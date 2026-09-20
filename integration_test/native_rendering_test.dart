import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/shared/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native 500-chapter scrolling remains lazy and reports frames', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp('bplayer-render-');
    final services = await AppServices.create(dataDirectory: directory);
    final timings = <FrameTiming>[];
    void record(List<FrameTiming> batch) {
      if (timings.length < 2000) {
        timings.addAll(batch.take(2000 - timings.length));
      }
    }

    try {
      await services.library.create(
        'Native 500-chapter fixture',
        List.generate(
          500,
          (index) => Track(
            id: 'demo:native-frame:$index',
            title: '${index + 1} · 安静的章节 · A quiet chapter',
            kind: SourceKind.demo,
            source: 'chapter-1.wav',
          ),
        ),
      );
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      expect(find.byType(TrackTile).evaluate().length, lessThan(30));
      final viewport = tester.view.physicalSize / tester.view.devicePixelRatio;
      SchedulerBinding.instance.addTimingsCallback(record);
      for (var i = 0; i < 6; i++) {
        await tester.fling(
          find.byType(ReorderableListView),
          Offset(0, i.isEven ? -600 : 600),
          1500,
        );
        await Future<void>.delayed(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byType(TrackTile).evaluate().length, lessThan(30));
        expect(tester.takeException(), isNull);
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(timings, isNotEmpty);
      final ui =
          timings.map((t) => t.buildDuration.inMicroseconds / 1000).toList()
            ..sort();
      final raster =
          timings.map((t) => t.rasterDuration.inMicroseconds / 1000).toList()
            ..sort();
      final report = <String, Object>{
        'scenario': 'native-500-chapter-six-flings',
        'logicalWidth': viewport.width,
        'logicalHeight': viewport.height,
        'frames': timings.length,
        'uiP95Ms': ui[((ui.length - 1) * .95).round()],
        'rasterP95Ms': raster[((raster.length - 1) * .95).round()],
        'uiMaxMs': ui.last,
        'rasterMaxMs': raster.last,
        'framesOver16_67Ms': timings
            .where(
              (t) =>
                  t.buildDuration.inMicroseconds > 16667 ||
                  t.rasterDuration.inMicroseconds > 16667,
            )
            .length,
      };
      binding.reportData = report;
      debugPrint('BPLAYER_FRAME_EVIDENCE ${jsonEncode(report)}');
    } finally {
      SchedulerBinding.instance.removeTimingsCallback(record);
      await tester.pumpWidget(const SizedBox.shrink());
      await services.close();
      await directory.delete(recursive: true);
    }
  });
}
