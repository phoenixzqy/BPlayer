import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';
import 'playback_mode_button.dart';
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
          isThreeLine: player.errorMessage != null,
          leading: AlbumArtwork(size: 42, cover: track.cover),
          title: Text(
            context.trackTitle(track),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            player.errorMessage != null
                ? context.message(player.errorMessage!)
                : player.loading
                ? context.l10n.preparingAudio
                : player.buffering
                ? context.l10n.bufferingAudio
                : context.l10n.playingRate(player.rate),
            maxLines: player.errorMessage == null ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: player.errorMessage == null
                ? null
                : TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          onTap: onExpand,
          trailing: IconButton(
            tooltip: player.isPlaying ? context.l10n.pause : context.l10n.play,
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
        return EmptyState(
          icon: Icons.headphones_rounded,
          title: context.l10n.nextChapterHeading,
          message: context.l10n.chooseChapter,
        );
      }
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            context.l10n.nowPlayingHeading,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 20),
          if (showArtwork) ...[
            Center(child: AlbumArtwork(size: 160, cover: track.cover)),
            const SizedBox(height: 24),
          ],
          Text(
            context.trackTitle(track),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            '${context.sourceLabel(track.kind)} · ${context.trackAuthor(track)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          if (player.loading || player.buffering)
            LinearProgressIndicator(
              semanticsLabel: player.loading
                  ? context.l10n.preparingAudio
                  : context.l10n.bufferingAudio,
            ),
          if (player.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                context.message(player.errorMessage!),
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
                tooltip: context.l10n.previousChapter,
                onPressed: () => perform(context, player.previous),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              IconButton(
                tooltip: context.l10n.rewind,
                onPressed: () => perform(context, () => player.skip(-15)),
                icon: const Icon(Icons.replay_rounded),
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
                  semanticLabel: player.isPlaying
                      ? context.l10n.pause
                      : context.l10n.play,
                ),
              ),
              IconButton(
                tooltip: context.l10n.forward,
                onPressed: () => perform(context, () => player.skip(15)),
                icon: const Icon(Icons.fast_forward_rounded),
              ),
              IconButton(
                tooltip: context.l10n.nextChapter,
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
              PlaybackModeButton(
                value: player.mode,
                enabled: !player.loading,
                onChanged: (mode) =>
                    perform(context, () => player.setMode(mode)),
              ),
              PopupMenuButton<double>(
                tooltip: context.l10n.playbackSpeed,
                initialValue: player.rate,
                onSelected: (v) => perform(context, () => player.setRate(v)),
                itemBuilder: (_) => [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
                    .map(
                      (v) => PopupMenuItem(
                        value: v,
                        child: Text(context.l10n.speedValue(v)),
                      ),
                    )
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(context.l10n.speedLabel(player.rate)),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: context.l10n.sleepTimer,
                onSelected: (v) =>
                    player.sleep(v == 0 ? null : Duration(minutes: v)),
                itemBuilder: (_) => [0, 5, 15, 30, 60]
                    .map(
                      (v) => PopupMenuItem(
                        value: v,
                        child: Text(
                          v == 0 ? context.l10n.off : context.l10n.minutes(v),
                        ),
                      ),
                    )
                    .toList(),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    player.sleepUntil == null
                        ? context.l10n.sleepTimer
                        : context.l10n.sleepUntil(player.sleepUntil!),
                  ),
                ),
              ),
              IconButton(
                tooltip: context.l10n.addBookmark,
                onPressed: () => perform(context, () async {
                  await player.bookmark(
                    label: context.l10n.bookmarkAt(
                      clock(player.position.value),
                    ),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(context.l10n.bookmarkSaved)),
                    );
                  }
                }),
                icon: const Icon(Icons.bookmark_add_outlined),
              ),
              IconButton(
                tooltip: context.l10n.savedBookmarks,
                onPressed: () => perform(context, () async {
                  final bookmarks = await player.repository.bookmarks(track.id);
                  if (!context.mounted) return;
                  await showModalBottomSheet<void>(
                    context: context,
                    builder: (context) => SafeArea(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          ListTile(title: Text(context.l10n.bookmarks)),
                          if (bookmarks.isEmpty)
                            ListTile(title: Text(context.l10n.noBookmarks)),
                          ...bookmarks.map(
                            (b) => ListTile(
                              title: Text(
                                b.label.isEmpty
                                    ? context.l10n.bookmarkAt(clock(b.position))
                                    : b.label,
                              ),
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
            context.l10n.upNext(player.queue.length),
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
                    context.trackTitle(entry.value),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () =>
                      perform(context, () => player.selectChapter(entry.key)),
                ),
              ),
          if (player.queue.length - player.index > 12)
            Text(context.l10n.moreChapters),
        ],
      );
    },
  );
}
