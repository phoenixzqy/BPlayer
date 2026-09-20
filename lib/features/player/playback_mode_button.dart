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
  });
  final PlaybackMode value;
  final ValueChanged<PlaybackMode> onChanged;
  final bool enabled;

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
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(switch (value) {
            PlaybackMode.sequential => Icons.playlist_play,
            PlaybackMode.listLoop => Icons.repeat,
            PlaybackMode.shuffle => Icons.shuffle,
          }),
          Text(playbackModeLabel(context, value)),
        ],
      ),
    ),
  );
}
