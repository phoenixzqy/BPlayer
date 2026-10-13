import 'dart:io';
import 'package:bplayer/core/diagnostics.dart';
import 'package:bplayer/features/diagnostics/diagnostics_controller.dart';
import 'package:bplayer/features/diagnostics/diagnostics_view.dart';
import 'package:bplayer/infrastructure/diagnostics/system_diagnostic_clipboard.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:bplayer/app/player_theme.dart';
import 'package:bplayer/core/preferences.dart';
import 'package:flutter/material.dart';
import 'native_capture.dart';
import '../test/support/fakes.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/features/downloads/download_view.dart';
import 'package:bplayer/features/library/library_controller.dart';

/// Explicit demo-only visual evidence. No live account or real device path.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = DiagnosticsController(
    _FixtureLogs(),
    const SystemDiagnosticClipboard(),
  );
  final downloads = DownloadController(
    MemoryLibrary(),
    FakeResolver(),
    Directory('/DEMO'),
  );
  final library = LibraryController(downloads.repository, FakePicker());
  const tracks = [
    Track(
      id: 'fixture-a',
      title: '山间故事 · A quiet journey',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
      cid: 1,
    ),
    Track(
      id: 'fixture-b',
      title: 'Chapter 2 · Saved audio',
      kind: SourceKind.bilibili,
      source: 'BV1xx411c7mD',
      cid: 2,
    ),
  ];
  library.albums = const [
    Album(id: 'fixture', title: 'Download recovery · DEMO', tracks: tracks),
  ];
  downloads.items[tracks[0].id] = DownloadItem(
    tracks[0],
    DownloadState.waiting,
    bytes: 1048576,
    total: 8388608,
    waitReason: DownloadWaitReason.cooldown,
    waitSeconds: 120,
    attempt: 1,
  );
  downloads.items[tracks[1].id] = DownloadItem(
    tracks[1],
    DownloadState.ready,
    bytes: 8388608,
  );
  final downloadSurface =
      Platform.environment['BPLAYER_FIXTURE_SURFACE'] == 'downloads';
  runApp(
    NativeCapture(
      child: MaterialApp(
        title: 'BPlayer · diagnostics DEMO',
        theme: playerTheme(AppPalette.bilibili, Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: downloadSurface
            ? Scaffold(
                body: DownloadView(
                  downloads: downloads,
                  library: library,
                  initialAlbumId: 'fixture',
                ),
              )
            : DiagnosticsView(controller: controller),
      ),
    ),
  );
}

class _FixtureLogs implements DiagnosticStore {
  @override
  String get path => '/app-private/DEMO/diagnostics/failures.jsonl';
  @override
  Future<DiagnosticReport> read() async => const DiagnosticReport(
    'BPlayer local diagnostics · DEMO\nPlatform: windows\nDropped events: 0\n'
    'Streaming target: 300s; forward cache: 32 MiB per demuxer\n\n'
    '{"time":"2026-10-13T10:00:00.000Z","operation":"downloading",'
    '"phase":"failure","reason":"riskControl","httpStatus":429,"savedBytes":1048576}\n'
    '{"time":"2026-10-13T10:00:01.000Z","operation":"downloading",'
    '"phase":"cooldown","attempt":1,"delaySeconds":120}\n'
    '{"time":"2026-10-13T10:02:01.000Z","operation":"downloading",'
    '"phase":"recovered","attempt":1}',
    empty: false,
  );
  @override
  void record(DiagnosticEvent event) {}
  @override
  Future<void> close() async {}
}
