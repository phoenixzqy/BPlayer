import '../../core/contracts.dart';
import '../../core/models.dart';

class DemoCatalog implements Catalog {
  static const tracks = [
    Track(
      id: 'demo:1',
      title: '01 · A quiet beginning',
      kind: SourceKind.demo,
      source: 'chapter-1.wav',
      duration: Duration(seconds: 30),
      author: 'BPlayer · original audio',
    ),
    Track(
      id: 'demo:2',
      title: '02 · The next horizon',
      kind: SourceKind.demo,
      source: 'chapter-2.wav',
      duration: Duration(seconds: 30),
      author: 'BPlayer · original audio',
    ),
  ];
  @override
  Future<SearchPage> search(String query, {int page = 1}) async => SearchPage(
    page > 1
        ? []
        : tracks
              .where(
                (t) => '${t.title} ${t.author}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
              )
              .toList(),
  );
  @override
  Future<List<Track>> importSource(String source) async => tracks;
}
