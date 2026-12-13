import 'dart:async';

import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/core/media.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/video_fakes.dart';

const _track = Track(
  id: 'remote',
  title: 'Remote',
  kind: SourceKind.bilibili,
  source: 'fixture',
  duration: Duration(hours: 1),
);

String _url(String path) => 'https://fixture.bilivideo.com/$path';

class _Resolver implements ModePlaybackResolver {
  int calls = 0;
  bool freshOnSecondCall = false;

  @override
  Future<PlaybackSource> resolve(Track track) =>
      resolveForMode(track, MediaMode.audio);

  @override
  Future<PlaybackSource> resolveForMode(Track track, MediaMode mode) async {
    if (++calls > 1 && freshOnSecondCall) {
      return PlaybackSource(
        _url('fresh'),
        streamMirrors: const StreamMirrors(),
      );
    }
    return PlaybackSource(
      _url('base'),
      externalAudioUri: mode == MediaMode.video ? _url('audio') : null,
      headers: const {'Referer': 'https://www.bilibili.com/'},
      streamMirrors: StreamMirrors(
        primary: ['backup-1', 'backup-2', 'backup-3'].map(_url).toList(),
        externalAudio: [_url('audio-backup')],
      ),
    );
  }
}

class _Engine extends FakeVideoEngine {
  final attempts = <String>[];
  String? reject;

  @override
  Future<void> open(
    PlaybackSource source, {
    Duration initialPosition = Duration.zero,
  }) async {
    attempts.add(Uri.parse(source.uri).path.substring(1));
    await super.open(source, initialPosition: initialPosition);
    if (attempts.last == reject) errorController.add('HTTP error 403');
  }
}

class _Logs implements DiagnosticSink {
  final events = <DiagnosticEvent>[];
  final retryScheduled = Completer<void>();

  @override
  void record(DiagnosticEvent event) {
    events.add(event);
    if (event.phase == DiagnosticPhase.retry && !retryScheduled.isCompleted) {
      retryScheduled.complete();
    }
  }
}

class _Fixture {
  _Fixture() {
    player = PlayerController(
      engine,
      resolver,
      MemoryLibrary(),
      diagnostics: logs,
      streamProbe: (uri, headers, cancelled) async {
        final path = Uri.parse(uri).path.substring(1);
        probes.add(path);
        if (path == 'base') {
          expect(headers['Referer'], 'https://www.bilibili.com/');
        }
        if (awaitCancellation) {
          started.complete();
          await cancelled;
        }
        final status = statuses[path] ?? 206;
        return (available: status == 206, httpStatus: status);
      },
    );
    addTearDown(() async {
      await player.shutdown();
      player.dispose();
    });
  }

  final _Resolver resolver = _Resolver();
  final _Engine engine = _Engine();
  final _Logs logs = _Logs();
  final List<String> probes = [];
  final Map<String, int> statuses = {};
  final started = Completer<void>();
  bool awaitCancellation = false;
  late final PlayerController player;
}

void main() {
  test('probe base first; a healthy open does not probe backups', () async {
    final fixture = _Fixture();
    await fixture.player.start([_track], 0);
    expect(fixture.probes, ['base']);
    expect(fixture.engine.attempts, ['base']);
    expect(fixture.resolver.calls, 1);
  });

  testWidgets('a passing probe can still fail to open; continue in order', (
    tester,
  ) async {
    final fixture = _Fixture();
    fixture.statuses.addAll({'base': 403, 'backup-2': 503});
    fixture.engine.reject = 'backup-1';
    await fixture.player.start([_track], 0);
    expect(fixture.probes, ['base', 'backup-1', 'backup-2', 'backup-3']);
    expect(fixture.engine.attempts, ['backup-1', 'backup-3']);
    expect(fixture.resolver.calls, 1);
    expect(fixture.player.isPlaying, isTrue);
    expect(
      fixture.logs.events.map((event) => event.phase),
      contains(DiagnosticPhase.cdnFailover),
    );
  });

  testWidgets('midstream failure reopens a backup at the current position', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.player.start([_track], 0);
    const middle = Duration(minutes: 30);
    fixture.engine.positionController.add(middle);
    fixture.engine.errorController.add('HTTP error 403');
    await tester.pump();
    expect(fixture.probes, ['base', 'backup-1']);
    expect(fixture.engine.sought, middle);
    expect(fixture.player.isPlaying, isTrue);
    expect(fixture.resolver.calls, 1);
  });

  testWidgets('exhaust all mirrors before applying the fresh-source backoff', (
    tester,
  ) async {
    final fixture = _Fixture();
    fixture.resolver.freshOnSecondCall = true;
    fixture.statuses.addAll({
      for (final url in ['base', 'backup-1', 'backup-2', 'backup-3']) url: 403,
    });
    final opening = fixture.player.start([_track], 0);
    await fixture.logs.retryScheduled.future;
    await tester.pump();
    expect(fixture.probes, ['base', 'backup-1', 'backup-2', 'backup-3']);
    expect(fixture.engine.attempts, isEmpty);
    expect(fixture.resolver.calls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(fixture.resolver.calls, 1);
    await tester.pump(const Duration(seconds: 1));
    await opening;
    expect(fixture.probes.last, 'fresh');
    expect(fixture.engine.attempts, ['fresh']);
    expect(fixture.resolver.calls, 2);
    expect(fixture.player.isPlaying, isTrue);
  });

  test('video checks separate audio and video lists', () async {
    final fixture = _Fixture();
    await fixture.player.start([_track], 0);
    fixture.probes.clear();
    fixture.statuses.addAll({'base': 403, 'audio': 503});
    await fixture.player.setMediaMode(MediaMode.video);
    expect(fixture.probes, ['base', 'backup-1', 'audio', 'audio-backup']);
    expect(fixture.engine.opened!.uri, _url('backup-1'));
    expect(fixture.engine.opened!.externalAudioUri, _url('audio-backup'));
  });

  test('risk-control stops without touching the rest of the list', () async {
    final fixture = _Fixture();
    fixture.statuses['base'] = 429;
    await fixture.player.start([_track], 0);
    expect(fixture.probes, ['base']);
    expect(fixture.engine.attempts, isEmpty);
    expect(fixture.player.errorMessage?.key, MessageKey.riskControl);
    expect(fixture.resolver.calls, 1);
  });

  test(
    'pause cancels an in-flight probe without opening or retrying',
    () async {
      final fixture = _Fixture()..awaitCancellation = true;
      final opening = fixture.player.start([_track], 0);
      await fixture.started.future;
      await fixture.player.pause();
      await opening;
      expect(fixture.probes, ['base']);
      expect(fixture.engine.attempts, isEmpty);
      expect(fixture.player.isPlaying, isFalse);
      expect(fixture.resolver.calls, 1);
    },
  );
}
