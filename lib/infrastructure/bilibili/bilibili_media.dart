import '../../core/media.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';

/// Observed CDN families, not arbitrary hosts supplied by pasted source URLs.
bool isBilibiliMediaUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    (!uri.hasPort || uri.port == 443) &&
    uri.fragment.isEmpty &&
    (uri.host.endsWith('.bilivideo.com') ||
        uri.host.endsWith('.bilivideo.cn') ||
        uri.host == 'upos-hz-mirrorakam.akamaized.net');

class BilibiliMediaSelection {
  const BilibiliMediaSelection(this.audio, this.audioUris, this.source);
  final Map audio;
  final List<Uri> audioUris;
  final PlaybackSource source;
}

bool _inactive(Object? value) => value == false || value == 0;

bool protectedMedia(Map data) {
  for (final key in [
    'is_drm',
    'drm_tech_type',
    'is_preview',
    'is_trial',
    'is_upower_preview',
  ]) {
    if (data.containsKey(key) && !_inactive(data[key])) return true;
  }
  for (final key in [
    'drm',
    'drm_info',
    'contentProtection',
    'content_protection',
    'protection',
  ]) {
    if (data.containsKey(key) &&
        data[key] != null &&
        data[key] != '' &&
        !_inactive(data[key])) {
      return true;
    }
  }
  return false;
}

/// Community video/info.md reviewed 2026-09-21. Missing permission is not consent.
void requireBilibiliDownloadPermission(Map data, Track track) {
  final rights = data['rights'];
  final season = data['ugc_season'];
  if (data['bvid'] != track.source ||
      data['state'] != 0 ||
      data['no_cache'] != false ||
      rights is! Map ||
      rights['download'] != 1 ||
      rights['pay'] != 0 ||
      rights['ugc_pay'] != 0 ||
      rights['ugc_pay_preview'] != 0 ||
      rights['arc_pay'] != 0 ||
      rights['movie'] != 0 ||
      data['is_chargeable_season'] != false ||
      data['is_upower_exclusive'] != false ||
      (data.containsKey('is_upower_play') && data['is_upower_play'] != false) ||
      (data.containsKey('is_upower_preview') &&
          data['is_upower_preview'] != false) ||
      (data['redirect_url'] != null && data['redirect_url'] != '') ||
      (season != null &&
          (season is! Map || season['is_pay_season'] != false)) ||
      protectedMedia(data) ||
      protectedMedia(rights)) {
    throw const AppFailure.localized(MessageKey.bilibiliDownloadNotPermitted);
  }
}

Uri _uri(Map item) {
  final uri = Uri.tryParse('${item['baseUrl'] ?? item['base_url']}');
  if (uri == null || !isBilibiliMediaUri(uri)) {
    throw const AppFailure.localized(MessageKey.unsafeMedia);
  }
  return uri;
}

List<Uri> _mediaUris(Map item, {bool preferDirect = false}) {
  final primary = _uri(item);
  final rawBackups = item['backupUrl'] ?? item['backup_url'];
  final candidates = <Uri>[primary];
  if (rawBackups is List) {
    for (final value in rawBackups.take(7)) {
      final uri = Uri.tryParse('$value');
      if (uri != null && isBilibiliMediaUri(uri)) candidates.add(uri);
    }
  }
  final unique = <String, Uri>{for (final uri in candidates) '$uri': uri};
  if (!preferDirect) return List.unmodifiable(unique.values);
  final direct = unique.values
      .where((uri) => !uri.host.split('.').contains('mcdn'))
      .toList();
  return List.unmodifiable(direct.isEmpty ? unique.values : direct);
}

List<String> _mirrors(List<Uri> uris) =>
    List.unmodifiable(uris.skip(1).map((uri) => uri.toString()));

double _frameRate(Object? value) {
  final parts = '$value'.split('/');
  final numerator = double.tryParse(parts.first);
  final denominator = parts.length == 1 ? 1.0 : double.tryParse(parts.last);
  if (numerator == null || denominator == null || denominator <= 0) return -1;
  return numerator / denominator;
}

