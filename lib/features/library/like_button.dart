import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'library_controller.dart';

class LikeButton extends StatelessWidget {
  const LikeButton({
    super.key,
    required this.library,
    required this.track,
    this.onResolve,
    this.enabled = true,
  });

  final LibraryController library;
  final Track track;
  final Future<void> Function()? onResolve;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final liked = onResolve == null && library.isLiked(track);
      return IconButton(
        key: ValueKey('like-${track.id}'),
        tooltip: onResolve != null
            ? context.l10n.chooseAudioToLike
            : liked
            ? context.l10n.unlikeAudio
            : context.l10n.likeAudio,
        isSelected: liked,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: !enabled || library.changingLike
            ? null
            : () => perform(
                context,
                onResolve ?? () => library.toggleLike(track),
              ),
        icon: const Icon(Icons.favorite_border),
        selectedIcon: const Icon(Icons.favorite),
      );
    },
  );
}
