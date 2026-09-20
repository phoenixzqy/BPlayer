import 'package:dio/dio.dart';
import '../../core/following.dart';

CancelToken? catalogCancelToken(CatalogRequest? request) {
  if (request == null) return null;
  final token = CancelToken();
  if (request.isCancelled) {
    token.cancel();
  } else {
    request.whenCancelled.then((_) => token.cancel());
  }
  return token;
}
