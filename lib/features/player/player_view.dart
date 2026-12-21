import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/media_tiles.dart';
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
  const _StageTitle(this.title, {this.dense = false});
  final String title;
  final bool dense;

  @override
  Widget build(BuildContext context) => Text(
    title,
    maxLines: dense ? 2 : 3,
    overflow: TextOverflow.ellipsis,
    style:
        (dense
                ? Theme.of(context).textTheme.titleLarge
                : Theme.of(context).textTheme.headlineSmall)
            ?.copyWith(color: const Color(0xfff3fff8)),
  );
}

class CoverPlaybackButton extends StatelessWidget {
  const CoverPlaybackButton({
    super.key,
    required this.player,
    this.size = 64,
    this.child,
  });
  final PlayerController player;
  final double size;
  final Widget? child;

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
              child:
                  child ??
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: AlbumArtwork(
                      size: size,
                      cover: player.current?.cover,
                    ),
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
          contentPadding: const EdgeInsetsDirectional.only(start: 6, end: 8),
          horizontalTitleGap: 10,
          isThreeLine: player.errorMessage != null,
          leading: MediaQuery.sizeOf(context).width < 600
              ? CoverPlaybackButton(
                  player: player,
                  child: AlbumArtwork(size: 56, cover: track.cover),
                )
              : AlbumArtwork(size: 56, cover: track.cover),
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildPlayer(constraints.maxHeight),
  );

  Widget _buildPlayer(double availableHeight) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final scaledText = MediaQuery.textScalerOf(context).scale(16);
      final dense = availableHeight < 640 + (scaledText - 16) * 6;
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
      final phone = MediaQuery.sizeOf(context).width < 600;
      final video = player.mediaMode == MediaMode.video;
      final canWatch =
          allowVideo && player.supportsVideo && player.videoOutput != null;
      final audioPlaying = !video && player.isPlaying;
      final immersiveCover =
          showArtwork &&
          track.cover != null &&
          !MediaQuery.highContrastOf(context) &&
          ArtworkScope.maybeOf(context) != null;
      final hasArtwork =
          showArtwork && !canWatch && (track.cover != null || phone);
      final artwork = !hasArtwork || immersiveCover
          ? null
          : phone
          ? CoverPlaybackButton(player: player, size: dense ? 60 : 128)
          : AlbumArtwork(size: dense ? 64 : 126, cover: track.cover);
      final stage = _NowPlayingStage(
        track: track,
        artwork: artwork,
        showcase: showcase,
        dense: dense,
        videoPlayer: canWatch ? player : null,
        initiallyFullscreen: initialVideoFullscreen,
        immersivePlayer: immersiveCover ? player : null,
        coverCanToggle: phone,
      );
      final details = <Widget>[
        const SizedBox(height: 8),
        Text(
          [
            if (player.playbackLocation != null)
              player.playbackLocation == PlaybackLocation.offline
                  ? context.l10n.playbackOffline
                  : context.l10n.playbackStreaming,
            context.sourceLabel(track.kind),
            if (!canWatch && !immersiveCover && !dense)
              context.trackAuthor(track),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SizedBox(height: dense ? 6 : 20),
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
      ];
      final controls = <Widget>[
        SeekControl(player: player),
        SizedBox(height: dense ? 6 : 12),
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
              key: const ValueKey('audio-toggle'),
              onPressed: player.loading
                  ? null
                  : () => perform(
                      context,
                      () => player.toggleMedium(MediaMode.audio),
                    ),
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
                audioPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 36,
                semanticLabel: audioPlaying
                    ? context.l10n.pause
                    : canWatch
                    ? context.l10n.playAudioHere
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
          spacing: 4,
          children: [
            if (library != null) LikeButton(library: library!, track: track),
            PlaybackModeButton(
              value: player.mode,
              iconOnly: true,
              enabled: !player.loading,
              onChanged: (mode) => perform(context, () => player.setMode(mode)),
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
              icon: Icon(
                Icons.speed,
                semanticLabel: context.l10n.speedLabel(player.rate),
              ),
            ),
            PopupMenuButton<int>(
              tooltip: player.sleepUntil == null
                  ? context.l10n.sleepTimer
                  : context.l10n.sleepUntil(player.sleepUntil!),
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
              icon: Icon(
                player.sleepUntil == null ? Icons.timer_outlined : Icons.timer,
              ),
            ),
            IconButton(
              tooltip: context.l10n.addBookmark,
              onPressed: () => perform(context, () async {
                await player.bookmark(
                  label: context.l10n.bookmarkAt(clock(player.position.value)),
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
        if (showcase && !dense && onQueue != null) ...[
          SizedBox(height: dense ? 8 : 20),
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
      ];
      const padding = EdgeInsets.all(14);
      if (canWatch &&
          MediaQuery.sizeOf(context).width < 1040 &&
          availableHeight.isFinite) {
        return Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: stage.media(context)),
                      _boundedSection(bounds.maxHeight - 64, [
                        ...stage.metadata(context),
                        ...details,
                      ]),
                    ],
                  ),
                ),
              ),
              _boundedSection(
                availableHeight - padding.vertical - 144,
                controls,
              ),
            ],
          ),
        );
      }
      return ListView(
        padding: padding,
        children: [stage, ...details, ...controls],
      );
    },
  );

  Widget _boundedSection(double height, List<Widget> children) =>
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: height.clamp(0.0, double.infinity),
        ),
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      );
}

