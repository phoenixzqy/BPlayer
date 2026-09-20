import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../../core/downloads.dart';
import '../../core/models.dart';
import 'audio_integrity.dart';
import 'download_record.dart';

class ResumableHttpDownloads implements RemoteDownloadStore {
  ResumableHttpDownloads(
    this.directory, {
    this.quotaBytes = 1024 * 1024 * 1024,
    this.maxJobs = 200,
    this.timeout = const Duration(seconds: 20),
    this.allowLoopbackHttp = false,
  });
  final Directory directory;
  final int quotaBytes;
  final int maxJobs;
  final Duration timeout;

  /// Only deterministic loopback fixtures may opt into plaintext transport.
  final bool allowLoopbackHttp;
  bool _busy = false;
  String _key(String id) => sha256.convert(utf8.encode(id)).toString();
  File _metadata(String id) =>
      File(p.join(directory.path, '${_key(id)}.resume.json'));
  File _final(DownloadRecord record) => File(
    p.join(directory.path, '${_key(record.track.id)}${record.extension}'),
  );
  File _partial(DownloadRecord record) => File('${_final(record).path}.part');

  Future<DownloadRecord?> _read(File file) async {
    if (!await file.exists()) return null;
    try {
      if (await file.length() > 16384) throw const FormatException();
      final record = DownloadRecord.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
      if (p.basename(file.path) !=
          p.basename(_metadata(record.track.id).path)) {
        throw const FormatException();
      }
      return record;
    } on FormatException {
      await file.delete();
      return null;
    } on TypeError {
      await file.delete();
      return null;
    } on ArgumentError {
      await file.delete();
      return null;
    }
  }

  Future<void> _write(DownloadRecord record) async {
    final file = _metadata(record.track.id);
    final staging = File('${file.path}.new');
    final json = jsonEncode(record.toJson());
    if (utf8.encode(json).length > 16384) {
      throw const AppFailure(
        'Download recovery metadata exceeds its size limit.',
      );
    }
    await staging.writeAsString(json, flush: true);
    await staging.rename(file.path);
  }

  Future<void> _discard(DownloadRecord record) async {
    final partial = _partial(record);
    if (await partial.exists()) await partial.delete();
    await acknowledge(record.track.id);
  }

