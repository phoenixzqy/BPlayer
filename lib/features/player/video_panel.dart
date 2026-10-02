import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/media.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';
import 'seek_control.dart';
import 'video_controls_visibility.dart';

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
  final _visibility = VideoControlsVisibility();
  final FocusNode _fullscreenFocusNode = FocusNode();
  final FocusNode _exitFullscreenFocusNode = FocusNode();
  final GlobalKey _speedFocusAnchorKey = GlobalKey();
  final _speedMenuRouteSettings = RouteSettings();
  bool _speedMenuKeyboard = false;
  bool _locked = false;
  bool _fill = false;
  bool _leaving = false;
  double? _volumePreview;
  late ThemeData _fullscreenTheme;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_changed);
    _visibility.addListener(_visibilityChanged);
    HardwareKeyboard.instance.addHandler(_observeKeyboard);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onPresented();
      _visibility.restartTimeout();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fullscreenTheme = _buildFullscreenTheme(
      Theme.of(context),
      highContrast: MediaQuery.highContrastOf(context),
    );
    _visibility.accessibleNavigationChanged(
      MediaQuery.accessibleNavigationOf(context),
    );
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
    HardwareKeyboard.instance.removeHandler(_observeKeyboard);
    _visibility.removeListener(_visibilityChanged);
    _visibility.dispose();
    _fullscreenFocusNode.dispose();
    _exitFullscreenFocusNode.dispose();
    widget.player.removeListener(_changed);
    super.dispose();
  }

  void _visibilityChanged() => setState(() {});

  bool _observeKeyboard(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final focusedRoute = focusContext == null
        ? null
        : ModalRoute.of(focusContext);
    final ownsSpeedMenuFocus =
        focusedRoute?.isCurrent == true &&
        identical(focusedRoute?.settings, _speedMenuRouteSettings);
    if (ownsSpeedMenuFocus) _speedMenuKeyboard = true;
    if (ownsSpeedMenuFocus ||
        (_fullscreenFocusNode.hasFocus &&
            ModalRoute.of(context)?.isCurrent == true)) {
      _visibility.keyboardActivity();
    }
    return false;
  }

  void _closeSpeedMenu() {
    if (_speedMenuKeyboard) {
      final anchorContext = _speedFocusAnchorKey.currentContext;
      if (anchorContext != null) Focus.of(anchorContext).requestFocus();
    }
    _speedMenuKeyboard = false;
    _visibility.menuChanged(false);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _visibility.visible) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
        event.logicalKey == LogicalKeyboardKey.shiftRight) {
      return KeyEventResult.ignored;
    }
    _visibility.show();
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      final reverse = HardwareKeyboard.instance.isShiftPressed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (reverse) {
          final anchorContext = _speedFocusAnchorKey.currentContext;
          if (anchorContext != null) {
            Focus.of(anchorContext).requestFocus();
          }
        } else {
          _exitFullscreenFocusNode.requestFocus();
        }
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
    final compactLandscape = constraints.maxWidth > constraints.maxHeight;
    final volumeHeight = compactLandscape
        ? 64.0
        : (constraints.maxHeight * 0.24).clamp(120.0, 180.0);
    final highContrast = MediaQuery.highContrastOf(context);
    final border = highContrast
        ? Border.all(color: Theme.of(context).colorScheme.onSurface, width: 2)
        : null;

    Widget ordered(double order, Widget child) =>
        FocusTraversalOrder(order: NumericFocusOrder(order), child: child);

    Widget transportControls() => Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ordered(
          9,
          IconButton(
            key: const ValueKey('video-previous'),
            tooltip: context.l10n.previousChapter,
            onPressed: player.loading
                ? null
                : () => perform(context, player.previous),
            icon: const Icon(Icons.skip_previous),
          ),
        ),
        ordered(
          10,
          IconButton(
            key: const ValueKey('video-back-15'),
            tooltip: context.l10n.videoBack15,
            onPressed: player.loading
                ? null
                : () => perform(context, () => player.skip(-15)),
            icon: const Icon(Icons.replay),
          ),
        ),
        ordered(
          11,
          IconButton(
            key: const ValueKey('video-forward-15'),
            tooltip: context.l10n.videoForward15,
            onPressed: player.loading
                ? null
                : () => perform(context, () => player.skip(15)),
            icon: const Icon(Icons.forward),
          ),
        ),
        ordered(
          12,
          IconButton(
            key: const ValueKey('video-next'),
            tooltip: context.l10n.nextChapter,
            onPressed: player.loading
                ? null
                : () => perform(context, player.next),
            icon: const Icon(Icons.skip_next),
          ),
        ),
        ordered(
          13,
          PopupMenuButton<double>(
            key: const ValueKey('video-speed'),
            routeSettings: _speedMenuRouteSettings,
            tooltip: context.l10n.playbackSpeed,
            enabled: !player.loading,
            onOpened: () {
              _speedMenuKeyboard = false;
              _visibility.menuChanged(true);
            },
            onCanceled: _closeSpeedMenu,
            onSelected: (v) {
              _closeSpeedMenu();
              perform(context, () => player.setRate(v));
            },
            itemBuilder: (_) => [0.75, 1.0, 1.25, 1.5, 2.0]
                .map(
                  (v) => PopupMenuItem(
                    value: v,
                    child: Text(context.l10n.speedValue(v)),
                  ),
                )
                .toList(),
            child: Builder(
              key: _speedFocusAnchorKey,
              builder: (context) => KeyedSubtree(
                key: const ValueKey('video-speed-focus-anchor'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(context.l10n.speedLabel(player.rate)),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    Widget status({required int titleLines}) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (player.current != null)
          Text(
            context.trackTitle(player.current!),
            maxLines: titleLines,
            overflow: TextOverflow.ellipsis,
          ),
        if (player.loading || player.buffering)
          LinearProgressIndicator(semanticsLabel: context.l10n.videoLoading),
        if (player.errorMessage != null)
          Text(
            context.message(player.errorMessage!),
            maxLines: titleLines,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );

    final seek = ordered(
      8,
      SeekControl(key: const ValueKey('video-seek'), player: player),
    );

    final bottomContent = compactLandscape
        ? Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 2, child: status(titleLines: 1)),
                const SizedBox(width: 8),
                Expanded(flex: 4, child: SizedBox(height: 96, child: seek)),
                const SizedBox(width: 8),
                Flexible(flex: 3, child: transportControls()),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: status(titleLines: 2),
                ),
                seek,
                transportControls(),
              ],
            ),
          );

    return Focus(
      onFocusChange: _visibility.focusChanged,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          key: const ValueKey('video-fullscreen-controls'),
          fit: StackFit.expand,
          children: [
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: DecoratedBox(
                  key: const ValueKey('video-fullscreen-top-controls'),
                  decoration: BoxDecoration(
                    color: highContrast ? Colors.black : Colors.black87,
                    border: border,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ordered(
                        1,
                        IconButton(
                          key: const ValueKey('video-exit-fullscreen'),
                          focusNode: _exitFullscreenFocusNode,
                          tooltip: context.l10n.videoExitFullscreen,
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.fullscreen_exit),
                        ),
                      ),
                      ordered(
                        2,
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
                      ),
                      ordered(
                        3,
                        IconButton(
                          key: const ValueKey('video-fit-fill'),
                          tooltip: _fill
                              ? context.l10n.videoFit
                              : context.l10n.videoFill,
                          onPressed: () => setState(() => _fill = !_fill),
                          icon: Icon(
                            _fill ? Icons.fit_screen : Icons.crop_free,
                          ),
                        ),
                      ),
                      ordered(
                        4,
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
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Center(
              child: ordered(
                5,
                FilledButton(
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
            ),
            SafeArea(
              minimum: const EdgeInsets.only(right: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: DecoratedBox(
                  key: const ValueKey('video-fullscreen-volume-controls'),
                  decoration: BoxDecoration(
                    color: highContrast ? Colors.black : Colors.black87,
                    border: border,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ordered(
                        6,
                        IconButton(
                          key: const ValueKey('video-volume-mute'),
                          tooltip: player.volume == 0
                              ? context.l10n.videoUnmute
                              : context.l10n.videoMute,
                          onPressed: () => perform(context, player.toggleMute),
                          icon: Icon(
                            player.volume == 0
                                ? Icons.volume_off
                                : Icons.volume_up,
                          ),
                        ),
                      ),
                      ordered(
                        7,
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
                                semanticFormatterCallback: (value) => context
                                    .l10n
                                    .videoVolumeValue((value * 100).round()),
                                onChanged: (value) =>
                                    setState(() => _volumePreview = value),
                                onChangeEnd: (value) =>
                                    perform(context, () async {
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
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: DecoratedBox(
                  key: const ValueKey('video-fullscreen-bottom-controls'),
                  decoration: BoxDecoration(
                    border: border,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: highContrast
                          ? const [Colors.black87, Colors.black]
                          : const [Color(0xB3000000), Colors.black87],
                    ),
                  ),
                  child: bottomContent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ThemeData _buildFullscreenTheme(
    ThemeData inherited, {
    required bool highContrast,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: inherited.colorScheme.primary,
      secondary: inherited.colorScheme.secondary,
      brightness: Brightness.dark,
      contrastLevel: highContrast ? 1 : 0,
    );
    return inherited.copyWith(
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.black,
      textTheme: inherited.textTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
      primaryTextTheme: inherited.primaryTextTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
      iconTheme: inherited.iconTheme.copyWith(color: scheme.onSurface),
      primaryIconTheme: inherited.primaryIconTheme.copyWith(
        color: scheme.onSurface,
      ),
      sliderTheme: inherited.sliderTheme.copyWith(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    key: const ValueKey('video-fullscreen-theme'),
    data: _fullscreenTheme,
    child: CallbackShortcuts(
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
        focusNode: _fullscreenFocusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            onHover: (_) => _visibility.show(),
            child: Listener(
              onPointerDown: (event) => _visibility.pointerDown(event.pointer),
              onPointerUp: (event) => _visibility.pointerEnded(event.pointer),
              onPointerCancel: (event) =>
                  _visibility.pointerEnded(event.pointer),
              onPointerMove: (_) => _visibility.show(),
              child: LayoutBuilder(
                builder: (context, constraints) => ListenableBuilder(
                  listenable: widget.player,
                  builder: (context, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      _VideoPicture(
                        player: widget.player,
                        fit: _fill ? BoxFit.cover : BoxFit.contain,
                        onTap: _visibility.toggle,
                        tapSemanticLabel: _visibility.visible
                            ? context.l10n.videoSurface
                            : context.l10n.videoShowControls,
                      ),
                      if (_visibility.visible) _controls(context, constraints),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
