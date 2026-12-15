import 'package:flutter/material.dart';

import '../../core/media.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';

class PreviewActions extends StatelessWidget {
  const PreviewActions({
    super.key,
    required this.player,
    required this.track,
    this.onWatch,
  });

  final PlayerController player;
  final Track track;
  final VoidCallback? onWatch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final mode in [
          MediaMode.audio,
          if (player.supportsVideo) MediaMode.video,
        ])
          IconButton(
            key: ValueKey('preview-${mode.name}-${track.id}'),
            tooltip: mode == MediaMode.audio
                ? context.l10n.previewAudio
                : context.l10n.previewVideo,
            onPressed: player.loading
                ? null
                : () => perform(context, () async {
                    final playback = player.startPreview(track, mode: mode);
                    if (mode == MediaMode.video) onWatch?.call();
                    await playback;
                  }),
            icon: Icon(
              mode == MediaMode.audio
                  ? Icons.headphones_outlined
                  : Icons.play_circle_outline,
            ),
          ),
      ],
    ),
  );
}
