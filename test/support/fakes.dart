import 'dart:async';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';

class MemoryLibrary implements LibraryRepository {
  final Map<String, Album> albums = {};
  final Map<String, Duration> progress = {};
  final Map<String, String> offline = {};
  final List<Bookmark> marks = [];
  int _nextBookmarkId = 1;
  String? last;
  @override
  Future<List<Album>> loadAlbums() async => albums.values.toList();
  @override
  Future<void> saveAlbum(Album album) async {
    if (album.tracks.length > 500) throw const AppFailure('Too many chapters');
    albums[album.id] = album;
  }

  @override
  Future<void> deleteAlbum(String id) async {
    albums.remove(id);
  }

  @override
  Future<Duration> loadPosition(String trackId) async =>
      progress[trackId] ?? Duration.zero;
  @override
  Future<void> savePosition(String trackId, Duration position) async {
    progress[trackId] = position;
  }

  @override
  Future<void> saveLastTrack(String trackId) async {
    last = trackId;
  }

  @override
  Future<String?> loadLastTrack() async => last;
  @override
  Future<void> addBookmark(Bookmark bookmark) async {
    marks.add(
      Bookmark(
        bookmark.trackId,
        bookmark.position,
        bookmark.label,
        id: _nextBookmarkId++,
      ),
    );
  }

  @override
  Future<List<Bookmark>> bookmarks(String trackId) async =>
      marks.where((b) => b.trackId == trackId).toList();
  @override
  Future<void> deleteBookmark(Bookmark bookmark) async {
    final id = ArgumentError.checkNotNull(bookmark.id, 'bookmark.id');
    marks.removeWhere((b) => b.id == id && b.trackId == bookmark.trackId);
  }

  @override
  Future<String?> offlinePath(String trackId) async => offline[trackId];
  @override
  Future<void> setOfflinePath(String trackId, String? path) async {
    if (path == null) {
      offline.remove(trackId);
    } else {
      offline[trackId] = path;
    }
  }

  @override
  Future<Map<String, String>> offlineFiles() async => Map.of(offline);
  @override
  Future<void> close() async {}
}

class FakePicker implements LocalAudioPicker {
  @override
  Future<List<Track>> pick() async => [];
}

class FakeResolver implements PlaybackResolver {
  @override
  Future<PlaybackSource> resolve(Track track) async =>
      PlaybackSource(track.source);
}

class FakeEngine implements AudioEngine {
  final positionController = StreamController<Duration>.broadcast(sync: true);
  final durationController = StreamController<Duration>.broadcast(sync: true);
  final playingController = StreamController<bool>.broadcast(sync: true);
  final completedController = StreamController<bool>.broadcast(sync: true);
  final bufferingController = StreamController<bool>.broadcast(sync: true);
  final errorController = StreamController<String>.broadcast(sync: true);
  PlaybackSource? opened;
  Duration sought = Duration.zero;
  double rate = 1;
  bool active = false;
  @override
  Stream<Duration> get positions => positionController.stream;
  @override
  Stream<Duration> get durations => durationController.stream;
  @override
  Stream<bool> get playing => playingController.stream;
  @override
  Stream<bool> get completed => completedController.stream;
  @override
  Stream<bool> get buffering => bufferingController.stream;
  @override
  Stream<String> get errors => errorController.stream;
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    opened = source;
    sought = initialPosition;
    positionController.add(initialPosition);
  }

  @override
  Future<void> play() async {
    active = true;
    playingController.add(true);
  }

  @override
  Future<void> pause() async {
    active = false;
    playingController.add(false);
  }

  @override
  Future<void> stop() => pause();

  @override
  Future<void> seek(Duration position) async {
    sought = position;
    positionController.add(position);
  }

  @override
  Future<void> setRate(double rate) async {
    this.rate = rate;
  }

  @override
  Future<void> dispose() async {
    await positionController.close();
    await durationController.close();
    await playingController.close();
    await completedController.close();
    await bufferingController.close();
    await errorController.close();
  }
}

class MemoryVault implements SessionVault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async {
    this.value = value;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}
