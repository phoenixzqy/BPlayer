import 'package:flutter/material.dart';

import '../../core/following.dart';
import '../../l10n/l10n.dart';
import 'following_controller.dart';

Future<void> confirmUnfollow(
  BuildContext context, {
  required FollowingController controller,
  required FollowedCreator creator,
  required bool fromFollowingList,
}) async {
  final scope = controller.scopeRevision;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.unfollowCreatorTitle),
      content: Text(
        '${creator.name}\n\n${context.l10n.unfollowCreatorMessage}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.l10n.unfollowCreator),
        ),
      ],
    ),
  );
  if (confirmed != true ||
      !context.mounted ||
      scope != controller.scopeRevision) {
    return;
  }
  if (fromFollowingList) {
    await controller.unfollowCreator(creator, expectedScopeRevision: scope);
  } else if (controller.selected?.id == creator.id) {
    await controller.setCreatorFollowed(false);
  }
}
