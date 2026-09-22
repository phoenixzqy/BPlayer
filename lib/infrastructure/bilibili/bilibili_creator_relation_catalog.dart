import '../../core/following.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';
import 'catalog_request.dart';

/// Community docs/user/relation.md verified 2026-09-22.
///
/// Bilibili does not publish this consumer-web relation API as an Open
/// Platform contract, so every response is validated before it reaches UI.
class BilibiliCreatorRelationCatalog implements CreatorRelationCatalog {
  BilibiliCreatorRelationCatalog(this.api);

  final BilibiliApi api;

  static final _creatorId = RegExp(r'^[1-9]\d*$');

  @override
  Future<CreatorRelation> creatorRelation(
    String creatorId, {
    CatalogRequest? request,
  }) async {
    _validateCreatorId(creatorId);
    final data = await api.get(
      '/x/relation',
      query: {'fid': creatorId},
      cancelToken: catalogCancelToken(request),
    );
    if ('${data['mid']}' != creatorId || data['attribute'] is! int) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return switch (data['attribute'] as int) {
      0 => CreatorRelation.notFollowing,
      2 || 6 => CreatorRelation.following,
      128 => CreatorRelation.blocked,
      _ => throw const AppFailure.localized(MessageKey.unexpectedResponse),
    };
  }

  @override
  Future<void> setCreatorFollowed(
    String creatorId, {
    required bool followed,
    CatalogRequest? request,
  }) async {
    _validateCreatorId(creatorId);
    await api.postFormWithCsrf(
      '/x/relation/modify',
      body: {'fid': creatorId, 'act': followed ? 1 : 2, 're_src': 11},
      cancelToken: catalogCancelToken(request),
      allowEmptyData: true,
    );
  }

  void _validateCreatorId(String creatorId) {
    if (!_creatorId.hasMatch(creatorId)) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
  }
}
