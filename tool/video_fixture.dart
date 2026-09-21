import 'dart:async';
import 'dart:io';
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/infrastructure/playback/media_kit_video_output.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import '../test/support/fakes.dart' show MemoryLibrary;
import 'native_capture.dart';

/// Demo-flavor-only, original video rendered by the real native player.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final directory = await Directory(
    'build/video-fixture',
  ).create(recursive: true);
  for (final name in ['original-colour.mp4', 'original-tone.m4a']) {
    final data = await rootBundle.load('assets/video/$name');
    await File('${directory.path}/$name').writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }
  final engine = MediaKitEngine();
  engine.errors.listen(
    (message) => debugPrint('BPLAYER_SYNTHETIC_NATIVE_ERROR $message'),
  );
  final player = PlayerController(
    engine,
    _VideoResolver(directory.absolute.path),
    MemoryLibrary(),
    videoOutput: MediaKitVideoOutput(engine),
  );
  runApp(NativeCapture(child: _VideoFixture(player: player)));
}

class _VideoResolver implements PlaybackResolver, ModePlaybackResolver {
  _VideoResolver(this.directory);
  final String directory;
  @override
  Future<PlaybackSource> resolve(Track track) =>
      resolveForMode(track, MediaMode.audio);
  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) async =>
      mode == MediaMode.audio
      ? PlaybackSource('$directory/original-tone.m4a')
      : PlaybackSource(
          '$directory/original-colour.mp4',
          externalAudioUri: '$directory/original-tone.m4a',
        );
}

class _VideoFixture extends StatefulWidget {
  const _VideoFixture({required this.player});
  final PlayerController player;
  @override
  State<_VideoFixture> createState() => _VideoFixtureState();
}

class _VideoFixtureState extends State<_VideoFixture> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_open()));
  }

  Future<void> _open() async {
    await widget.player.start(const [
      Track(
        id: 'original-video',
        title: 'Original colour and tone · 原创视听测试',
        kind: SourceKind.local,
        source: 'original-fixture',
        duration: Duration(seconds: 24),
      ),
    ], 0);
    await widget.player.pause();
    await widget.player.seek(const Duration(seconds: 5));
    await widget.player.setMediaMode(MediaMode.video);
    if (Platform.environment['BPLAYER_FIXTURE_PLAY'] == 'true') {
      await widget.player.play();
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(Platform.environment['BPLAYER_FIXTURE_LOCALE'] ?? 'en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: playerTheme(AppPalette.spotify, Brightness.dark),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(
          double.tryParse(
                Platform.environment['BPLAYER_FIXTURE_TEXT_SCALE'] ?? '',
              ) ??
              1,
        ),
      ),
      child: child!,
    ),
    home: Scaffold(
      body: PlayerView(
        player: widget.player,
        initialVideoFullscreen:
            Platform.environment['BPLAYER_FIXTURE_FULLSCREEN'] == 'true',
      ),
    ),
  );
}
