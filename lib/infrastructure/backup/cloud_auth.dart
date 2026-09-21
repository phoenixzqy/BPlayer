import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../core/backup.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../auth/secure_session_vault.dart';
import '../auth/session_write_queue.dart';
import 'browser_oauth.dart';
import 'cloud_transport.dart';
import 'google_cloud_authorization.dart';

abstract interface class CloudAuth {
  bool get configured;
  Future<bool> isConnected();
  Future<void> connect();
  Future<void> disconnect();
  Future<String> token({bool forceRefresh = false});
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
    SessionVault? vault,
    NativeGoogleAuthorization? nativeGoogle,
    DateTime Function()? now,
  }) : _vault =
           vault ??
           SecureSessionVault(
             key: 'bplayer.$namespace.cloud.${drive.name}.$clientId',
           ),
       _google =
           nativeGoogle ??
           (drive == CloudDrive.google &&
                   (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)
               ? GoogleCloudAuthorization(clientId, googleServerClientId)
               : null),
       _now = now ?? DateTime.now;
  final CloudDrive drive;
  final String clientId;
  final String googleDesktopSecret;
  final String googleServerClientId;
  final String namespace;
  final String Function() completedText;
  final CloudTransport transport;
  final BrowserOAuth _browser = BrowserOAuth();
  final SessionVault _vault;
  final NativeGoogleAuthorization? _google;
  final DateTime Function() _now;
  Future<String>? _renewing;
  bool _renewingForced = false;
  final _writes = SessionWriteQueue();
  bool _reauthorizationRequired = false;
  int _generation = 0;
  void _active(int generation) {
    if (generation != _generation) {
      throw const AppFailure.localized(MessageKey.backupCancelled);
    }
  }

  static const _googleScope = 'https://www.googleapis.com/auth/drive.file';
  @override
  bool get configured => clientId.isNotEmpty;
  @override
  Future<bool> isConnected() async {
    if (!configured) return false;
    final generation = _generation;
    await _writes.idle;
    _active(generation);
    final saved = await _vault.read();
    _active(generation);
    if (saved == null) return false;
    await token();
    return true;
  }

  Uri get _tokenUri => drive == CloudDrive.google
      ? Uri.https('oauth2.googleapis.com', '/token')
      : Uri.https('login.microsoftonline.com', '/consumers/oauth2/v2.0/token');

  @override
  Future<void> connect() async {
    final generation = ++_generation;
    if (!configured) {
      throw const AppFailure.localized(MessageKey.cloudNotConfigured);
    }
    await _writes.idle;
    _active(generation);
    transport.begin();
    if (_google case final google?) {
      final token = await google.token(interactive: true);
      _active(generation);
      await _save({
        'access_token': token,
        // Reacquire through the SDK on use; do not invent a token lifetime.
        'expires_in': 1,
      }, generation: generation);
      _reauthorizationRequired = false;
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
      }, generation: generation);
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
          oauthTokenResponse: true,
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
        generation: generation,
      );
    }
    _reauthorizationRequired = false;
  }

  Future<void> _save(
    Map<String, dynamic> data, {
    String? oldRefresh,
    required int generation,
  }) async {
    final token = cloudText(data, 'access_token');
    final expiry = data['expires_in'];
    if (expiry is! int || expiry <= 0) {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    await _writes.run(() async {
      _active(generation);
      await _vault.write(
        jsonEncode({
          'access_token': token,
          'refresh_token': data['refresh_token'] ?? oldRefresh,
          'expires_at': _now()
              .toUtc()
              .add(Duration(seconds: expiry - 60))
              .millisecondsSinceEpoch,
        }),
      );
    });
    _active(generation);
  }

  @override
  Future<String> token({bool forceRefresh = false}) {
    final active = _renewing;
    if (active != null) {
      if (forceRefresh && !_renewingForced) {
        return active.then((_) => token(forceRefresh: true));
      }
      return active;
    }
    final generation = _generation;
    _renewingForced = forceRefresh;
    final renewing = _token(generation, forceRefresh);
    _renewing = renewing;
    return renewing.whenComplete(() {
      if (identical(_renewing, renewing)) _renewing = null;
    });
  }

  Future<String> _token(int generation, bool forceRefresh) async {
    await _writes.idle;
    _active(generation);
    final saved = await _vault.read();
    _active(generation);
    if (saved == null) {
      throw const AppFailure.localized(MessageKey.cloudSessionExpired);
    }
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(saved) as Map<String, dynamic>;
      if (data['expires_at'] is! int) throw const FormatException();
      cloudText(data, 'access_token');
    } on FormatException {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    } on TypeError {
      throw const AppFailure.localized(MessageKey.cloudProtocol);
    }
    if (_reauthorizationRequired) {
      throw const AppFailure.localized(MessageKey.cloudSessionExpired);
    }
    transport.begin();
    if (_google case final google?) {
      if (forceRefresh) {
        await google.invalidate(cloudText(data, 'access_token'));
      }
      _active(generation);
      final token = await google.token();
      _active(generation);
      if (token == null) {
        _reauthorizationRequired = true;
        throw const AppFailure.localized(MessageKey.cloudSessionExpired);
      }
      if (token != data['access_token']) {
        await _save({
          'access_token': token,
          'expires_in': 1,
        }, generation: generation);
      }
      return token;
    }
    if (!forceRefresh &&
        (data['expires_at'] as int) > _now().millisecondsSinceEpoch) {
      return cloudText(data, 'access_token');
    }
    final refresh = data['refresh_token'];
    if (drive == CloudDrive.baidu || refresh is! String) {
      _reauthorizationRequired = true;
      throw const AppFailure.localized(MessageKey.cloudSessionExpired);
    }
    final Map<String, dynamic> renewed;
    try {
      renewed = await transport.json(
        _tokenUri,
        method: 'POST',
        contentType: 'application/x-www-form-urlencoded',
        oauthTokenResponse: true,
        data: {
          'grant_type': 'refresh_token',
          'refresh_token': refresh,
          'client_id': clientId,
          if (drive == CloudDrive.google && googleDesktopSecret.isNotEmpty)
            'client_secret': googleDesktopSecret,
        },
      );
    } on AppFailure catch (error) {
      _active(generation);
      if (error.presentation.key == MessageKey.cloudSessionExpired) {
        _reauthorizationRequired = true;
      }
      rethrow;
    }
    await _save(renewed, oldRefresh: refresh, generation: generation);
    return cloudText(renewed, 'access_token');
  }

  @override
  Future<void> disconnect() async {
    cancel();
    await _writes.run(() async {
      try {
        await _google?.signOut();
      } finally {
        await _vault.clear();
      }
      _reauthorizationRequired = false;
    });
  }

  @override
  void cancel() {
    _generation++;
    _browser.cancel();
    transport.cancel();
  }
}
