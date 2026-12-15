import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/preferences.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/media_tiles.dart';
import '../../shared/widgets/tide_surface.dart';
import '../downloads/download_controller.dart';
import '../player/player_controller.dart';
import 'library_controller.dart';
import 'like_button.dart';
import 'source_sync_dialog.dart';

class LibraryView extends StatelessWidget {
  const LibraryView({
    super.key,
    required this.library,
    required this.player,
    required this.downloads,
    this.onAlbumOpened,
    this.onBackFromAlbum,
  });
  final LibraryController library;
  final PlayerController player;
  final DownloadController downloads;
  final VoidCallback? onAlbumOpened;
  final VoidCallback? onBackFromAlbum;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final album = library.selected;
      if (album != null) {
        return AlbumView(
          library: library,
          player: player,
          downloads: downloads,
          album: album,
          onBack: onBackFromAlbum,
        );
      }
      return CustomScrollView(
        key: const PageStorageKey('library-albums'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.library,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FilledButton.tonalIcon(
                            onPressed: () async {
                              final name = await askName(
                                context,
                                context.l10n.createAlbum,
                              );
                              if (name != null && context.mounted) {
                                await perform(context, () async {
                                  await library.create(
                                    name.trim().isEmpty
                                        ? context.l10n.untitledAlbum
                                        : name,
                                  );
                                  onAlbumOpened?.call();
                                });
                              }
                            },
                            icon: const Icon(Icons.add),
                            label: Text(context.l10n.newAlbum),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (library.canUseDemo) ...[
                    const SizedBox(height: 24),
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.l10n.meetBplayer,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.l10n.demoHeading,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(context.l10n.demoDescription),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () => perform(context, () async {
                                await library.openDemo(
                                  title: context.l10n.demoAlbum,
                                );
                                onAlbumOpened?.call();
                              }),
                              icon: const Icon(Icons.headphones_rounded),
                              label: Text(context.l10n.openDemo),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!library.hasRegularAlbums)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TideNotice(context.l10n.emptyLibrary),
              ),
            ),
          MediaRows(
            count: library.albums.length,
            itemBuilder: (context, index) {
              final album = library.albums[index];
              return MediaTile(
                key: ValueKey(album.id),
                title: context.albumTitle(album),
                subtitle: Text(
                  context.l10n.localChapterCount(album.tracks.length),
                ),
                cover: album.artwork,
                onOpen: () {
                  library.select(album);
                  onAlbumOpened?.call();
                },
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );
}

class AlbumView extends StatefulWidget {
  const AlbumView({
    super.key,
    required this.library,
    required this.player,
    required this.downloads,
    required this.album,
    this.onBack,
  });
  final LibraryController library;
  final PlayerController player;
  final DownloadController downloads;
  final Album album;
  final VoidCallback? onBack;

  @override
  State<AlbumView> createState() => _AlbumViewState();
}

class _AlbumViewState extends State<AlbumView> {
  final Set<String> _selected = {};
  bool _bulkMode = false;

  LibraryController get library => widget.library;
  PlayerController get player => widget.player;
  DownloadController get downloads => widget.downloads;
  Album get album => widget.album;

  @override
  void didUpdateWidget(AlbumView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album.id != widget.album.id) {
      _bulkMode = false;
      _selected.clear();
    } else {
      _selected.retainAll(widget.album.tracks.map((track) => track.id));
    }
  }

  List<Track> get _selectedTracks => album.tracks
      .where((track) => _selected.contains(track.id))
      .toList(growable: false);

  void _setSelected(String id, bool selected) => setState(() {
    if (selected) {
      _selected.add(id);
    } else {
      _selected.remove(id);
    }
  });

  void _closeBulkMode() => setState(() {
    _bulkMode = false;
    _selected.clear();
  });

  Future<void> _removeSelected(BuildContext context) async {
    final ids = _selected
        .where(downloads.items.containsKey)
        .toList(growable: false);
    if (ids.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.removeSelectedDownloads),
        content: Text(context.l10n.removeSelectedDownloadsQuestion(ids.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.removeDownload),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await perform(context, () => downloads.removeAll(ids));
    if (mounted) _closeBulkMode();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([player, downloads]),
    builder: (context, _) {
      final compactLargeText =
          MediaQuery.sizeOf(context).width < 600 &&
          MediaQuery.textScalerOf(context).scale(1) >= 1.8;
      final header = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (library.syncingSource)
            LinearProgressIndicator(
              semanticsLabel: context.l10n.sourceSyncPreview,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 16, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: context.l10n.backToLibrary,
                  onPressed: widget.onBack ?? () => library.select(null),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(
                  child: Text(
                    context.albumTitle(album),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (!album.isLike)
                  PopupMenuButton<String>(
                    tooltip: context.l10n.albumOptions,
                    onSelected: (action) async {
                      if (action == 'source-sync') {
                        await perform(context, () async {
                          final preview = await library.previewSourceSync(
                            album,
                          );
                          if (context.mounted) {
                            await previewAlbumSource(context, library, preview);
                          }
                        });
                      } else if (action == 'rename') {
                        final name = await askName(
                          context,
                          context.l10n.renameAlbum,
                          initial: album.title,
                        );
                        if (name != null && context.mounted) {
                          await perform(
                            context,
                            () => library.update(
                              album.copyWith(
                                title: name.trim().isEmpty
                                    ? context.l10n.untitledAlbum
                                    : name,
                              ),
                            ),
                          );
                        }
                      } else if (action == 'delete') {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(context.l10n.deleteAlbumQuestion),
                            content: Text(context.l10n.deleteAlbumDescription),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: Text(context.l10n.cancel),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: Text(context.l10n.delete),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true && context.mounted) {
                          await perform(
                            context,
                            () => player.removeAlbum(
                              album.id,
                              () => library.remove(album),
                            ),
                          );
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'source-sync',
                        enabled:
                            album.provenance != null &&
                            library.canSyncSource &&
                            !library.syncingSource,
                        child: Text(
                          album.provenance == null
                              ? context.l10n.sourceSyncUnavailable
                              : context.l10n.sourceSyncPreview,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(context.l10n.renameAlbum),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(context.l10n.deleteAlbum),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!compactLargeText &&
                    MediaQuery.sizeOf(context).width >= 600)
                  AlbumArtwork(cover: album.artwork, size: 56),
                FilledButton.icon(
                  onPressed: album.tracks.isEmpty || player.loading
                      ? null
                      : () => perform(context, () => player.startAlbum(album)),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(context.l10n.playAlbum),
                ),
                if (!_bulkMode)
                  OutlinedButton.icon(
                    onPressed: downloads.canSaveAlbum(album)
                        ? () =>
                              perform(context, () => downloads.saveAlbum(album))
                        : null,
                    icon: const Icon(Icons.download_outlined),
                    label: Text(context.l10n.downloadAlbum),
                  ),
                BulkSelectionToolbar(
                  active: _bulkMode,
                  selectedCount: _selected.length,
                  totalCount: album.tracks.length,
                  onBegin: () => setState(() => _bulkMode = true),
                  onClose: _closeBulkMode,
                  onSelectAll: () => setState(
                    () =>
                        _selected.addAll(album.tracks.map((track) => track.id)),
                  ),
                  onClear: () => setState(_selected.clear),
                  canPrimaryAction: _selectedTracks.any(
                    (track) =>
                        downloads.canSaveAudio(track) &&
                        downloads.items[track.id]?.state != DownloadState.ready,
                  ),
                  canRemove: _selected.any(downloads.items.containsKey),
                  primaryActionLabel: context.l10n.downloadSelected,
                  onPrimaryAction: () {
                    final tracks = _selectedTracks;
                    _closeBulkMode();
                    unawaited(
                      perform(context, () => downloads.saveTracks(tracks)),
                    );
                  },
                  onRemove: () => unawaited(_removeSelected(context)),
                ),
                Text(
                  MediaLayoutScope.of(context) == MediaLayout.gallery
                      ? context.l10n.localChapterCount(album.tracks.length)
                      : context.l10n.reorderChapterCount(album.tracks.length),
                ),
              ],
            ),
          ),
        ],
      );
      if (album.tracks.isEmpty) {
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: header),
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.library_music,
                title: context.l10n.emptyAlbum,
                message: album.isLike
                    ? context.l10n.emptyLikeHelp
                    : player.albumId == album.id &&
                          player.retainingAlbumSnapshot
                    ? '${context.l10n.sourceSyncPlayingSnapshot}\n\n${context.l10n.emptyAlbumHelp}'
                    : context.l10n.emptyAlbumHelp,
              ),
            ),
          ],
        );
      }
      final gallery = MediaLayoutScope.of(context) == MediaLayout.gallery;
      final listHeader = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          if (player.albumId == album.id && player.retainingAlbumSnapshot)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(context.l10n.sourceSyncPlayingSnapshot),
            ),
        ],
      );
      Future<void> reorder(int oldIndex, int newIndex) async {
        final tracks = [...album.tracks];
        tracks.insert(newIndex, tracks.removeAt(oldIndex));
        await library.update(album.copyWith(tracks: tracks));
      }

      Widget buildChapter(BuildContext context, int index) {
        final track = album.tracks[index];
        final play = player.loading
            ? null
            : () => perform(context, () => player.startAlbum(album, at: index));
        final selected = _selected.contains(track.id);
        final compact = !gallery && MediaQuery.sizeOf(context).width < 600;
        final playButton = IconButton(
          tooltip: context.l10n.playTrack(context.trackTitle(track)),
          onPressed: play,
          style: compact
              ? IconButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                )
              : null,
          icon: const Icon(Icons.play_arrow_rounded),
        );
        return MediaTile(
          coverAction: compact && !_bulkMode ? playButton : null,
          key: gallery ? ValueKey(track.id) : null,
          title: context.trackTitle(track),
          cover: track.cover,
          duration: track.duration > Duration.zero
              ? clock(track.duration)
              : null,
          subtitle: Text(
            context.trackAuthor(track),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onOpen: _bulkMode ? () => _setSelected(track.id, !selected) : play,
          selected: _bulkMode && selected,
          selectionControl: _bulkMode
              ? Checkbox(
                  value: selected,
                  onChanged: (value) => _setSelected(track.id, value ?? false),
                )
              : null,
          actions: [
            if (!_bulkMode) ...[
              if (!compact) playButton,
              LikeButton(library: library, track: track),
              PopupMenuButton<String>(
                tooltip: context.l10n.chapterOptions,
                onSelected: (value) => perform(context, () async {
                  if (value == 'save') {
                    await downloads.save(track);
                  } else if (value == 'earlier' || value == 'later') {
                    await reorder(index, index + (value == 'earlier' ? -1 : 1));
                  } else {
                    await library.update(
                      album.copyWith(
                        tracks: album.tracks
                            .where((t) => t.id != track.id)
                            .toList(),
                      ),
                    );
                  }
                }),
                itemBuilder: (_) => [
                  if (gallery && index > 0)
                    PopupMenuItem(
                      value: 'earlier',
                      child: Text(context.l10n.moveChapterEarlier),
                    ),
                  if (gallery && index + 1 < album.tracks.length)
                    PopupMenuItem(
                      value: 'later',
                      child: Text(context.l10n.moveChapterLater),
                    ),
                  PopupMenuItem(
                    value: 'save',
                    enabled:
                        track.kind != SourceKind.local ||
                        downloads.canSaveAudio(track),
                    child: Text(
                      track.kind == SourceKind.local &&
                              !downloads.canSaveAudio(track)
                          ? context.l10n.localAudioExtractionUnavailable
                          : track.kind == SourceKind.bilibili
                          ? downloads.canSaveAudio(track)
                                ? context.l10n.saveAudioOffline
                                : context.l10n.offlineRights
                          : context.l10n.saveOffline,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'remove',
                    child: Text(context.l10n.removeFromAlbum),
                  ),
                ],
              ),
              if (!gallery)
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(
                      Icons.drag_handle,
                      semanticLabel: context.l10n.reorderChapter,
                    ),
                  ),
                ),
            ],
          ],
        );
      }

      if (gallery) {
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: listHeader),
            MediaRows(count: album.tracks.length, itemBuilder: buildChapter),
          ],
        );
      }
      return ReorderableListView.builder(
        header: listHeader,
        itemCount: album.tracks.length,
        buildDefaultDragHandles: false,
        onReorderItem: (oldIndex, newIndex) =>
            perform(context, () => reorder(oldIndex, newIndex)),
        itemBuilder: (context, index) => Padding(
          key: ValueKey(album.tracks[index].id),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: buildChapter(context, index),
        ),
      );
    },
  );
}
