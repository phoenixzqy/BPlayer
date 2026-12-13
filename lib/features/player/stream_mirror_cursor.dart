import '../../core/models.dart';

class StreamMirrorCursor {
  StreamMirrorCursor(this._source)
    : _primary = _Mirrors(_source.uri, _source.streamMirrors!.primary),
      _audio = _source.externalAudioUri == null
          ? null
          : _Mirrors(
              _source.externalAudioUri!,
              _source.streamMirrors!.externalAudio,
            );

  final PlaybackSource _source;
  final _Mirrors _primary;
  final _Mirrors? _audio;
  bool _preferAudio = false;
  bool _exhausted = false;

  Map<String, String> get headers => _source.headers;

  bool get hasRemaining =>
      !_exhausted && (_primary.hasRemaining || (_audio?.hasRemaining ?? false));

  Future<PlaybackSource?> next(Future<bool> Function(String) probe) async {
    final audio = _audio;
    final bool available;
    if (_primary.selected == null ||
        (audio != null && audio.selected == null)) {
      available =
          await _primary.advance(probe) &&
          (audio == null || await audio.advance(probe));
    } else if (audio == null) {
      available = await _primary.advance(probe);
    } else {
      final first = _preferAudio ? audio : _primary;
      final second = _preferAudio ? _primary : audio;
      final firstAdvanced = await first.advance(probe);
      available = firstAdvanced || await second.advance(probe);
      _preferAudio = firstAdvanced ? first == _primary : second == _primary;
    }
    if (!available) {
      _exhausted = true;
      return null;
    }
    return PlaybackSource(
      _primary.selected!,
      externalAudioUri: audio?.selected,
      headers: _source.headers,
    );
  }
}

class _Mirrors {
  _Mirrors(String base, List<String> backups) : _urls = [base, ...backups];

  final List<String> _urls;
  int _index = 0;
  String? selected;

  bool get hasRemaining => _index < _urls.length;

  Future<bool> advance(Future<bool> Function(String) probe) async {
    while (hasRemaining) {
      final uri = _urls[_index++];
      if (await probe(uri)) {
        selected = uri;
        return true;
      }
    }
    return false;
  }
}
