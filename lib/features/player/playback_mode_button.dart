import 'package:flutter/material.dart';
import '../../core/history.dart';
import '../../l10n/l10n.dart';

String playbackModeLabel(BuildContext context, PlaybackMode mode) =>
    switch (mode) {
      PlaybackMode.sequential => context.l10n.sequentialPlayback,
      PlaybackMode.listLoop => context.l10n.loopPlayback,
      PlaybackMode.shuffle => context.l10n.shufflePlayback,
    };

class PlaybackModeButton extends StatelessWidget {
  const PlaybackModeButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.iconOnly = false,
  });
  final PlaybackMode value;
  final ValueChanged<PlaybackMode> onChanged;
  final bool enabled;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) => PopupMenuButton<PlaybackMode>(
    tooltip: context.l10n.playbackMode,
    enabled: enabled,
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final mode in PlaybackMode.values)
        CheckedPopupMenuItem(
          value: mode,
          checked: mode == value,
          child: Text(playbackModeLabel(context, mode)),
        ),
    ],
    icon: iconOnly
        ? Icon(_icon(value), semanticLabel: playbackModeLabel(context, value))
        : null,
    child: iconOnly
        ? null
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(_icon(value)),
                Text(playbackModeLabel(context, value)),
              ],
            ),
          ),
  );

  IconData _icon(PlaybackMode mode) => switch (mode) {
    PlaybackMode.sequential => Icons.playlist_play,
    PlaybackMode.listLoop => Icons.repeat,
    PlaybackMode.shuffle => Icons.shuffle,
  };
}
