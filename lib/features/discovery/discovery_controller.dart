import 'package:flutter/foundation.dart';
import '../../core/contracts.dart';
import '../../core/models.dart';

class DiscoveryController extends ChangeNotifier {
  DiscoveryController({required this.live, required this.demo});
  final Catalog live;
  final Catalog demo;
  bool useDemo = true;
  bool busy = false;
  AppMessage? errorMessage;
  String? get error => errorMessage?.message;
  List<Track> results = [];
  List<Track> preview = [];
  final Set<String> selected = {};
  int _page = 1;
  String _query = '';
  bool hasMore = false;
  Catalog get _catalog => useDemo ? demo : live;
  void provider(bool demo) {
    if (busy) return;
    useDemo = demo;
    results = [];
    preview = [];
    selected.clear();
    errorMessage = null;
    hasMore = false;
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      errorMessage = e is AppFailure
          ? e.presentation
          : const AppMessage(MessageKey.providerUnavailable);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> search(String query, {bool more = false}) => _run(() async {
    if (!more) {
      _page = 1;
      _query = query;
      results = [];
      preview = [];
      selected.clear();
    }
    final page = await _catalog.search(_query, page: _page);
    results = [...results, ...page.tracks].take(500).toList();
    hasMore = page.hasMore && results.length < 500;
    _page++;
  });
  Future<void> import(String source) => _run(() async {
    preview = [];
    selected.clear();
    preview = await _catalog.importSource(source);
    selected.addAll(preview.map((t) => t.id));
  });
  void toggle(String id, bool value) {
    if (value) {
      selected.add(id);
    } else {
      selected.remove(id);
    }
    notifyListeners();
  }

  List<Track> get selectedTracks =>
      preview.where((t) => selected.contains(t.id)).toList();
}
