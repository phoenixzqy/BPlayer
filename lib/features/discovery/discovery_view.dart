import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../library/library_controller.dart';
import 'discovery_controller.dart';

class DiscoveryView extends StatefulWidget {
  const DiscoveryView({
    super.key,
    required this.discovery,
    required this.library,
    required this.onImported,
  });
  final DiscoveryController discovery;
  final LibraryController library;
  final VoidCallback onImported;
  @override
  State<DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends State<DiscoveryView> {
  final query = TextEditingController();
  final creator = TextEditingController();
  @override
  void dispose() {
    query.dispose();
    creator.dispose();
    super.dispose();
  }

  List<String> _popularity(BuildContext context, Track track) {
    final popularity = track.popularity;
    if (track.duration <= Duration.zero &&
        (popularity == null || popularity.isEmpty)) {
      return const [];
    }
    final format = NumberFormat.compact(
      locale: Localizations.localeOf(context).toLanguageTag(),
    );
    return [
      if (track.duration > Duration.zero)
        context.l10n.searchDuration(clock(track.duration)),
      if (popularity?.plays case final value?)
        context.l10n.searchPlayCount(format.format(value)),
      if (popularity?.favorites case final value?)
        context.l10n.searchFavoriteCount(format.format(value)),
      if (popularity?.danmaku case final value?)
        context.l10n.searchDanmakuCount(format.format(value)),
      if (popularity?.comments case final value?)
        context.l10n.searchCommentCount(format.format(value)),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.discovery,
    builder: (context, _) {
      final controller = widget.discovery;
      final collections = controller.mode == DiscoveryMode.collections
          ? controller.visibleCollections
          : controller.relatedCollections;
      void search({bool more = false}) => controller.search(
        controller.mode == DiscoveryMode.collections
            ? creator.text
            : query.text,
        more: more,
      );
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.discoveryHeading,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (controller.canUseDemo)
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: true,
                          label: Text(context.l10n.demo),
                          icon: const Icon(Icons.science_outlined),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text(context.l10n.bilibiliLive),
                          icon: const Icon(Icons.public),
                        ),
                      ],
                      selected: {controller.useDemo},
                      onSelectionChanged: controller.busy
                          ? null
                          : (v) => controller.provider(v.first),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    controller.useDemo
                        ? context.l10n.demoNotice
                        : context.l10n.liveNotice,
                  ),
                  const SizedBox(height: 20),
                  if (controller.canBrowseCollections) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final mode in DiscoveryMode.values)
                          ChoiceChip(
                            label: Text(
                              mode == DiscoveryMode.videos
                                  ? context.l10n.videoSearch
                                  : context.l10n.creatorCollections,
                            ),
                            selected: controller.mode == mode,
                            onSelected: controller.busy
                                ? null
                                : (_) => controller.setMode(mode),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (controller.canFindRelatedCollections) ...[
                    Text(context.l10n.relatedCollectionsHelp),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: controller.busy || !controller.hasRelatedVideos
                          ? null
                          : controller.findRelatedCollections,
                      icon: const Icon(Icons.video_library_outlined),
                      label: Text(context.l10n.findRelatedCollections),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (controller.mode == DiscoveryMode.collections) ...[
                    Text(context.l10n.creatorCollectionsHelp),
                    const SizedBox(height: 12),
                    TextField(
                      controller: creator,
                      decoration: InputDecoration(
                        labelText: context.l10n.creatorInput,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => search(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      decoration: InputDecoration(
                        labelText: context.l10n.filterLoadedCollections,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: controller.setFilter,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: controller.busy ? null : search,
                      icon: const Icon(Icons.playlist_play),
                      label: Text(context.l10n.browseCollections),
                    ),
                    const SizedBox(height: 20),
                  ],
                  TextField(
                    controller: query,
                    decoration: InputDecoration(
                      labelText: controller.mode == DiscoveryMode.videos
                          ? context.l10n.searchSource
                          : context.l10n.collectionSourceInput,
                      hintText: context.l10n.searchHint,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => controller.mode == DiscoveryMode.videos
                        ? controller.search(v)
                        : controller.import(v),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      if (controller.mode == DiscoveryMode.videos)
                        FilledButton.icon(
                          onPressed: controller.busy
                              ? null
                              : () => controller.search(query.text),
                          icon: const Icon(Icons.search),
                          label: Text(context.l10n.search),
                        ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.import(query.text),
                        icon: const Icon(Icons.playlist_add),
                        label: Text(context.l10n.previewSource),
                      ),
                    ],
                  ),
                  if (controller.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: LinearProgressIndicator(),
                    ),
                  if (controller.errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        context.message(controller.errorMessage!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (controller.preview.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    AlbumArtwork(cover: controller.previewCover, size: 80),
                    if (controller.previewTitle != null)
                      Text(
                        controller.previewTitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 12),
                    Text(
                      context.l10n.selectedChapters(controller.selected.length),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: controller.selected.isEmpty
                              ? null
                              : () async {
                                  final name = await askName(
                                    context,
                                    context.l10n.importAsAlbum,
                                    initial:
                                        controller.previewTitle ??
                                        (controller.useDemo
                                            ? context.l10n.demoListening
                                            : context.l10n.bilibiliListening),
                                  );
                                  if (name != null && context.mounted) {
                                    await perform(context, () async {
                                      await widget.library.create(
                                        name.trim().isEmpty
                                            ? context.l10n.untitledAlbum
                                            : name,
                                        controller.selectedTracks,
                                        controller.previewCover,
                                        controller.previewProvenance,
                                      );
                                      widget.onImported();
                                    });
                                  }
                                },
                          child: Text(context.l10n.newAlbum),
                        ),
                        if (widget.library.albums.isNotEmpty)
                          PopupMenuButton<String>(
                            tooltip: context.l10n.mergeExisting,
                            onSelected: (id) => perform(context, () async {
                              final album = widget.library.albums.firstWhere(
                                (a) => a.id == id,
                              );
                              await widget.library.merge(
                                album,
                                controller.selectedTracks,
                              );
                              widget.library.select(
                                widget.library.albums.firstWhere(
                                  (a) => a.id == id,
                                ),
                              );
                              widget.onImported();
                            }),
                            itemBuilder: (_) => widget.library.albums
                                .map(
                                  (a) => PopupMenuItem(
                                    value: a.id,
                                    child: Text(
                                      a.title.isEmpty
                                          ? context.l10n.untitledAlbum
                                          : a.title,
                                    ),
                                  ),
                                )
                                .toList(),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(context.l10n.mergeAlbum),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: controller.preview.length,
            itemBuilder: (context, i) {
              final track = controller.preview[i];
              return CheckboxListTile(
                secondary: AlbumArtwork(cover: track.cover, size: 40),
                value: controller.selected.contains(track.id),
                onChanged: (v) => controller.toggle(track.id, v ?? false),
                title: Text(context.trackTitle(track)),
                subtitle: Text(context.trackAuthor(track)),
              );
            },
          ),
          if (controller.mode == DiscoveryMode.videos &&
              controller.relatedChecked > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.relatedCollectionsChecked(
                        controller.relatedChecked,
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (collections.isEmpty)
                      Text(context.l10n.noRelatedCollections),
                  ],
                ),
              ),
            ),
          SliverList.builder(
            itemCount: collections.length,
            itemBuilder: (context, i) {
              final collection = collections[i];
              return ListTile(
                leading: AlbumArtwork(cover: collection.cover, size: 48),
                title: Text(
                  collection.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  context.l10n.collectionVideoCount(
                    collection.kind == CollectionKind.season
                        ? context.l10n.collectionKindSeason
                        : context.l10n.collectionKindSeries,
                    collection.videoCount,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: controller.busy
                    ? null
                    : () => controller.import(
                        collection.source,
                        cover: collection.cover,
                        title: collection.title,
                      ),
              );
            },
          ),
          SliverList.builder(
            itemCount: controller.results.length,
            itemBuilder: (context, i) {
              final track = controller.results[i];
              final popularity = _popularity(context, track);
              return ListTile(
                leading: AlbumArtwork(cover: track.cover, size: 48),
                title: Text(
                  context.trackTitle(track),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.trackAuthor(track)),
                    if (popularity.isNotEmpty)
                      Wrap(
                        spacing: 12,
                        runSpacing: 2,
                        children: popularity.map(Text.new).toList(),
                      ),
                  ],
                ),
                isThreeLine: popularity.isNotEmpty,
                trailing: const Icon(Icons.chevron_right),
                onTap: controller.busy
                    ? null
                    : () => controller.import(track.source),
              );
            },
          ),
          if (controller.searched &&
              !controller.busy &&
              controller.results.isEmpty &&
              collections.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  controller.mode == DiscoveryMode.collections
                      ? context.l10n.noLoadedCollections
                      : context.l10n.noSearchResults,
                ),
              ),
            ),
          if (controller.hasMore)
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: controller.busy ? null : () => search(more: true),
                child: Text(context.l10n.loadNextPage),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      );
    },
  );
}
