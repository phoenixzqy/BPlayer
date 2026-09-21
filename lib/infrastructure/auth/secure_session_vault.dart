import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/session.dart';

class SecureSessionVault implements SessionVault {
  SecureSessionVault({this.key = 'bplayer.bilibili.session'});
  final String key;
  final FlutterSecureStorage storage = const FlutterSecureStorage();
  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String value) => storage.write(key: key, value: value);
  @override
  Future<void> clear() => storage.delete(key: key);
}
