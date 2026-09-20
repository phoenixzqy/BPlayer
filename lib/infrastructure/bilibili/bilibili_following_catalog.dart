import '../../core/artwork.dart';
import '../../core/following.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';
import 'catalog_request.dart';

/// Community docs/user/relation.md verified 2026-09-20. Read-only web adapter.
class BilibiliFollowingCatalog implements FollowingCatalog {
  BilibiliFollowingCatalog(this.api);
  final BilibiliApi api;

  @override
  Future<FollowingPage> followings({
    int page = 1,
    String? expectedAccountId,
    CatalogRequest? request,
  }) async {
    if (page < 1) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final cancel = catalogCancelToken(request);
    final nav = await api.get(
      '/x/web-interface/nav',
      allowAnonymous: true,
      cancelToken: cancel,
    );
    if (nav['isLogin'] != true) {
      throw const AppFailure.localized(MessageKey.loginRequired);
    }
    final mid = '${nav['mid']}';
    if (!RegExp(r'^[1-9]\d*$').hasMatch(mid)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    if (expectedAccountId != null && expectedAccountId != mid) {
      throw const AppFailure.localized(MessageKey.followingAccountChanged);
    }
    final data = await api.get(
      '/x/relation/followings',
      query: {
        'vmid': mid,
        'pn': page,
        'ps': followingPageSize,
        'order_type': '',
      },
      cancelToken: cancel,
    );
    final items = data['list'];
    final total = data['total'];
    if (items is! List ||
        total is! int ||
        total < 0 ||
        items.length > followingPageSize ||
        (items.isEmpty && total > (page - 1) * followingPageSize)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    final seen = <String>{};
    final creators = <FollowedCreator>[];
    for (final item in items) {
      if (item is! Map ||
          item['uname'] is! String ||
          !RegExp(r'^[1-9]\d*$').hasMatch('${item['mid']}')) {
        throw const AppFailure.localized(MessageKey.unexpectedResponse);
      }
      final id = '${item['mid']}';
      if (seen.add(id)) {
        creators.add(
          FollowedCreator(
            id: id,
            name: item['uname'] as String,
            avatar: CoverUri.parse(item['face']),
          ),
        );
      }
    }
    return FollowingPage(
      List.unmodifiable(creators),
      accountId: mid,
      page: page,
      total: total,
    );
  }
}
