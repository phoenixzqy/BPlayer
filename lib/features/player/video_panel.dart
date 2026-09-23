import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/media.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';
import 'seek_control.dart';

class MediaModeControl extends StatelessWidget {
  const MediaModeControl({super.key, required this.player});
  final PlayerController player;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.videoModeLabel,
    child: Wrap(
      spacing: 8,
      children: [
        ChoiceChip(
          key: const ValueKey('media-mode-audio'),
          label: Text(context.l10n.videoAudioMode),
          avatar: const Icon(Icons.headphones),
          selected: player.mediaMode == MediaMode.audio,
          onSelected: player.loading
              ? null
              : (_) => perform(
                  context,
                  () => player.setMediaMode(MediaMode.audio),
                ),
        ),
        ChoiceChip(
          key: const ValueKey('media-mode-video'),
          label: Text(context.l10n.videoVideoMode),
          avatar: const Icon(Icons.videocam_outlined),
          selected: player.mediaMode == MediaMode.video,
          onSelected:
              player.loading ||
                  !player.supportsVideo ||
                  player.videoOutput == null
              ? null
              : (_) => perform(
                  context,
                  () => player.setMediaMode(MediaMode.video),
                ),
        ),
      ],
    ),
  );
}

class VideoPanel extends StatefulWidget {
  const VideoPanel({
    super.key,
    required this.player,
    this.initiallyFullscreen = false,
  });
  final PlayerController player;
  final bool initiallyFullscreen;
  @override
  State<VideoPanel> createState() => _VideoPanelState();
}

