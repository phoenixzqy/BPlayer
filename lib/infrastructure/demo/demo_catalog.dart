import '../../core/contracts.dart';
import '../../core/models.dart';

class DemoCatalog implements Catalog {
  static const tracks = [
    Track(
      id: 'demo:narrated:1',
      title: '01 · The quiet station',
      kind: SourceKind.demo,
      source: 'demo-chapter-1.wav',
      duration: Duration(milliseconds: 60855),
      author: 'BPlayer · original narrated story',
    ),
    Track(
      id: 'demo:narrated:2',
      title: '02 · A map of small sounds',
      kind: SourceKind.demo,
      source: 'demo-chapter-2.wav',
      duration: Duration(milliseconds: 57830),
      author: 'BPlayer · original narrated story',
    ),
    Track(
      id: 'demo:narrated:3',
      title: '03 · The next listener',
      kind: SourceKind.demo,
      source: 'demo-chapter-3.wav',
      duration: Duration(milliseconds: 57885),
      author: 'BPlayer · original narrated story',
    ),
  ];
  static const decoderTracks = [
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
  static const assetFiles = {
    'chapter-1.wav': 'assets/audio/chapter-1.wav',
    'chapter-2.wav': 'assets/audio/chapter-2.wav',
    'demo-chapter-1.wav': 'assets/demo/demo-chapter-1.wav',
    'demo-chapter-2.wav': 'assets/demo/demo-chapter-2.wav',
    'demo-chapter-3.wav': 'assets/demo/demo-chapter-3.wav',
  };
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
