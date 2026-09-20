import '../../core/contracts.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';
import 'wbi_signer.dart';

class BilibiliCatalog implements Catalog, PlaybackResolver {
  BilibiliCatalog(this.api, this.signer);
  final BilibiliApi api;
  final WbiSigner signer;
  static final _bv = RegExp(r'^BV[0-9A-Za-z]{10}$');
  static String plain(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  Track _summary(Map item) {
    final bv = item['bvid'] as String?;
    if (bv == null || !_bv.hasMatch(bv)) {
      throw const AppFailure('Bilibili returned an invalid video identity.');
    }
    return Track(
      id: 'bilibili:$bv',
      title: plain('${item['title'] ?? 'Untitled video'}'),
      kind: SourceKind.bilibili,
      source: bv,
      author:
          '${item['author'] ?? (item['owner'] as Map?)?['name'] ?? 'Bilibili'}',
    );
  }

  @override
  Future<SearchPage> search(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return const SearchPage([]);
    if (page < 1 || page > 25) {
      throw const AppFailure('Search is limited to 25 pages.');
    }
    final result = await api.get(
      '/x/web-interface/wbi/search/type',
      query: await signer.sign({
        'search_type': 'video',
        'keyword': query.trim(),
        'page': page,
        'page_size': 20,
      }),
    );
    final items = result['result'] as List? ?? [];
    return SearchPage(
      items.whereType<Map>().take(20).map(_summary).toList(),
      hasMore: page < (result['numPages'] as num? ?? 1) && page < 25,
    );
  }

  Future<List<Track>> video(String bvid, {int? page}) async {
    final data = await api.get('/x/web-interface/view', query: {'bvid': bvid});
    final pages = data['pages'] as List?;
    if (pages == null || pages.isEmpty) {
      throw const AppFailure('This video has no accessible chapters.');
    }
    final result = pages
        .whereType<Map>()
        .where((p) => page == null || p['page'] == page)
        .take(500)
        .map(
          (p) => Track(
            id: 'bilibili:$bvid:${p['cid']}',
            title: pages.length == 1
                ? plain('${data['title']}')
                : plain('${p['part']}'),
            kind: SourceKind.bilibili,
            source: bvid,
            cid: p['cid'] as int,
            page: p['page'] as int,
            duration: Duration(seconds: (p['duration'] as num? ?? 0).toInt()),
            author: '${(data['owner'] as Map?)?['name'] ?? 'Bilibili'}',
          ),
        )
        .toList();
    if (result.isEmpty) {
      throw const AppFailure('The selected page does not exist.');
    }
    return result;
  }

  @override
  Future<List<Track>> importSource(String input) async {
    input = input.trim();
    if (_bv.hasMatch(input)) return video(input);
    final uri = Uri.tryParse(input);
    if (uri == null ||
        uri.scheme != 'https' ||
        !{
          'www.bilibili.com',
          'm.bilibili.com',
          'bilibili.com',
          'space.bilibili.com',
        }.contains(uri.host) ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443)) {
      throw const AppFailure(
        'Use a BV ID or a full HTTPS bilibili.com video/collection URL. Short links are not followed.',
      );
    }
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        segments.first == 'video' &&
        _bv.hasMatch(segments[1])) {
      return video(
        segments[1],
        page: int.tryParse(uri.queryParameters['p'] ?? ''),
      );
    }
    final favorite =
        uri.queryParameters['fid'] ?? uri.queryParameters['media_id'];
    if (favorite != null && RegExp(r'^\d+$').hasMatch(favorite)) {
      return _collection('favorites', favorite, null);
    }
    final season = uri.queryParameters['season_id'];
    final series = uri.queryParameters['series_id'];
    final mid = segments.isNotEmpty && RegExp(r'^\d+$').hasMatch(segments.first)
        ? segments.first
        : uri.queryParameters['mid'];
    final type = uri.queryParameters['type'];
    if (mid != null &&
        segments.length >= 3 &&
        segments[1] == 'lists' &&
        (type == 'season' || type == 'series')) {
      return _collection(type!, segments[2], mid);
    }
    final sid = uri.queryParameters['sid'];
    if (mid != null && sid != null && segments.contains('seriesdetail')) {
      return _collection('series', sid, mid);
    }
    if (mid != null && sid != null && segments.contains('collectiondetail')) {
      return _collection('season', sid, mid);
    }
    if (season != null && mid != null) {
      return _collection('season', season, mid);
    }
    if (series != null && mid != null) {
      return _collection('series', series, mid);
    }
    throw const AppFailure(
      'Unsupported source. Paste a video, favorites fid, season_id, or series_id URL.',
    );
  }

  Future<List<Track>> _collection(String kind, String id, String? mid) async {
    if (!RegExp(r'^\d+$').hasMatch(id) ||
        (mid != null && !RegExp(r'^\d+$').hasMatch(mid))) {
      throw const AppFailure('Invalid collection identity.');
    }
    final videos = <Track>[];
    for (var page = 1; page <= 5; page++) {
      final path = switch (kind) {
        'favorites' => '/x/v3/fav/resource/list',
        'season' => '/x/polymer/web-space/seasons_archives_list',
        _ => '/x/series/archives',
      };
      final query = switch (kind) {
        'favorites' => <String, dynamic>{'media_id': id, 'pn': page, 'ps': 20},
        'season' => <String, dynamic>{
          'mid': mid,
          'season_id': id,
          'page_num': page,
          'page_size': 20,
        },
        _ => <String, dynamic>{
          'mid': mid,
          'series_id': id,
          'pn': page,
          'ps': 20,
          'only_normal': true,
          'sort': 'asc',
        },
      };
      final data = await api.get(path, query: query);
      final items =
          (data[kind == 'favorites' ? 'medias' : 'archives'] as List? ?? [])
              .whereType<Map>()
              .toList();
      videos.addAll(items.map(_summary));
      if (items.length < 20 || data['has_more'] == false) break;
      if (page == 5) {
        throw const AppFailure(
          'This collection exceeds the 100-video preview limit. Import a smaller collection or individual videos.',
        );
      }
    }
    if (videos.isEmpty) {
      throw const AppFailure(
        'This collection is empty, private, or unavailable.',
      );
    }
    // Bounded, sequential metadata reads avoid bursts against an unstable public API.
    final tracks = <Track>[];
    final seen = <String>{};
    for (final item in videos) {
      if (!seen.add(item.source)) continue;
      tracks.addAll(await video(item.source));
      if (tracks.length > 500) {
        throw const AppFailure(
          'Collection exceeds the 500-chapter import limit.',
        );
      }
    }
    return tracks;
  }

  @override
  Future<PlaybackSource> resolve(Track track) async {
    final selected = track.cid == null
        ? (await video(track.source, page: track.page)).first
        : track;
    final data = await api.get(
      '/x/player/wbi/playurl',
      query: await signer.sign({
        'bvid': selected.source,
        'cid': selected.cid,
        'fnval': 16,
        'fnver': 0,
        'fourk': 0,
      }),
    );
    final audio =
        ((data['dash'] as Map?)?['audio'] as List?)
            ?.whereType<Map>()
            .toList() ??
        [];
    if (audio.isEmpty) {
      throw const AppFailure(
        'No permitted DASH audio is available for this account or region.',
      );
    }
    audio.sort(
      (a, b) => ((a['bandwidth'] as num?) ?? 0).compareTo(
        (b['bandwidth'] as num?) ?? 0,
      ),
    );
    final item = audio.first;
    final uri = Uri.tryParse('${item['baseUrl'] ?? item['base_url']}');
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      throw const AppFailure('Bilibili returned an unsafe media address.');
    }
    // CDN requests intentionally carry no account cookies or refresh token.
    return PlaybackSource(
      uri.toString(),
      headers: {
        'Referer': 'https://www.bilibili.com/',
        'User-Agent': BilibiliApi.userAgent,
      },
    );
  }
}
