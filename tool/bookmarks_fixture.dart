import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/core/models.dart';
import 'package:bplayer/features/player/bookmarks_sheet.dart';
import 'package:bplayer/infrastructure/demo/demo_catalog.dart';
import 'package:flutter/material.dart';

import '../test/support/app_fixture.dart';
import 'native_capture.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = fixture();
  const album = Album(
    id: 'bookmark-fixture',
    title: 'The quiet station · DEMO',
    tracks: DemoCatalog.decoderTracks,
  );
  await services.repository.saveAlbum(album);
  await services.library.load();
  await services.player.startAlbum(album);
  await services.player.seek(const Duration(minutes: 7, seconds: 12));
  await services.player.bookmark(label: 'A quiet beginning · 山间故事');
  await services.player.seek(const Duration(minutes: 9, seconds: 30));
  await services.player.bookmark(label: '');
  await services.player.pause();
  final bookmarks = await services.player.bookmarks(
    services.player.current!.id,
  );
  var scheduled = false;
  runApp(
    NativeCapture(
      child: Builder(
        builder: (context) {
          if (!scheduled) {
            scheduled = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              BuildContext? playerContext;
              void visit(Element element) {
                if (element.widget is Scaffold) playerContext = element;
                element.visitChildren(visit);
              }

              context.visitChildElements(visit);
              final target = playerContext;
              if (target == null) {
                throw StateError('Bookmark fixture player is unavailable.');
              }
              showModalBottomSheet<void>(
                context: target,
                builder: (sheetContext) => BookmarksSheet(
                  bookmarks: bookmarks,
                  onDelete: services.player.deleteBookmark,
                  onSeek: (position) {
                    Navigator.pop(sheetContext);
                    services.player.seek(position);
                  },
                ),
              );
            });
          }
          return BPlayerApp(
            services: services,
            initialDestination: AppDestination.player,
          );
        },
      ),
    ),
  );
}
