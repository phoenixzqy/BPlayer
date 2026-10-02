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
  const scrolled = bool.fromEnvironment('BPLAYER_BOOKMARK_SCROLLED');
  if (scrolled) {
    for (var index = 0; index < 40; index++) {
      await services.player.bookmark(
        label: 'Bookmark $index · 山间的声音 Long bookmark title',
      );
    }
  }
  await services.player.pause();
  final bookmarks = await services.player.bookmarks(
    services.player.current!.id,
  );
  var scheduled = false;
  const deletionFailure = bool.fromEnvironment(
    'BPLAYER_BOOKMARK_DELETE_FAILURE',
  );
  var failureTriggered = false;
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
                builder: (sheetContext) => Builder(
                  builder: (context) {
                    if (deletionFailure && !failureTriggered) {
                      failureTriggered = true;
                      WidgetsBinding.instance.addPostFrameCallback((_) async {
                        if (scrolled) {
                          void scroll(Element element) {
                            if (element.widget is Scrollable) {
                              final state =
                                  (element as StatefulElement).state
                                      as ScrollableState;
                              state.position.jumpTo(1600);
                            }
                            element.visitChildren(scroll);
                          }

                          context.visitChildElements(scroll);
                          await WidgetsBinding.instance.endOfFrame;
                          if (!context.mounted) return;
                        }
                        var pressed = false;
                        void visit(Element element) {
                          if (pressed) return;
                          final widget = element.widget;
                          if (widget is IconButton &&
                              widget.icon is Icon &&
                              (widget.icon as Icon).icon ==
                                  Icons.delete_outline_rounded) {
                            final box =
                                element.findRenderObject()! as RenderBox;
                            final sheet =
                                context.findRenderObject()! as RenderBox;
                            final center = box.localToGlobal(
                              box.size.center(Offset.zero),
                            );
                            final bounds =
                                sheet.localToGlobal(Offset.zero) & sheet.size;
                            if (!bounds.contains(center)) return;
                            pressed = true;
                            widget.onPressed?.call();
                            return;
                          }
                          element.visitChildren(visit);
                        }

                        context.visitChildElements(visit);
                      });
                    }
                    return BookmarksSheet(
                      bookmarks: bookmarks,
                      onDelete: deletionFailure
                          ? (_) async {
                              throw const AppFailure.localized(
                                MessageKey.operationFailed,
                              );
                            }
                          : services.player.deleteBookmark,
                      onSeek: (position) {
                        Navigator.pop(sheetContext);
                        services.player.seek(position);
                      },
                    );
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
