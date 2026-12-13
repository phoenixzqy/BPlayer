import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../../core/artwork.dart';
import '../../core/following.dart';

class FileFollowingCache implements FollowingCache {
  const FileFollowingCache(this.file, {required this.accountId});

  final File file;
  @override
  final String accountId;

  @override
  Future<FollowingSnapshot?> read() async {
    if (!await file.exists()) return null;
    if (await file.length() > 5 * 1024 * 1024) {
      throw const FormatException('Following cache too large');
    }
    final text = await file.readAsString();
    final owner = accountId;
    return Isolate.run(() => _decode(text, owner));
  }

  static FollowingSnapshot _decode(String text, String owner) {
    final value = jsonDecode(text);
    if (value is! Map<String, dynamic> ||
        value['version'] != 1 ||
        value['account'] != owner ||
        value['page'] is! int ||
        (value['page'] as int) < 1 ||
        (value['page'] as int) > followingCacheLimit ~/ followingPageSize ||
        value['total'] is! int ||
        (value['total'] as int) < 0 ||
        value['synced'] is! String ||
        value['creators'] is! List ||
        (value['creators'] as List).length > followingCacheLimit) {
      throw const FormatException('Invalid following cache');
    }
    final creators = <FollowedCreator>[];
    final seen = <String>{};
    for (final item in value['creators'] as List) {
      if (item is! Map<String, dynamic> ||
          item['id'] is! String ||
          !RegExp(r'^[1-9]\d*$').hasMatch(item['id'] as String) ||
          item['name'] is! String ||
          (item['name'] as String).length > 256 ||
          !seen.add(item['id'] as String)) {
        throw const FormatException('Invalid cached creator');
      }
      creators.add(
        FollowedCreator(
          id: item['id'] as String,
          name: item['name'] as String,
          avatar: CoverUri.parse(item['avatar']),
        ),
      );
    }
    return (
      creators: List.unmodifiable(creators),
      page: value['page'] as int,
      total: value['total'] as int,
      syncedAt: DateTime.parse(value['synced'] as String),
    );
  }

  @override
  Future<void> write(FollowingSnapshot snapshot) async {
    final staging = File('${file.path}.new');
    await staging.writeAsString(
      jsonEncode({
        'version': 1,
        'account': accountId,
        'page': snapshot.page,
        'total': snapshot.total,
        'synced': snapshot.syncedAt.toUtc().toIso8601String(),
        'creators': [
          for (final item in snapshot.creators)
            {
              'id': item.id,
              'name': item.name,
              'avatar': item.avatar?.uri.toString(),
            },
        ],
      }),
      flush: true,
    );
    await staging.rename(file.path);
  }
}
