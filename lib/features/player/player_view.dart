import 'package:flutter/material.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';
import 'seek_control.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.player, required this.onExpand});
  final PlayerController player;
  final VoidCallback onExpand;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final track = player.current;
      if (track == null) return const SizedBox.shrink();
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: ListTile(
          leading: const AlbumArtwork(size: 42),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            player.loading
                ? 'Preparing audio…'
                : 'Now playing · ${player.rate}×',
            maxLines: 1,
          ),
          onTap: onExpand,
          trailing: IconButton(
            tooltip: player.isPlaying ? 'Pause' : 'Play',
            onPressed: () => perform(context, player.toggle),
            icon: Icon(
              player.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
        ),
      );
    },
  );
}

class PlayerView extends StatelessWidget {
  const PlayerView({super.key, required this.player, this.showArtwork = true});
  final PlayerController player;
  final bool showArtwork;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final track = player.current;
      if (track == null) {
        return const EmptyState(
          icon: Icons.headphones_rounded,
          title: 'Your next chapter',
          message: 'Choose a chapter from your library to start listening.',
        );
      }
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('NOW PLAYING', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 20),
          if (showArtwork) ...[
            const Center(child: AlbumArtwork(size: 160)),
            const SizedBox(height: 24),
          ],
          Text(track.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            '${track.kind.name.toUpperCase()} · ${track.author}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          if (player.loading) const LinearProgressIndicator(),
          if (player.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                player.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          SeekControl(player: player),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous chapter',
                onPressed: () => perform(context, player.previous),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              IconButton(
                tooltip: 'Rewind 15 seconds',
                onPressed: () => perform(context, () => player.skip(-15)),
                icon: const Icon(Icons.replay_10_rounded),
              ),
              FilledButton.tonal(
                onPressed: player.loading
                    ? null
                    : () => perform(context, player.toggle),
                style: FilledButton.styleFrom(minimumSize: const Size(72, 64)),
                child: Icon(
                  player.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 36,
                  semanticLabel: player.isPlaying ? 'Pause' : 'Play',
                ),
              ),
              IconButton(
                tooltip: 'Forward 15 seconds',
                onPressed: () => perform(context, () => player.skip(15)),
                icon: const Icon(Icons.forward_10_rounded),
              ),
              IconButton(
                tooltip: 'Next chapter',
                onPressed: () => perform(context, player.next),
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              PopupMenuButton<double>(
                tooltip: 'Playback speed',
                initialValue: player.rate,
                onSelected: (v) => perform(context, () => player.setRate(v)),
                itemBuilder: (_) => [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
                    .map((v) => PopupMenuItem(value: v, child: Text('$v×')))
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text('${player.rate}× Speed'),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: 'Sleep timer',
                onSelected: (v) =>
                    player.sleep(v == 0 ? null : Duration(minutes: v)),
                itemBuilder: (_) => [0, 5, 15, 30, 60]
                    .map(
                      (v) => PopupMenuItem(
                        value: v,
                        child: Text(v == 0 ? 'Off' : '$v minutes'),
                      ),
                    )
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    player.sleepUntil == null ? 'Sleep timer' : 'Sleep set',
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Add bookmark',
                onPressed: () => perform(context, () async {
                  await player.bookmark();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Bookmark saved')),
                    );
                  }
                }),
                icon: const Icon(Icons.bookmark_add_outlined),
              ),
              IconButton(
                tooltip: 'Saved bookmarks',
                onPressed: () => perform(context, () async {
                  final bookmarks = await player.repository.bookmarks(track.id);
                  if (!context.mounted) return;
                  await showModalBottomSheet<void>(
                    context: context,
                    builder: (context) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          const ListTile(title: Text('Bookmarks')),
                          if (bookmarks.isEmpty)
                            const ListTile(title: Text('No bookmarks yet')),
                          ...bookmarks.map(
                            (b) => ListTile(
                              title: Text(b.label),
                              trailing: Text(clock(b.position)),
                              onTap: () {
                                Navigator.pop(context);
                                perform(context, () => player.seek(b.position));
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                icon: const Icon(Icons.bookmarks_outlined),
              ),
            ],
          ),
          const Divider(height: 32),
          Text(
            'UP NEXT · ${player.queue.length} chapters',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          ...player.queue
              .asMap()
              .entries
              .skip(player.index)
              .take(12)
              .map(
                (entry) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  selected: entry.key == player.index,
                  leading: Icon(
                    entry.key == player.index
                        ? Icons.graphic_eq
                        : Icons.queue_music,
                  ),
                  title: Text(
                    entry.value.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => perform(
                    context,
                    () => player.start(player.queue, entry.key),
                  ),
                ),
              ),
          if (player.queue.length - player.index > 12)
            const Text('More chapters follow automatically.'),
        ],
      );
    },
  );
}
