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
    this.representation,
    this.localDigest,
  });
  final Track track;
  final String? digest;
  final int total;
  final String extension;
  final String? validator;
  final bool modifiedValidator;
  final String? representation;
  final String? localDigest;
  DownloadRecord withValidator(String? value, bool modified) => DownloadRecord(
    track,
    digest,
    total,
    extension,
    validator: value,
    modifiedValidator: modified,
    representation: representation,
    localDigest: localDigest,
  );
  DownloadRecord verified(String value) => DownloadRecord(
    track,
    digest,
    total,
    extension,
    validator: validator,
    modifiedValidator: modifiedValidator,
    representation: representation,
    localDigest: value,
  );
  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'digest': digest,
    'total': total,
    'extension': extension,
    'validator': validator,
    'modifiedValidator': modifiedValidator,
    'representation': representation,
    'localDigest': localDigest,
  };
  factory DownloadRecord.fromJson(Map<String, dynamic> value) {
    final record = DownloadRecord(
      Track.fromJson(Map<String, dynamic>.from(value['track'] as Map)),
      value['digest'] as String?,
      value['total'] as int,
      value['extension'] as String,
      validator: value['validator'] as String?,
      modifiedValidator: value['modifiedValidator'] as bool? ?? false,
      representation: value['representation'] as String?,
      localDigest: value['localDigest'] as String?,
    );
    if ((record.digest != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(record.digest!)) ||
        (record.localDigest != null &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(record.localDigest!)) ||
        (record.digest == null &&
            (record.extension != '.m4a' || record.representation == null)) ||
        (record.representation != null &&
            !RegExp(
              r'^[A-Za-z0-9:._-]{1,200}$',
            ).hasMatch(record.representation!)) ||
        (record.track.kind == SourceKind.bilibili &&
            (!RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(record.track.source) ||
                record.track.cid == null ||
                record.track.cid! <= 0)) ||
        record.total <= 0 ||
        !audioExtensions.contains(record.extension) ||
        (record.validator != null &&
            (record.validator!.length > 256 ||
                record.validator!.contains(RegExp(r'[\r\n]')) ||
                record.validator!.contains('://')))) {
      throw const FormatException('Invalid download recovery record');
    }
    return record;
  }
}
