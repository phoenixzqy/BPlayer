// Explicit opt-in only: read the app's existing vault, never write to it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../support/native_operation.dart';

import 'package:bplayer/core/models.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/downloads.dart';
import 'package:bplayer/core/session.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_api.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_creator_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_following_catalog.dart';
import 'package:bplayer/infrastructure/bilibili/bilibili_session.dart';
import 'package:bplayer/infrastructure/bilibili/wbi_signer.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:bplayer/infrastructure/playback/media_kit_video_output.dart';
import 'package:bplayer/infrastructure/persistence/sqlite_library.dart';
import 'package:bplayer/infrastructure/artwork/bilibili_artwork.dart';
import 'package:bplayer/infrastructure/storage/resumable_http_downloads.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _ReadOnlyVault implements SessionVault {
  final _vault = SecureSessionVault();
  @override
  Future<String?> read() => _vault.read();
  @override
  Future<void> write(String value) =>
      throw StateError('The live probe cannot write credentials.');
  @override
  Future<void> clear() =>
      throw StateError('The live probe cannot delete credentials.');
}

class _ProbeFailure implements Exception {
  const _ProbeFailure(this.code);
  final String code;
}

String _nativeDiagnostic(String message) {
  if (message.trim().isEmpty) return 'empty_diagnostic';
  if (message.contains('Failed to create file cache')) return 'file_cache';
  if (message.contains('property not found')) return 'unsupported_property';
  if (message == 'Failed to allocate AVHWDeviceContext.') return 'hw_probe';
  if (message.toLowerCase().contains('failed to create egl surface')) {
    return 'egl_surface_unavailable';
  }
  final status = RegExp(r'HTTP error ([1-5][0-9]{2})').firstMatch(message);
  if (status != null) return 'http_${status.group(1)}';
  return 'native_error';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('authorized saved-session search and streaming range contract', (
    tester,
  ) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    final media = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
      ),
    );
    var stage = 'restore';
    void phase(String value) {
      stage = value;
      debugPrint('BPLAYER_LIVE_STAGE $value');
    }

    final evidence = <String, Object>{};
    try {
      await tester.pumpWidget(const ColoredBox(color: Color(0xff000000)));
      await tester.pumpAndSettle();
      phase('restore');
      final api = BilibiliApi(dio);
      final state = await BilibiliSession(api, _ReadOnlyVault()).restore();
      if (state != LoginState.signedIn) {
        throw StateError('No valid saved session is available.');
      }
      evidence['savedSession'] = true;
      phase('search');
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (response.requestOptions.uri.path.endsWith('/search/type')) {
              final dynamic body = response.data is String
                  ? jsonDecode(response.data as String)
                  : response.data;
              final data = body is Map ? body['data'] : null;
              final items = data is Map ? data['result'] : null;
              if (items is List) {
                evidence['searchShapes'] = items.whereType<Map>().take(20).map((
                  item,
                ) {
                  final type = item['type'];
                  final bvid = item['bvid'];
                  return {
                    'type':
                        type is String &&
                            RegExp(r'^[a-z_]{1,40}$').hasMatch(type)
                        ? type
                        : 'other',
                    'bvidLength': bvid is String ? bvid.length : -1,
                    'validBvid':
                        bvid is String &&
                        RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(bvid),
                    'numericAid': item['aid'] is num,
                  };
                }).toList();
              }
            }
            handler.next(response);
          },
        ),
      );
      final signer = WbiSigner(api);
      final catalog = BilibiliCatalog(api, signer);
      final results = await catalog.search('\u6709\u58f0\u5c0f\u8bf4');
      if (results.tracks.isEmpty) throw StateError('No public search results.');
      evidence['videoResults'] = results.tracks.length;
      phase('metadata');
      Track? longTrack;
      for (final video in results.tracks.take(5)) {
        final tracks = await catalog.video(video.source);
        for (final track in tracks) {
          if (track.duration >= const Duration(hours: 1)) {
            longTrack = track;
            break;
          }
        }
        if (longTrack != null) break;
      }
      if (longTrack == null) {
        throw StateError('No hour-long public audio in the bounded search.');
      }
      evidence['hourLongAudio'] = true;
      evidence['coverMetadata'] = longTrack.cover != null;
      phase('artwork');
      final cover = longTrack.cover;
      if (cover != null) evidence['coverDecoded'] = await _decodeCover(cover);
      phase('collections');
      final detail = await api.get(
        '/x/web-interface/view',
        query: {'bvid': longTrack.source},
      );
      final owner = detail['owner'];
      final mid = owner is Map ? owner['mid'] : null;
      if (mid is! int) throw StateError('No public creator identity.');
      final collections = await BilibiliCreatorCatalog(
        api,
        signer,
      ).creatorCollections('$mid');
      evidence['creatorCollections'] = collections.collections.length;
      final related = await catalog.relatedCollection(longTrack);
      evidence['relatedCollection'] = related != null;
      phase('resolve');
      final source = await catalog.resolve(longTrack);
      if (source.headers.keys.any((key) => key.toLowerCase() == 'cookie')) {
        throw StateError('Media must not receive account cookies.');
      }
      phase('range');
      evidence['rangeBytes'] = await _boundedRange(
        media,
        source,
        offset: 1048576,
      );
      evidence['uncachedRangeStatus'] = 206;
      phase('video-resolve');
      final video = await catalog.resolveForMode(longTrack, MediaMode.video);
      if (video.externalAudioUri == null) {
        throw StateError('Video resolution omitted its paired audio.');
      }
      phase('video-ranges');
      evidence['videoRangeBytes'] = await _boundedRange(media, video);
      evidence['pairedAudioRangeBytes'] = await _boundedRange(
        media,
        PlaybackSource(video.externalAudioUri!, headers: video.headers),
      );
      phase('offline-permission');
      try {
        final offline = await catalog.resolveAudioDownload(longTrack);
        if (offline.downloadGrant == null) {
          throw StateError('Authorized audio resolution omitted its grant.');
        }
        evidence['offlinePermission'] = 'permitted';
        evidence['offlineProbeBytes'] = await _boundedRange(
          media,
          offline,
          length: 1,
        );
        phase('offline-download');
        final scratch = await Directory.systemTemp.createTemp(
          'bplayer-live-download-',
        );
        try {
          final saved =
              await ResumableHttpDownloads(
                scratch,
                timeout: const Duration(seconds: 20),
              ).download(
                longTrack,
                offline,
                DownloadCancellation(),
                (_, _) {},
                refreshSource: () => catalog.resolveAudioDownload(longTrack!),
              );
          evidence['offlineDownloadBytes'] = saved.total;
        } finally {
          await scratch.delete(recursive: true);
        }
      } on AppFailure catch (failure) {
        if (failure.presentation.key !=
            MessageKey.bilibiliDownloadNotPermitted) {
          rethrow;
        }
        evidence['offlinePermission'] = 'denied';
        evidence['offlinePositivePermissionValidated'] = false;
      }
      phase('native-seek');
      evidence['nativeSeek'] = await _decodeAtMiddle(
        tester,
        source,
        resume: false,
        evidence: evidence,
      );
      phase('native-resume');
      evidence['nativeResume'] = await _decodeAtMiddle(
        tester,
        await catalog.resolve(longTrack),
        resume: true,
        evidence: evidence,
      );
      phase('native-avc-aac');
      evidence['nativeSplitVideo'] = await _decodeAtMiddle(
        tester,
        await catalog.resolveForMode(longTrack, MediaMode.video),
        resume: true,
        mode: MediaMode.video,
        evidence: evidence,
      );
      phase('controller-cycles');
      evidence['controllerCycles'] = await _controllerCycles(
        catalog,
        longTrack,
        evidence,
      );
      phase('followings');
      final following = await BilibiliFollowingCatalog(api).followings();
      evidence['followingPageCount'] = following.creators.length;
      evidence['followingHasMore'] = following.hasMore;
      if (following.creators.isNotEmpty) {
        final creators = BilibiliCreatorCatalog(api, signer);
        phase('followed-creator-videos');
        final videos = await creators.creatorVideos(
          following.creators.first.id,
        );
        evidence['followedCreatorVideos'] = videos.videos.length;
        phase('followed-creator-collections');
        final playlists = await creators.creatorCollections(
          following.creators.first.id,
        );
        evidence['followedCreatorPlaylists'] = playlists.collections.length;
      }
      debugPrint('BPLAYER_LIVE_EVIDENCE ${jsonEncode(evidence)}');
    } catch (error) {
      // Native/test reporters must not stringify a request, response, or URL.
      final code = error is AppFailure
          ? error.presentation.key.name
          : error is _ProbeFailure
          ? error.code
          : error is DioException
          ? 'http_${error.response?.statusCode ?? error.type.name}'
          : 'contract_failed';
      debugPrint('BPLAYER_LIVE_EVIDENCE ${jsonEncode(evidence)}');
      fail('Authenticated probe failed at $stage ($code); details redacted.');
    } finally {
      media.close(force: true);
      dio.close(force: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Future<int> _boundedRange(
  Dio media,
  PlaybackSource source, {
  int offset = 0,
  int length = 4096,
}) async {
  if (source.headers.keys.any(
    (key) => {'cookie', 'authorization'}.contains(key.toLowerCase()),
  )) {
    throw StateError('Media must not receive account credentials.');
  }
  final last = offset + length - 1;
  final response = await media.get<ResponseBody>(
    source.uri,
    options: Options(
      responseType: ResponseType.stream,
      followRedirects: false,
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        ...source.headers,
        'Range': 'bytes=$offset-$last',
        'Accept-Encoding': 'identity',
      },
    ),
  );
  final body = response.data;
  if (response.statusCode != 206 ||
      body == null ||
      !(response.headers.value('content-range') ?? '').startsWith(
        'bytes $offset-$last/',
      )) {
    if (body != null) await body.stream.listen((_) {}).cancel();
    throw StateError('The media endpoint did not honor a bounded range.');
  }
  var received = 0;
  await for (final chunk in body.stream) {
    received += chunk.length;
    if (received > length) {
      throw StateError('The range body exceeded its bound.');
    }
  }
  if (received != length) {
    throw StateError('The range response was incomplete.');
  }
  return received;
}

Future<int> _controllerCycles(
  BilibiliCatalog catalog,
  Track track,
  Map<String, Object> evidence,
) async {
  sqfliteFfiInit();
  final repository = await SqliteLibrary.open(
    databaseFactoryFfiNoIsolate,
    inMemoryDatabasePath,
  );
  final engine = MediaKitEngine();
  final player = PlayerController(engine, catalog, repository);
  final album = Album(
    id: 'temporary-probe',
    title: 'Temporary probe',
    tracks: [track],
  );
  try {
    final native = engine.player.platform as NativePlayer;
    // Keep the hardware clock without playing private source audio aloud.
    // Non-silent, bounded PCM decoding is verified separately above.
    await native.setProperty('ao', 'wasapi');
    await player.setVolume(0);
    await repository.saveAlbum(album);
    await player.startAlbum(album);
    if (player.error != null) {
      throw const _ProbeFailure('controller_start');
    }
    for (final minute in [48, 30]) {
      final target = Duration(minutes: minute);
      await player.seek(target);
      await _controllerAdvances(player, target + const Duration(seconds: 1));
      if (await native.getProperty('current-ao') != 'wasapi') {
        throw const _ProbeFailure('controller_audio_clock');
      }
      evidence['controllerAudioClock'] = 'wasapi';
      await player.toggle();
      await player.seek(target + const Duration(seconds: 3));
      evidence['controllerPausedState'] = {
        'loading': player.loading,
        'controllerPlaying': player.isPlaying,
        'nativePlaying': engine.player.state.playing,
        'hasError': player.error != null,
      };
      if (player.loading ||
          player.isPlaying ||
          engine.player.state.playing ||
          player.error != null) {
        throw const _ProbeFailure('controller_paused_seek');
      }
      await player.resumeAlbum(album);
      await _controllerAdvances(player, target + const Duration(seconds: 4));
      if (!player.isPlaying ||
          !engine.player.state.playing ||
          player.error != null) {
        throw const _ProbeFailure('controller_resume_state');
      }
      await player.toggle();
      await player.toggle();
    }
    return 2;
  } finally {
    await player.shutdown();
    player.dispose();
    await repository.close();
  }
}

Future<void> _controllerAdvances(
  PlayerController player,
  Duration target,
) async {
  final advanced = Completer<void>();
  void check() {
    if (!advanced.isCompleted && player.position.value >= target) {
      advanced.complete();
    }
  }

  player.position.addListener(check);
  check();
  try {
    await advanced.future.timeout(const Duration(seconds: 25));
  } finally {
    player.position.removeListener(check);
  }
}

Future<bool> _decodeCover(CoverUri cover) async {
  final provider = BilibiliArtwork();
  final decoded = Completer<bool>();
  final stream = provider
      .image(cover, pixels: 128)
      .resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener(
    (image, _) {
      if (!decoded.isCompleted) {
        decoded.complete(image.image.width <= 128 && image.image.height <= 128);
      }
      image.dispose();
    },
    onError: (_, _) {
      if (!decoded.isCompleted) {
        decoded.completeError(StateError('Artwork unavailable.'));
      }
    },
  );
  stream.addListener(listener);
  try {
    final bounded = await decoded.future.timeout(const Duration(seconds: 20));
    if (!bounded) throw StateError('Artwork decode exceeded its bound.');
    return true;
  } finally {
    stream.removeListener(listener);
    provider.dispose();
  }
}

Future<bool> _decodeAtMiddle(
  WidgetTester tester,
  PlaybackSource source, {
  required bool resume,
  required Map<String, Object> evidence,
  MediaMode mode = MediaMode.audio,
}) async {
  MediaKit.ensureInitialized();
  final directory = await Directory.systemTemp.createTemp('bplayer-live-pcm-');
  final output = File('${directory.path}/decoded.wav');
  final engine = MediaKitEngine();
  var errors = 0;
  var disposed = false;
  final fatalKinds = <String>[];
  final subscription = engine.errors.listen((message) {
    errors++;
    if (fatalKinds.length < 8) fatalKinds.add(_nativeDiagnostic(message));
  });
  final diagnostics = <String>[];
  final logSubscription = engine.player.stream.log.listen((log) {
    if (diagnostics.length < 12 && log.level == 'error') {
      const components = {
        'cplayer',
        'demux',
        'cache',
        'ffmpeg',
        'ffmpeg/video',
        'ffmpeg/demuxer',
        'vo/gpu',
        'vo/gpu-next',
        'vo/gpu-next/libplacebo',
        'vo/libmpv',
        'ao/pcm',
        'stream',
        'file',
        'global',
        'vd',
        'vd-lavc',
        'vf',
        'af',
        'vulkan',
      };
      final component = components.contains(log.prefix) ? log.prefix : 'other';
      diagnostics.add('$component:${_nativeDiagnostic(log.text)}');
    }
  });
  evidence['nativeDiagnostics'] = diagnostics;
  evidence['nativeFatalKinds'] = fatalKinds;
  const middle = Duration(minutes: 30);
  try {
    final native = engine.player.platform;
    if (native is! NativePlayer) throw StateError('Native decoder required.');
    await native.setProperty('ao', 'pcm');
    await native.setProperty('ao-pcm-file', output.absolute.path);
    await native.setProperty('ao-pcm-waveheader', 'yes');
    await native.setProperty('audio-format', 's16');
    if (mode == MediaMode.video) {
      debugPrint('BPLAYER_NATIVE_STAGE video-mode');
      await pumpNativeOperation(tester, engine.setMediaMode(mode));
      final videoOutput = MediaKitVideoOutput(engine);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Builder(
                builder: (context) =>
                    videoOutput.buildSurface(context, fit: BoxFit.contain),
              ),
              // Exercise the native surface without exposing live content.
              const ColoredBox(color: Color(0xff000000)),
            ],
          ),
        ),
      );
    }
    evidence['nativePhase'] = 'open';
    debugPrint('BPLAYER_NATIVE_STAGE open');
    await pumpNativeOperation(
      tester,
      engine.open(source, initialPosition: resume ? middle : Duration.zero),
    );
    await native.setProperty('end', '${middle.inSeconds + 4}');
    evidence['nativePhase'] = 'seek';
    debugPrint('BPLAYER_NATIVE_STAGE seek');
    if (!resume) await pumpNativeOperation(tester, engine.seek(middle));
    final advanced = engine.positions.firstWhere(
      (position) => position > middle + const Duration(seconds: 1),
    );
    evidence['nativePhase'] = 'play';
    debugPrint('BPLAYER_NATIVE_STAGE play');
    await pumpNativeOperation(tester, engine.play());
    await pumpNativeOperation(
      tester,
      advanced.timeout(const Duration(seconds: 25)).then<void>((_) {}),
    );
    await pumpNativeOperation(tester, engine.pause());
    if (mode == MediaMode.video) {
      debugPrint('BPLAYER_NATIVE_STAGE video-frame');
      await pumpNativeOperation(
        tester,
        engine.videoController.value!.waitUntilFirstFrameRendered,
      );
      if (await native.getProperty('video-format') != 'h264' ||
          await native.getProperty('audio-codec-name') != 'aac') {
        throw StateError('The paired AVC/AAC decoders were not selected.');
      }
      final frame = await engine.player.screenshot(format: null);
      if (frame == null || frame.isEmpty || frame.length > 16 * 1024 * 1024) {
        throw StateError('No bounded decoded video frame.');
      }
      evidence['avcAacFrameDecoded'] = true;
    }
    await tester.pumpWidget(const ColoredBox(color: Color(0xff000000)));
    await pumpNativeOperation(tester, engine.dispose());
    disposed = true;
    if (errors != 0 || await output.length() > 16 * 1024 * 1024) {
      throw StateError('Native decode error or output limit.');
    }
    final bytes = await output.readAsBytes();
    final data = ByteData.sublistView(bytes);
    for (var offset = 12; offset + 8 <= bytes.length;) {
      final length = data.getUint32(offset + 4, Endian.little);
      final end = offset + 8 + length;
      if (end > bytes.length) throw StateError('Incomplete PCM evidence.');
      if (ascii.decode(bytes.sublist(offset, offset + 4)) == 'data') {
        if (length < 32000 ||
            !bytes.sublist(offset + 8, end).any((byte) => byte != 0)) {
          throw StateError('No non-silent PCM evidence.');
        }
        return true;
      }
      offset = end + (length.isOdd ? 1 : 0);
    }
    throw StateError('Missing PCM data.');
  } finally {
    await subscription.cancel();
    await logSubscription.cancel();
    await tester.pumpWidget(const ColoredBox(color: Color(0xff000000)));
    if (!disposed) await pumpNativeOperation(tester, engine.dispose());
    await directory.delete(recursive: true);
  }
}
