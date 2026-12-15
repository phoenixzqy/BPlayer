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
import '../../shared/widgets/media_tiles.dart';
import '../../shared/widgets/scroll_pagination.dart';
import '../library/library_controller.dart';
import '../library/like_button.dart';
import '../player/player_controller.dart';
import 'discovery_controller.dart';
import 'discovery_topics.dart';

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
  final searchFocus = FocusNode();
  @override
  void initState() {
    super.initState();
    searchFocus.addListener(_focusChanged);
    _activate();
  }

  void _focusChanged() {
    final controller = widget.discovery;
    if (searchFocus.hasFocus &&
        controller.keywords.isEmpty &&
        controller.keywordFailure == null) {
      controller.loadKeywords();
    }
  }

  @override
  void didUpdateWidget(DiscoveryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active || oldWidget.discovery != widget.discovery) {
      _activate();
    }
  }

  void _activate() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) widget.discovery.activate();
    });
  }

  @override
  void dispose() {
    query.dispose();
    searchFocus.dispose();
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
    searchFocus.unfocus();
    final value = query.text.trim();
    if (widget.discovery.busy ||
        (value.isEmpty && !widget.discovery.supportsFeed)) {
      return;
    }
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

  List<Widget> _popularity(BuildContext context, Track track) {
    final popularity = track.popularity;
    if (track.duration <= Duration.zero &&
        (popularity == null || popularity.isEmpty)) {
      return const [];
    }
    final format = NumberFormat.compact(
      locale: Localizations.localeOf(context).toLanguageTag(),
    );
    Widget metric(IconData icon, int value, String Function(String) label) {
      final number = format.format(value);
      return Tooltip(
        message: label(number),
        child: Semantics(
          label: label(number),
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              Icon(icon, size: 15),
              Text(number, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      );
    }

    return [
      if (popularity?.plays case final value?)
        metric(Icons.play_circle_outline, value, context.l10n.searchPlayCount),
      if (popularity?.favorites case final value?)
        metric(Icons.star_outline, value, context.l10n.searchFavoriteCount),
      if (popularity?.danmaku case final value?)
        metric(
          Icons.subtitles_outlined,
          value,
          context.l10n.searchDanmakuCount,
        ),
      if (popularity?.comments case final value?)
        metric(
          Icons.chat_bubble_outline,
          value,
          context.l10n.searchCommentCount,
        ),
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
            MediaRows(
              count: controller.preview.length,
              itemBuilder: (context, i) {
                final track = controller.preview[i];
                return MediaTile(
                  key: ValueKey(track.id),
                  cover: track.cover,
                  title: context.trackTitle(track),
                  selected: controller.selected.contains(track.id),
                  selectionControl: Checkbox(
                    value: controller.selected.contains(track.id),
                    onChanged: (value) =>
                        controller.toggle(track.id, value ?? false),
                  ),
                  subtitle: Text(context.trackAuthor(track)),
                  actions: [_previewButtons(track)],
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
                    : (values) {
                        controller.provider(values.first);
                        query.clear();
                        _activate();
                      },
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              focusNode: searchFocus,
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
            if (controller.supportsFeed ||
                (controller.query.isNotEmpty &&
                    controller.canBrowseCollections)) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (controller.canBrowseCollections)
                    SegmentedButton<DiscoveryMode>(
                      style: SegmentedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                      ),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: DiscoveryMode.videos,
                          icon: Icon(
                            Icons.video_library_outlined,
                            semanticLabel: context.l10n.videoSearch,
                          ),
                          tooltip: context.l10n.videoSearch,
                        ),
                        ButtonSegment(
                          value: DiscoveryMode.collections,
                          icon: Icon(
                            Icons.collections_bookmark_outlined,
                            semanticLabel: context.l10n.collectionSearch,
                          ),
                          tooltip: context.l10n.collectionSearch,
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
                  if (controller.supportsFeed) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: DiscoveryTopics(
                        controller: controller,
                        focus: searchFocus,
                        onKeyword: (keyword) {
                          query.text = keyword;
                          searchFocus.unfocus();
                          if (scroll.hasClients) scroll.jumpTo(0);
                          controller.submit(keyword);
                        },
                        onCategory: (category) {
                          query.clear();
                          if (scroll.hasClients) scroll.jumpTo(0);
                          controller.selectCategory(category);
                        },
                      ),
                    ),
                  ],
                ],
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
                      if (controller.supportsFeed && controller.query.isEmpty)
                        TextButton(
                          onPressed: () => controller.search(''),
                          child: Text(context.l10n.accountRetry),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          MediaRows(
            count: collections.length,
            itemBuilder: (context, i) {
              final collection = collections[i];
              return MediaTile(
                key: ValueKey(collection.id),
                cover: collection.cover,
                title: collection.title,
                subtitle: Text(
                  context.l10n.collectionVideoCount(
                    collection.kind == CollectionKind.season
                        ? context.l10n.collectionKindSeason
                        : context.l10n.collectionKindSeries,
                    collection.videoCount,
                  ),
                ),
                actions: [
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
                ],
                onOpen: controller.busy
                    ? null
                    : () => _openPreview(
                        collection.source,
                        cover: collection.cover,
                        title: collection.title,
                      ),
              );
            },
          ),
          MediaRows(
            count: controller.results.length,
            itemBuilder: (context, i) {
              final track = controller.results[i];
              final popularity = _popularity(context, track);
              final byline = Text(
                context.trackAuthor(track),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              );
              return MediaTile(
                duration: track.duration > Duration.zero
                    ? clock(track.duration)
                    : null,
                key: ValueKey(track.id),
                title: context.trackTitle(track),
                cover: track.cover,
                subtitle: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (track.creatorId case final creatorId?)
                      InkWell(
                        key: ValueKey('search-creator-${track.id}'),
                        onTap: () => _openCreator(
                          creatorId,
                          track.author,
                          avatar: track.cover,
                        ),
                        child: SizedBox(
                          height: 48,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: 1,
                            child: byline,
                          ),
                        ),
                      )
                    else
                      byline,
                    if (popularity.isNotEmpty)
                      Wrap(spacing: 12, runSpacing: 2, children: popularity),
                  ],
                ),
                actions: [_previewButtons(track, searchResult: true)],
                onOpen: controller.busy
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
