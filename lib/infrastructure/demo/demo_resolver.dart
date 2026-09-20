import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/contracts.dart';
import '../../core/models.dart';
import 'demo_catalog.dart';

class DemoResolver implements PlaybackResolver {
  DemoResolver(this.directory);
  final Directory directory;

  @override
  Future<PlaybackSource> resolve(Track track) async {
    final asset = DemoCatalog.assetFiles[track.source];
    if (asset == null) {
      throw const AppFailure.localized(MessageKey.unknownDemo);
    }
    final file = File(p.join(directory.path, track.source));
    if (!await file.exists()) {
      await directory.create(recursive: true);
      final bytes = await rootBundle.load(asset);
      await file.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
    }
    return PlaybackSource(p.normalize(p.absolute(file.path)));
  }
}