class _NowPlayingStage extends StatelessWidget {
  const _NowPlayingStage({
    required this.track,
    required this.artwork,
    required this.showcase,
    required this.dense,
    required this.videoPlayer,
    required this.initiallyFullscreen,
    required this.immersivePlayer,
    required this.coverCanToggle,
  });

  final Track track;
  final Widget? artwork;
  final bool showcase;
  final bool dense;
  final PlayerController? videoPlayer;
  final bool initiallyFullscreen;
  final PlayerController? immersivePlayer;
  final bool coverCanToggle;

  @override
  Widget build(BuildContext context) {
    final heading = _StageLabel(context.l10n.nowPlayingHeading);
    final details = [
      _StageTitle(context.trackTitle(track), dense: dense),
      SizedBox(height: dense ? 4 : 8),
      Text(
        context.trackAuthor(track),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ];
    if (immersivePlayer != null || videoPlayer != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [media(context), ...metadata(context)],
      );
    }
    return _fallback(heading, details);
  }

  Widget media(BuildContext context) {
    final image = immersivePlayer == null
        ? null
        : LayoutBuilder(
            builder: (context, constraints) => ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxWidth.clamp(160.0, 480.0),
                ),
                child: Image(
                  key: const ValueKey('immersive-source-cover'),
                  image: ArtworkScope.maybeOf(
                    context,
                  )!.image(track.cover!, pixels: 512),
                  width: constraints.maxWidth,
                  fit: BoxFit.contain,
                  semanticLabel: context.l10n.coverImage,
                  errorBuilder: (context, error, stack) => SizedBox(
                    height: 110,
                    child: Center(child: Text(context.l10n.artworkUnavailable)),
                  ),
                ),
              ),
            ),
          );
    if (videoPlayer case final player?) {
      return VideoPanel(
        key: GlobalObjectKey(player),
        player: player,
        cover: image,
        initiallyFullscreen: initiallyFullscreen,
        compactPictureHeight: dense ? 140 : null,
      );
    }
    return coverCanToggle
        ? CoverPlaybackButton(player: immersivePlayer!, child: image)
        : image!;
  }

  List<Widget> metadata(BuildContext context) => [
    const SizedBox(height: 12),
    Text(
      context.trackTitle(track),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleLarge,
    ),
    Text(
      context.trackAuthor(track),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  ];

  Widget _fallback(Widget heading, List<Widget> details) {
    return TideStage(
      padding: dense ? const EdgeInsets.all(14) : null,
      child: dense
          ? Row(
              children: [
                if (artwork != null) ...[artwork!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [heading, const SizedBox(height: 4), ...details],
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                if (artwork != null) ...[
                  const SizedBox(height: 16),
                  Center(child: artwork),
                ],
                SizedBox(height: showcase ? 46 : 20),
                ...details,
              ],
            ),
    );
  }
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
            MediaTile(
              title: context.trackTitle(track),
              cover: track.cover,
              duration: track.duration > Duration.zero
                  ? clock(track.duration)
                  : null,
              onOpen: onQueue,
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
