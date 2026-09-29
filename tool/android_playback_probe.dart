import 'dart:async';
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
  Directory? directory;
  SqliteLibrary? repository;
  MediaKitEngine? engine;
  PlatformMobileAudioSession? session;
  PlayerController? player;
  MobileAudioService? binding;
  StreamSubscription<dynamic>? errors;
  HttpServer? server;
  var nativeErrors = 0;
  Object? failure;
  StackTrace? failureStack;
  final cleanupFailures = <({Object error, StackTrace stack})>[];
  Future<void> cleanUp(FutureOr<void> Function() action) async {
    try {
      await action();
    } catch (error, stack) {
      cleanupFailures.add((error: error, stack: stack));
    }
  }

  try {
    try {
      directory = await Directory(
        '${(await getTemporaryDirectory()).path}/android-playback-probe',
      ).create(recursive: true);
      final audio = '${directory.path}/synthetic.wav';
      await Isolate.run(() => _writeAudio(audio));
      repository = await SqliteLibrary.open(
        databaseFactory,
        '${directory.path}/library.db',
      );
      engine = MediaKitEngine();
      session = await PlatformMobileAudioSession.create();
      player = PlayerController(
        engine,
        _ProbeResolver(audio),
        repository,
        audioFocus: session,
      );
      binding = await MobileAudioService.initialize(
        player: player,
        session: session,
        notificationChannelName: 'SYNTHETIC playback probe',
        likeAlbumTitle: 'Like',
      );
      errors = engine.errors.listen((_) => nativeErrors++);
      runApp(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: Text('ANDROID PLAYBACK PROBE\nSYNTHETIC AUDIO ONLY'),
            ),
          ),
        ),
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8765);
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
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
  } finally {
    await cleanUp(() => server?.close(force: true));
    await cleanUp(() => errors?.cancel());
    await cleanUp(() => binding?.dispose());
    if (player case final ownedPlayer?) {
      await cleanUp(ownedPlayer.shutdown);
      await cleanUp(ownedPlayer.dispose);
    } else {
      await cleanUp(() => engine?.dispose());
    }
    await cleanUp(() => session?.dispose());
    await cleanUp(() => repository?.close());
    await cleanUp(() => directory?.delete(recursive: true));
  }

  if (failure != null) {
    if (cleanupFailures.isEmpty) {
      Error.throwWithStackTrace(failure, failureStack!);
    }
    Error.throwWithStackTrace(
      _ProbeFailure(failure, cleanupFailures),
      failureStack!,
    );
  }
  if (cleanupFailures.isNotEmpty) {
    final first = cleanupFailures.first;
    if (cleanupFailures.length == 1) {
      Error.throwWithStackTrace(first.error, first.stack);
    }
    Error.throwWithStackTrace(
      _ProbeFailure(null, cleanupFailures),
      first.stack,
    );
  }
}

class _ProbeFailure implements Exception {
  const _ProbeFailure(this.failure, this.cleanupFailures);

  final Object? failure;
  final List<({Object error, StackTrace stack})> cleanupFailures;

  @override
  String toString() {
    final buffer = StringBuffer('Android playback probe failed');
    if (failure != null) buffer.write(': $failure');
    for (final cleanup in cleanupFailures) {
      buffer.write('\nCleanup failed: ${cleanup.error}\n${cleanup.stack}');
    }
    return buffer.toString();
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
