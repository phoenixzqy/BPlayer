import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../shared/widgets/common.dart';
import '../../l10n/l10n.dart';
import '../cache/cache_controller.dart';
import '../cache/cache_panel.dart';
import '../library/library_controller.dart';
import 'download_controller.dart';

class DownloadView extends StatelessWidget {
  const DownloadView({
    super.key,
    required this.downloads,
    required this.library,
    this.cache,
  });
  final DownloadController downloads;
  final LibraryController library;
  final CacheController? cache;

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
      await downloads.remove(id);
      await cache?.refresh();
    });
  }

  List<_DownloadSection> _sections(List<DownloadItem> items) {
    final byTrack = {for (final item in items) item.track.id: item};
    final grouped = <String>{};
    final sections = <_DownloadSection>[];
    for (final album in library.albums) {
      final albumItems = album.tracks
          .map((track) => byTrack[track.id])
          .whereType<DownloadItem>()
          .toList();
      if (albumItems.isEmpty) continue;
      grouped.addAll(albumItems.map((item) => item.track.id));
      sections.add(_DownloadSection(album, albumItems));
    }
    final other = items
        .where((item) => !grouped.contains(item.track.id))
        .toList();
    if (other.isNotEmpty) sections.add(_DownloadSection(null, other));
    return sections;
  }

  Widget _sectionHeader(BuildContext context, _DownloadSection section) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(14),
            leading: section.album == null
                ? const Icon(Icons.folder_off_outlined, size: 40)
                : AlbumArtwork(cover: section.album!.artwork),
            title: Text(
              section.album == null
                  ? context.l10n.offlineOtherDownloads
                  : section.album!.title.isEmpty
                  ? context.l10n.untitledAlbum
                  : section.album!.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              context.l10n.offlineAlbumItems(section.items.length),
            ),
          ),
        ),
      );

  Widget _itemTile(BuildContext context, DownloadItem item) => ListTile(
    contentPadding: const EdgeInsetsDirectional.fromSTEB(32, 0, 16, 0),
    leading: Icon(switch (item.state) {
      DownloadState.ready => Icons.offline_pin,
      DownloadState.queued => Icons.schedule,
      _ => Icons.downloading,
    }),
    title: Text(
      item.track.title.isEmpty
          ? context.l10n.orphanAudio
          : context.trackTitle(item.track),
    ),
    subtitle: Text(
      item.errorMessage != null
          ? context.message(item.errorMessage!)
          : context.l10n.downloadStatus(switch (item.state) {
              DownloadState.queued => context.l10n.queued,
              DownloadState.copying => context.l10n.copying,
              DownloadState.ready => context.l10n.ready,
              DownloadState.cancelled => context.l10n.cancelled,
              DownloadState.failed => context.l10n.failed,
              DownloadState.paused => context.l10n.paused,
            }, item.bytes / 1024 / 1024),
    ),
    trailing:
        item.state != DownloadState.copying &&
            item.state != DownloadState.queued
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.resumable)
                IconButton(
                  tooltip: context.l10n.resumeDownload,
                  onPressed: downloads.busy
                      ? null
                      : () =>
                            perform(context, () => downloads.save(item.track)),
                  icon: const Icon(Icons.play_circle_outline),
                ),
              IconButton(
                tooltip: context.l10n.removeDownload,
                onPressed: downloads.busy
                    ? null
                    : () => _remove(context, item.track.id),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          )
        : null,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([downloads, library]),
    builder: (context, _) {
      final items = downloads.items.values.toList();
      final sections = _sections(items);
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.offlineHeading,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(context.l10n.offlineDescription),
                  const SizedBox(height: 12),
                  Text(context.l10n.offlineNotice),
                  const SizedBox(height: 12),
                  Text(context.l10n.downloadAudioOnly),
                  if (downloads.transferring)
                    TextButton.icon(
                      onPressed: downloads.cancel,
                      icon: const Icon(Icons.cancel_outlined),
                      label: Text(context.l10n.cancelTransfer),
                    ),
                  if (cache != null) CachePanel(controller: cache!),
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.offline_pin_outlined,
                title: context.l10n.offlineEmpty,
                message: context.l10n.offlineEmptyHelp,
              ),
            ),
          for (final section in sections) ...[
            SliverToBoxAdapter(child: _sectionHeader(context, section)),
            SliverList.builder(
              itemCount: section.items.length,
              itemBuilder: (context, index) =>
                  _itemTile(context, section.items[index]),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );
}

class _DownloadSection {
  const _DownloadSection(this.album, this.items);
  final Album? album;
  final List<DownloadItem> items;
}
