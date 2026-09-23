import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/artwork.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/library/library_controller.dart';
import 'package:bplayer/features/player/player_view.dart';
import 'package:bplayer/infrastructure/artwork/bilibili_artwork.dart';
import 'package:bplayer/shared/widgets/artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/fakes.dart';

class _CountingLibrary extends MemoryLibrary {
  int saves = 0;
  @override
  Future<void> saveAlbum(Album album) async {
    saves++;
    await super.saveAlbum(album);
  }
}

void main() {
  test('imported cover and chapters are saved as one album snapshot', () async {
    final repository = _CountingLibrary();
    final library = LibraryController(repository, FakePicker());
    final cover = CoverUri.parse('https://i0.hdslb.com/bfs/archive/cover.jpg');
    final album = await library.create('A collection', [], cover);
    expect(repository.saves, 1);
    expect(album.cover, cover);
    expect((await repository.loadAlbums()).single.cover, cover);
    library.dispose();
  });

  testWidgets(
    'app installs its artwork provider and preserves an injected scope',
    (tester) async {
      // Drain artwork in the same real-async zone that owns its operation queue.
      final (production, injected) = (await tester.runAsync(
        () async => (BilibiliArtwork(), BilibiliArtwork()),
      ))!;
      final services = fixture(artwork: production);
      await tester.pumpWidget(BPlayerApp(services: services));
      expect(
        ArtworkScope.maybeOf(tester.element(find.byType(AppShell))),
        same(production),
      );
      await tester.pumpWidget(
        ArtworkScope(
          provider: injected,
          child: BPlayerApp(services: services),
        ),
      );
      expect(
        ArtworkScope.maybeOf(tester.element(find.byType(AppShell))),
        same(injected),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
      injected.dispose();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'buffering remains visible without losing the chapter or controls',
    (tester) async {
      final services = fixture();
      final engine = services.player.engine as FakeEngine;
      await services.player.start([
        const Track(
          id: 'buffer',
          title: 'A streaming chapter',
          kind: SourceKind.local,
          source: 'fixture.wav',
        ),
      ], 0);
      await tester.pumpWidget(
        BPlayerApp(
          services: services,
          initialDestination: AppDestination.player,
        ),
      );
      engine.bufferingController.add(true);
      await tester.pump();
      expect(services.player.loading, isFalse);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('A streaming chapter'), findsWidgets);
      expect(find.byType(PlayerView), findsOneWidget);
      engine.bufferingController.add(false);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
