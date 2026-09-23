import 'dart:io';

import 'package:path/path.dart' as p;

Directory accountDirectory(Directory root, String accountId) {
  if (!RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(accountId)) {
    throw ArgumentError.value(accountId, 'accountId', 'Invalid account ID');
  }
  return Directory(p.join(root.path, 'accounts', 'bilibili', accountId));
}
