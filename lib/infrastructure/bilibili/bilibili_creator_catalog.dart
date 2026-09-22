import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';
import 'catalog_request.dart';
import 'wbi_signer.dart';

/// Community user/space.md and video/collection.md verified 2026-09-20.
class BilibiliCreatorCatalog implements CreatorCatalog {
  BilibiliCreatorCatalog(this.api, this.signer);
  final BilibiliApi api;
  final WbiSigner signer;

  static String _creator(String creator) {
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
    return mid;
  }

  static String _plain(String value) => value
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");

  @override
  Future<CreatorVideoPage> creatorVideos(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    final mid = _creator(creatorId);
    if (page < 1) throw const AppFailure.localized(MessageKey.invalidCreator);
    final cancel = catalogCancelToken(request);
    final query = await signer.sign({
      'mid': mid,
      'pn': page,
      'ps': creatorVideoPageSize,
      'order': 'pubdate',
    });
    final data = await api.get(
      '/x/space/wbi/arc/search',
      query: query,
      cancelToken: cancel,
    );
    if (data['is_risk'] == true ||
        (data['gaia_res_type'] is num && data['gaia_res_type'] != 0)) {
      throw const AppFailure.localized(MessageKey.verificationRequired);
    }
    final list = data['list'];
    final paging = data['page'];
    if (list is! Map ||
        list['vlist'] is! List ||
        paging is! Map ||
        paging['count'] is! int ||
        (paging['count'] as int) < 0 ||
        paging['pn'] != page ||
        paging['ps'] != creatorVideoPageSize) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final items = list['vlist'] as List;
    final total = paging['count'] as int;
    if (items.length > creatorVideoPageSize ||
        (items.isEmpty && total > (page - 1) * creatorVideoPageSize)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final seen = <String>{};
    final videos = <Track>[];
    for (final item in items) {
      if (item is! Map ||
          item['title'] is! String ||
          !RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch('${item['bvid']}')) {
        throw const AppFailure.localized(MessageKey.invalidVideo);
      }
      final bv = item['bvid'] as String;
      if (seen.add(bv)) {
        videos.add(
          Track(
            id: 'bilibili:$bv',
            title: _plain(item['title'] as String),
            kind: SourceKind.bilibili,
            source: bv,
            author: item['author'] as String? ?? '',
            creatorId: mid,
            cover: CoverUri.parse(item['pic']),
          ),
        );
      }
    }
    return CreatorVideoPage(
      List.unmodifiable(videos),
      page: page,
      total: total,
    );
  }

  @override
  Future<CollectionPage> creatorCollections(
    String creatorId, {
    int page = 1,
    CatalogRequest? request,
  }) async {
    final mid = _creator(creatorId);
    if (page < 1) {
      throw const AppFailure.localized(MessageKey.invalidCollection);
    }
    final data = await api.get(
      '/x/polymer/web-space/seasons_series_list',
      query: {'mid': mid, 'page_num': page, 'page_size': 20},
      cancelToken: catalogCancelToken(request),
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
      final items =
          lists[kind == CollectionKind.season ? 'seasons_list' : 'series_list']
              as List;
      if (items.length > 20) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      for (final item in items) {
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
            title: _plain(meta['name'] as String),
            kind: kind,
            videoCount: (meta['total'] as num? ?? 0).toInt(),
            cover: CoverUri.parse(meta['cover']),
          ),
        );
      }
    }
    final total = (lists['page'] as Map)['total'];
    if (total is! num ||
        total < 0 ||
        (result.isEmpty && total > (page - 1) * 20)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return CollectionPage(
      List.unmodifiable(result),
      hasMore: page * 20 < total,
    );
  }
}
