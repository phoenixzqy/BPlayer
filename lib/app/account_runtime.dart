import 'dart:async';

import 'package:flutter/foundation.dart';

import '../features/session/session_controller.dart';
import 'services.dart';

/// Owns at most one account workspace. A replacement cannot open until the
/// previous workspace has drained its downloads and stopped its player.
class AccountRuntime extends ChangeNotifier {
  AccountRuntime({
    required this.session,
    required this.open,
    this.closeAuthentication,
  }) {
    session.addListener(_changed);
  }

  final SessionController session;
  final Future<AppServices> Function(String accountId) open;
  final void Function()? closeAuthentication;
  AppServices? _services;
  AppServices? _retiring;
  String? _owner;
  bool _starting = true;
  bool _running = false;
  bool _closed = false;
  bool failed = false;
  String? _failedOwner;
  Future<void>? _draining;

  AppServices? get services =>
      !_closed && session.accountId == _owner ? _services : null;
  bool get loading =>
      !_closed &&
      (_starting || (session.accountId != null && services == null && !failed));

  Future<void> start() async {
    try {
      await session.maintain();
    } finally {
      _starting = false;
      _changed();
    }
    await _draining;
  }

  void _changed() {
    if (_closed) return;
    // A failure belongs to the identity that failed to open. Once the session
    // moves to another owner or signs out, that state is stale and must not
    // keep the failure screen in place of the login gate.
    if (failed && _failedOwner != session.accountId) {
      failed = false;
      _failedOwner = null;
    }
    notifyListeners();
    if (failed) return;
    if (!_running) _draining = _reconcile();
  }

  Future<void> _reconcile() async {
    _running = true;
    try {
      while (!_closed) {
        final next = session.accountId;
        if (_retiring == null &&
            next == _owner &&
            (next == null || _services != null)) {
          break;
        }
        _retiring ??= _services;
        _services = null;
        _owner = null;
        failed = false;
        notifyListeners();
        await _retiring?.close();
        _retiring = null;
        if (_closed) break;
        if (next == null || next != session.accountId) continue;
        final AppServices created;
        try {
          created = await open(next);
        } catch (_) {
          if (next != session.accountId) continue;
          rethrow;
        }
        if (_closed || session.accountId != next) {
          _retiring = created;
          await created.close();
          _retiring = null;
          continue;
        }
        _owner = next;
        _services = created;
        notifyListeners();
      }
    } catch (_) {
      // Keep the gate closed on storage/native initialization or teardown
      // failure; never substitute a blank or another account's workspace.
      failed = true;
      _failedOwner = session.accountId;
      if (!_closed) notifyListeners();
    } finally {
      _running = false;
    }
  }

  void retry() {
    if (_running || _closed) return;
    failed = false;
    _changed();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    session.removeListener(_changed);
    session.dispose();
    await _draining;
    await _retiring?.close();
    await _services?.close();
    _services = null;
    closeAuthentication?.call();
  }

  @override
  void dispose() {
    assert(_closed, 'Close the account runtime before disposing it');
    super.dispose();
  }
}
