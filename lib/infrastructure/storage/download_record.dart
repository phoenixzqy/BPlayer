import '../../core/models.dart';

const audioExtensions = {
  '.wav',
  '.mp3',
  '.m4a',
  '.flac',
  '.ogg',
  '.aac',
  '.opus',
};

class DownloadRecord {
  const DownloadRecord(
    this.track,
    this.digest,
    this.total,
    this.extension, {
    this.validator,
    this.modifiedValidator = false,
  });
  final Track track;
  final String digest;
  final int total;
  final String extension;
  final String? validator;
  final bool modifiedValidator;
  DownloadRecord withValidator(String? value, bool modified) => DownloadRecord(
    track,
    digest,
    total,
    extension,
    validator: value,
    modifiedValidator: modified,
  );
  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'digest': digest,
    'total': total,
    'extension': extension,
    'validator': validator,
    'modifiedValidator': modifiedValidator,
  };
  factory DownloadRecord.fromJson(Map<String, dynamic> value) {
    final record = DownloadRecord(
      Track.fromJson(Map<String, dynamic>.from(value['track'] as Map)),
      value['digest'] as String,
      value['total'] as int,
      value['extension'] as String,
      validator: value['validator'] as String?,
      modifiedValidator: value['modifiedValidator'] as bool? ?? false,
    );
    if (record.track.kind == SourceKind.bilibili ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(record.digest) ||
        record.total <= 0 ||
        !audioExtensions.contains(record.extension) ||
        (record.validator != null &&
            (record.validator!.length > 256 ||
                record.validator!.contains(RegExp(r'[\r\n]'))))) {
      throw const FormatException('Invalid download recovery record');
    }
    return record;
  }
}
