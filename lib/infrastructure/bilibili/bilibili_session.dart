import 'dart:convert';

import '../../core/models.dart';
import '../../core/session.dart';
import '../auth/session_write_queue.dart';
import 'bilibili_api.dart';
import 'bilibili_cookie_refresh.dart';

class BilibiliSession implements IdentifiedSessionGateway {
  BilibiliSession(
    this.api,
    this.vault, {
    BilibiliCookieRefresh? refresh,
    DateTime Function()? now,
  }) : _refresh = refresh ?? BilibiliCookieRefresh(api),
       _now = now ?? DateTime.now;
  final BilibiliApi api;
  final SessionVault vault;
  final BilibiliCookieRefresh _refresh;
  final DateTime Function() _now;
  @override
  String? get accountId => _accountId;
  String? _accountId;

  // Community nav contract checked 2026-09-23: mid is the authenticated owner.
  String _owner(Map<String, dynamic> nav) {
    final mid = nav['mid'];
    if (nav['isLogin'] != true || mid is! int || mid <= 0) {
      throw const AppFailure.localized(MessageKey.unexpectedResponse);
    }
    return '$mid';
  }

  Future<LoginState>? _maintenance;
  // The live generate endpoint moved its QR page to account on 2026-09-20.
  // These are QR destinations, not hosts authorized to receive our cookies.
  static const _qrHosts = {'passport.bilibili.com', 'account.bilibili.com'};
  int _generation = 0;
  final _writes = SessionWriteQueue();
  @override
  Future<LoginState> restore() => _maintenance ?? _restore();

  Future<LoginState> _restore({bool persistOwner = false}) async {
    final generation = _generation;
    await _writes.idle;
    if (generation != _generation) return LoginState.signedOut;
    final value = await vault.read();
    if (generation != _generation) return LoginState.signedOut;
    if (value == null) {
      _accountId = null;
      api.clearCookies();
      return LoginState.signedOut;
    }
    final Map<String, dynamic> saved;
    try {
      saved = jsonDecode(value) as Map<String, dynamic>;
      api.restoreCookies((saved['cookies'] as List).cast<String>());
    } catch (_) {
      api.clearCookies();
      _accountId = null;
      rethrow;
    }
    Map<String, dynamic>? nav;
    try {
      nav = await api.get('/x/web-interface/nav');
    } on AppFailure catch (error) {
      if (generation != _generation) return LoginState.signedOut;
      final key = error.presentation.key;
      if (key != MessageKey.loginRequired) {
        final mid = saved['verified_mid'];
        if ((key == MessageKey.networkFailed ||
                key == MessageKey.providerUnavailable) &&
            mid is int &&
            mid > 0) {
          _accountId = '$mid';
          throw SessionMaintenanceFailure(error.presentation);
        }
        rethrow;
      }
    }
    if (generation != _generation) return LoginState.signedOut;
    if (nav != null && nav['isLogin'] == true) {
      // A malformed owner in an otherwise successful response is a protocol
      // failure, not a sign-out: keep the verified account until the session
      // is confirmed signed out or expired.
      final owner = _owner(nav);
      if (persistOwner && saved['verified_mid'] != nav['mid']) {
        saved['verified_mid'] = nav['mid'];
        await _save(saved, generation);
      }
      _accountId = owner;
      return LoginState.signedIn;
    }
    api.clearCookies();
    _accountId = null;
    if (persistOwner && saved.remove('verified_mid') != null) {
      await _save(saved, generation);
    }
    return LoginState.expired;
  }

  @override
  Future<LoginState> maintain() {
    final pending = _maintenance;
    if (pending != null) return pending;
    final operation = _maintain();
    _maintenance = operation;
    return operation.whenComplete(() {
      if (identical(_maintenance, operation)) _maintenance = null;
    });
  }

  void _active(int generation) {
    if (generation != _generation) {
      throw const AppFailure.localized(MessageKey.sessionExpired);
    }
  }

  Future<void> _save(Map<String, dynamic> value, int generation) async {
    await _writes.run(() async {
      _active(generation);
      await vault.write(jsonEncode(value));
    });
    _active(generation);
  }

