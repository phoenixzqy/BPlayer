import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/models.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'native_capture.dart';

/// Opt-in, deterministic 500-chapter fixture for native profile/capture runs.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final services = await AppServices.create(
    dataDirectory: Directory(p.join(support.path, 'performance-fixture')),
  );
  const id = 'bplayer-performance-fixture';
  const title = 'Performance fixture · 500 original-audio chapters';
  final album = Album(
    id: id,
    title: title,
    tracks: List.generate(
      500,
      (index) => Track(
        id: 'demo:performance:$index',
        title: '${index + 1} · 安静的章节 · A quiet chapter along the horizon',
        kind: SourceKind.demo,
        source: 'chapter-${index % 2 + 1}.wav',
        author: 'Explicit performance fixture · Original BPlayer audio',
        duration: const Duration(seconds: 30),
      ),
    ),
  );
  await services.repository.saveAlbum(album);
  await services.library.load();
  services.library.select(album);
  runApp(NativeCapture(child: BPlayerApp(services: services)));
}
