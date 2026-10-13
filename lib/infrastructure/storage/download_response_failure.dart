import 'dart:io';
import '../../core/diagnostics.dart';
import '../../core/models.dart';
import '../../core/network_failure.dart';

class RefreshDownloadTransfer implements Exception {
  const RefreshDownloadTransfer(this.status);
  final int status;
}

void checkDownloadStatus(
  HttpClientResponse response,
  DiagnosticSink? diagnostics,
) {
  final status = response.statusCode;
  if (status == 200 || status == 206) return;
  final key = switch (status) {
    401 => MessageKey.loginRequired,
    412 || 429 => MessageKey.riskControl,
    408 || 500 || 502 || 503 || 504 => MessageKey.networkFailed,
    _ => MessageKey.serverRejected,
  };
  final delay = parseRetryAfter(
    response.headers.value(HttpHeaders.retryAfterHeader),
  );
  diagnostics?.record(
    DiagnosticEvent(
      DiagnosticOperation.downloading,
      DiagnosticPhase.failure,
      reason: key,
      httpStatus: status,
      delay: delay,
    ),
  );
  // A CDN capability rejection says nothing about the saved bytes or entitlement.
  if ({403, 404, 410}.contains(status)) throw RefreshDownloadTransfer(status);
  throw NetworkFailure.localized(key, httpStatus: status, retryAfter: delay);
}
