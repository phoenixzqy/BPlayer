import 'dart:io';
import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/app/services.dart';
import 'package:bplayer/features/downloads/download_controller.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/infrastructure/playback/media_kit_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'real native decoder, seek, speed, next, offline and restart resume',
    (tester) async {
      MediaKit.ensureInitialized();
      final directory = Directory('build/native-playback-evidence');
      if (await directory.exists()) await directory.delete(recursive: true);
      await directory.create(recursive: true);
      var services = await AppServices.create(dataDirectory: directory);
      final nativeErrors = <String>[];
      final errorSubscription = services.player.engine.errors.listen(
        nativeErrors.add,
      );
      await services.library.create('Native demo', DemoCatalog.tracks);
      await tester.pumpWidget(BPlayerApp(services: services));
      await tester.pumpAndSettle();
      await services.player.start(DemoCatalog.tracks, 0);
      for (
        var i = 0;
        i < 40 && services.player.position.value.inMilliseconds < 500;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(services.player.error, isNull, reason: nativeErrors.join('\n'));
      expect(services.player.isPlaying, isTrue);
      expect(services.player.position.value.inMilliseconds, greaterThan(500));
      expect(
        services.player.duration.value.inMilliseconds,
        closeTo(DemoCatalog.tracks.first.duration.inMilliseconds, 100),
      );
      await services.player.seek(const Duration(seconds: 8));
      await services.player.setRate(1.5);
      await tester.pump(const Duration(milliseconds: 500));
      expect(services.player.position.value.inSeconds, greaterThanOrEqualTo(8));
      await services.player.next();
      expect(services.player.current!.id, DemoCatalog.tracks[1].id);
      await services.downloads.save(DemoCatalog.tracks[1]);
      expect(
        services.downloads.items[DemoCatalog.tracks[1].id]!.state,
        DownloadState.ready,
      );
      await services.player.seek(const Duration(seconds: 12));
      await services.player.toggle();
      await services.player.persist();
      await tester.pumpWidget(const SizedBox.shrink());
      await errorSubscription.cancel();
      await services.close();
      await Directory('${directory.path}/demo').delete(recursive: true);
      services = await AppServices.create(dataDirectory: directory);
      expect(services.library.albums, isNotEmpty);
      expect(services.player.current!.id, DemoCatalog.tracks[1].id);
      expect(
        services.player.position.value.inSeconds,
        greaterThanOrEqualTo(12),
      );
      expect(services.player.isPlaying, isFalse);
      await services.player.toggle();
      final resumedPosition = services.player.position.value;
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(services.player.isPlaying, isTrue);
      expect(services.player.error, isNull);
      expect(services.player.position.value, greaterThan(resumedPosition));
      expect(
        (services.player.engine as MediaKitEngine)
            .player
            .state
            .playlist
            .medias
            .single
            .uri,
        contains('offline'),
      );
      await services.close();
      await directory.delete(recursive: true);
    },
  );
}
