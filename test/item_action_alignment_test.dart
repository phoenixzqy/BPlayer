import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/discovery/discovery_controller.dart';
import 'package:bplayer/features/discovery/discovery_view.dart';
import 'package:bplayer/features/library/library_view.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:bplayer/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_fixture.dart';
import 'support/video_fakes.dart';

const _track = Track(
  id: 'alignment-demo',
  title: 'A long chapter title / 很长的中文章节标题',
  author: 'A long author name / 很长的中文作者名称',
  kind: SourceKind.demo,
  source: 'alignment.wav',
);

class _PreviewCatalog extends DemoCatalog {
  @override
  Future<List<Track>> importSource(String source) async => [_track];
}

void main() {
  for (final size in [
    const Size(360, 800),
    const Size(390, 844),
    const Size(700, 900),
    const Size(1280, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      for (final direction in TextDirection.values) {
        for (final preview in [true, false]) {
          testWidgets('${preview ? 'Preview' : 'Album'} actions at $size, '
              '$scale, $direction', (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final services = fixture(
              demoLibrary: false,
              engine: FakeVideoEngine(),
              playbackResolver: FakeModeResolver(),
              videoOutput: FakeVideoOutput(),
            );
            final discovery = DiscoveryController(live: _PreviewCatalog());
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox.shrink());
              discovery.dispose();
              await services.close();
            });
            await services.library.load();
            final album = await services.library.create('Album', [_track]);
            await discovery.import('demo');
            await tester.pumpWidget(
              MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: Directionality(
                    textDirection: direction,
                    child: child!,
                  ),
                ),
                home: Scaffold(
                  body: preview
                      ? DiscoveryView(
                          discovery: discovery,
                          library: services.library,
                          player: services.player,
                          onImported: () {},
                        )
                      : AlbumView(
                          library: services.library,
                          player: services.player,
                          downloads: services.downloads,
                          album: album,
                        ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final heart = find.byKey(const ValueKey('like-alignment-demo'));
            await tester.scrollUntilVisible(
              heart,
              150,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            final tile = find.ancestor(
              of: heart,
              matching: find.byType(ListTile),
            );
            final lastAction = preview
                ? find.descendant(
                    of: tile,
                    matching: find.byKey(
                      const ValueKey('preview-video-alignment-demo'),
                    ),
                  )
                : find.byType(ReorderableDragStartListener);
            final tileRect = tester.getRect(tile);
            final actionRect = tester.getRect(lastAction);
            expect(
              direction == TextDirection.ltr
                  ? tileRect.right - actionRect.right
                  : actionRect.left - tileRect.left,
              closeTo(preview ? 24 : 16, 0.01),
            );
            if (preview || size.width < 600) {
              expect(
                actionRect.top,
                greaterThanOrEqualTo(
                  tester.getRect(find.text(_track.title)).bottom,
                ),
              );
            } else {
              expect(actionRect.center.dy, closeTo(tileRect.center.dy, 0.01));
            }
            expect(tester.getSize(heart).width, greaterThanOrEqualTo(48));
            expect(tester.getSize(heart).height, greaterThanOrEqualTo(48));
            await tester.tap(heart);
            await tester.pumpAndSettle();
            expect(services.library.isLiked(_track), isTrue);
            if (preview) {
              await tester.tap(find.byType(Checkbox));
              await tester.pumpAndSettle();
              expect(discovery.selected, isEmpty);
              await tester.tap(
                find.descendant(
                  of: tile,
                  matching: find.byKey(
                    const ValueKey('preview-audio-alignment-demo'),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(services.player.current?.id, _track.id);
            } else {
              await tester.tap(find.byTooltip('Chapter options'));
              await tester.pumpAndSettle();
              expect(find.text('Remove from album'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  }
}
