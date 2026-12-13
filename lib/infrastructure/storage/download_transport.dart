import 'dart:io';
import '../../core/models.dart';

bool publicDownloadAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return bytes[0] != 0 &&
        bytes[0] != 10 &&
        bytes[0] != 127 &&
        bytes[0] < 224 &&
        !(bytes[0] == 169 && bytes[1] == 254) &&
        !(bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) &&
        !(bytes[0] == 192 && bytes[1] == 168) &&
        !(bytes[0] == 192 &&
            bytes[1] == 0 &&
            (bytes[2] == 0 || bytes[2] == 2)) &&
        !(bytes[0] == 192 && bytes[1] == 88 && bytes[2] == 99) &&
        !(bytes[0] == 198 && (bytes[1] == 18 || bytes[1] == 19)) &&
        !(bytes[0] == 198 && bytes[1] == 51 && bytes[2] == 100) &&
        !(bytes[0] == 203 && bytes[1] == 0 && bytes[2] == 113) &&
        !(bytes[0] == 100 && bytes[1] >= 64 && bytes[1] <= 127);
  }
  // Only global unicast; excludes mapped IPv4, ULA, multicast and link-local.
  return bytes.length == 16 &&
      (bytes[0] & 0xe0) == 0x20 &&
      !(bytes[0] == 0x20 && bytes[1] == 0x02) &&
      !(bytes[0] == 0x20 &&
          bytes[1] == 0x01 &&
          (bytes[2] < 2 || (bytes[2] == 0x0d && bytes[3] == 0xb8)));
}

HttpClient downloadHttpClient(
  Duration timeout, {
  required bool allowLoopbackHttp,
  bool useSystemAddressSelection = false,
}) {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..autoUncompress = false;
  // Provider CDNs can reject requests made through a custom socket factory.
  // Callers enabling this must separately constrain the HTTPS host.
  if (useSystemAddressSelection) return client;
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    if (proxyHost != null) {
      throw const AppFailure.localized(MessageKey.invalidAuthorization);
    }
    final loopbackFixture =
        allowLoopbackHttp &&
        uri.scheme == 'http' &&
        {'127.0.0.1', '::1'}.contains(uri.host);
    final task = await (uri.scheme == 'https'
        ? SecureSocket.startConnect(uri.host, uri.port)
        : Socket.startConnect(uri.host, uri.port));
    return ConnectionTask.fromSocket(
      task.socket.then((socket) {
        if (uri.scheme == 'https' && socket is! SecureSocket) {
          socket.destroy();
          throw const HandshakeException('HTTPS transport requires TLS.');
        }
        if (!loopbackFixture && !publicDownloadAddress(socket.remoteAddress)) {
          socket.destroy();
          throw const AppFailure.localized(MessageKey.invalidAuthorization);
        }
        return socket;
      }),
      task.cancel,
    );
  };
  return client;
}

void downloadHeaders(HttpHeaders target, Map<String, String> source) {
  target.set(HttpHeaders.acceptEncodingHeader, 'identity');
  target.set(
    HttpHeaders.userAgentHeader,
    'BPlayer/0.5 authorized-audio-download',
  );
  for (final entry in source.entries) {
    if ({'referer', 'user-agent'}.contains(entry.key.toLowerCase())) {
      if (entry.value.length > 1024 ||
          entry.value.contains(RegExp(r'[\r\n]'))) {
        throw const AppFailure.localized(MessageKey.invalidAuthorization);
      }
      target.set(entry.key, entry.value);
    }
  }
}