class _VideoPanelState extends State<VideoPanel> {
  @override
  void initState() {
    super.initState();
    if (widget.initiallyFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(perform(context, _fullscreen));
      });
    }
  }

  Future<void> _fullscreen() async {
    final player = widget.player;
    final output = player.videoOutput;
    if (output == null || player.videoFullscreen.value || !mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    player.markVideoFullscreen(true);
    try {
      // Remove the inline surface before attaching this same native texture
      // fullscreen. Shared presentation state also covers shell resizing.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || player.mediaMode != MediaMode.video) return;
      final presented = Completer<void>();
      final route = PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) =>
            _FullscreenVideo(player: player, onPresented: presented.complete),
      );
      final popped = navigator.push(route);
      try {
        // Android may invalidate a texture while changing system UI. Paint the
        // replacement surface first so immersive mode cannot race its attach.
        await Future.any([presented.future, popped]);
        if (!presented.isCompleted || !route.isActive) return;
        await output.enterFullscreen();
        await popped;
        await route.completed;
      } catch (_) {
        if (navigator.mounted && route.isActive) {
          navigator.removeRoute(route);
          await route.completed;
        }
        rethrow;
      }
    } finally {
      try {
        await output.exitFullscreen();
      } finally {
        player.markVideoFullscreen(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.player.videoFullscreen,
    builder: (context, fullscreen, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => SizedBox(
            height: (constraints.maxWidth * 9 / 16).clamp(0.0, 360.0),
            child: fullscreen
                ? Center(child: Text(context.l10n.videoFullscreenActive))
                : _VideoPicture(player: widget.player, fit: BoxFit.contain),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            key: const ValueKey('video-fullscreen'),
            tooltip: context.l10n.videoFullscreen,
            onPressed: fullscreen ? null : () => perform(context, _fullscreen),
            icon: const Icon(Icons.fullscreen),
          ),
        ),
        Text(
          context.l10n.videoSeekHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _VideoPicture extends StatelessWidget {
  const _VideoPicture({
    required this.player,
    required this.fit,
    this.onTap,
    this.tapSemanticLabel,
  });
  final PlayerController player;
  final BoxFit fit;
  final VoidCallback? onTap;
  final String? tapSemanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tapSemanticLabel ?? context.l10n.videoSurface,
    onTap: onTap,
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player.videoOutput != null)
            player.videoOutput!.buildSurface(context, fit: fit),
          Row(
            children: [
              for (final seconds in [-15, 15])
                Expanded(
                  child: Semantics(
                    button: true,
                    label: seconds < 0
                        ? context.l10n.videoBack15
                        : context.l10n.videoForward15,
                    onTap: player.loading
                        ? null
                        : () => perform(context, () => player.skip(seconds)),
                    child: ExcludeSemantics(
                      child: GestureDetector(
                        key: ValueKey('video-double-tap-$seconds'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onTap,
                        onDoubleTap: player.loading
                            ? null
                            : () =>
                                  perform(context, () => player.skip(seconds)),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _FullscreenVideo extends StatefulWidget {
  const _FullscreenVideo({required this.player, required this.onPresented});
  final PlayerController player;
  final VoidCallback onPresented;
  @override
  State<_FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<_FullscreenVideo> {
  static const _controlsTimeout = Duration(seconds: 5);

  bool _locked = false;
  bool _fill = false;
  bool _leaving = false;
  bool _controlsVisible = true;
  bool _controlsFocused = false;
  double? _volumePreview;
  Timer? _controlsTimer;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onPresented();
      _scheduleControlsHide();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.accessibleNavigationOf(context)) {
      _controlsTimer?.cancel();
      _controlsVisible = true;
    } else if (_controlsTimer == null) {
      _scheduleControlsHide();
    }
  }

  void _changed() {
    if (_leaving || widget.player.mediaMode == MediaMode.video) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _controlsTimer?.cancel();
    widget.player.removeListener(_changed);
    super.dispose();
  }

  bool get _keepControlsVisible =>
      _controlsFocused || MediaQuery.accessibleNavigationOf(context);

  void _scheduleControlsHide() {
    _controlsTimer?.cancel();
    _controlsTimer = null;
    if (!mounted || !_controlsVisible || _keepControlsVisible) return;
    _controlsTimer = Timer(_controlsTimeout, () {
      _controlsTimer = null;
      if (!mounted || _keepControlsVisible) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleControlsHide();
  }

  void _toggleControls() {
    if (_controlsVisible && !_keepControlsVisible) {
      _controlsTimer?.cancel();
      _controlsTimer = null;
      setState(() => _controlsVisible = false);
      return;
    }
    _showControls();
  }

  void _controlsFocusChanged(bool focused) {
    _controlsFocused = focused;
    if (focused) {
      _showControls();
    } else {
      _scheduleControlsHide();
    }
  }

  Future<void> _rotation() async {
    final value = !_locked;
    await widget.player.videoOutput!.setRotationLock(
      value,
      landscape: MediaQuery.orientationOf(context) == Orientation.landscape,
    );
    if (mounted) setState(() => _locked = value);
  }

  Widget _controls(BuildContext context, BoxConstraints constraints) {
    final player = widget.player;
    final volumeHeight = (constraints.maxHeight * 0.24).clamp(120.0, 180.0);
    return Focus(
      onFocusChange: _controlsFocusChanged,
      child: Stack(
        key: const ValueKey('video-fullscreen-controls'),
        fit: StackFit.expand,
        children: [
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('video-exit-fullscreen'),
                      tooltip: context.l10n.videoExitFullscreen,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.fullscreen_exit),
                    ),
                    IconButton(
                      key: const ValueKey('video-rotation-lock'),
                      tooltip: !player.videoOutput!.supportsRotationLock
                          ? context.l10n.videoRotationMobileOnly
                          : _locked
                          ? context.l10n.videoUnlockRotation
                          : context.l10n.videoLockRotation,
                      onPressed: player.videoOutput!.supportsRotationLock
                          ? () => perform(context, _rotation)
                          : null,
                      icon: Icon(
                        _locked
                            ? Icons.screen_lock_rotation
                            : Icons.screen_rotation,
                      ),
                    ),
                    IconButton(
                      tooltip: _fill
                          ? context.l10n.videoFit
                          : context.l10n.videoFill,
                      onPressed: () => setState(() => _fill = !_fill),
                      icon: Icon(_fill ? Icons.fit_screen : Icons.crop_free),
                    ),
                    IconButton(
                      key: const ValueKey('video-to-audio'),
                      tooltip: context.l10n.videoAudioMode,
                      onPressed: player.loading
                          ? null
                          : () => perform(
                              context,
                              () => player.setMediaMode(MediaMode.audio),
                            ),
                      icon: const Icon(Icons.headphones),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: FilledButton(
              key: const ValueKey('video-toggle'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 64),
                shape: const CircleBorder(),
              ),
              onPressed: player.loading
                  ? null
                  : () => perform(context, player.toggle),
              child: Icon(
                player.isPlaying ? Icons.pause : Icons.play_arrow,
                semanticLabel: player.isPlaying
                    ? context.l10n.pause
                    : context.l10n.play,
              ),
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.only(right: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: player.volume == 0
                          ? context.l10n.videoUnmute
                          : context.l10n.videoMute,
                      onPressed: () => perform(context, player.toggleMute),
                      icon: Icon(
                        player.volume == 0 ? Icons.volume_off : Icons.volume_up,
                      ),
                    ),
                    Semantics(
                      label: context.l10n.videoVolume,
                      child: SizedBox(
                        key: const ValueKey('video-volume-slider'),
                        width: 48,
                        height: volumeHeight,
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            value: _volumePreview ?? player.volume,
                            semanticFormatterCallback: (value) => context.l10n
                                .videoVolumeValue((value * 100).round()),
                            onChanged: (value) =>
                                setState(() => _volumePreview = value),
                            onChangeEnd: (value) => perform(context, () async {
                              try {
                                await player.setVolume(value);
                              } finally {
                                if (mounted) {
                                  setState(() => _volumePreview = null);
                                }
                              }
                            }),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            key: const ValueKey('video-fullscreen-bottom-controls'),
            top: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (player.current != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            context.trackTitle(player.current!),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (player.loading || player.buffering)
                        LinearProgressIndicator(
                          semanticsLabel: context.l10n.videoLoading,
                        ),
                      if (player.errorMessage != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            context.message(player.errorMessage!),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      SeekControl(player: player),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton(
                            tooltip: context.l10n.previousChapter,
                            onPressed: player.loading
                                ? null
                                : () => perform(context, player.previous),
                            icon: const Icon(Icons.skip_previous),
                          ),
                          IconButton(
                            tooltip: context.l10n.videoBack15,
                            onPressed: player.loading
                                ? null
                                : () =>
                                      perform(context, () => player.skip(-15)),
                            icon: const Icon(Icons.replay),
                          ),
                          IconButton(
                            tooltip: context.l10n.videoForward15,
                            onPressed: player.loading
                                ? null
                                : () => perform(context, () => player.skip(15)),
                            icon: const Icon(Icons.forward),
                          ),
                          IconButton(
                            tooltip: context.l10n.nextChapter,
                            onPressed: player.loading
                                ? null
                                : () => perform(context, player.next),
                            icon: const Icon(Icons.skip_next),
                          ),
                          PopupMenuButton<double>(
                            tooltip: context.l10n.playbackSpeed,
                            enabled: !player.loading,
                            onSelected: (v) =>
                                perform(context, () => player.setRate(v)),
                            itemBuilder: (_) => [0.75, 1.0, 1.25, 1.5, 2.0]
                                .map(
                                  (v) => PopupMenuItem(
                                    value: v,
                                    child: Text(context.l10n.speedValue(v)),
                                  ),
                                )
                                .toList(),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(context.l10n.speedLabel(player.rate)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
      const SingleActivator(LogicalKeyboardKey.space): () =>
          perform(context, widget.player.toggle),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          perform(context, () => widget.player.skip(-15)),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          perform(context, () => widget.player.skip(15)),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _showControls(),
          child: Listener(
            onPointerDown: (_) {
              if (_controlsVisible) _scheduleControlsHide();
            },
            onPointerMove: (_) => _showControls(),
            child: LayoutBuilder(
              builder: (context, constraints) => ListenableBuilder(
                listenable: widget.player,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    _VideoPicture(
                      player: widget.player,
                      fit: _fill ? BoxFit.cover : BoxFit.contain,
                      onTap: _toggleControls,
                      tapSemanticLabel: _controlsVisible
                          ? context.l10n.videoSurface
                          : context.l10n.videoShowControls,
                    ),
                    if (_controlsVisible) _controls(context, constraints),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
