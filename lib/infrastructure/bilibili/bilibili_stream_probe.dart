import 'dart:async';
import 'dart:io';

import '../../core/media.dart';
import '../../core/models.dart';
import '../storage/download_transport.dart';
import 'bilibili_media.dart';

Future<StreamProbeResult> probeBilibiliStream(
  String url,
  Map<String, String> headers,
  Future<void> cancelled,
) {
  final uri = Uri.tryParse(url);
  if (uri == null || !isBilibiliMediaUri(uri)) {
    throw const AppFailure.localized(MessageKey.unsafeMedia);
  }
  return probeStreamRange(
    downloadHttpClient(_timeout, allowLoopbackHttp: false),
    uri,
    headers,
    cancelled,
  );
}

const _timeout = Duration(seconds: 2);

Future<StreamProbeResult> probeStreamRange(
  HttpClient client,
  Uri uri,
  Map<String, String> headers,
  Future<void> cancelled,
) async {
  int? status;
  StreamProbeResult failed(StreamProbeFailure failure) =>
      StreamProbeResult.failed(failure, httpStatus: status);
  try {
    return await Future.any([
      cancelled.then((_) => failed(StreamProbeFailure.cancelled)),
      (() async {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        downloadHeaders(request.headers, headers);
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
        final response = await request.close();
        status = response.statusCode;
        if (status != HttpStatus.partialContent) {
          return failed(StreamProbeFailure.responseStatus);
        }
        final valid =
            RegExp(r'^bytes 0-0/[1-9]\d*$').hasMatch(
              response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
            ) &&
            (response.headers.value(HttpHeaders.contentEncodingHeader) ??
                    'identity') ==
                'identity';
        if (!valid ||
            (response.contentLength >= 0 && response.contentLength != 1)) {
          return failed(StreamProbeFailure.invalidRange);
        }
        var received = 0;
        await for (final chunk in response) {
          received += chunk.length;
          if (received > 1) break;
        }
        return received == 1
            ? const StreamProbeResult.passed()
            : failed(StreamProbeFailure.invalidBody);
      })().timeout(_timeout),
    ]);
  } on TimeoutException {
    return failed(StreamProbeFailure.timeout);
  } on TlsException {
    return failed(StreamProbeFailure.tls);
  } on SocketException {
    return failed(StreamProbeFailure.socket);
  } on HttpException {
    return failed(StreamProbeFailure.httpProtocol);
  } on IOException {
    return failed(StreamProbeFailure.transport);
  } finally {
    client.close(force: true);
  }
}
