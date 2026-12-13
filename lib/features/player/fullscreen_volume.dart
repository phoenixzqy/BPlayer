import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';

class FullscreenVolume extends StatefulWidget {
  const FullscreenVolume({
    super.key,
    required this.player,
    required this.availableHeight,
    required this.preferredTrackHeight,
    required this.border,
    required this.highContrast,
  });

  final PlayerController player;
  final double availableHeight;
  final double preferredTrackHeight;
  final Border? border;
  final bool highContrast;

  @override
  State<FullscreenVolume> createState() => _FullscreenVolumeState();
}

class _FullscreenVolumeState extends State<FullscreenVolume> {
  double? _volumePreview;

  @override
  Widget build(BuildContext context) {
    const targetSize = 48.0;
    const verticalPadding = 4.0;
    final contentHeight = widget.availableHeight - verticalPadding * 2;
    if (contentHeight < targetSize) return const SizedBox.shrink();
    final trackHeight = widget.preferredTrackHeight
        .clamp(120.0, 216.0)
        .clamp(0.0, contentHeight - targetSize);
    final player = widget.player;
    return DecoratedBox(
      key: const ValueKey('video-fullscreen-volume-controls'),
      decoration: BoxDecoration(
        color: widget.highContrast ? Colors.black : Colors.black87,
        border: widget.border,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: verticalPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FocusTraversalOrder(
              order: const NumericFocusOrder(6),
              child: SizedBox.square(
                dimension: targetSize,
                child: IconButton(
                  key: const ValueKey('video-volume-mute'),
                  tooltip: player.volume == 0
                      ? context.l10n.videoUnmute
                      : context.l10n.videoMute,
                  onPressed: () => perform(context, player.toggleMute),
                  icon: Icon(
                    player.volume == 0 ? Icons.volume_off : Icons.volume_up,
                  ),
                ),
              ),
            ),
            if (trackHeight >= targetSize)
              FocusTraversalOrder(
                order: const NumericFocusOrder(7),
                child: Semantics(
                  label: context.l10n.videoVolume,
                  child: SizedBox(
                    key: const ValueKey('video-volume-slider'),
                    width: targetSize,
                    height: trackHeight,
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: Slider(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        value: _volumePreview ?? player.volume,
                        semanticFormatterCallback: (value) => context.l10n
                            .videoVolumeValue((value * 100).round()),
                        onChanged: (value) =>
                            setState(() => _volumePreview = value),
                        onChangeEnd: (value) => perform(context, () async {
                          try {
                            await player.setVolume(value);
                          } finally {
                            if (mounted) setState(() => _volumePreview = null);
                          }
                        }),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
