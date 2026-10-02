import 'package:flutter/material.dart';

import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/page_navigation_button.dart';
import 'following_controller.dart';
import 'confirm_unfollow.dart';

class FollowingView extends StatelessWidget {
  const FollowingView({
    super.key,
    required this.controller,
    required this.onAccount,
    required this.onVideo,
    required this.onCollection,
    this.previewBusy = false,
    this.onNavigationChanged,
    this.onCreator,
  });
  final FollowingController controller;
  final VoidCallback onAccount;
  final ValueChanged<Track> onVideo;
  final ValueChanged<CatalogCollection> onCollection;
  final bool previewBusy;
  final VoidCallback? onNavigationChanged;
  final ValueChanged<FollowedCreator>? onCreator;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.signedIn &&
          !controller.favoritesOnly &&
          controller.selected == null) {
        return EmptyState(
          icon: Icons.people_outline,
          title: context.l10n.followingHeading,
          message: controller.followingError == null
              ? context.l10n.followingSignIn
              : context.message(controller.followingError!),
          action: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: onAccount,
                child: Text(context.l10n.account),
              ),
              if (controller.favorites != null)
                OutlinedButton(
                  onPressed: () => controller.showFavorites(true),
                  child: Text(context.l10n.favoriteCreators),
                ),
            ],
          ),
        );
      }
      final creator = controller.selected;
      final browsing = creator != null;
      final local = controller.favoritesOnly;
      final busy = browsing
          ? controller.loadingCreator
          : local
          ? controller.loadingFavorites
          : controller.loadingFollowing;
      final error = browsing
          ? controller.creatorError
          : local
          ? controller.favoriteError
          : controller.followingError;
      final loaded = browsing
          ? controller.creatorLoaded
          : local
          ? controller.favoritesLoaded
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
          : local
          ? controller.loadFavorites()
          : controller.loadFollowing(page: next);
      return CustomScrollView(
        key: PageStorageKey('${creator?.id}:${controller.content.name}'),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (creator != null) ...[
                    TextButton.icon(
                      onPressed: () {
                        controller.backToFollowing();
                        onNavigationChanged?.call();
                      },
                      icon: const Icon(Icons.arrow_back),
                      label: Text(context.l10n.backToPrevious),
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
                        if (controller.favorites != null)
                          IconButton(
                            tooltip: controller.isFavorite(creator.id)
                                ? context.l10n.favoriteRemove
                                : context.l10n.favoriteAdd,
                            onPressed: controller.savingFavorite
                                ? null
                                : () => controller.toggleFavorite(creator),
                            icon: Icon(
                              controller.isFavorite(creator.id)
                                  ? Icons.star
                                  : Icons.star_border,
                            ),
                          ),
                      ],
                    ),
                    if (controller.canManageRelation) ...[
                      const SizedBox(height: 12),
                      _RelationAction(
                        controller: controller,
                        onAccount: onAccount,
                      ),
                      if (controller.relationError case final error?) ...[
                        const SizedBox(height: 8),
                        Text(
                          context.message(error),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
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
                    if (controller.favorites != null) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text(context.l10n.followingHeading),
                            selected: !local,
                            onSelected: (_) => controller.showFavorites(false),
                          ),
                          ChoiceChip(
                            label: Text(context.l10n.favoriteCreators),
                            selected: local,
                            onSelected: (_) => controller.showFavorites(true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(context.l10n.favoriteScope),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      key: ValueKey(
                        'following-filter:${controller.scopeRevision}',
                      ),
                      initialValue: controller.filter,
                      maxLength: 120,
                      onChanged: controller.setFilter,
                      decoration: InputDecoration(
                        labelText: local
                            ? context.l10n.favoriteFilter
                            : context.l10n.filterFollowingPage,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!local) Text(context.l10n.followingFilterHelp),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy || controller.changingRelation
                        ? null
                        : () => load(1),
                    icon: const Icon(Icons.refresh),
                    label: Text(
                      browsing || local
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
                  if (controller.favoriteError != null &&
                      controller.favoriteError != error) ...[
                    const SizedBox(height: 12),
                    Text(
                      context.message(controller.favoriteError!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (!browsing && controller.relationError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        context.message(controller.relationError!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (!loaded && !busy && error == null) ...[
                    const SizedBox(height: 20),
                    Text(context.l10n.followingSyncHelp),
                  ],
                  if (loaded) ...[
                    const SizedBox(height: 16),
                    Text(
                      browsing
                          ? context.l10n.creatorPageStatus(page)
                          : local
                          ? context.l10n.favoriteCreators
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
                            : local
                            ? context.l10n.favoriteEmpty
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
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!local && controller.canManageRelation)
                        IconButton(
                          key: ValueKey('unfollow-creator:${item.id}'),
                          tooltip: context.l10n.unfollowCreator,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: controller.canUnfollowFromList
                              ? () => confirmUnfollow(
                                  context,
                                  controller: controller,
                                  creator: item,
                                  fromFollowingList: true,
                                )
                              : null,
                          icon: Icon(
                            Icons.person_remove_outlined,
                            semanticLabel: context.l10n.unfollowCreator,
                          ),
                        ),
                      if (controller.favorites == null)
                        const Icon(Icons.chevron_right)
                      else
                        IconButton(
                          tooltip: controller.isFavorite(item.id)
                              ? context.l10n.favoriteRemove
                              : context.l10n.favoriteAdd,
                          onPressed:
                              controller.savingFavorite ||
                                  controller.loadingFavorites
                              ? null
                              : () => controller.toggleFavorite(item),
                          icon: Icon(
                            controller.isFavorite(item.id)
                                ? Icons.star
                                : Icons.star_border,
                          ),
                        ),
                    ],
                  ),
                  onTap: () {
                    if (onCreator != null) {
                      onCreator!(item);
                    } else {
                      controller.openCreator(item);
                      onNavigationChanged?.call();
                    }
                  },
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
          if (loaded && (browsing || !local))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    PageNavigationButton(
                      onPressed:
                          busy || controller.changingRelation || page <= 1
                          ? null
                          : () => load(page - 1),
                      child: Text(context.l10n.previousPage),
                    ),
                    PageNavigationButton(
                      onPressed: busy || controller.changingRelation || !hasMore
                          ? null
                          : () => load(page + 1),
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

class _RelationAction extends StatelessWidget {
  const _RelationAction({required this.controller, required this.onAccount});

  final FollowingController controller;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    if (!controller.signedIn) {
      return OutlinedButton.icon(
        onPressed: onAccount,
        icon: const Icon(Icons.login),
        label: Text(context.l10n.signInToFollow),
      );
    }
    if (controller.loadingRelation) {
      return OutlinedButton.icon(
        onPressed: null,
        icon: const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: Text(context.l10n.checkingFollowStatus),
      );
    }
    return switch (controller.relation) {
      CreatorRelation.following => OutlinedButton.icon(
        key: const ValueKey('unfollow-creator'),
        onPressed: () => confirmUnfollow(
          context,
          controller: controller,
          creator: controller.selected!,
          fromFollowingList: false,
        ),
        icon: const Icon(Icons.person_remove_outlined),
        label: Text(context.l10n.unfollowCreator),
      ),
      CreatorRelation.notFollowing => FilledButton.icon(
        key: const ValueKey('follow-creator'),
        onPressed: () => controller.setCreatorFollowed(true),
        icon: const Icon(Icons.person_add_outlined),
        label: Text(context.l10n.followCreator),
      ),
      CreatorRelation.blocked => OutlinedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.block),
        label: Text(context.l10n.creatorBlocked),
      ),
      null => OutlinedButton.icon(
        onPressed: controller.loadRelation,
        icon: const Icon(Icons.refresh),
        label: Text(context.l10n.retryFollowStatus),
      ),
    };
  }
}
