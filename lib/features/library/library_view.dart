import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../shared/widgets/common.dart';
import '../downloads/download_controller.dart';
import '../player/player_controller.dart';
import 'library_controller.dart';

class LibraryView extends StatelessWidget {
  const LibraryView({
    super.key,
    required this.library,
    required this.player,
    required this.downloads,
    required this.onDiscover,
  });
  final LibraryController library;
  final PlayerController player;
  final DownloadController downloads;
  final VoidCallback onDiscover;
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
        );
      }
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'A little space to listen.',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text('Your library. Your pace. One chapter at a time.'),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => perform(context, library.importFiles),
                        icon: const Icon(Icons.audio_file_outlined),
                        label: const Text('Import audio'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onDiscover,
                        icon: const Icon(Icons.add_link),
                        label: const Text('Discover'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final name = await askName(context, 'Create album');
                          if (name != null && context.mounted) {
                            await perform(context, () async {
                              await library.create(name);
                            });
                          }
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('New album'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'MEET BPLAYER',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Try the original audio demo',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Three original narrated chapters. Real audio, no account, no network. Demo is always explicit.',
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: () => perform(context, library.openDemo),
                            icon: const Icon(Icons.headphones_rounded),
                            label: const Text('Open demo album'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'YOUR ALBUMS · ${library.albums.length}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ),
          ),
          if (library.albums.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Your library is ready for its first chapter. Import your own audio or choose the demo above.',
                ),
              ),
            ),
          SliverList.builder(
            itemCount: library.albums.length,
            itemBuilder: (context, index) {
              final album = library.albums[index];
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(14),
                    leading: AlbumArtwork(index: index),
                    title: Text(
                      album.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${album.tracks.length} chapters · Local album',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => library.select(album),
                  ),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );
}

class AlbumView extends StatelessWidget {
  const AlbumView({
    super.key,
    required this.library,
    required this.player,
    required this.downloads,
    required this.album,
  });
  final LibraryController library;
  final PlayerController player;
  final DownloadController downloads;
  final Album album;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 0),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Back to library',
              onPressed: () => library.select(null),
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: Text(
                album.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Album options',
              onSelected: (action) async {
                if (action == 'rename') {
                  final name = await askName(
                    context,
                    'Rename album',
                    initial: album.title,
                  );
                  if (name != null && context.mounted) {
                    await perform(
                      context,
                      () => library.update(album.copyWith(title: name)),
                    );
                  }
                } else if (action == 'delete') {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Delete this album?'),
                      content: const Text(
                        'Original audio files are not removed. Offline copies can be removed in Offline.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true && context.mounted) {
                    await perform(context, () => library.remove(album));
                  }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'rename', child: Text('Rename album')),
                PopupMenuItem(value: 'delete', child: Text('Delete album')),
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
            FilledButton.icon(
              onPressed: album.tracks.isEmpty
                  ? null
                  : () => perform(context, () => player.start(album.tracks, 0)),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play album'),
            ),
            Text('${album.tracks.length} chapters · Drag to reorder'),
          ],
        ),
      ),
      if (album.tracks.isEmpty)
        const Expanded(
          child: EmptyState(
            icon: Icons.library_music,
            title: 'An open chapter',
            message:
                'Use Discover to preview tracks and merge them into this album.',
          ),
        ),
      if (album.tracks.isNotEmpty)
        Expanded(
          child: ReorderableListView.builder(
            itemCount: album.tracks.length,
            buildDefaultDragHandles: false,
            onReorderItem: (oldIndex, newIndex) => perform(context, () async {
              final tracks = [...album.tracks];
              tracks.insert(newIndex, tracks.removeAt(oldIndex));
              await library.update(album.copyWith(tracks: tracks));
            }),
            itemBuilder: (context, index) {
              final track = album.tracks[index];
              return TrackTile(
                key: ValueKey(track.id),
                track: track,
                onPlay: () =>
                    perform(context, () => player.start(album.tracks, index)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: 'Chapter options',
                      onSelected: (value) => perform(context, () async {
                        if (value == 'save') {
                          await downloads.save(track);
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
                        PopupMenuItem(
                          value: 'save',
                          child: Text(
                            track.kind == SourceKind.bilibili
                                ? 'Offline unavailable (rights)'
                                : 'Save offline',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Remove from album'),
                        ),
                      ],
                    ),
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(
                          Icons.drag_handle,
                          semanticLabel: 'Drag to reorder chapter',
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
    ],
  );
}
