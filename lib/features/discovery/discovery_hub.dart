import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import '../../core/following.dart';
import '../../l10n/l10n.dart';
import '../following/following_controller.dart';
import '../following/following_view.dart';
import '../library/library_controller.dart';
import '../player/player_controller.dart';
import '../player/preview_actions.dart';
import 'discovery_controller.dart';
import 'discovery_view.dart';

class DiscoveryHub extends StatefulWidget {
  const DiscoveryHub({
    super.key,
    required this.discovery,
    required this.library,
    required this.onImported,
    required this.onAccount,
    this.player,
    this.onWatch,
    this.onNavigationChanged,
    this.following,
    this.initialFollowing = false,
    this.active = true,
  });
  final DiscoveryController discovery;
  final LibraryController library;
  final FollowingController? following;
  final VoidCallback onImported;
  final VoidCallback onAccount;
  final PlayerController? player;
  final VoidCallback? onWatch;
  final VoidCallback? onNavigationChanged;
  final bool initialFollowing;
  final bool active;
  @override
  State<DiscoveryHub> createState() => DiscoveryHubState();
}

class DiscoveryHubState extends State<DiscoveryHub>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: _following ? 1 : 0,
  );
  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  late bool _following = widget.initialFollowing;
  bool _previewing = false;
  bool _returnToFollowingAfterPreview = false;
  bool _returnToSearchAfterCreator = false;

  @override
  void initState() {
    super.initState();
    _activateFollowing();
  }

  @override
  void didUpdateWidget(DiscoveryHub oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) _activateFollowing();
  }

  void _activateFollowing() {
    if (!widget.active || !_following) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final following = widget.following;
      if (!mounted || !widget.active || !_following || following == null) {
        return;
      }
      if (following.selected != null) {
        unawaited(following.activateCreator());
      } else if (!following.favoritesOnly) {
        unawaited(following.activate());
      }
    });
  }

  bool get canGoBack =>
      widget.discovery.preview.isNotEmpty ||
      (_following && widget.following?.selected != null) ||
      _following;

  void goBack() {
    if (widget.discovery.preview.isNotEmpty) {
      widget.discovery.clearPreview();
      if (_returnToFollowingAfterPreview) {
        setState(() {
          _following = true;
          _returnToFollowingAfterPreview = false;
        });
      }
      widget.onNavigationChanged?.call();
      return;
    }
    if (_following && widget.following?.selected != null) {
      widget.following!.backToFollowing();
      if (_returnToSearchAfterCreator) {
        setState(() {
          _following = false;
          _returnToSearchAfterCreator = false;
        });
      }
      if (_following) unawaited(widget.following?.activate());
      widget.onNavigationChanged?.call();
      return;
    }

    if (_following) {
      setState(() => _following = false);
      widget.onNavigationChanged?.call();
    }
  }

  Future<void> _openCreator(
    FollowedCreator creator, {
    required bool fromSearch,
  }) async {
    final following = widget.following;
    if (following == null) return;
    setState(() {
      _following = true;
      _returnToSearchAfterCreator = fromSearch;
    });
    widget.onNavigationChanged?.call();
    await following.openCreator(creator, allowAnonymous: fromSearch);
  }

  Future<void> _preview(String source, {CoverUri? cover, String? title}) async {
    if (_previewing || widget.discovery.busy) return;
    setState(() => _previewing = true);
    try {
      final returnToFollowing = _following;
      await widget.discovery.import(source, cover: cover, title: title);
      if (mounted && widget.discovery.preview.isNotEmpty) {
        setState(() {
          _returnToFollowingAfterPreview = returnToFollowing;
          _following = false;
        });
        widget.onNavigationChanged?.call();
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final following = widget.following;
    final search = DiscoveryView(
      active: widget.active && !_following,
      discovery: widget.discovery,
      library: widget.library,
      player: widget.player,
      onWatch: widget.onWatch,
      onImported: widget.onImported,
      onBack: goBack,
      onPreviewOpened: widget.onNavigationChanged,
      onCreator: (creator) => _openCreator(creator, fromSearch: true),
    );
    if (following == null) return search;
    if (_tabs.index != (_following ? 1 : 0)) {
      _tabs.animateTo(_following ? 1 : 0);
    }
    return Column(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: TabBar(
              controller: _tabs,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              tabs: [
                Tab(
                  key: const ValueKey('discovery-search-tab'),
                  text: context.l10n.searchAndImport,
                ),
                Tab(
                  key: const ValueKey('discovery-following-tab'),
                  text: context.l10n.followingHeading,
                ),
              ],
              onTap: (index) {
                if (index == 1 && _following && following.selected == null) {
                  return;
                }
                setState(() => _following = index == 1);
                if (_following) unawaited(following.activate());
                widget.onNavigationChanged?.call();
              },
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _following ? 1 : 0,
            children: [
              search,
              FollowingView(
                videoActions: widget.player == null
                    ? null
                    : (track) => PreviewActions(
                        player: widget.player!,
                        track: track,
                        onWatch: widget.onWatch,
                      ),
                controller: following,
                active: widget.active && _following,
                onAccount: widget.onAccount,
                previewBusy: _previewing,
                onVideo: (item) =>
                    _preview(item.source, cover: item.cover, title: item.title),
                onCollection: (item) =>
                    _preview(item.source, cover: item.cover, title: item.title),
                onCreator: (creator) =>
                    _openCreator(creator, fromSearch: false),
                onNavigationChanged: widget.onNavigationChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
