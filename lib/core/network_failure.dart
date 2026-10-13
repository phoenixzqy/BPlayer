import 'dart:io';
import 'models.dart';

/// Network metadata is retained without preserving the request or response.
class NetworkFailure extends AppFailure {
  const NetworkFailure(
    super.message, {
    this.httpStatus,
    this.providerCode,
    this.retryAfter,
  });
  const NetworkFailure.localized(
    super.key, {
    super.arguments,
    this.httpStatus,
    this.providerCode,
    this.retryAfter,
  }) : super.localized();
  const NetworkFailure.fromMessage(
    super.presentation, {
    this.httpStatus,
    this.providerCode,
    this.retryAfter,
  }) : super.fromMessage();
  final int? httpStatus;
  final int? providerCode;
  final Duration? retryAfter;
}

Duration? parseRetryAfter(String? value, {DateTime? now}) {
  if (value == null || value.length > 80) return null;
  final seconds = int.tryParse(value.trim());
  if (seconds != null) {
    if (seconds < 0 || seconds > 2147483647) return null;
    return Duration(seconds: seconds);
  }
  try {
    final delay = HttpDate.parse(value).difference(now ?? DateTime.now());
    return delay.isNegative ? Duration.zero : delay;
  } on FormatException {
    return null;
  } on HttpException {
    return null;
  }
}
