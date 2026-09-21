import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';

abstract interface class NativeGoogleAuthorization {
  Future<String?> token({bool interactive = false});
  Future<void> invalidate(String token);
  Future<void> signOut();
}

class GoogleCloudAuthorization implements NativeGoogleAuthorization {
  GoogleCloudAuthorization(this.clientId, this.serverClientId);
  final String clientId;
  final String serverClientId;
  static const scope = 'https://www.googleapis.com/auth/drive.file';
  Future<void>? _initialization;
  GoogleSignInAccount? _account;
  int _generation = 0;

  Future<void> _initialize() =>
      _initialization ??= GoogleSignIn.instance.initialize(
        clientId: Platform.isAndroid ? null : clientId,
        serverClientId: serverClientId.isEmpty ? null : serverClientId,
      );

  @override
  Future<String?> token({bool interactive = false}) async {
    final generation = interactive ? ++_generation : _generation;
    await _initialize();
    if (generation != _generation) return null;
    if (interactive) {
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: const [scope],
      );
      if (generation != _generation) return null;
      _account = account;
      return (await _account!.authorizationClient.authorizeScopes(const [
        scope,
      ])).accessToken;
    }
    final account =
        _account ??
        await GoogleSignIn.instance.attemptLightweightAuthentication();
    if (generation != _generation) return null;
    _account = account;
    return (await _account?.authorizationClient.authorizationForScopes(const [
      scope,
    ]))?.accessToken;
  }

  @override
  Future<void> invalidate(String token) async {
    await _initialize();
    await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
      accessToken: token,
    );
  }

  @override
  Future<void> signOut() async {
    _generation++;
    if (_initialization != null) {
      await _initialization;
      await GoogleSignIn.instance.signOut();
    }
    _account = null;
  }
}
