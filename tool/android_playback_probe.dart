import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:bplayer/core/contracts.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/infrastructure/playback/mobile_audio_service.dart';
import 'package:bplayer/infrastructure/playback/mobile_audio_session.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

// Explicit emulator-only entry point; never imported by production composition.
Future<void> main() async {
  if (!const bool.fromEnvironment('ANDROID_PLAYBACK_PROBE') ||
      !Platform.isAndroid) {
    throw StateError('Explicit Android playback probe build required');
  }
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final directory = await Directory(
    '${(await getTemporaryDirectory()).path}/android-playback-probe',
  ).create(recursive: true);
  final audio = '${directory.path}/synthetic.wav';
  await Isolate.run(() => _writeAudio(audio));
  final repository = await SqliteLibrary.open(
    databaseFactory,
    '${directory.path}/library.db',
  );
  final engine = MediaKitEngine();
  final session = await PlatformMobileAudioSession.create();
  final player = PlayerController(
    engine,
    _ProbeResolver(audio),
    repository,
    audioFocus: session,
  );
  final binding = await MobileAudioService.initialize(
    player: player,
    session: session,
    notificationChannelName: 'SYNTHETIC playback probe',
  );
  var nativeErrors = 0;
  final errors = engine.errors.listen((_) => nativeErrors++);
  runApp(
    const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('ANDROID PLAYBACK PROBE\nSYNTHETIC AUDIO ONLY'),
        ),
      ),
    ),
  );
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
  try {
    await for (final request in server) {
      final action = request.uri.path;
      try {
        if (request.method == 'POST' &&
            (action == '/local' || action == '/stream')) {
          await player.stop();
          for (var index = 0; index < 2; index++) {
            await repository.savePosition(
              '${action.substring(1)}-$index',
              Duration.zero,
            );
          }
          await player.start([
            for (var index = 0; index < 2; index++)
              Track(
                id: '${action.substring(1)}-$index',
                title: 'Synthetic chapter ${index + 1}',
                kind: SourceKind.local,
                source: action.substring(1),
                duration: const Duration(minutes: 15),
              ),
          ], 0);
        } else if (request.method == 'POST' && action == '/close') {
          request.response.write('closed');
          await request.response.close();
          break;
        } else if (request.method != 'GET' || action != '/state') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          continue;
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'playing': player.isPlaying,
            'loading': player.loading,
            'buffering': player.buffering,
            'streaming': player.isStreaming,
            'positionMs': player.position.value.inMilliseconds,
            'nativePositionMs': engine.player.state.position.inMilliseconds,
            'track': player.current?.id,
            'error': player.errorMessage?.key.name,
            'nativeErrors': nativeErrors,
          }),
        );
      } catch (error, stack) {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('Synthetic probe command failed');
        debugPrint('$error\n$stack');
      }
      await request.response.close();
    }
  } finally {
    await server.close(force: true);
    await errors.cancel();
    await binding?.dispose();
    await player.shutdown();
    player.dispose();
    await session?.dispose();
    await repository.close();
    await directory.delete(recursive: true);
  }
}

class _ProbeResolver implements PlaybackResolver {
  _ProbeResolver(this.audio);
  final String audio;

  @override
  Future<PlaybackSource> resolve(Track track) async => PlaybackSource(
    track.source == 'local' ? audio : 'http://10.0.2.2:8766/synthetic.wav',
  );
}

Future<void> _writeAudio(String path) async {
  const sampleRate = 24000;
  const byteRate = sampleRate * 2;
  const dataLength = byteRate * 900;
  final header = ByteData(44);
  for (final part in [(0, 'RIFF'), (8, 'WAVEfmt '), (36, 'data')]) {
    header.buffer.asUint8List().setRange(
      part.$1,
      part.$1 + part.$2.length,
      ascii.encode(part.$2),
    );
  }
  header
    ..setUint32(4, 36 + dataLength, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, byteRate, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, dataLength, Endian.little);
  final second = ByteData(byteRate);
  for (var index = 0; index < sampleRate; index++) {
    second.setInt16(
      index * 2,
      (4000 * sin(2 * pi * 440 * index / sampleRate)).round(),
      Endian.little,
    );
  }
  final output = await File(path).open(mode: FileMode.write);
  try {
    await output.writeFrom(header.buffer.asUint8List());
    for (var index = 0; index < 900; index++) {
      await output.writeFrom(second.buffer.asUint8List());
    }
  } finally {
    await output.close();
  }
}
