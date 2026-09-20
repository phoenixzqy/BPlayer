import 'package:flutter/material.dart';
import '../../core/catalog.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'following_controller.dart';

class FollowingView extends StatelessWidget {
  const FollowingView({
    super.key,
    required this.controller,
    required this.onAccount,
    required this.onVideo,
    required this.onCollection,
    this.previewBusy = false,
  });
  final FollowingController controller;
  final VoidCallback onAccount;
  final ValueChanged<Track> onVideo;
  final ValueChanged<CatalogCollection> onCollection;
  final bool previewBusy;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.signedIn) {
        return EmptyState(
          icon: Icons.people_outline,
          title: context.l10n.followingHeading,
          message: controller.followingError == null
              ? context.l10n.followingSignIn
              : context.message(controller.followingError!),
          action: FilledButton(
            onPressed: onAccount,
            child: Text(context.l10n.account),
          ),
        );
      }
      final creator = controller.selected;
      final browsing = creator != null;
      final busy = browsing
          ? controller.loadingCreator
          : controller.loadingFollowing;
      final error = browsing
          ? controller.creatorError
          : controller.followingError;
      final loaded = browsing
          ? controller.creatorLoaded
          : controller.followingLoaded;
      final page = browsing ? controller.creatorPage : controller.followingPage;
      final hasMore = browsing
          ? controller.creatorHasMore
          : controller.followingHasMore;
      final followers = controller.filteredCreators;
      final videos = controller.videos;
      final collections = controller.collections;
      final count = !browsing
          ? followers.length
          : controller.content == CreatorContent.videos
          ? videos.length
          : collections.length;
      Future<void> load(int next) => browsing
          ? controller.loadCreator(page: next)
          : controller.loadFollowing(page: next);
      return CustomScrollView(
        key: ValueKey('${creator?.id}:${controller.content.name}'),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (creator != null) ...[
                    TextButton.icon(
                      onPressed: controller.backToFollowing,
                      icon: const Icon(Icons.arrow_back),
                      label: Text(context.l10n.backToFollowing),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        AlbumArtwork(cover: creator.avatar, size: 48),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            creator.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final content in CreatorContent.values)
                          ChoiceChip(
                            label: Text(
                              content == CreatorContent.videos
                                  ? context.l10n.videoSearch
                                  : context.l10n.followingPlaylists,
                            ),
                            selected: controller.content == content,
                            onSelected: (_) => controller.setContent(content),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(context.l10n.creatorBrowseHelp),
                  ] else ...[
                    Text(
                      context.l10n.followingHeading,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(context.l10n.followingReadOnly),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: ValueKey(
                        'following-filter:${controller.scopeRevision}',
                      ),
                      initialValue: controller.filter,
                      maxLength: 120,
                      onChanged: controller.setFilter,
                      decoration: InputDecoration(
                        labelText: context.l10n.filterFollowingPage,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(context.l10n.followingFilterHelp),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy ? null : () => load(1),
                    icon: const Icon(Icons.refresh),
                    label: Text(
                      browsing
                          ? context.l10n.refresh
                          : context.l10n.syncFollowing,
                    ),
                  ),
                  if (busy || previewBusy) ...[
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      context.message(error),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    if (loaded) Text(context.l10n.previousPageRetained),
                  ],
                  if (!loaded && !busy && error == null) ...[
                    const SizedBox(height: 20),
                    Text(context.l10n.followingSyncHelp),
                  ],
                  if (loaded) ...[
                    const SizedBox(height: 16),
                    Text(
                      browsing
                          ? context.l10n.creatorPageStatus(page)
                          : context.l10n.followingPageStatus(
                              page,
                              controller.followingTotal,
                            ),
                    ),
                    if (count == 0) ...[
                      const SizedBox(height: 12),
                      Text(
                        browsing
                            ? context.l10n.creatorPageEmpty
                            : controller.filter.trim().isEmpty
                            ? context.l10n.followingEmpty
                            : context.l10n.followingFilterEmpty,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: count,
            itemBuilder: (context, index) {
              if (!browsing) {
                final item = followers[index];
                return ListTile(
                  leading: AlbumArtwork(cover: item.avatar, size: 48),
                  title: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(context.l10n.creatorBrowseAction),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => controller.openCreator(item),
                );
              }
              if (controller.content == CreatorContent.videos) {
                final item = videos[index];
                return ListTile(
                  leading: AlbumArtwork(cover: item.cover, size: 48),
                  title: Text(
                    context.trackTitle(item),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    context.trackAuthor(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.playlist_add),
                  onTap: previewBusy ? null : () => onVideo(item),
                );
              }
              final item = collections[index];
              return ListTile(
                leading: AlbumArtwork(cover: item.cover, size: 48),
                title: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  context.l10n.collectionVideoCount(
                    item.kind == CollectionKind.season
                        ? context.l10n.collectionKindSeason
                        : context.l10n.collectionKindSeries,
                    item.videoCount,
                  ),
                ),
                trailing: const Icon(Icons.playlist_add),
                onTap: previewBusy ? null : () => onCollection(item),
              );
            },
          ),
          if (loaded)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: busy || page <= 1
                          ? null
                          : () => load(page - 1),
                      child: Text(context.l10n.previousPage),
                    ),
                    OutlinedButton(
                      onPressed: busy || !hasMore ? null : () => load(page + 1),
                      child: Text(context.l10n.loadNextPage),
                    ),
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    },
  );
}
