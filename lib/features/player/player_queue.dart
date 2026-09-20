import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';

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
    _extent = math.max(72, MediaQuery.textScalerOf(context).scale(72));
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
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
      SizedBox(
        height: math.min(360, MediaQuery.sizeOf(context).height * .45),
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
              return ListTile(
                key: ValueKey('queue-${track.id}'),
                selected: selected,
                leading: Icon(selected ? Icons.graphic_eq : Icons.queue_music),
                title: Text(
                  context.trackTitle(track),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: widget.enabled ? () => widget.onSelect(index) : null,
              );
            },
          ),
        ),
      ),
    ],
  );
}
