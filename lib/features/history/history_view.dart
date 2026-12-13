import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import 'package:intl/intl.dart';
import '../../core/history.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/scroll_pagination.dart';
import '../player/playback_mode_button.dart';
import 'history_controller.dart';

class HistoryView extends StatefulWidget {
  const HistoryView({super.key, required this.history});
  final HistoryController? history;

  @override
  State<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<HistoryView> {
  bool _albums = true;

  @override
  void initState() {
    super.initState();
    unawaited(widget.history?.load());
  }

  Future<void> _clear() async {
    final albums = _albums;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.clearHistoryTitle),
        content: Text(
          albums
              ? context.l10n.clearAlbumHistoryBody
              : context.l10n.clearTimelineHistoryBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.clearHistory),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final history = widget.history;
      if (history != null) {
        await (albums ? history.clearAlbums() : history.clearTimeline());
      }
    }
  }

  String _date(DateTime date) =>
      DateFormat.yMMMd(context.l10n.localeName).add_jm().format(date.toLocal());

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    if (history == null) {
      return EmptyState(
        icon: Icons.history,
        title: context.l10n.listeningHistory,
        message: context.l10n.noHistoryHint,
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([history, history.player]),
      builder: (context, _) {
        final count = _albums ? history.albums.length : history.timeline.length;
        final list = CustomScrollView(
          key: PageStorageKey(_albums ? 'album-history' : 'timeline-history'),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(24),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.listeningHistory,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: Text(context.l10n.albumHistory),
                          selected: _albums,
                          onSelected: (_) => setState(() => _albums = true),
                        ),
                        ChoiceChip(
                          label: Text(context.l10n.chronologicalHistory),
                          selected: !_albums,
                          onSelected: (_) => setState(() => _albums = false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: history.loading ? null : history.load,
                          icon: const Icon(Icons.refresh),
                          label: Text(context.l10n.refresh),
                        ),
                        TextButton.icon(
                          onPressed: history.loading || count == 0
                              ? null
                              : _clear,
                          icon: const Icon(Icons.delete_sweep_outlined),
                          label: Text(context.l10n.clearHistory),
                        ),
                      ],
                    ),
                    if (history.loading && !history.loadingMore)
                      const LinearProgressIndicator(),
                    if (history.errorMessage != null &&
                        (_albums || !history.pageFailed))
                      Text(
                        context.message(history.errorMessage!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    if (!history.loading && count == 0) ...[
                      const SizedBox(height: 24),
                      Text(context.l10n.noHistory),
                      const SizedBox(height: 8),
                      Text(context.l10n.noHistoryHint),
                    ],
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: count,
              itemBuilder: (context, index) => _albums
                  ? _albumCard(history, history.albums[index])
                  : _timelineCard(history, history.timeline[index]),
            ),
            if (!_albums && history.pageFailed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    context.message(history.errorMessage!),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (!_albums && (history.loadingMore || history.pageFailed))
              PaginationFooter(
                loading: history.loadingMore,
                onRetry: history.loadMore,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        );
        return ScrollPagination(
          key: ValueKey(_albums),
          onLoad:
              !_albums &&
                  history.hasMore &&
                  !history.loading &&
                  history.errorMessage == null
              ? history.loadMore
              : null,
          child: list,
        );
      },
    );
  }

  Widget _card({
    required String title,
    required CoverUri? cover,
    required List<Widget> details,
    required List<Widget> actions,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AlbumArtwork(cover: cover, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...details,
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _albumCard(HistoryController history, AlbumHistoryEntry entry) =>
      _card(
        cover: entry.track.cover,
        title: entry.albumId == Album.likeId
            ? context.l10n.likeAlbum
            : entry.albumTitle.isEmpty
            ? context.l10n.untitledAlbum
            : entry.albumTitle,
        details: [
          Text(context.l10n.historyChapter(context.trackTitle(entry.track))),
          Text(context.l10n.resumeAt(clock(entry.position))),
          Text(context.l10n.lastListened(_date(entry.lastPlayedAt))),
          if (!entry.canResume) Text(context.l10n.chapterUnavailable),
        ],
        actions: [
          FilledButton.tonalIcon(
            onPressed:
                history.loading || history.player.loading || !entry.canResume
                ? null
                : () => history.resumeAlbum(entry),
            icon: const Icon(Icons.play_arrow),
            label: Text(context.l10n.resumeListening),
          ),
          PlaybackModeButton(
            value: entry.mode,
            enabled: !history.loading && !history.player.loading,
            onChanged: (mode) => history.setMode(entry, mode),
          ),
          IconButton(
            tooltip: context.l10n.removeHistory,
            onPressed: history.loading
                ? null
                : () => history.removeAlbum(entry.albumId),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      );

  Widget _timelineCard(HistoryController history, PlaybackHistoryEntry entry) =>
      _card(
        cover: entry.track.cover,
        title: context.trackTitle(entry.track),
        details: [
          Text(context.l10n.resumeAt(clock(entry.position))),
          Text(context.l10n.lastListened(_date(entry.playedAt))),
        ],
        actions: [
          FilledButton.tonalIcon(
            onPressed: history.loading || history.player.loading
                ? null
                : () => history.replay(entry),
            icon: const Icon(Icons.play_arrow),
            label: Text(context.l10n.resumeListening),
          ),
          IconButton(
            tooltip: context.l10n.removeHistory,
            onPressed: history.loading
                ? null
                : () => history.removeTimeline(entry.id),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      );
}
