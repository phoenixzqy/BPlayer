import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/media_tiles.dart';
import '../cache/cache_controller.dart';
import '../cache/cache_panel.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import 'download_controller.dart';

class DownloadView extends StatefulWidget {
  const DownloadView({
    super.key,
    required this.downloads,
    required this.library,
    this.cache,
    this.player,
    this.initialAlbumId,
    this.active = true,
  });
  final DownloadController downloads;
  final LibraryController library;
  final CacheController? cache;
  final PlayerController? player;
  final String? initialAlbumId;
  final bool active;

  @override
  State<DownloadView> createState() => _DownloadViewState();
}

class _DownloadViewState extends State<DownloadView> {
  late String? _selectedSection;
  final Set<String> _selected = {};
  bool _bulkMode = false;

  @override
  void initState() {
    super.initState();
    _selectedSection = widget.initialAlbumId;
    _measureOnEntry();
  }

  @override
  void didUpdateWidget(DownloadView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!oldWidget.active && widget.active) ||
        oldWidget.cache != widget.cache) {
      _measureOnEntry();
    }
  }

  void _measureOnEntry() {
    if (!widget.active || widget.cache == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cache = widget.cache;
      if (mounted && widget.active && cache != null && !cache.busy) {
        unawaited(perform(context, cache.refresh));
      }
    });
  }

  Future<void> _remove(BuildContext context, String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.removeDownload),
        content: Text(context.l10n.cacheRemoveConfirm),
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
    await perform(context, () async {
      await widget.downloads.remove(id);
      await widget.cache?.refresh();
    });
  }

  void _closeBulkMode() => setState(() {
    _bulkMode = false;
    _selected.clear();
  });

  void _setSelected(String id, bool selected) => setState(() {
    if (selected) {
      _selected.add(id);
    } else {
      _selected.remove(id);
    }
  });

  Future<void> _removeSelected(BuildContext context) async {
    final ids = _selected.toList(growable: false);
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
    await perform(context, () async {
      await widget.downloads.removeAll(ids);
      await widget.cache?.refresh();
    });
    if (mounted) _closeBulkMode();
  }

  double _megabytes(Iterable<DownloadItem> items) =>
      items.fold<int>(0, (sum, item) => sum + item.bytes) / 1024 / 1024;

  Widget _batchProgress(BuildContext context) {
    final completed = widget.downloads.batchCompletedCount;
    final total = widget.downloads.batchTotalCount;
    if (!widget.downloads.batchInProgress || total == 0) {
      return const SizedBox.shrink();
    }
    final label = context.l10n.downloadBatchProgress(completed, total);
    return Semantics(
      key: const ValueKey('download-batch-progress'),
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: label,
      value: '${(completed / total * 100).round()}%',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: completed / total,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Future<void> _clearAll(BuildContext context, List<DownloadItem> items) async {
    if (items.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.clearAllDownloads),
        content: Text(
          context.l10n.clearAllDownloadsQuestion(
            items.length,
            _megabytes(items),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.clearAllDownloads),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await perform(context, () async {
      await widget.downloads.removeAll(
        items.map((item) => item.track.id).toList(growable: false),
      );
      await widget.cache?.refresh();
    });
  }

  List<_DownloadSection> _sections(List<DownloadItem> items) {
    final byTrack = {for (final item in items) item.track.id: item};
    final grouped = <String>{};
    final sections = <_DownloadSection>[];
    for (final album in widget.library.albums) {
      final albumItems = album.tracks
          .map((track) => byTrack[track.id])
          .whereType<DownloadItem>()
          .toList();
      if (albumItems.isEmpty) continue;
      grouped.addAll(albumItems.map((item) => item.track.id));
      sections.add(_DownloadSection(album.id, album, albumItems));
    }
    final other = items
        .where((item) => !grouped.contains(item.track.id))
        .toList();
    if (other.isNotEmpty) {
      sections.add(const _DownloadSection.other().withItems(other));
    }
    return sections;
  }

  String _title(BuildContext context, _DownloadSection section) =>
      section.album == null
      ? context.l10n.offlineOtherDownloads
      : context.albumTitle(section.album!);

  Future<void> _play(_DownloadSection section, DownloadItem item) async {
    final ready = section.items
        .where((entry) => entry.state == DownloadState.ready)
        .map((entry) => entry.track)
        .toList();
    final index = ready.indexWhere((track) => track.id == item.track.id);
    if (index < 0 || widget.player == null) return;
    final album =
        section.album?.copyWith(tracks: ready) ??
        Album(
          id: 'offline-other',
          title: context.l10n.offlineOtherDownloads,
          tracks: ready,
        );
    await widget.player!.startAlbum(album, at: index);
  }

  Widget _itemTile(
    BuildContext context,
    DownloadItem item,
    _DownloadSection section,
  ) {
    final playable = item.state == DownloadState.ready && widget.player != null;
    final selected = _selected.contains(item.track.id);
    return MediaTile(
      key: ValueKey(item.track.id),
      cover: item.track.cover,
      selected: _bulkMode && selected,
      selectionControl: _bulkMode
          ? Semantics(
              label: context.trackTitle(item.track),
              checked: selected,
              child: Checkbox(
                value: selected,
                onChanged: (value) =>
                    _setSelected(item.track.id, value ?? false),
              ),
            )
          : null,
      actions: [
        if (!_bulkMode)
          IconButton(
            tooltip: item.resumable
                ? context.l10n.resumeDownload
                : playable
                ? context.l10n.playTrack(context.trackTitle(item.track))
                : null,
            onPressed: item.resumable
                ? widget.downloads.busy
                      ? null
                      : () => perform(
                          context,
                          () => widget.downloads.save(item.track),
                        )
                : playable
                ? () => perform(context, () => _play(section, item))
                : null,
            icon: Icon(
              item.resumable
                  ? Icons.downloading_outlined
                  : playable
                  ? Icons.play_circle_outline
                  : switch (item.state) {
                      DownloadState.ready => Icons.offline_pin,
                      DownloadState.queued => Icons.schedule,
                      _ => Icons.downloading,
                    },
            ),
          ),
        if (!_bulkMode &&
            item.state != DownloadState.copying &&
            item.state != DownloadState.queued &&
            item.state != DownloadState.waiting)
          IconButton(
            tooltip: context.l10n.removeDownload,
            onPressed: widget.downloads.busy
                ? null
                : () => _remove(context, item.track.id),
            icon: const Icon(Icons.delete_outline),
          ),
      ],
      title: item.track.title.isEmpty
          ? context.l10n.orphanAudio
          : context.trackTitle(item.track),
      subtitle: Text(
        item.state == DownloadState.waiting
            ? switch (item.waitReason) {
                DownloadWaitReason.cooldown => context.l10n.downloadCooldown(
                  item.waitSeconds,
                ),
                DownloadWaitReason.retry => context.l10n.downloadRetryScheduled(
                  item.attempt,
                  item.waitSeconds,
                ),
                _ => context.l10n.downloadPacing(item.waitSeconds),
              }
            : item.errorMessage != null
            ? context.message(item.errorMessage!)
            : context.l10n.downloadStatus(switch (item.state) {
                DownloadState.queued => context.l10n.queued,
                DownloadState.copying => context.l10n.copying,
                DownloadState.ready => context.l10n.ready,
                DownloadState.cancelled => context.l10n.cancelled,
                DownloadState.failed => context.l10n.failed,
                DownloadState.paused => context.l10n.paused,
                DownloadState.waiting => context.l10n.queued,
              }, item.bytes / 1024 / 1024),
      ),
      onOpen: _bulkMode
          ? () => _setSelected(item.track.id, !selected)
          : playable
          ? () => perform(context, () => _play(section, item))
          : null,
    );
  }

  Widget _albumList(
    BuildContext context,
    List<DownloadItem> items,
    List<_DownloadSection> sections,
  ) => CustomScrollView(
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CachePanel(
                controller: widget.cache,
                savedBytes: items.fold(0, (total, item) => total + item.bytes),
                onClearDownloads: items.isEmpty || widget.downloads.busy
                    ? null
                    : () => _clearAll(context, items),
              ),
              if (widget.downloads.batchInProgress) ...[
                const SizedBox(height: 12),
                _batchProgress(context),
              ],
              if (widget.downloads.transferring)
                TextButton.icon(
                  onPressed: widget.downloads.cancel,
                  icon: const Icon(Icons.cancel_outlined),
                  label: Text(context.l10n.cancelTransfer),
                ),
            ],
          ),
        ),
      ),
      if (items.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text(
              context.l10n.offlineEmpty,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
      MediaRows(
        count: sections.length,
        itemBuilder: (context, index) {
          final section = sections[index];
          return MediaTile(
            key: ValueKey(section.id),
            title: _title(context, section),
            subtitle: Text(
              context.l10n.offlineAlbumSummary(
                section.items.length,
                _megabytes(section.items),
              ),
            ),
            cover: section.album?.artwork,
            onOpen: () => setState(() {
              _selectedSection = section.id;
              _bulkMode = false;
              _selected.clear();
            }),
          );
        },
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ],
  );

  Widget _albumDetail(BuildContext context, _DownloadSection section) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: context.l10n.offline,
              onPressed: () => setState(() {
                _selectedSection = null;
                _bulkMode = false;
                _selected.clear();
              }),
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: Text(
                _title(context, section),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.downloads.batchInProgress) ...[
              _batchProgress(context),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: BulkSelectionToolbar(
                active: _bulkMode,
                selectedCount: _selected.length,
                totalCount: section.items.length,
                onBegin: () => setState(() => _bulkMode = true),
                onClose: _closeBulkMode,
                onSelectAll: () => setState(
                  () => _selected.addAll(
                    section.items.map((item) => item.track.id),
                  ),
                ),
                onClear: () => setState(_selected.clear),
                canPrimaryAction: section.items.any(
                  (item) =>
                      _selected.contains(item.track.id) &&
                      (item.state == DownloadState.paused ||
                          item.state == DownloadState.cancelled ||
                          item.state == DownloadState.failed) &&
                      widget.downloads.canSaveAudio(item.track),
                ),
                canPause: section.items.any(
                  (item) =>
                      _selected.contains(item.track.id) &&
                      (item.state == DownloadState.queued ||
                          item.state == DownloadState.copying ||
                          item.state == DownloadState.waiting),
                ),
                canRemove:
                    !widget.downloads.busy &&
                    section.items.any(
                      (item) =>
                          _selected.contains(item.track.id) &&
                          item.state != DownloadState.queued &&
                          item.state != DownloadState.copying &&
                          item.state != DownloadState.waiting,
                    ),
                primaryActionLabel: context.l10n.resumeSelectedDownloads,
                onPrimaryAction: () {
                  final tracks = section.items
                      .where(
                        (item) =>
                            _selected.contains(item.track.id) &&
                            (item.state == DownloadState.paused ||
                                item.state == DownloadState.cancelled ||
                                item.state == DownloadState.failed),
                      )
                      .map((item) => item.track)
                      .toList(growable: false);
                  _closeBulkMode();
                  unawaited(
                    perform(context, () => widget.downloads.saveTracks(tracks)),
                  );
                },
                onPause: () {
                  final ids = section.items
                      .where(
                        (item) =>
                            _selected.contains(item.track.id) &&
                            (item.state == DownloadState.queued ||
                                item.state == DownloadState.copying ||
                                item.state == DownloadState.waiting),
                      )
                      .map((item) => item.track.id)
                      .toList(growable: false);
                  widget.downloads.pauseAll(ids);
                  _closeBulkMode();
                },
                onRemove: () => unawaited(_removeSelected(context)),
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: CustomScrollView(
          slivers: [
            MediaRows(
              count: section.items.length,
              itemBuilder: (context, index) =>
                  _itemTile(context, section.items[index], section),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.downloads, widget.library]),
    builder: (context, _) {
      final items = widget.downloads.items.values.toList();
      final sections = _sections(items);
      final selected = sections
          .where((section) => section.id == _selectedSection)
          .firstOrNull;
      if (selected != null) return _albumDetail(context, selected);
      return _albumList(context, items, sections);
    },
  );
}

class _DownloadSection {
  const _DownloadSection(this.id, this.album, this.items);
  const _DownloadSection.other()
    : id = 'offline-other',
      album = null,
      items = const [];

  final String id;
  final Album? album;
  final List<DownloadItem> items;

  _DownloadSection withItems(List<DownloadItem> value) =>
      _DownloadSection(id, album, value);
}
