import '../../core/contracts.dart';
import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';
import 'wbi_signer.dart';

class BilibiliCatalog
    implements
        Catalog,
        PlaybackResolver,
        CollectionCatalog,
        RelatedCollectionCatalog,
        SourcePreviewCatalog {
  BilibiliCatalog(this.api, this.signer);
  final BilibiliApi api;
  final WbiSigner signer;
  static final _bv = RegExp(r'^BV[0-9A-Za-z]{10}$');
  static String plain(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");

  // Community video/info.md ugc_season shape reviewed 2026-09-20.
  @override
  Future<CatalogCollection?> relatedCollection(Track video) async {
    if (video.kind != SourceKind.bilibili || !_bv.hasMatch(video.source)) {
      throw const AppFailure.localized(MessageKey.invalidVideo);
    }
    final data = await api.get(
      '/x/web-interface/view',
      query: {'bvid': video.source},
    );
    final season = data['ugc_season'];
    if (season == null) return null;
    if (season is! Map) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final id = '${season['id']}';
    final mid = '${season['mid']}';
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id) ||
        !RegExp(r'^[1-9]\d*$').hasMatch(mid) ||
        season['title'] is! String) {
      throw const AppFailure.localized(MessageKey.invalidCollection);
    }
    return CatalogCollection(
      id: id,
      creatorId: mid,
      title: plain(season['title'] as String),
      kind: CollectionKind.season,
      videoCount: (season['ep_count'] as num? ?? 0).toInt(),
      cover: CoverUri.parse(season['cover']),
    );
  }

  Track _summary(Map item) {
    final bv = item['bvid'] as String?;
    if (bv == null || !_bv.hasMatch(bv)) {
      throw const AppFailure.localized(MessageKey.invalidVideo);
    }
    return Track(
      id: 'bilibili:$bv',
      title: plain('${item['title'] ?? ''}'),
      kind: SourceKind.bilibili,
      source: bv,
      cover: CoverUri.parse(item['pic'] ?? item['cover']),
      author:
          '${item['author'] ?? (item['owner'] as Map?)?['name'] ?? 'Bilibili'}',
    );
  }

  // Community web API collection.md reviewed 2026-09-20; not an official API.
  @override
  Future<CollectionPage> collections(String creator, {int page = 1}) async {
    var mid = creator.trim();
    final uri = Uri.tryParse(mid);
    if (uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'space.bilibili.com' &&
        uri.userInfo.isEmpty &&
        !uri.hasPort &&
        uri.pathSegments.isNotEmpty) {
      mid = uri.pathSegments.first;
    }
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(mid)) {
      throw const AppFailure.localized(MessageKey.invalidCreator);
    }
    if (page < 1 || page > 25) {
      throw const AppFailure.localized(MessageKey.searchLimit);
    }
    final data = await api.get(
      '/x/polymer/web-space/seasons_series_list',
      query: {'mid': mid, 'page_num': page, 'page_size': 20},
    );
    final lists = data['items_lists'];
    if (lists is! Map ||
        lists['page'] is! Map ||
        lists['seasons_list'] is! List ||
        lists['series_list'] is! List) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final result = <CatalogCollection>[];
    for (final kind in CollectionKind.values) {
      for (final item
          in (lists[kind == CollectionKind.season
                      ? 'seasons_list'
                      : 'series_list']
                  as List)
              .take(20)) {
        if (item is! Map || item['meta'] is! Map) {
          throw const AppFailure.localized(MessageKey.unexpectedResponse);
        }
        final meta = item['meta'] as Map;
        final id = '${meta['${kind.name}_id']}';
        if (!RegExp(r'^[1-9]\d*$').hasMatch(id) || meta['name'] is! String) {
          throw const AppFailure.localized(MessageKey.invalidCollection);
        }
        result.add(
          CatalogCollection(
            id: id,
            creatorId: mid,
            title: plain(meta['name'] as String),
            kind: kind,
            videoCount: (meta['total'] as num? ?? 0).toInt(),
            cover: CoverUri.parse(meta['cover']),
          ),
        );
      }
    }
    final total = (lists['page'] as Map)['total'];
    if (total is! num || total < 0) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return CollectionPage(result, hasMore: page < 25 && page * 20 < total);
  }

  @override
  Future<SearchPage> search(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return const SearchPage([]);
    if (page < 1 || page > 25) {
      throw const AppFailure.localized(MessageKey.searchLimit);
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
      items
          .whereType<Map>()
          // Live video searches can include non-video classroom promotions.
          .where((item) => item['type'] == null || item['type'] == 'video')
          .take(20)
          .map(_summary)
          .toList(),
      hasMore: page < (result['numPages'] as num? ?? 1) && page < 25,
    );
  }

  Future<List<Track>> video(String bvid, {int? page}) async {
    final data = await api.get('/x/web-interface/view', query: {'bvid': bvid});
    final pages = data['pages'] as List?;
    if (pages == null || pages.isEmpty) {
      throw const AppFailure.localized(MessageKey.noChapters);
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
            cover: CoverUri.parse(data['pic']),
          ),
        )
        .toList();
    if (result.isEmpty) {
      throw const AppFailure.localized(MessageKey.pageMissing);
    }
    return result;
  }

  @override
  Future<List<Track>> importSource(String input) async =>
      (await previewSource(input)).tracks;

  @override
  Future<SourcePreview> previewSource(String input) async {
    input = input.trim();
    if (_bv.hasMatch(input)) return SourcePreview(await video(input));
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
      throw const AppFailure.localized(MessageKey.invalidSource);
    }
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        segments.first == 'video' &&
        _bv.hasMatch(segments[1])) {
      return SourcePreview(
        await video(
          segments[1],
          page: int.tryParse(uri.queryParameters['p'] ?? ''),
        ),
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
    throw const AppFailure.localized(MessageKey.unsupportedSource);
  }

  Future<SourcePreview> _collection(String kind, String id, String? mid) async {
    if (!RegExp(r'^\d+$').hasMatch(id) ||
        (mid != null && !RegExp(r'^\d+$').hasMatch(mid))) {
      throw const AppFailure.localized(MessageKey.invalidCollection);
    }
    final videos = <Track>[];
    CoverUri? cover;
    String? title;
    if (kind == 'series') {
      final data = await api.get('/x/series/series', query: {'series_id': id});
      final meta = data['meta'];
      if (meta is! Map) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      cover = CoverUri.parse(meta['cover']);
      if (meta['name'] is String) title = plain(meta['name'] as String);
    }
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
      final meta = data[kind == 'favorites' ? 'info' : 'meta'];
      if (page == 1 && meta is Map) {
        cover = CoverUri.parse(meta['cover']);
        final name = meta['name'] ?? meta['title'];
        if (name is String) title = plain(name);
      }
      final items =
          (data[kind == 'favorites' ? 'medias' : 'archives'] as List? ?? [])
              .whereType<Map>()
              .toList();
      videos.addAll(items.map(_summary));
      final total = (data['page'] as Map?)?['total'];
      if (items.length < 20 ||
          data['has_more'] == false ||
          (total is num && page * 20 >= total)) {
        break;
      }
      if (page == 5) {
        throw const AppFailure.localized(MessageKey.collectionLimit);
      }
    }
    if (videos.isEmpty) {
      throw const AppFailure.localized(MessageKey.collectionUnavailable);
    }
    // Bounded, sequential metadata reads avoid bursts against an unstable public API.
    final tracks = <Track>[];
    final seen = <String>{};
    for (final item in videos) {
      if (!seen.add(item.source)) continue;
      tracks.addAll(await video(item.source));
      if (tracks.length > 500) {
        throw const AppFailure.localized(MessageKey.importLimit);
      }
    }
    return SourcePreview(tracks, title: title, cover: cover);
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
      throw const AppFailure.localized(MessageKey.noAudio);
    }
    audio.sort(
      (a, b) => ((a['bandwidth'] as num?) ?? 0).compareTo(
        (b['bandwidth'] as num?) ?? 0,
      ),
    );
    final item = audio.first;
    final uri = Uri.tryParse('${item['baseUrl'] ?? item['base_url']}');
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      throw const AppFailure.localized(MessageKey.unsafeMedia);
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
