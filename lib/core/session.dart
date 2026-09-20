enum LoginState { signedOut, waiting, scanned, signedIn, expired, error }

class QrChallenge {
  const QrChallenge(this.url, this.key);
  final String url;
  final String key;
}

abstract interface class SessionGateway {
  Future<LoginState> restore();
  Future<QrChallenge> generate();
  Future<LoginState> poll(String key);
  Future<void> logout();
}
