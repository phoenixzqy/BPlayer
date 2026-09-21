import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/backup.dart';
import '../../core/models.dart';
import 'browser_oauth.dart';
import 'cloud_transport.dart';

abstract interface class CloudAuth {
  bool get configured;
  Future<bool> isConnected();
  Future<void> connect();
  Future<void> disconnect();
  Future<String> token();
  void cancel();
}

class OAuthCloudAuth implements CloudAuth {
  OAuthCloudAuth({
    required this.drive,
    required this.clientId,
    required this.transport,
    required this.completedText,
    this.googleDesktopSecret = '',
    this.googleServerClientId = '',
    this.namespace = 'production',
  });
  final CloudDrive drive;
  final String clientId;
  final String googleDesktopSecret;
  final String googleServerClientId;
  final String namespace;
  final String Function() completedText;
  final CloudTransport transport;
  final BrowserOAuth _browser = BrowserOAuth();
  final FlutterSecureStorage _vault = const FlutterSecureStorage();
  Future<void>? _googleInitialization;
  GoogleSignInAccount? _googleAccount;
  int _generation = 0;
  void _active(int generation) {
    if (generation != _generation) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  bool get _nativeGoogle =>
      drive == CloudDrive.google &&
      (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);
  String get _key => 'bplayer.$namespace.cloud.${drive.name}.$clientId';
  static const _googleScope = 'https://www.googleapis.com/auth/drive.file';
  @override
  bool get configured => clientId.isNotEmpty;
  @override
  Future<bool> isConnected() async =>
      configured && await _vault.read(key: _key) != null;

  Future<void> _initializeGoogle() =>
      _googleInitialization ??= GoogleSignIn.instance.initialize(
        clientId: Platform.isAndroid ? null : clientId,
        serverClientId: googleServerClientId.isEmpty
            ? null
            : googleServerClientId,
      );

  Uri get _tokenUri => drive == CloudDrive.google
      ? Uri.https('oauth2.googleapis.com', '/token')
      : Uri.https('login.microsoftonline.com', '/consumers/oauth2/v2.0/token');

  @override
  Future<void> connect() async {
    final generation = ++_generation;
    if (!configured) {
      throw const AppFailure.localized(MessageKey.cloudNotConfigured);
    }
    transport.begin();
    if (_nativeGoogle) {
      await _initializeGoogle();
      _active(generation);
      _googleAccount = await GoogleSignIn.instance.authenticate(
        scopeHint: const [_googleScope],
      );
      final authorization = await _googleAccount!.authorizationClient
          .authorizeScopes(const [_googleScope]);
      _active(generation);
      await _save({
        'access_token': authorization.accessToken,
        'expires_in': 3500,
      });
      return;
    }
    final state = oauthRandom();
    final verifier = oauthRandom();
    Uri? callback;
    final result = await _browser.authorize(
      provider: drive.name,
      state: state,
      completedText: completedText(),
      authorization: (redirect) {
        callback = redirect;
        final uri = switch (drive) {
          CloudDrive.google => Uri.https(
            'accounts.google.com',
            '/o/oauth2/v2/auth',
          ),
          CloudDrive.oneDrive => Uri.https(
            'login.microsoftonline.com',
            '/consumers/oauth2/v2.0/authorize',
          ),
          CloudDrive.baidu => Uri.https(
            'openapi.baidu.com',
            '/oauth/2.0/authorize',
          ),
        };
        return uri.replace(
          queryParameters: {
            'client_id': clientId,
            'redirect_uri': redirect.toString(),
            'response_type': drive == CloudDrive.baidu ? 'token' : 'code',
            'state': state,
            'scope': switch (drive) {
              CloudDrive.google => _googleScope,
              CloudDrive.oneDrive => 'offline_access Files.ReadWrite',
              CloudDrive.baidu => 'basic,netdisk',
            },
            if (drive != CloudDrive.baidu) ...{
              'code_challenge': base64UrlEncode(
                sha256.convert(utf8.encode(verifier)).bytes,
              ).replaceAll('=', ''),
              'code_challenge_method': 'S256',
            },
            if (drive == CloudDrive.google) ...{
              'access_type': 'offline',
              'prompt': 'consent',
            },
          },
        );
      },
    );
    _active(generation);
    if (drive == CloudDrive.baidu) {
      final values = Uri.splitQueryString(result.fragment);
      await _save({
        'access_token': values['access_token'],
        'expires_in': int.tryParse(values['expires_in'] ?? ''),
      });
    } else {
      final code = result.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const AppFailure.localized(MessageKey.cloudAuthorizationFailed);
      }
      await _save(
        await transport.json(
          _tokenUri,
          method: 'POST',
          contentType: 'application/x-www-form-urlencoded',
          data: {
            'grant_type': 'authorization_code',
            'code': code,
            'client_id': clientId,
            'redirect_uri': callback.toString(),
            'code_verifier': verifier,
            if (drive == CloudDrive.google && googleDesktopSecret.isNotEmpty)
              'client_secret': googleDesktopSecret,
          },
        ),
      );
    }
  }

  Future<void> _save(Map<String, dynamic> data, {String? oldRefresh}) async {
    final token = cloudText(data, 'access_token');
    final expiry = data['expires_in'];
    if (expiry is! int || expiry <= 0) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    await _vault.write(
      key: _key,
      value: jsonEncode({
        'access_token': token,
        'refresh_token': data['refresh_token'] ?? oldRefresh,
        'expires_at': DateTime.now()
            .toUtc()
            .add(Duration(seconds: expiry - 60))
            .millisecondsSinceEpoch,
      }),
    );
  }

  @override
  Future<String> token() async {
    final saved = await _vault.read(key: _key);
    if (saved == null) {
      throw const AppFailure.localized(MessageKey.cloudSessionExpired);
    }
    final data = jsonDecode(saved) as Map<String, dynamic>;
    if ((data['expires_at'] as int) > DateTime.now().millisecondsSinceEpoch) {
      return cloudText(data, 'access_token');
    }
    if (_nativeGoogle) {
      await _initializeGoogle();
      _googleAccount ??= await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      final authorization = await _googleAccount?.authorizationClient
          .authorizationForScopes(const [_googleScope]);
      if (authorization == null) {
        throw const AppFailure.localized(MessageKey.cloudSessionExpired);
      }
      await _save({
        'access_token': authorization.accessToken,
        'expires_in': 3500,
      });
      return authorization.accessToken;
    }
    final refresh = data['refresh_token'];
    if (drive == CloudDrive.baidu || refresh is! String) {
      throw const AppFailure.localized(MessageKey.cloudSessionExpired);
    }
    final renewed = await transport.json(
      _tokenUri,
      method: 'POST',
      contentType: 'application/x-www-form-urlencoded',
      data: {
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        'client_id': clientId,
        if (drive == CloudDrive.google && googleDesktopSecret.isNotEmpty)
          'client_secret': googleDesktopSecret,
      },
    );
    await _save(renewed, oldRefresh: refresh);
    return cloudText(renewed, 'access_token');
  }

  @override
  Future<void> disconnect() async {
    if (_nativeGoogle && _googleInitialization != null) {
      await GoogleSignIn.instance.signOut();
      _googleAccount = null;
    }
    await _vault.delete(key: _key);
  }

  @override
  void cancel() {
    _generation++;
    _browser.cancel();
  }
}
