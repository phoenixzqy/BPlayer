import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import 'demo_services.dart';
import 'native_capture.dart';

class _ProgressDownloads extends DownloadController {
  _ProgressDownloads(DownloadController source)
    : super(source.repository, source.resolver, source.directory);

  @override
  int get batchCompletedCount => 30;

  @override
  int get batchTotalCount => 100;

  @override
  bool get batchInProgress => true;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final services = await createDemoServices();
  final downloads = _ProgressDownloads(services.downloads);
  final tracks = List.generate(
    100,
    (index) => Track(
      id: 'download-chapter-$index',
      title: 'Chapter ${index + 1} · The lantern in the last carriage',
      kind: SourceKind.demo,
      source: 'fixture-$index.wav',
    ),
  );
  final album = Album(
    id: 'download-progress-fixture',
    title: 'Night train stories · DEMO',
    tracks: tracks,
  );
  for (var index = 0; index < tracks.length; index++) {
    downloads.items[tracks[index].id] = DownloadItem(
      tracks[index],
      index < 30
          ? DownloadState.ready
          : index == 30
          ? DownloadState.copying
          : DownloadState.queued,
      bytes: index < 30 ? 18 * 1024 * 1024 : 0,
      total: 18 * 1024 * 1024,
    );
  }
  services.library.albums = [album];

  runApp(
    NativeCapture(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.noScaling),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: child!,
          ),
        ),
        home: Scaffold(
          body: SafeArea(
            child: DownloadView(
              downloads: downloads,
              library: services.library,
            ),
          ),
        ),
      ),
    ),
  );
}
