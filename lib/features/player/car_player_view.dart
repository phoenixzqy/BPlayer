import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';

/// Manual, transport-only surface. No artwork, timers, progress or animations.
class CarPlayerView extends StatelessWidget {
  const CarPlayerView({super.key, required this.player, required this.onExit});
  final PlayerController player;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        surface: Colors.black,
        onSurface: Colors.white,
        primary: Colors.white,
        onPrimary: Colors.black,
      ),
      scaffoldBackgroundColor: Colors.black,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      filledButtonTheme: const FilledButtonThemeData(
        style: ButtonStyle(
          animationDuration: Duration.zero,
          minimumSize: WidgetStatePropertyAll(Size(72, 72)),
          padding: WidgetStatePropertyAll(EdgeInsets.all(8)),
        ),
      ),
    ),
    child: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: player,
            builder: (context, _) {
              final track = player.current;
              final enabled = track != null && !player.loading;
              Widget control(
                String key,
                String label,
                IconData icon,
                Future<void> Function() action, {
                String? seconds,
              }) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: FilledButton(
                    key: ValueKey(key),
                    onPressed: enabled ? () => perform(context, action) : null,
                    child: seconds == null
                        ? Icon(icon, size: 40, semanticLabel: label)
                        : Text(
                            seconds,
                            semanticsLabel: label,
                            style: const TextStyle(fontSize: 24),
                          ),
                  ),
                ),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.l10n.carMode,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        track == null
                            ? context.l10n.chooseChapter
                            : context.trackTitle(track),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  if (player.loading || player.buffering)
                    Text(
                      player.loading
                          ? context.l10n.preparingAudio
                          : context.l10n.bufferingAudio,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (player.errorMessage != null)
                    Text(
                      context.message(player.errorMessage!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Row(
                    children: [
                      control(
                        'car-rewind',
                        context.l10n.rewind,
                        Icons.replay,
                        () => player.skip(-15),
                        seconds: '−15',
                      ),
                      control(
                        'car-toggle',
                        player.isPlaying
                            ? context.l10n.pause
                            : context.l10n.play,
                        player.isPlaying ? Icons.pause : Icons.play_arrow,
                        player.toggle,
                      ),
                      control(
                        'car-forward',
                        context.l10n.forward,
                        Icons.forward,
                        () => player.skip(15),
                        seconds: '+15',
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      control(
                        'car-previous',
                        context.l10n.previousChapter,
                        Icons.skip_previous,
                        player.previous,
                      ),
                      control(
                        'car-next',
                        context.l10n.nextChapter,
                        Icons.skip_next,
                        player.next,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('car-exit'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(72, 72),
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      animationDuration: Duration.zero,
                    ),
                    onPressed: onExit,
                    icon: const Icon(Icons.close),
                    label: Text(context.l10n.carModeExit),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
