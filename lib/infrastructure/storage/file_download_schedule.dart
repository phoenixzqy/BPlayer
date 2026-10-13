import 'dart:convert';
import 'dart:io';
import '../../core/download_schedule_state.dart';

/// Account-private pacing metadata contains only times and a bounded counter.
class FileDownloadSchedule implements DownloadScheduleStore {
  const FileDownloadSchedule(this.file);
  final File file;
  @override
  Future<DownloadScheduleState?> read() async {
    if (!await file.exists()) return null;
    if (await file.length() > 2048) {
      throw const FormatException('Invalid schedule');
    }
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['starts'] is! int ||
        (value['starts'] as int) < 0 ||
        (value['starts'] as int) > 200) {
      throw const FormatException('Invalid schedule');
    }
    DateTime? date(String key) {
      final entry = value[key];
      if (entry == null) return null;
      if (entry is! String || entry.length > 32) {
        throw const FormatException('Invalid schedule');
      }
      return DateTime.parse(entry);
    }

    return DownloadScheduleState(
      nextStart: date('nextStart'),
      bucketStart: date('bucketStart'),
      starts: value['starts'] as int,
      cooldownUntil: date('cooldownUntil'),
    );
  }

  @override
  Future<void> write(DownloadScheduleState state) async {
    await file.parent.create(recursive: true);
    final staging = File('${file.path}.new');
    await staging.writeAsString(
      jsonEncode({
        'version': 1,
        'starts': state.starts,
        'nextStart': state.nextStart?.toUtc().toIso8601String(),
        'bucketStart': state.bucketStart?.toUtc().toIso8601String(),
        'cooldownUntil': state.cooldownUntil?.toUtc().toIso8601String(),
      }),
      flush: true,
    );
    await staging.rename(file.path);
  }
}
