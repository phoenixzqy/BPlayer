import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/models.dart';
import '../../core/following.dart';
import '../../core/session.dart';
export '../../core/session.dart' show LoginState;

class SessionController extends ChangeNotifier implements AccountScope {
  SessionController(this.gateway);
  final SessionGateway gateway;
  LoginState state = LoginState.signedOut;
  String? qrUrl;
  AppMessage? statusMessage;
  String? get message => statusMessage?.message;
  String? _key;
  Timer? _poll;
  DateTime? _deadline;
  int _generation = 0;
  @override
  int get accountRevision => _generation;
  @override
  bool get signedIn => state == LoginState.signedIn;
  int? _pollingGeneration;
  Future<void> restore() async {
    cancel();
    state = LoginState.signedOut;
    statusMessage = null;
    notifyListeners();
    final generation = _generation;
    try {
      final restored = await gateway.restore();
      if (generation != _generation) return;
      state = restored;
      statusMessage = state == LoginState.expired
          ? const AppMessage(MessageKey.sessionExpired)
          : null;
    } catch (error) {
      if (generation != _generation) return;
      state = LoginState.error;
      statusMessage = error is AppFailure
          ? error.presentation
          : const AppMessage(MessageKey.sessionRestoreFailed);
    }
    notifyListeners();
  }

  Future<void> begin() async {
    cancel();
    state = LoginState.waiting;
    statusMessage = null;
    notifyListeners();
    final generation = _generation;
    try {
      final challenge = await gateway.generate();
      if (generation != _generation) return;
      qrUrl = challenge.url;
      _key = challenge.key;
      _deadline = DateTime.now().add(const Duration(minutes: 3));
      state = LoginState.waiting;
      statusMessage = const AppMessage(MessageKey.scanQr);
      notifyListeners();
      _schedule(generation);
    } catch (error) {
      if (generation != _generation) return;
      state = LoginState.error;
      statusMessage = error is AppFailure
          ? error.presentation
          : const AppMessage(MessageKey.qrCreateFailed);
      notifyListeners();
    }
  }

  void _schedule(int generation) {
    _poll?.cancel();
    _poll = Timer(const Duration(seconds: 3), () => pollOnce(generation));
  }

  Future<void> pollOnce([int? expectedGeneration]) async {
    final generation = expectedGeneration ?? _generation;
    if (_key == null ||
        generation != _generation ||
        _pollingGeneration == generation) {
      return;
    }
    if (_deadline != null && DateTime.now().isAfter(_deadline!)) {
      state = LoginState.expired;
      statusMessage = const AppMessage(MessageKey.qrExpired);
      qrUrl = null;
      _key = null;
      notifyListeners();
      return;
    }
    _pollingGeneration = generation;
    try {
      final next = await gateway.poll(_key!);
      if (generation != _generation) return;
      state = next;
      switch (state) {
        case LoginState.signedIn:
          qrUrl = null;
          _key = null;
          statusMessage = const AppMessage(MessageKey.signedInSecure);
        case LoginState.scanned:
          statusMessage = const AppMessage(MessageKey.qrScanned);
        case LoginState.expired:
          qrUrl = null;
          _key = null;
          statusMessage = const AppMessage(MessageKey.qrExpired);
        default:
          break;
      }
      notifyListeners();
      if (state == LoginState.waiting || state == LoginState.scanned) {
        _schedule(generation);
      }
    } catch (error) {
      if (generation != _generation) return;
      state = LoginState.error;
      qrUrl = null;
      _key = null;
      statusMessage = error is AppFailure
          ? error.presentation
          : const AppMessage(MessageKey.loginFailed);
      notifyListeners();
    } finally {
      if (_pollingGeneration == generation) _pollingGeneration = null;
    }
  }

  void cancel() {
    _generation++;
    _poll?.cancel();
    _key = null;
    qrUrl = null;
  }

  Future<void> logout() async {
    cancel();
    final generation = _generation;
    state = LoginState.signedOut;
    statusMessage = null;
    notifyListeners();
    await gateway.logout();
    if (generation != _generation) return;
    state = LoginState.signedOut;
    statusMessage = const AppMessage(MessageKey.loggedOut);
    notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