BilibiliMediaSelection selectBilibiliMedia(
  Map<String, dynamic> data,
  MediaMode mode, {
  bool downloadableAudio = false,
}) {
  final dash = data['dash'];
  if (downloadableAudio &&
      data.containsKey('no_cache') &&
      data['no_cache'] != false) {
    throw const AppFailure.localized(MessageKey.bilibiliDownloadNotPermitted);
  }
  if (protectedMedia(data) || (dash is Map && protectedMedia(dash))) {
    throw const AppFailure.localized(MessageKey.bilibiliProtectedMedia);
  }
  if (dash is! Map || dash['audio'] is! List) {
    throw const AppFailure.localized(MessageKey.noAudio);
  }
  final rawAudio = dash['audio'] as List;
  if (rawAudio.length > 64) {
    throw const AppFailure.localized(MessageKey.unexpectedResponse);
  }
  final audio =
      rawAudio
          .whereType<Map>()
          .where(
            (item) =>
                !protectedMedia(item) &&
                item['bandwidth'] is num &&
                item['bandwidth'] > 0 &&
                (!downloadableAudio ||
                    ((item['mimeType'] ?? item['mime_type']) == 'audio/mp4' &&
                        {
                          'mp4a.40.2',
                          'mp4a.40.5',
                          'mp4a.40.29',
                        }.contains(item['codecs']) &&
                        {30216, 30232, 30280}.contains(item['id']))),
          )
          .toList()
        ..sort(
          (a, b) => (a['bandwidth'] as num).compareTo(b['bandwidth'] as num),
        );
  if (audio.isEmpty) {
    throw const AppFailure.localized(MessageKey.noAudio);
  }
  final selected = audio.first;
  final audioUris = _mediaUris(selected, preferDirect: downloadableAudio);
  final audioUri = audioUris.first.toString();
  List<Uri>? videoUris;
  if (mode == MediaMode.video) {
    final rawVideo = dash['video'];
    if (rawVideo is! List || rawVideo.length > 128) {
      throw const AppFailure.localized(MessageKey.bilibiliVideoUnavailable);
    }
    final video = rawVideo.whereType<Map>().where((item) {
      final width = item['width'];
      final height = item['height'];
      final fps = _frameRate(item['frameRate'] ?? item['frame_rate']);
      return !protectedMedia(item) &&
          item['codecid'] == 7 &&
          '${item['codecs']}'.startsWith('avc1.') &&
          (item['mimeType'] ?? item['mime_type']) == 'video/mp4' &&
          width is int &&
          height is int &&
          width > 0 &&
          height > 0 &&
          width <= 1280 &&
          height <= 1280 &&
          width * height <= 1280 * 720 &&
          fps > 0 &&
          fps <= 30 &&
          item['bandwidth'] is num &&
          item['bandwidth'] > 0;
    }).toList();
    video.sort((a, b) {
      final aBaseline = '${a['codecs']}'.startsWith('avc1.42');
      final bBaseline = '${b['codecs']}'.startsWith('avc1.42');
      if (aBaseline != bBaseline) return aBaseline ? -1 : 1;
      final pixels = ((b['width'] as int) * (b['height'] as int)).compareTo(
        (a['width'] as int) * (a['height'] as int),
      );
      return pixels != 0
          ? pixels
          : (a['bandwidth'] as num).compareTo(b['bandwidth'] as num);
    });
    if (video.isEmpty) {
      throw const AppFailure.localized(MessageKey.bilibiliVideoUnavailable);
    }
    videoUris = _mediaUris(video.first);
  }
  return BilibiliMediaSelection(
    selected,
    audioUris,
    PlaybackSource(
      videoUris?.first.toString() ?? audioUri,
      externalAudioUri: videoUris == null ? null : audioUri,
      streamMirrors: downloadableAudio
          ? null
          : StreamMirrors(
              primary: _mirrors(videoUris ?? audioUris),
              externalAudio: videoUris == null ? const [] : _mirrors(audioUris),
            ),
      headers: {
        'Referer': 'https://www.bilibili.com/',
        'User-Agent': BilibiliApi.userAgent,
      },
    ),
  );
}
