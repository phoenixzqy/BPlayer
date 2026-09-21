import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';

import '../../core/mobile_audio.dart';

/// Owns audio_session subscriptions, not the shared plugin singleton.
class PlatformMobileAudioSession implements MobileAudioSession {
  PlatformMobileAudioSession._(this._session);

  /// Call after constructing the audio engine; plugins may override the shared
  /// iOS session category while loading. Desktop never initializes this plugin.
  static Future<PlatformMobileAudioSession?> create() async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    final bridge = PlatformMobileAudioSession._(session);
    try {
      await bridge._listen();
    } catch (_) {
      await bridge.dispose();
      rethrow;
    }
    return bridge;
  }

  final AudioSession _session;
  final _events = StreamController<MobileAudioEvent>.broadcast(sync: true);
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Set<String> _route = const {};
  static const _routeChannel = MethodChannel('dev.bplayer/media_route');
  Timer? _routeRefresh;
  int _routeGeneration = 0;
  bool _closed = false;

  @override
  Stream<MobileAudioEvent> get events => _events.stream;

  Future<void> _listen() async {
    _subscriptions.add(
      _session.interruptionEventStream.listen((event) {
        _events.add(
          MobileInterruptionEvent(event.begin, switch (event.type) {
            AudioInterruptionType.pause => MobileInterruption.pause,
            AudioInterruptionType.duck => MobileInterruption.duck,
            AudioInterruptionType.unknown => MobileInterruption.unknown,
          }),
        );
      }, onError: _events.addError),
    );
    if (Platform.isAndroid) {
      _route = await _androidMediaRoute();
      _subscriptions.add(
        _session.becomingNoisyEventStream.listen((_) {
          _events.add(MobileRouteEvent(removed: _route, becomingNoisy: true));
          _route = const {};
        }, onError: _events.addError),
      );
      _subscriptions.add(
        _session.devicesChangedEventStream.listen((event) {
          // Inventory changes only trigger a query; they never authorize play.
          _routeRefresh?.cancel();
          final generation = ++_routeGeneration;
          if (event.devicesRemoved.isNotEmpty) {
            unawaited(_refreshAndroidRoute(generation).catchError(_routeError));
          }
          _routeRefresh = Timer(const Duration(milliseconds: 500), () {
            _routeRefresh = null;
            unawaited(_refreshAndroidRoute(generation).catchError(_routeError));
          });
        }, onError: _events.addError),
      );
    } else {
      final av = AVAudioSession();
      _route = _externalOutputs(await av.currentRoute);
      _subscriptions.add(
        av.routeChangeStream.listen((change) {
          final generation = ++_routeGeneration;
          final previous = _route;
          if (change.reason ==
              AVAudioSessionRouteChangeReason.oldDeviceUnavailable) {
            _events.add(
              MobileRouteEvent(removed: previous, becomingNoisy: true),
            );
            _route = const {};
          }
          unawaited(
            _refreshRoute(av, change.reason, previous, generation).catchError((
              Object error,
              StackTrace stack,
            ) {
              if (!_closed) _events.addError(error, stack);
            }),
          );
        }, onError: _events.addError),
      );
    }
  }

  void _routeError(Object error, StackTrace stack) {
    if (!_closed) _events.addError(error, stack);
  }

  Future<Set<String>> _androidMediaRoute() async =>
      (await _routeChannel.invokeListMethod<String>('mediaRoute'))?.toSet() ??
      const {};

  Future<void> _refreshAndroidRoute(int generation) async {
    final next = await _androidMediaRoute();
    if (_closed || generation != _routeGeneration) return;
    final previous = _route;
    _route = next;
    final removed = previous.difference(next);
    final added = next.difference(previous);
    if (removed.isNotEmpty || added.isNotEmpty) {
      _events.add(MobileRouteEvent(removed: removed, added: added));
    }
  }

  Future<void> _refreshRoute(
    AVAudioSession av,
    AVAudioSessionRouteChangeReason reason,
    Set<String> previous,
    int generation,
  ) async {
    final next = _externalOutputs(await av.currentRoute);
    if (_closed || generation != _routeGeneration) return;
    _route = next;
    if (reason == AVAudioSessionRouteChangeReason.newDeviceAvailable) {
      _events.add(MobileRouteEvent(added: next.difference(previous)));
    }
  }

  static Set<String> _externalOutputs(AVAudioSessionRouteDescription route) =>
      route.outputs.length != 1
      ? const {}
      : route.outputs
            .where(
              (port) => const {
                AVAudioSessionPort.headphones,
                AVAudioSessionPort.bluetoothA2dp,
                AVAudioSessionPort.bluetoothLe,
                AVAudioSessionPort.bluetoothHfp,
                AVAudioSessionPort.carAudio,
                AVAudioSessionPort.usbAudio,
              }.contains(port.portType),
            )
            .map((port) => '${port.portType.name}:${port.uid}')
            .toSet();

  @override
  Future<bool> activate({Set<String>? expectedRoute}) async {
    if (_closed) return false;
    final granted = await _session.setActive(true);
    if (granted && !_closed) {
      final generation = _routeGeneration;
      final route = Platform.isAndroid
          ? await _androidMediaRoute()
          : _externalOutputs(await AVAudioSession().currentRoute);
      if (expectedRoute != null &&
          (route.length != 1 ||
              expectedRoute.length != 1 ||
              route.single != expectedRoute.single)) {
        await _session.setActive(false);
        return false;
      }
      if (!_closed && generation == _routeGeneration) _route = route;
    }
    return granted;
  }

  @override
  Future<void> deactivate() => _session.setActive(false);

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _routeRefresh?.cancel();
    ++_routeGeneration;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _session.setActive(false);
    await _events.close();
  }
}
