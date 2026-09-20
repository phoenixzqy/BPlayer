import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/session.dart';
export '../../core/session.dart' show LoginState;

class SessionController extends ChangeNotifier {
  SessionController(this.gateway);
  final SessionGateway gateway;
  LoginState state = LoginState.signedOut;
  String? qrUrl;
  String? message;
  String? _key;
  Timer? _poll;
  DateTime? _deadline;
  int _generation = 0;
  int? _pollingGeneration;
  Future<void> restore() async {
    final generation = _generation;
    try {
      final restored = await gateway.restore();
      if (generation != _generation) return;
      state = restored;
      message = state == LoginState.expired
          ? 'Session expired. Scan a new QR code.'
          : null;
    } catch (_) {
      if (generation != _generation) return;
      state = LoginState.error;
      message = 'Could not restore secure session. Retry login.';
    }
    notifyListeners();
  }

  Future<void> begin() async {
    cancel();
    final generation = _generation;
    try {
      final challenge = await gateway.generate();
      if (generation != _generation) return;
      qrUrl = challenge.url;
      _key = challenge.key;
      _deadline = DateTime.now().add(const Duration(minutes: 3));
      state = LoginState.waiting;
      message = 'Scan with the official Bilibili app, then confirm.';
      notifyListeners();
      _schedule(generation);
    } catch (_) {
      if (generation != _generation) return;
      state = LoginState.error;
      message = 'Unable to create a login QR. Check your connection.';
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
          message =
              'Signed in. Credentials are stored in platform secure storage.';
        case LoginState.scanned:
          message = 'Scanned. Confirm in the official app.';
        case LoginState.expired:
          qrUrl = null;
          _key = null;
          message = 'QR expired. Generate a new one.';
        default:
          break;
      }
      notifyListeners();
      if (state == LoginState.waiting || state == LoginState.scanned) {
        _schedule(generation);
      }
    } catch (_) {
      if (generation != _generation) return;
      state = LoginState.error;
      qrUrl = null;
      _key = null;
      message = 'Login failed. No session was accepted. Try a new QR.';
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
    await gateway.logout();
    state = LoginState.signedOut;
    message = 'Local session removed. Other Bilibili sessions are not revoked.';
    notifyListeners();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
