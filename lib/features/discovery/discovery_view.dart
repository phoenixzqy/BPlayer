import 'package:flutter/material.dart';

import '../../shared/widgets/tide_surface.dart';

import 'package:intl/intl.dart';

import '../../core/artwork.dart';
import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/media.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/scroll_pagination.dart';
import '../library/library_controller.dart';
import '../library/like_button.dart';
import '../player/player_controller.dart';
import 'discovery_controller.dart';

class DiscoveryView extends StatefulWidget {
  const DiscoveryView({
    super.key,
    required this.discovery,
    required this.library,
    required this.onImported,
    this.player,
    this.onBack,
    this.onPreviewOpened,
    this.onCreator,
    this.active = true,
  });
  final DiscoveryController discovery;
  final LibraryController library;
  final VoidCallback onImported;
  final PlayerController? player;
  final VoidCallback? onBack;
  final VoidCallback? onPreviewOpened;
  final ValueChanged<FollowedCreator>? onCreator;
  final bool active;
  @override
  State<DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends State<DiscoveryView> {
  late final query = TextEditingController(text: widget.discovery.query);
  final scroll = ScrollController();
  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _play(Track track, MediaMode mode) =>
      perform(context, () => widget.player!.startPreview(track, mode: mode));

  Future<void> _openPreview(
    String source, {
    CoverUri? cover,
    String? title,
  }) async {
    await widget.discovery.import(source, cover: cover, title: title);
    if (widget.discovery.preview.isNotEmpty) {
      widget.onPreviewOpened?.call();
    }
  }

  Future<void> _submit() async {
    final value = query.text.trim();
    if (value.isEmpty || widget.discovery.busy) return;
    if (scroll.hasClients) scroll.jumpTo(0);
    if (RegExp(r'^BV[0-9A-Za-z]{10}(?:\b|$)').hasMatch(value) ||
        RegExp(
          r'https?://\S*(?:bilibili\.com|b23\.tv)/',
          caseSensitive: false,
        ).hasMatch(value)) {
      await _openPreview(value);
    } else {
      await widget.discovery.submit(value);
    }
  }

  Future<void> _likeSearchResult(Track track) async {
    final audio = await widget.discovery.audioToLike(track);
    if (!mounted) return;
    if (audio != null) {
      if (!widget.library.isLiked(audio)) {
        await widget.library.toggleLike(audio);
      }
    } else if (widget.discovery.preview.isNotEmpty) {
      widget.onPreviewOpened?.call();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.chooseAudioToLike)));
    }
  }

  Widget _previewButtons(
    Track track, {
    bool searchResult = false,
    bool includeLike = true,
  }) {
    final player = widget.player;
    return ListenableBuilder(
      listenable: player ?? widget.discovery,
      builder: (context, _) => Wrap(
        spacing: 4,
        children: [
          if (includeLike)
            LikeButton(
              library: widget.library,
              track: track,
              enabled: !widget.discovery.busy,
              onResolve:
                  searchResult &&
                      track.kind == SourceKind.bilibili &&
                      track.cid == null
                  ? () => _likeSearchResult(track)
                  : null,
            ),
          if (player != null)
            IconButton(
              key: ValueKey('preview-audio-${track.id}'),
              tooltip: context.l10n.previewAudio,
              onPressed: player.loading
                  ? null
                  : () => _play(track, MediaMode.audio),
              icon: const Icon(Icons.headphones_outlined),
            ),
          if (player?.supportsVideo ?? false)
            IconButton(
              key: ValueKey('preview-video-${track.id}'),
              tooltip: context.l10n.previewVideo,
              onPressed: player!.loading
                  ? null
                  : () => _play(track, MediaMode.video),
              icon: const Icon(Icons.play_circle_outline),
            ),
        ],
      ),
    );
  }

  void _openCreator(String id, String name, {CoverUri? avatar}) => widget
      .onCreator
      ?.call(FollowedCreator(id: id, name: name, avatar: avatar));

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
          ? controller.collectionResults
          : const <CatalogCollection>[];
      if (controller.preview.isNotEmpty) {
        final previewTrack =
            controller.selectedTracks.firstOrNull ?? controller.preview.first;
        return CustomScrollView(
          key: const PageStorageKey('discovery-preview'),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton.icon(
                      onPressed: widget.onBack ?? controller.clearPreview,
                      icon: const Icon(Icons.arrow_back),
                      label: Text(context.l10n.backToSearchResults),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        AlbumArtwork(cover: controller.previewCover, size: 76),
                        if (controller.previewTitle != null) ...[
                          const SizedBox(width: 14),
                          Expanded(child: TideTitle(controller.previewTitle!)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    _previewButtons(previewTrack, includeLike: false),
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
                                    child: Text(context.albumTitle(a)),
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
                ),
              ),
            ),
            SliverList.builder(
              itemCount: controller.preview.length,
              itemBuilder: (context, i) {
                final track = controller.preview[i];
                return ListTile(
                  leading: Checkbox(
                    value: controller.selected.contains(track.id),
                    onChanged: (value) =>
                        controller.toggle(track.id, value ?? false),
                  ),
                  title: Text(context.trackTitle(track)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.trackAuthor(track)),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _previewButtons(track),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        );
      }
      final controls = Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (controller.canUseDemo) ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: true, label: Text(context.l10n.demo)),
                  ButtonSegment(
                    value: false,
                    label: Text(context.l10n.bilibiliLive),
                  ),
                ],
                selected: {controller.useDemo},
                onSelectionChanged: controller.busy
                    ? null
                    : (values) => controller.provider(values.first),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: query,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: context.l10n.searchSource,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: context.l10n.search,
                  onPressed: controller.busy ? null : _submit,
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (controller.query.isNotEmpty &&
                controller.canBrowseCollections) ...[
              const SizedBox(height: 12),
              SegmentedButton<DiscoveryMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: DiscoveryMode.videos,
                    label: Text(context.l10n.videoSearch),
                  ),
                  ButtonSegment(
                    value: DiscoveryMode.collections,
                    label: Text(context.l10n.collectionSearch),
                  ),
                ],
                selected: {controller.mode},
                onSelectionChanged: controller.busy
                    ? null
                    : (selection) {
                        if (scroll.hasClients) scroll.jumpTo(0);
                        controller.selectResults(selection.first);
                      },
              ),
            ],
          ],
        ),
      );
      final results = CustomScrollView(
        key: const PageStorageKey('discovery-search'),
        controller: scroll,
        primary: false,
        physics: controller.hasMore
            ? const AlwaysScrollableScrollPhysics()
            : null,
        slivers: [
          if ((controller.busy && !controller.loadingMore) ||
              (controller.errorMessage != null && controller.pageError == null))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (controller.busy) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    if (controller.errorMessage case final error?) ...[
                      const SizedBox(height: 12),
                      Text(
                        context.message(error),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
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
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      key: ValueKey('collection-creator-${collection.id}'),
                      tooltip: context.l10n.viewCreator,
                      onPressed: () => _openCreator(
                        collection.creatorId,
                        context.l10n.creatorUid(collection.creatorId),
                        avatar: collection.cover,
                      ),
                      icon: const Icon(Icons.person_outline),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                onTap: controller.busy
                    ? null
                    : () => _openPreview(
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
                    if (track.creatorId case final creatorId?)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: ValueKey('search-creator-${track.id}'),
                          onPressed: () => _openCreator(
                            creatorId,
                            track.author,
                            avatar: track.cover,
                          ),
                          icon: const Icon(Icons.person_outline, size: 18),
                          label: Text(
                            context.trackAuthor(track),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                    else
                      Text(context.trackAuthor(track)),
                    if (popularity.isNotEmpty)
                      Wrap(
                        spacing: 12,
                        runSpacing: 2,
                        children: popularity.map(Text.new).toList(),
                      ),
                    _previewButtons(track, searchResult: true),
                  ],
                ),
                isThreeLine: popularity.isNotEmpty || track.creatorId != null,
                onTap: controller.busy
                    ? null
                    : () => _openPreview(track.source),
              );
            },
          ),
          if (controller.searched &&
              !controller.busy &&
              controller.errorMessage == null &&
              controller.results.isEmpty &&
              collections.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  controller.hasMore
                      ? context.l10n.scrollForMoreResults
                      : controller.mode == DiscoveryMode.collections
                      ? context.l10n.noLoadedCollections
                      : context.l10n.noSearchResults,
                ),
              ),
            ),
          if (controller.pageError case final error?)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: TideNotice(context.message(error), error: true),
              ),
            ),
          if (controller.loadingMore || controller.pageError != null)
            PaginationFooter(
              loading: controller.loadingMore,
              onRetry: () => controller.search(controller.query, more: true),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      );
      return Column(
        children: [
          controls,
          Expanded(
            child: ScrollPagination(
              onLoad:
                  widget.active &&
                      !controller.busy &&
                      controller.hasMore &&
                      controller.errorMessage == null
                  ? () => controller.search(controller.query, more: true)
                  : null,
              child: results,
            ),
          ),
        ],
      );
    },
  );
}
