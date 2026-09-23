import 'messages.dart';

enum LoginState { signedOut, waiting, scanned, signedIn, expired, error }

class SessionMaintenanceFailure implements Exception {
  const SessionMaintenanceFailure(this.message);
  final AppMessage message;
}

class QrChallenge {
  const QrChallenge(this.url, this.key);
  final String url;
  final String key;
}

abstract interface class SessionGateway {
  Future<LoginState> restore();
  Future<LoginState> maintain();
  void cancelMaintenance();
  Future<QrChallenge> generate();
  Future<LoginState> poll(String key);
  Future<void> logout();
}

abstract interface class IdentifiedSessionGateway implements SessionGateway {
  String? get accountId;
}

abstract interface class SessionVault {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}
