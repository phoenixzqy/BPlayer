import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/downloads.dart';
import '../../core/models.dart';
import 'audio_integrity.dart';
import 'download_record.dart';
import 'download_transport.dart';

class ResumableHttpDownloads implements RemoteDownloadStore {
  ResumableHttpDownloads(
    this.directory, {
    this.maxJobs = 200,
    this.timeout = const Duration(seconds: 20),
    this.allowLoopbackHttp = false,
    this.providerSegmentBytes = 16 * 1024 * 1024,
  }) : assert(providerSegmentBytes > 0);
  final Directory directory;
  final int maxJobs;
  final Duration timeout;
  final int providerSegmentBytes;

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
      throw const AppFailure.localized(MessageKey.metadataLimit);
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
      throw const AppFailure.localized(MessageKey.waitForDownload);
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
      throw const AppFailure.localized(MessageKey.recoveryBusy);
    }
    await directory.create(recursive: true);
    final recovered = <RecoveredDownload>[];
    final retained = <String>{};
    await for (final entry in directory.list()) {
      if (entry is! File || !entry.path.endsWith('.resume.json')) continue;
      final record = await _read(entry);
      if (record == null) continue;
      final partial = _partial(record);
      if (recovered.length >= maxJobs) {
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
          if (record.digest == null && record.localDigest == null) {
            throw const AppFailure.localized(MessageKey.integrityFailed);
          }
          await verifyAudioFile(
            _final(record),
            record.total,
            record.digest ?? record.localDigest,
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

  Uri _authorizedUri(Track track, PlaybackSource source) {
    final uri = Uri.tryParse(source.uri);
    final stable = Uri.tryParse(track.source);
    final grant = source.downloadGrant;
    final fixture =
        uri != null &&
        allowLoopbackHttp &&
        uri.scheme == 'http' &&
        {'127.0.0.1', '::1'}.contains(uri.host);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.fragment.isNotEmpty ||
        !(fixture ||
            (uri.scheme == 'https' && (!uri.hasPort || uri.port == 443))) ||
        stable?.scheme == 'https' ||
        stable?.scheme == 'http' ||
        source.externalAudioUri != null ||
        grant == null ||
        grant.permission.trim().isEmpty ||
        (grant.bytes != null && grant.bytes! <= 0) ||
        (grant.sha256 != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(grant.sha256!)) ||
        !audioExtensions.contains(grant.extension) ||
        (grant.representation != null &&
            !RegExp(
              r'^[A-Za-z0-9:._-]{1,200}$',
            ).hasMatch(grant.representation!)) ||
        (grant.sha256 == null &&
            (grant.extension != '.m4a' || grant.representation == null)) ||
        (track.kind == SourceKind.bilibili &&
            (grant.representation == null ||
                !RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(track.source) ||
                track.cid == null ||
                track.cid! <= 0 ||
                (!fixture &&
                    !(uri.host.endsWith('.bilivideo.com') ||
                        uri.host.endsWith('.bilivideo.cn') ||
                        uri.host == 'upos-hz-mirrorakam.akamaized.net'))))) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    final literal = InternetAddress.tryParse(uri.host);
    if (!fixture &&
        (uri.host == 'localhost' ||
            uri.host.endsWith('.localhost') ||
            (literal != null && !publicDownloadAddress(literal)))) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    return uri;
  }

  List<Uri> _authorizedUris(Track track, PlaybackSource source) {
    final primary = _authorizedUri(track, source);
    final grant = source.downloadGrant!;
    if (grant.alternateUris.length > 7) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    final sanitizedGrant = RemoteDownloadGrant(
      sha256: grant.sha256,
      bytes: grant.bytes,
      extension: grant.extension,
      permission: grant.permission,
      representation: grant.representation,
    );
    final candidates = <String, Uri>{};
    candidates[primary.toString()] = primary;
    for (final value in grant.alternateUris) {
      final candidate = PlaybackSource(
        value,
        headers: source.headers,
        downloadGrant: sanitizedGrant,
      );
      final uri = _authorizedUri(track, candidate);
      candidates.putIfAbsent(uri.toString(), () => uri);
    }
    return List.unmodifiable(candidates.values);
  }

  Future<(int, String?, bool)> _probe(
    Uri uri,
    Map<String, String> headers,
    DownloadCancellation cancellation, {
    bool allowModified = true,
    bool useSystemAddressSelection = false,
  }) async {
    final client = downloadHttpClient(
      timeout,
      allowLoopbackHttp: allowLoopbackHttp,
      useSystemAddressSelection: useSystemAddressSelection,
    );
    cancellation.attach(() => client.close(force: true));
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.followRedirects = false;
      downloadHeaders(request.headers, headers);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final response = await request.close().timeout(timeout);
      _checkStatus(response.statusCode);
      final match = RegExp(r'^bytes 0-0/([1-9]\d*)$').firstMatch(
        response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
      );
      final total = match == null ? null : int.tryParse(match[1]!);
      if (response.statusCode != HttpStatus.partialContent ||
          total == null ||
          (response.contentLength >= 0 && response.contentLength != 1) ||
          (response.headers.value(HttpHeaders.contentEncodingHeader) ??
                  'identity') !=
              'identity') {
        throw const _InvalidTransfer(MessageKey.invalidRange);
      }
      var received = 0;
      await for (final chunk in response.timeout(timeout)) {
        received += chunk.length;
        if (received > 1) {
          throw const _InvalidTransfer(MessageKey.responseTooLarge);
        }
      }
      if (received != 1) {
        throw const AppFailure.localized(MessageKey.transferIncomplete);
      }
      final validator = _validator(
        response.headers,
        allowModified: allowModified,
      );
      return (total, validator.$1, validator.$2);
    } finally {
      client.close(force: true);
      cancellation.detach();
    }
  }

  Future<(Uri, int, String?, bool)> _probeAny(
    List<Uri> candidates,
    Map<String, String> headers,
    DownloadCancellation cancellation, {
    bool allowModified = true,
    bool useSystemAddressSelection = false,
  }) async {
    Object? lastError;
    StackTrace? lastStack;
    for (final uri in candidates) {
      try {
        final result = await _probe(
          uri,
          headers,
          cancellation,
          allowModified: allowModified,
          useSystemAddressSelection: useSystemAddressSelection,
        );
        return (uri, result.$1, result.$2, result.$3);
      } catch (error, stackTrace) {
        if (cancellation.cancelled || !_candidateFailure(error)) rethrow;
        lastError = error;
        lastStack = stackTrace;
      }
    }
    Error.throwWithStackTrace(lastError!, lastStack!);
  }

  Future<PlaybackSource> _refresh(
    Track track,
    PlaybackSource source,
    DownloadRecord record,
    Future<PlaybackSource> Function()? refresh,
    DownloadCancellation cancellation,
  ) async {
    if (refresh == null) {
      if (track.kind == SourceKind.bilibili) {
        throw const AppFailure.localized(MessageKey.downloadUnauthorized);
      }
      return source;
    }
    if (cancellation.cancelled) return source;
    final fresh = await refresh();
    final candidates = _authorizedUris(track, fresh);
    final grant = fresh.downloadGrant!;
    if (grant.sha256 != record.digest ||
        grant.extension != record.extension ||
        grant.representation != record.representation ||
        (grant.bytes != null && grant.bytes != record.total)) {
      throw const _InvalidTransfer(MessageKey.resourceChanged);
    }
    if (grant.bytes == null || track.kind == SourceKind.bilibili) {
      final probe = await _probeAny(
        candidates,
        fresh.headers,
        cancellation,
        allowModified: record.digest != null,
        useSystemAddressSelection: track.kind == SourceKind.bilibili,
      );
      if (probe.$2 != record.total) {
        throw const _InvalidTransfer(MessageKey.resourceLengthChanged);
      }
    }
    return fresh;
  }

  @override
  Future<RecoveredDownload> download(
    Track track,
    PlaybackSource source,
    DownloadCancellation cancellation,
    void Function(int, int) onProgress, {
    Future<PlaybackSource> Function()? refreshSource,
  }) async {
    if (_busy) throw const AppFailure.localized(MessageKey.remoteBusy);
    var candidates = _authorizedUris(track, source);
    var candidateIndex = 0;
    var uri = candidates.first;
    final grant = source.downloadGrant!;
    _busy = true;
    var record = DownloadRecord(
      track,
      grant.sha256,
      grant.bytes ?? 0,
      grant.extension,
      representation: grant.representation,
    );
    try {
      await directory.create(recursive: true);
      final previous = await _read(_metadata(track.id));
      if (previous != null) {
        if (previous.digest == record.digest &&
            (record.total == 0 || previous.total == record.total) &&
            previous.extension == record.extension &&
            previous.representation == record.representation) {
          record = previous;
        } else {
          await _discard(previous);
        }
      }
      if (grant.bytes == null || track.kind == SourceKind.bilibili) {
        final probe = await _probeAny(
          candidates,
          source.headers,
          cancellation,
          allowModified: grant.sha256 != null,
          useSystemAddressSelection: track.kind == SourceKind.bilibili,
        );
        uri = probe.$1;
        candidateIndex = candidates.indexOf(uri);
        if (grant.bytes != null && grant.bytes != probe.$2) {
          throw const _InvalidTransfer(MessageKey.resourceLengthChanged);
        }
        if (record.total != 0 &&
            (record.total != probe.$2 ||
                (record.validator != null &&
                    (record.validator != probe.$3 ||
                        record.modifiedValidator != probe.$4)))) {
          await _discard(record);
          record = DownloadRecord(
            track,
            grant.sha256,
            probe.$2,
            grant.extension,
            representation: grant.representation,
          );
        }
        record = DownloadRecord(
          track,
          grant.sha256,
          probe.$2,
          grant.extension,
          representation: grant.representation,
          localDigest: record.localDigest,
          validator: probe.$3,
          modifiedValidator: probe.$4,
        );
      }
      var jobs = 0;
      await for (final file in directory.list()) {
        if (file is File && file.path.endsWith('.resume.json')) jobs++;
      }
      final partial = _partial(record);
      var bytes = await partial.exists() ? await partial.length() : 0;
      if (previous == null && jobs >= maxJobs) {
        throw const AppFailure.localized(MessageKey.offlineListLimit);
      }
      if (bytes > record.total ||
          (bytes > 0 && bytes < record.total && record.validator == null)) {
        await _discard(record);
        bytes = 0;
      }
      var segmentedRanges = record.digest != null || record.validator != null;
      for (var attempt = 0; attempt < 2 && bytes < record.total; attempt++) {
        if (cancellation.cancelled) break;
        try {
          while (true) {
            try {
              record = await _transfer(
                uri,
                record,
                bytes,
                cancellation,
                onProgress,
                source.headers,
                requireRange: track.kind == SourceKind.bilibili,
                segmentedRanges: segmentedRanges,
              );
              break;
            } catch (error) {
              bytes = await partial.exists() ? await partial.length() : 0;
              // A failed segmented transfer may have persisted a newer validator.
              record = await _read(_metadata(track.id)) ?? record;
              if (cancellation.cancelled ||
                  !_candidateFailure(error) ||
                  candidateIndex + 1 >= candidates.length) {
                rethrow;
              }
              if (bytes > 0 && record.validator == null) {
                await _discard(record);
                bytes = 0;
              }
              uri = candidates[++candidateIndex];
              await Future<void>.delayed(
                Duration(milliseconds: 200 * candidateIndex),
              );
            }
          }
          bytes = await partial.exists() ? await partial.length() : 0;
          break;
        } on _RestartTransfer {
          await _discard(record);
          record = record.withValidator(null, false);
          bytes = 0;
          segmentedRanges = false;
          if (attempt == 1) {
            throw const _InvalidTransfer(MessageKey.resourceChanged);
          }
          source = await _refresh(
            track,
            source,
            record,
            refreshSource,
            cancellation,
          );
          candidates = _authorizedUris(track, source);
          candidateIndex = 0;
          uri = candidates.first;
        } on _RefreshTransfer {
          if (attempt == 1) {
            throw const AppFailure.localized(MessageKey.serverRejected);
          }
          source = await _refresh(
            track,
            source,
            record,
            refreshSource,
            cancellation,
          );
          candidates = _authorizedUris(track, source);
          candidateIndex = 0;
          uri = candidates.first;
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
      final localDigest = await verifyAudioFile(
        partial,
        record.total,
        record.digest ?? record.localDigest,
        record.extension,
      );
      record = record.verified(localDigest);
      await _write(record);
      if (cancellation.cancelled) {
        return RecoveredDownload(track, record.total, record.total);
      }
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
          (error is AppFailure &&
              {
                MessageKey.integrityFailed,
                MessageKey.containerMismatch,
                MessageKey.bilibiliDownloadNotPermitted,
                MessageKey.invalidAuthorization,
              }.contains(error.presentation.key));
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
      throw DownloadTransferFailure.localized(
        error is AppFailure
            ? error.presentation
            : error is _InvalidTransfer
            ? AppMessage(error.key)
            : error is _RefreshTransfer
            ? const AppMessage(MessageKey.serverRejected)
            : const AppMessage(MessageKey.transferInterrupted),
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
    Map<String, String> headers, {
    bool requireRange = false,
    bool segmentedRanges = true,
  }) async {
    final client = downloadHttpClient(
      timeout,
      allowLoopbackHttp: allowLoopbackHttp,
      useSystemAddressSelection: requireRange,
    );
    cancellation.attach(() => client.close(force: true));
    RandomAccessFile? output;
    try {
      var lastNotification = DateTime.fromMillisecondsSinceEpoch(0);
      while (offset < record.total && !cancellation.cancelled) {
        final requestedEnd =
            requireRange &&
                segmentedRanges &&
                offset + providerSegmentBytes < record.total
            ? offset + providerSegmentBytes - 1
            : record.total - 1;
        final request = await client.getUrl(uri).timeout(timeout);
        request.followRedirects = false;
        downloadHeaders(request.headers, headers);
        if (requireRange) {
          request.headers.set(
            HttpHeaders.rangeHeader,
            'bytes=$offset-$requestedEnd',
          );
        } else if (offset > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
        }
        if (offset > 0 && record.validator != null) {
          request.headers.set(HttpHeaders.ifRangeHeader, record.validator!);
        }
        final response = await request.close().timeout(timeout);
        if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
            offset > 0) {
          throw const _RestartTransfer();
        }
        _checkStatus(response.statusCode);
        if ((response.headers.value(HttpHeaders.contentEncodingHeader) ??
                'identity') !=
            'identity') {
          throw const _InvalidTransfer(MessageKey.encodedRange);
        }
        final validator = _validator(
          response.headers,
          allowModified: record.digest != null,
        );
        var expectedEnd = record.total - 1;
        if (response.statusCode == HttpStatus.partialContent) {
          final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(
            response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
          );
          expectedEnd = int.tryParse(match?[2] ?? '') ?? -1;
          if (match == null ||
              int.tryParse(match[1]!) != offset ||
              expectedEnd != requestedEnd ||
              int.tryParse(match[3]!) != record.total ||
              (response.contentLength >= 0 &&
                  response.contentLength != expectedEnd - offset + 1)) {
            throw const _InvalidTransfer(MessageKey.invalidRange);
          }
          if (offset > 0 &&
              record.validator != null &&
              (validator.$1 != record.validator ||
                  validator.$2 != record.modifiedValidator)) {
            throw const _RestartTransfer();
          }
        } else {
          offset = 0;
          if (response.contentLength >= 0 &&
              response.contentLength != record.total) {
            throw const _InvalidTransfer(MessageKey.resourceLengthChanged);
          }
        }
        record = record.withValidator(validator.$1, validator.$2);
        output ??= await _partial(
          record,
        ).open(mode: offset > 0 ? FileMode.append : FileMode.write);
        await _write(record);
        var bytes = offset;
        await for (final chunk in response.timeout(timeout)) {
          if (cancellation.cancelled) break;
          if (bytes + chunk.length > expectedEnd + 1) {
            throw const _InvalidTransfer(MessageKey.responseTooLarge);
          }
          await output.writeFrom(chunk);
          bytes += chunk.length;
          if (DateTime.now().difference(lastNotification).inMilliseconds >=
                  200 ||
              bytes == record.total) {
            onProgress(bytes, record.total);
            lastNotification = DateTime.now();
          }
        }
        await output.flush();
        if (cancellation.cancelled) break;
        if (bytes != expectedEnd + 1) {
          throw const AppFailure.localized(MessageKey.transferIncomplete);
        }
        offset = bytes;
        if (requireRange &&
            offset < record.total &&
            record.digest == null &&
            record.validator == null) {
          throw const _InvalidTransfer(MessageKey.resourceChanged);
        }
        if (!requireRange) break;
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

  void _checkStatus(int status) {
    if (status == 200 || status == 206) return;
    // HTTP rejection says nothing about the validity of bytes already saved.
    if ({403, 404, 410}.contains(status)) throw const _RefreshTransfer();
    throw AppFailure.localized(switch (status) {
      401 => MessageKey.loginRequired,
      412 || 429 => MessageKey.riskControl,
      408 || 500 || 502 || 503 || 504 => MessageKey.networkFailed,
      _ => MessageKey.serverRejected,
    });
  }

  (String?, bool) _validator(HttpHeaders headers, {bool allowModified = true}) {
    final etag = headers.value(HttpHeaders.etagHeader);
    if (etag != null && RegExp(r'^"[A-Za-z0-9._:-]{1,200}"$').hasMatch(etag)) {
      return (etag, false);
    }
    final modified = allowModified
        ? headers.value(HttpHeaders.lastModifiedHeader)
        : null;
    if (modified != null) {
      try {
        return (HttpDate.format(HttpDate.parse(modified)), true);
      } on FormatException {
        return (null, false);
      }
    }
    return (null, false);
  }

  bool _candidateFailure(Object error) =>
      error is SocketException ||
      error is HttpException ||
      error is TimeoutException ||
      error is TlsException ||
      error is _RefreshTransfer ||
      (error is AppFailure &&
          {
            MessageKey.transferIncomplete,
            MessageKey.networkFailed,
          }.contains(error.presentation.key));
}

class _RestartTransfer implements Exception {
  const _RestartTransfer();
}

class _RefreshTransfer implements Exception {
  const _RefreshTransfer();
}

class _InvalidTransfer implements Exception {
  const _InvalidTransfer(this.key);
  final MessageKey key;
}
