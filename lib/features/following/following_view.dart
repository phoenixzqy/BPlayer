import 'package:flutter/material.dart';

import '../../core/catalog.dart';
import '../../core/following.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/scroll_pagination.dart';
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
    this.active = true,
    this.onNavigationChanged,
    this.onCreator,
  });
  final FollowingController controller;
  final VoidCallback onAccount;
  final ValueChanged<Track> onVideo;
  final ValueChanged<CatalogCollection> onCollection;
  final bool previewBusy;
  final bool active;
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
      final hasMore = browsing
          ? controller.creatorHasMore
          : !local && controller.followingHasMore;
      final followers = controller.filteredCreators;
      final videos = controller.videos;
      final collections = controller.collections;
      final count = !browsing
          ? followers.length
          : controller.content == CreatorContent.videos
          ? videos.length
          : collections.length;
      final paging = browsing
          ? controller.loadingMoreCreator
          : !local && controller.loadingMoreFollowing;
      final pageError = browsing
          ? controller.creatorPageError
          : local
          ? null
          : controller.followingPageError;
      final inlineError = pageError == null ? error : null;
      final progress = LinearProgressIndicator(
        semanticsLabel: controller.syncingFollowing && !browsing
            ? context.l10n.syncFollowing
            : null,
      );
      final results = ScrollPagination(
        key: ValueKey((creator?.id, browsing ? controller.content : local)),
        onLoad:
            active &&
                loaded &&
                hasMore &&
                !busy &&
                !previewBusy &&
                !controller.changingRelation &&
                error == null
            ? browsing
                  ? controller.loadNextCreator
                  : controller.loadNextFollowing
            : null,
        child: CustomScrollView(
          key: PageStorageKey((
            creator?.id,
            browsing ? controller.content : local,
          )),
          primary: false,
          physics: hasMore ? const AlwaysScrollableScrollPhysics() : null,
          slivers: [
            if (inlineError != null ||
                controller.favoriteError != null ||
                (!browsing && controller.relationError != null) ||
                (loaded && count == 0))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (inlineError != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          context.message(inlineError),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        if (browsing)
                          TextButton(
                            onPressed: controller.loadCreator,
                            child: Text(context.l10n.accountRetry),
                          ),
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
                      if (loaded) ...[
                        if (count == 0) ...[
                          const SizedBox(height: 12),
                          Text(
                            browsing && hasMore
                                ? context.l10n.scrollForMoreResults
                                : browsing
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
            if (pageError != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    context.message(pageError),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (paging || pageError != null)
              PaginationFooter(
                loading: paging,
                onRetry: browsing
                    ? () => controller.loadNextCreator(retry: true)
                    : () => controller.loadNextFollowing(retry: true),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      );
      if (creator != null) {
        return Column(
          children: [
            _CreatorHeader(
              controller: controller,
              creator: creator,
              onAccount: onAccount,
              onBack: () {
                controller.backToFollowing();
                onNavigationChanged?.call();
              },
            ),
            if ((busy && !paging) || previewBusy) progress,
            Expanded(child: results),
          ],
        );
      }
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: ValueKey(
                          'following-filter:${controller.scopeRevision}:$local',
                        ),
                        initialValue: controller.filter,
                        maxLength: 120,
                        onChanged: controller.setFilter,
                        decoration: InputDecoration(
                          counterText: '',
                          prefixIcon: const Icon(Icons.search),
                          labelText: local
                              ? context.l10n.favoriteFilter
                              : context.l10n.filterFollowingPage,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: local
                          ? context.l10n.refresh
                          : context.l10n.syncFollowing,
                      onPressed: busy || controller.changingRelation
                          ? null
                          : local
                          ? controller.loadFavorites
                          : controller.syncFollowing,
                      icon: const Icon(Icons.sync),
                    ),
                  ],
                ),
                if ((busy && !paging) || previewBusy) ...[
                  const SizedBox(height: 8),
                  progress,
                ],
              ],
            ),
          ),
          Expanded(child: results),
        ],
      );
    },
  );
}

class _CreatorHeader extends StatelessWidget {
  const _CreatorHeader({
    required this.controller,
    required this.creator,
    required this.onAccount,
    required this.onBack,
  });

  final FollowingController controller;
  final FollowedCreator creator;
  final VoidCallback onAccount;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: context.l10n.backToPrevious,
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
            ),
            AlbumArtwork(cover: creator.avatar, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                creator.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (controller.canManageRelation)
              _RelationAction(controller: controller, onAccount: onAccount),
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
        if (controller.relationError case final error?)
          Text(
            context.message(error),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final content in CreatorContent.values)
              ChoiceChip(
                showCheckmark: false,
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
      ],
    ),
  );
}

class _RelationAction extends StatelessWidget {
  const _RelationAction({required this.controller, required this.onAccount});

  final FollowingController controller;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    if (!controller.signedIn) {
      return IconButton(
        onPressed: onAccount,
        icon: const Icon(Icons.login),
        tooltip: context.l10n.signInToFollow,
      );
    }
    if (controller.loadingRelation) {
      return IconButton(
        onPressed: null,
        icon: const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        tooltip: context.l10n.checkingFollowStatus,
      );
    }
    return switch (controller.relation) {
      CreatorRelation.following => IconButton(
        key: const ValueKey('unfollow-creator'),
        onPressed: () => confirmUnfollow(
          context,
          controller: controller,
          creator: controller.selected!,
          fromFollowingList: false,
        ),
        icon: const Icon(Icons.person_remove_outlined),
        tooltip: context.l10n.unfollowCreator,
      ),
      CreatorRelation.notFollowing => IconButton(
        key: const ValueKey('follow-creator'),
        onPressed: () => controller.setCreatorFollowed(true),
        icon: const Icon(Icons.person_add_outlined),
        tooltip: context.l10n.followCreator,
      ),
      CreatorRelation.blocked => IconButton(
        onPressed: null,
        icon: const Icon(Icons.block),
        tooltip: context.l10n.creatorBlocked,
      ),
      null => IconButton(
        onPressed: controller.loadRelation,
        icon: const Icon(Icons.refresh),
        tooltip: context.l10n.retryFollowStatus,
      ),
    };
  }
}
