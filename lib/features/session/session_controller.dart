import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models.dart';
import '../../core/following.dart';
import '../../core/session.dart';
export '../../core/session.dart' show LoginState;

class SessionController extends ChangeNotifier implements AccountScope {
  SessionController(this.gateway, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final SessionGateway gateway;
  final DateTime Function() _now;
  DateTime? _lastMaintenance;
  Future<void>? _maintenance;
  int _pendingLogouts = 0;
  bool _closed = false;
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
  String? get accountId {
    final source = gateway;
    return signedIn && source is IdentifiedSessionGateway
        ? source.accountId
        : null;
  }

  int? _pollingGeneration;
  Future<void> maintain() {
    if (_closed ||
        _pendingLogouts > 0 ||
        state == LoginState.waiting ||
        state == LoginState.scanned) {
      return Future.value();
    }
    final pending = _maintenance;
    if (pending != null) return pending;
    final last = _lastMaintenance;
    final now = _now();
    if (last != null &&
        !now.isBefore(last) &&
        now.difference(last) < const Duration(minutes: 15)) {
      return Future.value();
    }
    _lastMaintenance = now;
    final operation = _maintain();
    _maintenance = operation;
    return operation.whenComplete(() {
      if (identical(_maintenance, operation)) _maintenance = null;
    });
  }

  Future<void> _maintain() async {
    final generation = _generation;
    final previousOwner = accountId;
    try {
      final next = await gateway.maintain();
      if (_closed || generation != _generation) return;
      if (next != state ||
          (gateway is IdentifiedSessionGateway &&
              (gateway as IdentifiedSessionGateway).accountId !=
                  previousOwner)) {
        _generation++;
      }
      state = next;
      statusMessage = next == LoginState.expired
          ? const AppMessage(MessageKey.sessionExpired)
          : null;
    } catch (error) {
      if (_closed || generation != _generation) return;
      // A transport failure is not proof that a previously valid login expired.
      if (error is SessionMaintenanceFailure) {
        state = LoginState.signedIn;
        statusMessage = error.message;
      } else {
        if (state != LoginState.signedIn) state = LoginState.error;
        statusMessage = error is AppFailure
            ? error.presentation
            : const AppMessage(MessageKey.sessionRestoreFailed);
      }
    }
    notifyListeners();
  }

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
    } on SessionMaintenanceFailure catch (error) {
      if (generation != _generation) return;
      state = LoginState.signedIn;
      statusMessage = error.message;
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
    _pendingLogouts++;
    state = LoginState.signedOut;
    statusMessage = null;
    notifyListeners();
    try {
      await gateway.logout();
    } finally {
      _pendingLogouts--;
    }
    if (generation != _generation) return;
    state = LoginState.signedOut;
    statusMessage = const AppMessage(MessageKey.loggedOut);
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    gateway.cancelMaintenance();
    cancel();
    super.dispose();
  }
}
