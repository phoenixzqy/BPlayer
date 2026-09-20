import 'package:flutter/foundation.dart';
import '../../core/contracts.dart';
import '../../core/models.dart';
import '../../core/artwork.dart';

class LibraryController extends ChangeNotifier {
  LibraryController(this.repository, this.picker, [this.demo]);
  final LibraryRepository repository;
  final LocalAudioPicker picker;
  final Catalog? demo;
  bool get canUseDemo => demo != null;
  List<Album> albums = [];
  Album? selected;
  Future<void> load() async {
    albums = await repository.loadAlbums();
    notifyListeners();
  }

  void select(Album? album) {
    selected = album;
    notifyListeners();
  }

  Future<Album> create(
    String title, [
    List<Track> tracks = const [],
    CoverUri? cover,
  ]) async {
    if (albums.length >= 200) {
      throw const AppFailure.localized(MessageKey.albumLimit);
    }
    final album = Album(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title.trim().isEmpty
          ? MessageKey.untitledAlbum.diagnostic
          : title.trim(),
      tracks: List.unmodifiable(tracks),
      cover: cover,
    );
    await repository.saveAlbum(album);
    albums = [album, ...albums];
    selected = album;
    notifyListeners();
    return album;
  }

  Future<void> update(Album album) async {
    await repository.saveAlbum(album);
    albums = albums.map((a) => a.id == album.id ? album : a).toList();
    if (selected?.id == album.id) selected = album;
    notifyListeners();
  }

  Future<void> merge(Album album, List<Track> incoming) async {
    final ids = album.tracks.map((t) => t.id).toSet();
    await update(
      album.copyWith(
        tracks: [...album.tracks, ...incoming.where((t) => ids.add(t.id))],
      ),
    );
  }

  Future<void> remove(Album album) async {
    await repository.deleteAlbum(album.id);
    albums = albums.where((a) => a.id != album.id).toList();
    if (selected?.id == album.id) selected = null;
    notifyListeners();
  }

  Future<void> importFiles({String? title}) async {
    final tracks = await picker.pick();
    if (tracks.isNotEmpty) {
      await create(title ?? MessageKey.localListening.diagnostic, tracks);
    }
  }

  Future<void> openDemo({String? title}) async {
    final catalog = demo;
    if (catalog == null) {
      throw const AppFailure.localized(MessageKey.unknownDemo);
    }
    final tracks = await catalog.importSource('demo');
    final ids = tracks.map((track) => track.id).toSet();
    final existing = albums
        .where((a) => a.tracks.any((t) => ids.contains(t.id)))
        .firstOrNull;
    if (existing != null) {
      select(existing);
    } else {
      await create(title ?? MessageKey.demoAlbum.diagnostic, tracks);
    }
  }
}