  Future<LoginState> _maintain() async {
    final generation = _generation;
    final state = await _restore(persistOwner: true);
    if (state != LoginState.signedIn || generation != _generation) return state;
    final value = await vault.read();
    if (value == null || generation != _generation) return LoginState.signedOut;
    final saved = Map<String, dynamic>.from(jsonDecode(value) as Map);
    final oldToken = saved['refresh_token'];
    if (oldToken is! String || oldToken.isEmpty) return state;
    _refresh.begin();
    try {
      final pending = saved['pending_confirmation'];
      if (pending is String) {
        await _refresh.confirm(pending);
        _active(generation);
        saved.remove('pending_confirmation');
        await _save(saved, generation);
      }
      final checked = saved['refresh_checked_at'];
      final now = _now().millisecondsSinceEpoch;
      if (checked is int &&
          checked <= now &&
          now - checked < const Duration(days: 1).inMilliseconds) {
        return state;
      }
      final refreshed = await _refresh.refresh(oldToken);
      _active(generation);
      saved['refresh_checked_at'] = now;
      if (refreshed != null) {
        saved['cookies'] = refreshed.cookies;
        saved['refresh_token'] = refreshed.refreshToken;
        saved['pending_confirmation'] = oldToken;
      }
      // Persist the replacement before invalidating the old session. A failed
      // confirmation can be resumed with the new cookies after process death.
      await _save(saved, generation);
      if (refreshed != null) {
        api.restoreCookies(refreshed.cookies);
        await _refresh.confirm(oldToken);
        _active(generation);
        saved.remove('pending_confirmation');
        await _save(saved, generation);
      }
      return state;
    } on AppFailure catch (error) {
      if (generation != _generation) return LoginState.signedOut;
      if (error.presentation.key == MessageKey.loginRequired ||
          error.presentation.key == MessageKey.sessionExpired) {
        api.clearCookies();
        _accountId = null;
        return LoginState.expired;
      }
      throw SessionMaintenanceFailure(error.presentation);
    } catch (_) {
      if (generation != _generation) return LoginState.signedOut;
      throw const SessionMaintenanceFailure(
        AppMessage(MessageKey.sessionRestoreFailed),
      );
    }
  }

  @override
  Future<QrChallenge> generate() async {
    cancelMaintenance();
    final data = await api.get(
      '/x/passport-login/web/qrcode/generate',
      passport: true,
    );
    final uri = Uri.tryParse('${data['url']}');
    final key = data['qrcode_key'];
    if (uri == null ||
        uri.scheme != 'https' ||
        !_qrHosts.contains(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        key is! String ||
        key.isEmpty) {
      throw const AppFailure.localized(MessageKey.unexpectedQr);
    }
    return QrChallenge(uri.toString(), key);
  }

  @override
  Future<LoginState> poll(String key) async {
    final generation = _generation;
    final response = await api.request(
      '/x/passport-login/web/qrcode/poll',
      passport: true,
      query: {'qrcode_key': key},
    );
    if (generation != _generation) return LoginState.signedOut;
    final data = api.data(response);
    switch (data['code']) {
      case 86101:
        return LoginState.waiting;
      case 86090:
        return LoginState.scanned;
      case 86038:
        return LoginState.expired;
      case 0:
        final cookies = response.headers['set-cookie'] ?? [];
        final checked = BilibiliApi(api.dio)..restoreCookies(cookies);
        if (!checked
            .cookieHeader(Uri.https('api.bilibili.com', '/'))
            .contains('SESSDATA=')) {
          api.clearCookies();
          throw const AppFailure.localized(MessageKey.noSessionCookies);
        }
        try {
          final owner = _owner(await checked.get('/x/web-interface/nav'));
          _active(generation);
          await _save({
            'verified_mid': int.parse(owner),
            'cookies': cookies,
            'refresh_token': data['refresh_token'],
          }, generation);
          api.restoreCookies(cookies);
          _accountId = owner;
        } catch (_) {
          if (generation == _generation) api.clearCookies();
          rethrow;
        }
        return generation == _generation
            ? LoginState.signedIn
            : LoginState.signedOut;
      default:
        throw const AppFailure.localized(MessageKey.unknownLogin);
    }
  }

  @override
  Future<void> logout() async {
    cancelMaintenance();
    api.clearCookies();
    _accountId = null;
    await _writes.run(vault.clear);
  }

  @override
  void cancelMaintenance() {
    _generation++;
    _refresh.cancel();
  }
}
