import '../../core/contracts.dart';
import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import '../../core/catalog_request.dart';
import '../../core/downloads.dart';
import '../../core/media.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'bilibili_api.dart';
import 'wbi_signer.dart';
import 'catalog_request.dart';
import 'bilibili_media.dart';

class BilibiliCatalog
    implements
        Catalog,
        DiscoveryFeed,
        PlaybackResolver,
        ModePlaybackResolver,
        AuthorizedAudioDownloadResolver,
        RelatedCollectionCatalog,
        CancellableSourcePreviewCatalog {
  BilibiliCatalog(this.api, this.signer);
  final BilibiliApi api;
  final WbiSigner signer;
  static final _bv = RegExp(r'^BV[0-9A-Za-z]{10}$');
  static String plain(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'");

  static int? _count(Object? value) {
    final parsed = value is num ? value.toInt() : int.tryParse('$value');
    return parsed != null && parsed >= 0 ? parsed : null;
  }

  static Duration _searchDuration(Object? value) {
    if (value is int && value >= 0) return Duration(seconds: value);
    if (value is! String) return Duration.zero;
    final parts = value.split(':');
    if (parts.length < 2 || parts.length > 3) return Duration.zero;
    final numbers = parts.map(int.tryParse).toList();
    if (numbers.any((part) => part == null || part < 0)) {
      return Duration.zero;
    }
    final seconds = parts.length == 2
        ? numbers[0]! * 60 + numbers[1]!
        : numbers[0]! * 3600 + numbers[1]! * 60 + numbers[2]!;
    return Duration(seconds: seconds);
  }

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

  Track _summary(
    Map item, {
    bool includeSearchMetadata = false,
    String? creatorId,
  }) {
    final bv = item['bvid'] as String?;
    if (bv == null || !_bv.hasMatch(bv)) {
      throw const AppFailure.localized(MessageKey.invalidVideo);
    }
    final rawCreatorId =
        creatorId ?? item['mid'] ?? (item['owner'] as Map?)?['mid'];
    final stableCreatorId = rawCreatorId == null ? null : '$rawCreatorId';
    if (stableCreatorId != null &&
        !RegExp(r'^[1-9]\d*$').hasMatch(stableCreatorId)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return Track(
      id: 'bilibili:$bv',
      title: plain('${item['title'] ?? ''}'),
      kind: SourceKind.bilibili,
      source: bv,
      page: null,
      cover: CoverUri.parse(item['pic'] ?? item['cover']),
      author:
          '${item['author'] ?? (item['owner'] as Map?)?['name'] ?? 'Bilibili'}',
      creatorId: stableCreatorId,
      duration: includeSearchMetadata
          ? _searchDuration(item['duration'])
          : Duration.zero,
      popularity: includeSearchMetadata
          ? SourcePopularity(
              plays: _count(item['play']),
              favorites: _count(item['favorites']),
              danmaku: _count(item['video_review']),
              comments: _count(item['review']),
            )
          : null,
    );
  }

  @override
  Future<SearchPage> recommendations(
    int page,
    DiscoveryCategory category,
  ) async {
    final topic = switch (category) {
      DiscoveryCategory.recommended => null,
      DiscoveryCategory.novels => ('有声小说', null),
      DiscoveryCategory.music => ('音乐', 3),
      DiscoveryCategory.film => ('影视解说', 181),
      DiscoveryCategory.crosstalk => ('相声', null),
      DiscoveryCategory.storytelling => ('评书', null),
      DiscoveryCategory.podcasts => ('播客', null),
      DiscoveryCategory.history => ('历史故事', null),
      DiscoveryCategory.knowledge => ('科普', 36),
      DiscoveryCategory.sleep => ('助眠', null),
    };
    if (topic != null) return _search(topic.$1, page, region: topic.$2);
    if (page < 1 || page > 50) {
      throw const AppFailure.localized(MessageKey.searchLimit);
    }
    final response = await api.get(
      '/x/web-interface/wbi/index/top/feed/rcmd',
      query: {'ps': 10, 'fresh_idx': page, 'fresh_idx_1h': page},
    );
    final items = response['item'];
    if (items is! List) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final videos = <Track>[];
    for (final item in items.take(10)) {
      if (item is! Map || item['goto'] != 'av') continue;
      final stats = item['stat'];
      if (item['title'] is! String || item['owner'] is! Map) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      videos.add(
        _summary({
          ...item,
          if (stats is Map) ...{
            'play': stats['view'],
            'video_review': stats['danmaku'],
          },
        }, includeSearchMetadata: true),
      );
    }
    return SearchPage(videos, hasMore: items.isNotEmpty && page < 50);
  }

  @override
  Future<List<String>> trendingKeywords() async {
    final response = await api.get(
      '/x/web-interface/wbi/search/square',
      query: {'limit': 10},
    );
    final trending = response['trending'];
    if (trending is! Map || trending['list'] is! List) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return (trending['list'] as List)
        .whereType<Map>()
        .map((item) => item['keyword'])
        .whereType<String>()
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty && word.length <= 100)
        .toSet()
        .take(10)
        .toList();
  }

  @override
  Future<SearchPage> search(String query, {int page = 1}) =>
      _search(query, page);

  Future<SearchPage> _search(String query, int page, {int? region}) async {
    if (query.trim().isEmpty) return const SearchPage([]);
    if (page < 1 || page > 25) {
      throw const AppFailure.localized(MessageKey.searchLimit);
    }
    final result = await api.get(
      '/x/web-interface/wbi/search/type',
      query: await signer.sign({
        'search_type': 'video',
        'keyword': query.trim(),
        'tids': ?region,
        'page': page,
        'page_size': 20,
      }),
    );
    final items = result['result'];
    final numPages = result['numPages'];
    if (items is! List ||
        numPages is! num ||
        !numPages.isFinite ||
        numPages < 0 ||
        numPages % 1 != 0) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return SearchPage(
      items
          .whereType<Map>()
          // Live video searches can include non-video classroom promotions.
          .where((item) => item['type'] == null || item['type'] == 'video')
          .take(20)
          // Community search/search_response.md reviewed 2026-09-21.
          .map((item) => _summary(item, includeSearchMetadata: true))
          .toList(),
      hasMore: page < numPages && page < 25,
    );
  }

  Future<List<Track>> video(String bvid, {int? page}) async =>
      (await _videoPreview(bvid, page: page)).tracks;

  Future<SourcePreview> _videoPreview(
    String bvid, {
    int? page,
    CancelToken? cancelToken,
  }) async {
    final data = await api.get(
      '/x/web-interface/view',
      query: {'bvid': bvid},
      cancelToken: cancelToken,
    );
    final pages = data['pages'] as List?;
    if (pages == null || pages.isEmpty) {
      throw const AppFailure.localized(MessageKey.noChapters);
    }
    if (pages.any(
      (p) =>
          p is! Map ||
          p['cid'] is! int ||
          (p['cid'] as int) <= 0 ||
          p['page'] is! int ||
          (p['page'] as int) <= 0,
    )) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final owner = data['owner'];
    final rawCreatorId = owner is Map ? owner['mid'] : null;
    final creatorId = rawCreatorId == null ? null : '$rawCreatorId';
    if (creatorId != null && !RegExp(r'^[1-9]\d*$').hasMatch(creatorId)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    if (page == null && pages.length > 500) {
      throw const AppFailure.localized(MessageKey.importLimit);
    }
    final result = pages
        .whereType<Map>()
        .where((p) => page == null || p['page'] == page)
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
            creatorId: creatorId,
            cover: CoverUri.parse(data['pic']),
          ),
        )
        .toList();
    if (result.isEmpty) {
      throw const AppFailure.localized(MessageKey.pageMissing);
    }
    if (result.map((t) => t.id).toSet().length != result.length) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return SourcePreview(
      result,
      title: data['title'] is String ? plain(data['title'] as String) : null,
      cover: CoverUri.parse(data['pic']),
      source: AlbumSourceIdentity(
        kind: AlbumSourceKind.video,
        id: bvid,
        creatorId: creatorId,
        page: page,
      ),
      isComplete: true,
    );
  }

  @override
  Future<List<Track>> importSource(String input) async =>
      (await previewSource(input)).tracks;

  @override
  Future<SourcePreview> previewSource(
    String input, {
    CatalogRequest? request,
  }) async {
    final cancelToken = catalogCancelToken(request);
    input = input.trim();
    if (_bv.hasMatch(input)) {
      return _videoPreview(input, cancelToken: cancelToken);
    }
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
      final rawPage = uri.queryParameters['p'];
      final page = rawPage == null ? null : int.tryParse(rawPage);
      if (rawPage != null && (page == null || page < 1)) {
        throw const AppFailure.localized(MessageKey.invalidSource);
      }
      return _videoPreview(segments[1], page: page, cancelToken: cancelToken);
    }
    final favorite =
        uri.queryParameters['fid'] ?? uri.queryParameters['media_id'];
    if (favorite != null && RegExp(r'^\d+$').hasMatch(favorite)) {
      return _collection('favorites', favorite, null, cancelToken: cancelToken);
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
      return _collection(type!, segments[2], mid, cancelToken: cancelToken);
    }
    final sid = uri.queryParameters['sid'];
    if (mid != null && sid != null && segments.contains('seriesdetail')) {
      return _collection('series', sid, mid, cancelToken: cancelToken);
    }
    if (mid != null && sid != null && segments.contains('collectiondetail')) {
      return _collection('season', sid, mid, cancelToken: cancelToken);
    }
    if (season != null && mid != null) {
      return _collection('season', season, mid, cancelToken: cancelToken);
    }
    if (series != null && mid != null) {
      return _collection('series', series, mid, cancelToken: cancelToken);
    }
    throw const AppFailure.localized(MessageKey.unsupportedSource);
  }

  Future<SourcePreview> _collection(
    String kind,
    String id,
    String? mid, {
    CancelToken? cancelToken,
  }) async {
    if (!RegExp(r'^\d+$').hasMatch(id) ||
        (mid != null && !RegExp(r'^\d+$').hasMatch(mid))) {
      throw const AppFailure.localized(MessageKey.invalidCollection);
    }
    final videos = <Track>[];
    CoverUri? cover;
    String? title;
    var confirmedEmpty = false;
    int? expectedTotal;
    if (kind == 'series') {
      final data = await api.get(
        '/x/series/series',
        query: {'series_id': id},
        cancelToken: cancelToken,
      );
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
      final data = await api.get(path, query: query, cancelToken: cancelToken);
      final meta = data[kind == 'favorites' ? 'info' : 'meta'];
      if (page == 1 && meta is Map) {
        cover = CoverUri.parse(meta['cover']) ?? cover;
        final name = meta['name'] ?? meta['title'];
        if (name is String) title = plain(name);
      }
      final rawItems = data[kind == 'favorites' ? 'medias' : 'archives'];
      if (rawItems is! List || rawItems.any((item) => item is! Map)) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      final items = rawItems.cast<Map>();
      if (items.length > 20) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      videos.addAll(items.map((item) => _summary(item, creatorId: mid)));
      final total =
          (data['page'] as Map?)?['total'] ??
          (kind == 'favorites' && meta is Map ? meta['media_count'] : null);
      if (total != null) {
        if (total is! int ||
            total < 0 ||
            (expectedTotal != null && expectedTotal != total)) {
          throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
        }
        expectedTotal = total;
      }
      confirmedEmpty = page == 1 && total == 0 && items.isEmpty;
      if (total is num && total > 100) {
        throw const AppFailure.localized(MessageKey.collectionLimit);
      }
      if (data['has_more'] == true && total is num && videos.length >= total) {
        throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
      }
      if (items.length < 20 &&
          (data['has_more'] == true ||
              (total is num && videos.length < total))) {
        throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
      }
      if (data['has_more'] == false && total is num && videos.length < total) {
        throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
      }
      if (items.length < 20 ||
          data['has_more'] == false ||
          (total is num && videos.length >= total)) {
        break;
      }
      if (page == 5) {
        throw const AppFailure.localized(MessageKey.collectionLimit);
      }
    }
    if (expectedTotal != null && videos.length != expectedTotal) {
      throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
    }
    if (videos.isEmpty && !confirmedEmpty) {
      throw const AppFailure.localized(MessageKey.collectionUnavailable);
    }
    // Bounded, sequential metadata reads avoid bursts against an unstable public API.
    final tracks = <Track>[];
    final seen = <String>{};
    for (final item in videos) {
      if (!seen.add(item.source)) continue;
      tracks.addAll(
        (await _videoPreview(item.source, cancelToken: cancelToken)).tracks,
      );
      if (tracks.length > 500) {
        throw const AppFailure.localized(MessageKey.importLimit);
      }
    }
    if (seen.length != videos.length) {
      throw const AppFailure.localized(MessageKey.sourceSyncIncomplete);
    }
    return SourcePreview(
      tracks,
      title: title,
      cover: cover,
      source: AlbumSourceIdentity(
        kind: AlbumSourceKind.values.byName(kind),
        id: id,
        creatorId: mid,
      ),
      isComplete: true,
    );
  }

  @override
  Future<PlaybackSource> resolve(Track track) =>
      resolveForMode(track, MediaMode.audio);

  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) async {
    if (track.kind != SourceKind.bilibili ||
        !_bv.hasMatch(track.source) ||
        (track.cid != null && track.cid! <= 0)) {
      throw const AppFailure.localized(MessageKey.invalidVideo);
    }
    final selected = track.cid == null
        ? (await video(track.source, page: track.page)).first
        : track;
    return selectBilibiliMedia(
      await _playData(selected.source, selected.cid!),
      mode,
    ).source;
  }

  Future<Map<String, dynamic>> _playData(
    String bvid,
    int cid, {
    CancelToken? cancelToken,
  }) async => api.get(
    '/x/player/wbi/playurl',
    cancelToken: cancelToken,
    query: await signer.sign({
      'bvid': bvid,
      'cid': cid,
      'fnval': 16,
      'fnver': 0,
      'fourk': 0,
      'qn': 64,
    }),
  );

  @override
  bool supportsAudioDownload(Track track) =>
      track.kind == SourceKind.bilibili && track.cid != null && track.cid! > 0;

  @override
  Future<PlaybackSource> resolveAudioDownload(
    Track track, {
    DownloadCancellation? cancellation,
  }) async {
    if (!supportsAudioDownload(track) || !_bv.hasMatch(track.source)) {
      throw const AppFailure.localized(MessageKey.bilibiliDownloadNotPermitted);
    }
    final token = CancelToken();
    cancellation?.attach(token.cancel);
    try {
      final data = await api.get(
        '/x/web-interface/view',
        query: {'bvid': track.source},
        cancelToken: token,
      );
      requireBilibiliDownloadPermission(data, track);
      final pages = data['pages'];
      if (pages is! List) {
        throw const AppFailure.localized(
          MessageKey.bilibiliDownloadNotPermitted,
        );
      }
      final selected = pages
          .whereType<Map>()
          .where((page) => page['cid'] == track.cid)
          .toList();
      if (selected.length != 1 || selected.single['from'] != 'vupload') {
        throw const AppFailure.localized(
          MessageKey.bilibiliDownloadNotPermitted,
        );
      }
      final media = selectBilibiliMedia(
        await _playData(track.source, track.cid!, cancelToken: token),
        MediaMode.audio,
        downloadableAudio: true,
      );
      final audio = media.audio;
      final size = audio['size'];
      if (size != null && (size is! int || size <= 0)) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      return PlaybackSource(
        media.source.uri,
        headers: media.source.headers,
        downloadGrant: RemoteDownloadGrant(
          extension: '.m4a',
          permission: 'bilibili.web.rights.download.v1',
          bytes: size is int && size > 0 ? size : null,
          representation:
              '${track.source}:${track.cid}:audio:${audio['id']}:${audio['codecs']}:${audio['bandwidth']}',
          alternateUris: media.audioUris
              .skip(1)
              .map((uri) => uri.toString())
              .toList(growable: false),
        ),
      );
    } finally {
      cancellation?.detach();
    }
  }
}
