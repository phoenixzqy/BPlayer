import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/preferences.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/media_tiles.dart';

class PlayerQueue extends StatefulWidget {
  const PlayerQueue({
    super.key,
    required this.tracks,
    required this.currentIndex,
    required this.onSelect,
    this.enabled = true,
  });
  final List<Track> tracks;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final bool enabled;

  @override
  State<PlayerQueue> createState() => _PlayerQueueState();
}

class _PlayerQueueState extends State<PlayerQueue> {
  final _scroll = ScrollController();
  double _extent = 144;
  bool _locateScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleLocate();
  }

  @override
  void didUpdateWidget(PlayerQueue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex ||
        !identical(oldWidget.tracks, widget.tracks)) {
      _scheduleLocate();
    }
  }

  void _scheduleLocate() {
    if (_locateScheduled) return;
    _locateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _locateScheduled = false;
      if (mounted) _locate();
    });
  }

  void _locate() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(
      (widget.currentIndex * _extent).clamp(
        0,
        _scroll.position.maxScrollExtent,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.tracks.isEmpty
      ? EmptyState(
          icon: Icons.queue_music,
          title: context.l10n.nextChapterHeading,
          message: context.l10n.chooseChapter,
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.upNext(widget.tracks.length),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.locateCurrentChapter,
                    onPressed: _locate,
                    icon: const Icon(Icons.my_location),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth - 2 * MediaRows.inset;
                  final scale = MediaQuery.textScalerOf(context).scale(16);
                  final stacked = width < 190 || scale > 25;
                  final extent = stacked ? 182 + 4.5 * scale : 144.0;
                  if (extent != _extent) {
                    _extent = extent;
                    _scheduleLocate();
                  }
                  return Scrollbar(
                    controller: _scroll,
                    child: MediaLayoutScope(
                      layout: MediaLayout.wideList,
                      child: ListView.builder(
                        key: const ValueKey('full-player-queue'),
                        controller: _scroll,
                        primary: false,
                        padding: const EdgeInsets.symmetric(
                          horizontal: MediaRows.inset,
                        ),
                        itemExtent: _extent,
                        itemCount: widget.tracks.length,
                        itemBuilder: (context, index) {
                          final track = widget.tracks[index];
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: MediaRows.gap,
                            ),
                            child: MediaTile(
                              key: ValueKey('queue-${track.id}'),
                              selected: index == widget.currentIndex,
                              cover: track.cover,
                              title: context.trackTitle(track),
                              subtitle: Text(
                                context.trackAuthor(track),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              duration: track.duration > Duration.zero
                                  ? clock(track.duration)
                                  : null,
                              onOpen: widget.enabled
                                  ? () => widget.onSelect(index)
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
}
