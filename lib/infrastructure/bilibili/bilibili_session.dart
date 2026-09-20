import 'dart:convert';
import '../../core/models.dart';
import '../../core/session.dart';
import 'bilibili_api.dart';

class BilibiliSession implements SessionGateway {
  BilibiliSession(this.api, this.vault);
  final BilibiliApi api;
  final SessionVault vault;
  // The live generate endpoint moved its QR page to account on 2026-09-20.
  // These are QR destinations, not hosts authorized to receive our cookies.
  static const _qrHosts = {'passport.bilibili.com', 'account.bilibili.com'};
  int _generation = 0;
  Future<void> _write = Future.value();
  @override
  Future<LoginState> restore() async {
    final generation = _generation;
    final value = await vault.read();
    if (value == null || generation != _generation) return LoginState.signedOut;
    try {
      final saved = jsonDecode(value) as Map;
      api.restoreCookies((saved['cookies'] as List).cast<String>());
    } catch (_) {
      api.clearCookies();
      rethrow;
    }
    final nav = await api.get('/x/web-interface/nav', allowAnonymous: true);
    if (generation != _generation) return LoginState.signedOut;
    if (nav['isLogin'] == true) return LoginState.signedIn;
    api.clearCookies();
    return LoginState.expired;
  }

  @override
  Future<QrChallenge> generate() async {
    _generation++;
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
        api.restoreCookies(cookies);
        if (!api
            .cookieHeader(Uri.https('api.bilibili.com', '/'))
            .contains('SESSDATA=')) {
          api.clearCookies();
          throw const AppFailure.localized(MessageKey.noSessionCookies);
        }
        _write = vault.write(
          jsonEncode({
            'cookies': cookies,
            'refresh_token': data['refresh_token'],
          }),
        );
        try {
          await _write;
        } catch (_) {
          api.clearCookies();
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
    _generation++;
    api.clearCookies();
    // An in-flight secure write must finish before deletion, or logout can resurrect it.
    try {
      await _write;
    } finally {
      await vault.clear();
    }
  }
}