  @override
  Future<void> acknowledge(String trackId) async {
    for (final file in [
      _metadata(trackId),
      File('${_metadata(trackId).path}.new'),
    ]) {
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<void> remove(String trackId) async {
    if (_busy) {
      throw const AppFailure(
        'Wait for the active download before removing files.',
      );
    }
    for (final extension in audioExtensions) {
      for (final suffix in ['', '.part']) {
        final file = File(
          p.join(directory.path, '${_key(trackId)}$extension$suffix'),
        );
        if (await file.exists()) await file.delete();
      }
    }
    await acknowledge(trackId);
  }

  @override
  Future<List<RecoveredDownload>> recover() async {
    if (_busy) {
      throw const AppFailure(
        'Cannot recover downloads while a transfer is active.',
      );
    }
    await directory.create(recursive: true);
    final recovered = <RecoveredDownload>[];
    final retained = <String>{};
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.resume.json')) continue;
      final record = await _read(entry);
      if (record == null) continue;
      final partial = _partial(record);
      if (recovered.length >= maxJobs || record.total > quotaBytes) {
        await _discard(record);
        continue;
      }
      if (await partial.exists()) {
        final bytes = await partial.length();
        if (bytes > 0 &&
            bytes <= record.total &&
            (record.validator != null || bytes == record.total)) {
          retained.add(partial.path);
          recovered.add(RecoveredDownload(record.track, bytes, record.total));
        } else {
          await _discard(record);
        }
      } else if (await _final(record).exists()) {
        try {
          await verifyAudioFile(
            _final(record),
            record.total,
            record.digest,
            record.extension,
          );
          recovered.add(
            RecoveredDownload(
              record.track,
              record.total,
              record.total,
              completedPath: _final(record).path,
            ),
          );
        } on AppFailure {
          await acknowledge(record.track.id);
        }
      } else {
        await acknowledge(record.track.id);
      }
    }
    await for (final entry in directory.list()) {
      if (entry is File &&
          ((entry.path.endsWith('.part') && !retained.contains(entry.path)) ||
              entry.path.endsWith('.resume.json.new'))) {
        await entry.delete();
      }
    }
    return recovered;
  }

  @override
  Future<RecoveredDownload> download(
    Track track,
    PlaybackSource source,
    DownloadCancellation cancellation,
    void Function(int, int) onProgress,
  ) async {
    if (_busy) throw const AppFailure('One remote download is already active.');
    final uri = Uri.tryParse(source.uri);
    final stableUri = Uri.tryParse(track.source);
    final grant = source.downloadGrant;
    final loopback =
        uri != null &&
        allowLoopbackHttp &&
        uri.scheme == 'http' &&
        {'127.0.0.1', '::1'}.contains(uri.host);
    if (track.kind == SourceKind.bilibili ||
        stableUri?.scheme == 'http' ||
        stableUri?.scheme == 'https' ||
        grant == null ||
        grant.permission.trim().isEmpty ||
        grant.bytes <= 0 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(grant.sha256) ||
        !audioExtensions.contains(grant.extension) ||
        uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !(uri.scheme == 'https' || loopback)) {
      throw const AppFailure(
        'This remote source has no valid, explicit offline authorization.',
      );
    }
    _busy = true;
    var record = DownloadRecord(
      track,
      grant.sha256,
      grant.bytes,
      grant.extension,
    );
    try {
      await directory.create(recursive: true);
      final previous = await _read(_metadata(track.id));
      if (previous != null) {
        if (previous.digest == record.digest &&
            previous.total == record.total &&
            previous.extension == record.extension) {
          record = previous;
        } else {
          await _discard(previous);
        }
      }
      var used = 0;
      var jobs = 0;
      await for (final file in directory.list()) {
        if (file is File) {
          used += await file.length();
          if (file.path.endsWith('.resume.json')) jobs++;
        }
      }
      final partial = _partial(record);
      var bytes = await partial.exists() ? await partial.length() : 0;
      if (record.total > quotaBytes ||
          used + record.total - bytes + 16384 > quotaBytes ||
          (previous == null && jobs >= maxJobs)) {
        throw const AppFailure(
          'Offline quota exceeded. Remove copies or partial downloads before retrying.',
        );
      }
      if (bytes > record.total ||
          (bytes > 0 && bytes < record.total && record.validator == null)) {
        await _discard(record);
        bytes = 0;
      }
      for (var attempt = 0; attempt < 2 && bytes < record.total; attempt++) {
        if (cancellation.cancelled) break;
        try {
          record = await _transfer(
            uri,
            record,
            bytes,
            cancellation,
            onProgress,
          );
          bytes = await partial.exists() ? await partial.length() : 0;
          break;
        } on _RestartTransfer {
          await _discard(record);
          record = record.withValidator(null, false);
          bytes = 0;
          if (attempt == 1) {
            throw const _InvalidTransfer(
              'The server repeatedly changed the download resource.',
            );
          }
        }
      }
      bytes = await partial.exists() ? await partial.length() : 0;
      if (cancellation.cancelled) {
        if (bytes == 0 || (record.validator == null && bytes != record.total)) {
          await _discard(record);
          bytes = 0;
        }
        return RecoveredDownload(track, bytes, record.total);
      }
      await verifyAudioFile(
        partial,
        record.total,
        record.digest,
        record.extension,
      );
      await partial.rename(_final(record).path);
      // Recovery metadata stays until the caller commits the SQLite reference.
      return RecoveredDownload(
        track,
        record.total,
        record.total,
        completedPath: _final(record).path,
      );
    } catch (error) {
      final saved = await _read(_metadata(track.id));
      final partial = _partial(record);
      var bytes = await partial.exists() ? await partial.length() : 0;
      final invalid =
          error is _InvalidTransfer ||
          (error is AppFailure && error.message.contains('integrity')) ||
          (error is AppFailure && error.message.contains('container'));
      final resumable =
          !invalid &&
          bytes > 0 &&
          bytes <= record.total &&
          (saved?.validator != null || bytes == record.total);
      if (!resumable) {
        await _discard(record);
        bytes = 0;
      }
      if (cancellation.cancelled) {
        return RecoveredDownload(track, bytes, record.total);
      }
      throw DownloadTransferFailure(
        error is AppFailure
            ? error.message
            : error is _InvalidTransfer
            ? error.message
            : 'Transfer interrupted. Retry or resume when the connection is available.',
        resumable: resumable,
        bytes: bytes,
        total: record.total,
      );
    } finally {
      cancellation.detach();
      _busy = false;
    }
  }

  Future<DownloadRecord> _transfer(
    Uri uri,
    DownloadRecord record,
    int offset,
    DownloadCancellation cancellation,
    void Function(int, int) onProgress,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..autoUncompress = false;
    cancellation.attach(() => client.close(force: true));
    RandomAccessFile? output;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'BPlayer/0.1 authorized-download',
      );
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
        request.headers.set(HttpHeaders.ifRangeHeader, record.validator!);
      }
      final response = await request.close().timeout(timeout);
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          offset > 0) {
        throw const _RestartTransfer();
      }
      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw const AppFailure(
          'The authorized media server rejected the download. No redirects or authentication are followed.',
        );
      }
      if ((response.headers.value(HttpHeaders.contentEncodingHeader) ??
              'identity') !=
          'identity') {
        throw const _InvalidTransfer(
          'Encoded range responses are not supported.',
        );
      }
      final validator = _validator(response.headers);
      if (response.statusCode == HttpStatus.partialContent) {
        final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(
          response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
        );
        if (match == null ||
            int.tryParse(match[1]!) != offset ||
            int.tryParse(match[2]!) != record.total - 1 ||
            int.tryParse(match[3]!) != record.total ||
            (response.contentLength >= 0 &&
                response.contentLength != record.total - offset)) {
          throw const _InvalidTransfer(
            'The server returned a malformed or inconsistent Content-Range.',
          );
        }
        if (offset > 0 &&
            (validator.$1 != record.validator ||
                validator.$2 != record.modifiedValidator)) {
          throw const _RestartTransfer();
        }
      } else {
        offset = 0;
        if (response.contentLength >= 0 &&
            response.contentLength != record.total) {
          throw const _InvalidTransfer(
            'The remote resource length changed. Obtain fresh authorization before downloading.',
          );
        }
      }
      record = record.withValidator(validator.$1, validator.$2);
      output = await _partial(
        record,
      ).open(mode: offset > 0 ? FileMode.append : FileMode.write);
      await _write(record);
      var bytes = offset;
      var lastNotification = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in response.timeout(timeout)) {
        if (cancellation.cancelled) break;
        if (bytes + chunk.length > record.total) {
          throw const _InvalidTransfer(
            'The response exceeded the authorized size.',
          );
        }
        await output.writeFrom(chunk);
        bytes += chunk.length;
        if (DateTime.now().difference(lastNotification).inMilliseconds >= 200 ||
            bytes == record.total) {
          onProgress(bytes, record.total);
          lastNotification = DateTime.now();
        }
      }
      await output.flush();
      if (!cancellation.cancelled && bytes != record.total) {
        throw const AppFailure(
          'Transfer interrupted before the authorized audio was complete.',
        );
      }
      return record;
    } finally {
      if (output != null) {
        try {
          await output.flush();
        } finally {
          await output.close();
        }
      }
      client.close(force: true);
      cancellation.detach();
    }
  }

  (String?, bool) _validator(HttpHeaders headers) {
    final etag = headers.value(HttpHeaders.etagHeader);
    if (etag != null && RegExp(r'^"[^"\r\n]{1,200}"$').hasMatch(etag)) {
      return (etag, false);
    }
    final modified = headers.value(HttpHeaders.lastModifiedHeader);
    if (modified != null) {
      try {
        return (HttpDate.format(HttpDate.parse(modified)), true);
      } on FormatException {
        return (null, false);
      }
    }
    return (null, false);
  }
}

class _RestartTransfer implements Exception {
  const _RestartTransfer();
}

class _InvalidTransfer implements Exception {
  const _InvalidTransfer(this.message);
  final String message;
}
