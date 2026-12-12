import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/player_surfaces.dart';
import 'player_controller.dart';
import 'seek_control.dart';

/// A static, transport-only page. Position ticks belong only to SeekControl.
class CarPlayerView extends StatelessWidget {
  const CarPlayerView({
    super.key,
    required this.player,
    required this.onExit,
    this.busy = false,
  });
  final PlayerController player;
  final VoidCallback onExit;
  final bool busy;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
    ),
    child: Scaffold(
      appBar: AppBar(
        toolbarHeight: 80,
        leadingWidth: 88,
        leading: Center(
          child: IconButton(
            key: const ValueKey('car-exit'),
            tooltip: context.l10n.carModeExit,
            style: IconButton.styleFrom(minimumSize: const Size(64, 64)),
            onPressed: onExit,
            icon: const Icon(Icons.close_rounded, size: 32),
          ),
        ),
        title: Text(
          context.l10n.carMode,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final track = player.current;
            final enabled = track != null && !player.loading && !busy;
            void toggle() => perform(context, player.toggle);
            final toggleLabel = player.isPlaying
                ? context.l10n.pause
                : context.l10n.play;
            return GestureDetector(
              key: const ValueKey('car-background'),
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: enabled ? toggle : null,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide =
                      constraints.maxWidth >= 900 ||
                      (constraints.maxWidth >= 700 &&
                          constraints.maxHeight < 500);
                  final largeText =
                      MediaQuery.textScalerOf(context).scale(16) > 24;
                  final coverSize = wide
                      ? ((constraints.maxWidth - 88) / 2 -
                                ArtworkDisc.frameExtent)
                            .clamp(144.0, 300.0)
                      : largeText
                      ? 144.0
                      : 224.0;
                  final cover = Semantics(
                    key: const ValueKey('car-cover'),
                    button: true,
                    enabled: enabled,
                    label: toggleLabel,
                    onTap: enabled ? toggle : null,
                    child: ExcludeSemantics(
                      child: ArtworkDisc(size: coverSize, cover: track?.cover),
                    ),
                  );
                  final controls = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track == null
                            ? context.l10n.chooseChapter
                            : context.trackTitle(track),
                        key: const ValueKey('car-title'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 12),
                      if (busy || player.loading || player.buffering)
                        Text(
                          busy || player.loading
                              ? context.l10n.preparingAudio
                              : context.l10n.bufferingAudio,
                          textAlign: TextAlign.center,
                        ),
                      if (player.errorMessage != null)
                        Text(
                          context.message(player.errorMessage!),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      _TapBoundary(
                        child: SeekControl(player: player, enabled: enabled),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _control(
                            context,
                            'previous',
                            context.l10n.previousChapter,
                            Icons.skip_previous_rounded,
                            player.previous,
                            enabled,
                          ),
                          const SizedBox(width: 16),
                          _control(
                            context,
                            'toggle',
                            toggleLabel,
                            player.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            player.toggle,
                            enabled,
                            dominant: true,
                          ),
                          const SizedBox(width: 16),
                          _control(
                            context,
                            'next',
                            context.l10n.nextChapter,
                            Icons.skip_next_rounded,
                            player.next,
                            enabled,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _control(
                            context,
                            'rewind',
                            context.l10n.rewind,
                            Icons.replay_rounded,
                            () => player.skip(-15),
                            enabled,
                            seconds: '−15',
                          ),
                          const SizedBox(width: 32),
                          _control(
                            context,
                            'forward',
                            context.l10n.forward,
                            Icons.forward_rounded,
                            () => player.skip(15),
                            enabled,
                            seconds: '+15',
                          ),
                        ],
                      ),
                    ],
                  );
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 1100,
                          minHeight: wide
                              ? (constraints.maxHeight - 40).clamp(
                                  0.0,
                                  double.infinity,
                                )
                              : 0,
                        ),
                        child: wide
                            ? Row(
                                children: [
                                  Expanded(child: Center(child: cover)),
                                  const SizedBox(width: 40),
                                  Expanded(child: controls),
                                ],
                              )
                            : Column(
                                children: [
                                  cover,
                                  const SizedBox(height: 24),
                                  controls,
                                ],
                              ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _control(
    BuildContext context,
    String name,
    String label,
    IconData icon,
    Future<void> Function() action,
    bool enabled, {
    bool dominant = false,
    String? seconds,
  }) {
    final colors = Theme.of(context).colorScheme;
    return _TapBoundary(
      child: FilledButton(
        key: ValueKey('car-$name'),
        style: FilledButton.styleFrom(
          animationDuration: Duration.zero,
          minimumSize: Size.square(dominant ? 96 : 72),
          maximumSize: Size.square(dominant ? 96 : 72),
          padding: EdgeInsets.zero,
          shape: CircleBorder(side: BorderSide(color: colors.outline)),
          backgroundColor: dominant
              ? colors.tertiaryContainer
              : colors.secondaryContainer,
          foregroundColor: dominant
              ? colors.onTertiaryContainer
              : colors.onSecondaryContainer,
        ),
        onPressed: enabled ? () => perform(context, action) : null,
        child: Semantics(
          label: label,
          child: ExcludeSemantics(
            child: seconds == null
                ? Icon(icon, size: dominant ? 48 : 32)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 26),
                      Text(
                        seconds,
                        style: const TextStyle(
                          fontSize: 12,
                          letterSpacing: 0,
                          height: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Disabled controls still own their tap region instead of activating the page.
class _TapBoundary extends StatelessWidget {
  const _TapBoundary({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: () {},
    child: child,
  );
}
