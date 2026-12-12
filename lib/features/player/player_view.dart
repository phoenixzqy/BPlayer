import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/tide_surface.dart';
import 'player_controller.dart';
import 'playback_mode_button.dart';
import 'seek_control.dart';
import 'bookmarks_sheet.dart';
import '../../core/media.dart';
import 'video_panel.dart';
import '../library/library_controller.dart';
import '../library/like_button.dart';

class _StageLabel extends StatelessWidget {
  const _StageLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: Theme.of(context).textTheme.labelLarge?.copyWith(
      color: const Color(0xffcce4dc),
      letterSpacing: 1.3,
    ),
  );
}

class _StageTitle extends StatelessWidget {
  const _StageTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(
      context,
    ).textTheme.headlineSmall?.copyWith(color: const Color(0xfff3fff8)),
  );
}

class CoverPlaybackButton extends StatelessWidget {
  const CoverPlaybackButton({
    super.key,
    required this.player,
    required this.size,
  });
  final PlayerController player;
  final double size;

  @override
  Widget build(BuildContext context) {
    final onTap = player.loading ? null : () => perform(context, player.toggle);
    final label = player.isPlaying
        ? context.l10n.coverPlaybackPause
        : context.l10n.coverPlaybackPlay;
    return Semantics(
      container: true,
      button: true,
      enabled: !player.loading,
      label: label,
      hint: context.l10n.coverPlaybackHint,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('cover-playback'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: AlbumArtwork(size: size, cover: player.current?.cover),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.player,
    required this.onExpand,
    this.library,
  });
  final PlayerController player;
  final LibraryController? library;
  final VoidCallback onExpand;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final track = player.current;
      if (track == null) return const SizedBox.shrink();
      return TidePanel(
        radius: 16,
        child: ListTile(
          isThreeLine: player.errorMessage != null,
          leading: MediaQuery.sizeOf(context).width < 600
              ? CoverPlaybackButton(player: player, size: 42)
              : AlbumArtwork(size: 42, cover: track.cover),
          title: Text(
            context.trackTitle(track),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            player.errorMessage != null
                ? context.message(player.errorMessage!)
                : player.loading
                ? player.mediaMode == MediaMode.video
                      ? context.l10n.videoLoading
                      : context.l10n.preparingAudio
                : player.buffering
                ? player.mediaMode == MediaMode.video
                      ? context.l10n.videoBuffering
                      : context.l10n.bufferingAudio
                : player.playbackLocation == null
                ? context.l10n.playingRate(player.rate)
                : context.l10n.playingRateFrom(
                    player.rate,
                    player.playbackLocation == PlaybackLocation.offline
                        ? context.l10n.playbackOffline
                        : context.l10n.playbackStreaming,
                  ),
            maxLines: player.errorMessage == null ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: player.errorMessage == null
                ? null
                : TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          onTap: onExpand,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (library != null) LikeButton(library: library!, track: track),
              IconButton(
                tooltip: player.isPlaying
                    ? context.l10n.pause
                    : context.l10n.play,
                onPressed: player.loading
                    ? null
                    : () => perform(context, player.toggle),
                icon: Icon(
                  player.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class PlayerView extends StatelessWidget {
  const PlayerView({
    super.key,
    required this.player,
    this.showArtwork = true,
    this.initialVideoFullscreen = false,
    this.onQueue,
    this.allowVideo = true,
    this.library,
    this.showcase = false,
  });
  final PlayerController player;
  final LibraryController? library;
  final bool showArtwork;
  final bool initialVideoFullscreen;
  final VoidCallback? onQueue;
  final bool allowVideo;
  final bool showcase;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final track = player.current;
      if (track == null) {
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            TideStage(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: showcase ? 246 : 174),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _StageLabel(context.l10n.nowPlayingHeading),
                    const SizedBox(height: 40),
                    _StageTitle(context.l10n.nextChapterHeading),
                    const SizedBox(height: 8),
                    Text(context.l10n.chooseChapter),
                  ],
                ),
              ),
            ),
          ],
        );
      }
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (allowVideo &&
              player.supportsVideo &&
              player.videoOutput != null) ...[
            MediaModeControl(player: player),
            const SizedBox(height: 12),
          ],
          if (allowVideo &&
              player.mediaMode == MediaMode.video &&
              player.videoOutput != null) ...[
            VideoPanel(
              player: player,
              initiallyFullscreen: initialVideoFullscreen,
            ),
            const SizedBox(height: 16),
          ],
          TideStage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StageLabel(context.l10n.nowPlayingHeading),
                if (showArtwork &&
                    player.mediaMode != MediaMode.video &&
                    (track.cover != null ||
                        MediaQuery.sizeOf(context).width < 600)) ...[
                  const SizedBox(height: 16),
                  Center(
                    child: MediaQuery.sizeOf(context).width < 600
                        ? CoverPlaybackButton(player: player, size: 128)
                        : AlbumArtwork(size: 126, cover: track.cover),
                  ),
                ],
                SizedBox(height: showcase ? 46 : 20),
                _StageTitle(context.trackTitle(track)),
                const SizedBox(height: 8),
                Text(
                  context.trackAuthor(track),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (player.playbackLocation != null)
                player.playbackLocation == PlaybackLocation.offline
                    ? context.l10n.playbackOffline
                    : context.l10n.playbackStreaming,
              context.sourceLabel(track.kind),
              context.trackAuthor(track),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          if (player.loading || player.buffering)
            LinearProgressIndicator(
              semanticsLabel: player.loading
                  ? player.mediaMode == MediaMode.video
                        ? context.l10n.videoLoading
                        : context.l10n.preparingAudio
                  : player.mediaMode == MediaMode.video
                  ? context.l10n.videoBuffering
                  : context.l10n.bufferingAudio,
            ),
          if (player.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TideNotice(
                context.message(player.errorMessage!),
                error: true,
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
                onPressed: player.loading
                    ? null
                    : () => perform(context, player.previous),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              IconButton(
                tooltip: context.l10n.rewind,
                onPressed: player.loading
                    ? null
                    : () => perform(context, () => player.skip(-15)),
                icon: const Icon(Icons.replay_rounded),
              ),
              FilledButton(
                onPressed: player.loading
                    ? null
                    : () => perform(context, player.toggle),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 64),
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.tertiaryContainer,
                  foregroundColor: Theme.of(
                    context,
                  ).colorScheme.onTertiaryContainer,
                ),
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
                onPressed: player.loading
                    ? null
                    : () => perform(context, () => player.skip(15)),
                icon: const Icon(Icons.fast_forward_rounded),
              ),
              IconButton(
                tooltip: context.l10n.nextChapter,
                onPressed: player.loading
                    ? null
                    : () => perform(context, player.next),
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              if (library != null) LikeButton(library: library!, track: track),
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
                  final bookmarks = await player.bookmarks(track.id);
                  if (!context.mounted) return;
                  await showModalBottomSheet<void>(
                    context: context,
                    builder: (sheetContext) => BookmarksSheet(
                      bookmarks: bookmarks,
                      onDelete: player.deleteBookmark,
                      onSeek: (position) {
                        Navigator.pop(sheetContext);
                        perform(context, () => player.seek(position));
                      },
                    ),
                  );
                }),
                icon: const Icon(Icons.bookmarks_outlined),
              ),
            ],
          ),
          if (showcase && onQueue != null) ...[
            const SizedBox(height: 20),
            _QueuePreview(
              tracks: player.queue.skip(player.index + 1).take(2).toList(),
              onQueue: onQueue,
            ),
          ] else if (onQueue != null) ...[
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const ValueKey('open-player-queue'),
              onPressed: onQueue,
              icon: const Icon(Icons.queue_music),
              label: Text(context.l10n.openQueue),
            ),
          ],
        ],
      );
    },
  );
}

class _QueuePreview extends StatelessWidget {
  const _QueuePreview({required this.tracks, required this.onQueue});

  final List<Track> tracks;
  final VoidCallback? onQueue;

  @override
  Widget build(BuildContext context) => TidePanel(
    radius: 16,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.queueHeading,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final track in tracks) ...[
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.trackTitle(track),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(clock(track.duration)),
              ],
            ),
          ],
          if (onQueue != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('open-player-queue'),
              onPressed: onQueue,
              icon: const Icon(Icons.queue_music),
              label: Text(context.l10n.openQueue),
            ),
          ],
        ],
      ),
    ),
  );
}
