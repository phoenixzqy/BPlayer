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
  bool _exhausted = false;

  Map<String, String> get headers => _source.headers;

  bool get hasRemaining =>
      !_exhausted && (_primary.hasRemaining || (_audio?.hasRemaining ?? false));

  Future<PlaybackSource?> next(Future<bool> Function(String) probe) async {
    if (_exhausted) return null;
    final audio = _audio;
    final bool available;
    if (_primary.selected == null ||
        (audio != null && audio.selected == null)) {
      available =
          await _primary.advance(probe) &&
          (audio == null || await audio.advance(probe));
    } else if (audio == null) {
      available = await _primary.advance(probe);
    } else if (await audio.advance(probe)) {
      available = true;
    } else if (await _primary.advance(probe)) {
      audio.rewind();
      available = await audio.advance(probe);
    } else {
      available = false;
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
  final List<String> _available = [];
  int _nextProbe = 0;
  int _selectedIndex = -1;

  String? get selected =>
      _selectedIndex < 0 ? null : _available[_selectedIndex];

  bool get hasRemaining =>
      _selectedIndex + 1 < _available.length || _nextProbe < _urls.length;

  void rewind() => _selectedIndex = -1;

  Future<bool> advance(Future<bool> Function(String) probe) async {
    if (_selectedIndex + 1 < _available.length) {
      _selectedIndex++;
      return true;
    }
    while (_nextProbe < _urls.length) {
      final uri = _urls[_nextProbe++];
      if (await probe(uri)) {
        _available.add(uri);
        _selectedIndex++;
        return true;
      }
    }
    return false;
  }
}
