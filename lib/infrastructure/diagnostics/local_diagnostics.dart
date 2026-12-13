import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/diagnostics.dart';
import '../../core/models.dart';
import '../../core/media.dart';

/// Two 256 KiB files per account, at most 64 pending writes, and a bounded
/// 64 KiB report. Writes are lazy and serialized; playback never awaits disk.
class LocalDiagnostics implements DiagnosticStore {
  static final _buildFormat = RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}\+\d{1,10}$');
  LocalDiagnostics(
    this.directory, {
    this.maxFileBytes = 256 * 1024,
    this.maxReportBytes = 64 * 1024,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final Directory directory;
  final int maxFileBytes;
  final int maxReportBytes;
  final DateTime Function() _clock;
  Future<void> _writes = Future.value();
  int _pending = 0;
  int _dropped = 0;
  bool _closed = false;
  bool _writeFailed = false;
  @override
  String get path => p.join(directory.path, 'failures.jsonl');
  File get _file => File(path);
  File get _previous => File('$path.1');

  @override
  void record(DiagnosticEvent event) {
    if (_closed) return;
    if (_pending >= 64) {
      _dropped++;
      return;
    }
    final line = '${jsonEncode(event.toJson(_clock()))}\n';
    _pending++;
    _writes = _writes.then((_) async {
      try {
        await directory.create(recursive: true);
        if (await _file.exists() &&
            await _file.length() + utf8.encode(line).length > maxFileBytes) {
          if (await _previous.exists()) await _previous.delete();
          await _file.rename(_previous.path);
        }
        await _file.writeAsString(line, mode: FileMode.append, flush: true);
        _writeFailed = false;
      } on FileSystemException {
        _writeFailed = true;
        _dropped++;
      } finally {
        _pending--;
      }
    });
  }

  @override
  Future<DiagnosticReport> read() async {
    await _writes;
    if (_writeFailed) {
      throw const FileSystemException('Diagnostics unavailable');
    }
    final lines = <String>[];
    var remaining = maxReportBytes;
    for (final file in [_file, _previous]) {
      if (remaining <= 0 || !await file.exists()) continue;
      final length = await file.length();
      final start = (length - remaining).clamp(0, length);
      final bytes = await file
          .openRead(start)
          .fold<List<int>>([], (a, b) => a..addAll(b));
      var content = utf8.decode(bytes, allowMalformed: true);
      if (start > 0) {
        final newline = content.indexOf('\n');
        content = newline < 0 ? '' : content.substring(newline + 1);
      }
      remaining -= bytes.length;
      // Only re-export records matching our schema, even if storage was edited.
      final valid = content.split('\n').where(_validLine).toList();
      lines.insertAll(0, valid);
    }
    return DiagnosticReport(
      'BPlayer local diagnostics\nPlatform: ${Platform.operatingSystem}\n'
      'Dropped events: $_dropped\n'
      'Streaming target: 300s; forward cache: 32 MiB per demuxer\n'
      'No cookies, signed URLs, titles, account IDs, or device paths included.\n\n'
      '${lines.join('\n')}',
      empty: lines.isEmpty,
      dropped: _dropped,
    );
  }

  bool _validLine(String line) {
    try {
      final value = jsonDecode(line);
      if (value is! Map<String, dynamic>) return false;
      final time = value['time'];
      if (time is! String ||
          time.length > 32 ||
          DateTime.tryParse(time) == null) {
        return false;
      }
      if (!DiagnosticOperation.values.any(
            (v) => v.name == value['operation'],
          ) ||
          !DiagnosticPhase.values.any((v) => v.name == value['phase'])) {
        return false;
      }
      for (final entry in value.entries) {
        switch (entry.key) {
          case 'time':
          case 'operation':
          case 'phase':
            break;
          case 'reason':
            if (!MessageKey.values.any((v) => v.name == entry.value)) {
              return false;
            }
          case 'mediaMode':
            if (!MediaMode.values.any((v) => v.name == entry.value)) {
              return false;
            }
          case 'build':
            final build = entry.value;
            if (build is! String ||
                build.length > 31 ||
                !_buildFormat.hasMatch(build)) {
              return false;
            }
          case 'stage':
            if (!DiagnosticStage.values.any(
              (stage) => stage.name == entry.value,
            )) {
              return false;
            }
          case 'cdn':
            if (!DiagnosticCdn.values.any(
              (family) => family.name == entry.value,
            )) {
              return false;
            }
          case 'sourceChanged':
          case 'cdnHostChanged':
            if (entry.value is! bool) return false;
          case 'probeFailure':
            if (!StreamProbeFailure.values.any(
              (failure) => failure.name == entry.value,
            )) {
              return false;
            }
          case 'probeElapsedMs':
            final elapsed = entry.value;
            if (elapsed is! int || elapsed < 0) return false;
          case 'httpStatus':
          case 'providerCode':
          case 'attempt':
          case 'savedBytes':
          case 'totalBytes':
          case 'delaySeconds':
          case 'positionSeconds':
          case 'secondsUntilExpiry':
          case 'bufferedSeconds':
          case 'byteOffset':
            if (entry.value is! int) return false;
          default:
            return false;
        }
      }
      return true;
    } on FormatException {
      return false;
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _writes;
  }
}
