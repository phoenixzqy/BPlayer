import 'models.dart';

enum PlaybackMode { sequential, listLoop, shuffle }

const maxTimelineEntries = 1000;
const maxAlbumHistoryEntries = 200;
const maxHistoryPageSize = 200;

bool sameTrackIdentity(Track a, Track b) =>
    a.id == b.id &&
    a.kind == b.kind &&
    a.source == b.source &&
    a.cid == b.cid &&
    a.page == b.page;

class AlbumHistoryEntry {
  const AlbumHistoryEntry({
    required this.albumId,
    required this.albumTitle,
    required this.track,
    required this.position,
    required this.lastPlayedAt,
    required this.mode,
    required this.canResume,
    required this.sessionId,
  });
  final String albumId;
  final String albumTitle;
  final Track track;
  final Duration position;
  final DateTime lastPlayedAt;
  final PlaybackMode mode;

  /// False if the last chapter was removed or its stable source changed.
  final bool canResume;
  final int sessionId;
}

class PlaybackHistoryEntry {
  const PlaybackHistoryEntry({
    required this.id,
    required this.track,
    required this.position,
    required this.playedAt,
    this.albumId,
    this.albumTitle,
  });
  final int id;
  final Track track;
  final Duration position;
  final DateTime playedAt;
  final String? albumId;
  final String? albumTitle;
}

/// History is optional and deliberately separate from LibraryRepository.
/// Only recordPlayback creates activity timestamps. Position writes never do.
abstract interface class HistoryRepository {
  Future<Album?> historyAlbum(String albumId);
  Future<List<AlbumHistoryEntry>> loadAlbumHistory({int limit = 200});
  Future<AlbumHistoryEntry?> albumHistory(String albumId);
  Future<Duration> loadAlbumPosition(String albumId, Track track);
  Future<PlaybackMode> loadAlbumMode(String albumId);
  Future<void> saveAlbumMode(String albumId, PlaybackMode mode);
  Future<List<PlaybackHistoryEntry>> loadTimeline({
    int limit = 100,
    int offset = 0,
  });
  Future<int> recordPlayback({
    required Track track,
    required Duration position,
    required DateTime playedAt,
    String? albumId,
    String? albumTitle,
  });
  Future<void> updateHistoryPosition({
    required int sessionId,
    required Track track,
    required Duration position,
    String? albumId,
  });

  /// Forget this album's resume/positions, retaining its mode and the timeline.
  /// Further position ticks cannot recreate cleared history; a new play can.
  Future<void> removeAlbumHistory(String albumId);
  Future<void> clearAlbumHistory();

  /// Timeline removal does not change album resume or mode.
  Future<void> removeTimelineEntry(int id);
  Future<void> clearTimeline();

  /// Forget both histories and album-owned positions; preserve modes/library.
  Future<void> clearHistory();
}
