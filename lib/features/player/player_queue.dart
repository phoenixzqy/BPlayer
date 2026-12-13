import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';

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
  double _extent = 72;
  bool _locateScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _extent = math.max(88, MediaQuery.textScalerOf(context).scale(24) * 2 + 32);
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
              child: Scrollbar(
                controller: _scroll,
                child: ListView.builder(
                  key: const ValueKey('full-player-queue'),
                  controller: _scroll,
                  primary: false,
                  itemExtent: _extent,
                  itemCount: widget.tracks.length,
                  itemBuilder: (context, index) {
                    final track = widget.tracks[index];
                    final selected = index == widget.currentIndex;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Center(
                        child: Material(
                          color: selected
                              ? Theme.of(context).colorScheme.secondaryContainer
                              : Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: selected
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(
                                      context,
                                    ).colorScheme.outlineVariant,
                            ),
                          ),
                          child: ListTile(
                            key: ValueKey('queue-${track.id}'),
                            selected: selected,
                            titleAlignment: ListTileTitleAlignment.center,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: Stack(
                              children: [
                                AlbumArtwork(size: 40, cover: track.cover),
                                if (selected)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Icon(
                                      Icons.play_circle_fill,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      size: 20,
                                    ),
                                  ),
                              ],
                            ),
                            title: Text(
                              context.trackTitle(track),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: widget.enabled
                                ? () => widget.onSelect(index)
                                : null,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
}
