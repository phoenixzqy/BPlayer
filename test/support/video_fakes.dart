import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/video_output.dart';
import 'package:bplayer/core/models.dart';

import 'fakes.dart';

class FakeVideoEngine extends FakeEngine implements VideoPlaybackEngine {
  final modes = <MediaMode>[];
  final sources = <PlaybackSource>[];
  double volume = 1;
  @override
  Future<void> setMediaMode(MediaMode mode) async => modes.add(mode);
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    sources.add(source);
    await super.open(source, initialPosition: initialPosition);
  }
}

class FakeModeResolver extends FakeResolver implements ModePlaybackResolver {
  final requested = <MediaMode>[];
  Completer<PlaybackSource>? videoPending;
  bool failVideo = false;
  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) async {
    requested.add(mode);
    if (mode == MediaMode.video) {
      if (failVideo) {
        throw const AppFailure.localized(MessageKey.videoUnavailable);
      }
      if (videoPending != null) return videoPending!.future;
      return PlaybackSource(
        'fixture-video:${track.id}',
        externalAudioUri: 'fixture-audio:${track.id}',
      );
    }
    return PlaybackSource('fixture-audio:${track.id}');
  }
}

class FakeVideoOutput implements VideoOutput {
  int surfaces = 0;
  int maxSurfaces = 0;
  int enters = 0;
  int exits = 0;
  int? surfacesAtEnter;
  final orientations = <bool>[];
  @override
  final ValueNotifier<Rect?> displayBounds = ValueNotifier<Rect?>(null);
  @override
  bool get supportsRotationLock => true;
  @override
  Widget buildSurface(BuildContext context, {required BoxFit fit}) =>
      _FakeSurface(output: this);
  @override
  Future<void> enterFullscreen() async {
    enters++;
    surfacesAtEnter = surfaces;
  }

  @override
  Future<void> exitFullscreen() async => exits++;
  @override
  Future<void> setFullscreenOrientation({required bool landscape}) async =>
      orientations.add(landscape);
}

class _FakeSurface extends StatefulWidget {
  const _FakeSurface({required this.output});
  final FakeVideoOutput output;
  @override
  State<_FakeSurface> createState() => _FakeSurfaceState();
}

class _FakeSurfaceState extends State<_FakeSurface> {
  @override
  void initState() {
    super.initState();
    widget.output.surfaces++;
    if (widget.output.surfaces > widget.output.maxSurfaces) {
      widget.output.maxSurfaces = widget.output.surfaces;
    }
  }

  @override
  void dispose() {
    widget.output.surfaces--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xff125678));
}
