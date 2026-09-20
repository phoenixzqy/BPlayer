import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import '../../l10n/l10n.dart';
import '../following/following_controller.dart';
import '../following/following_view.dart';
import '../library/library_controller.dart';
import 'discovery_controller.dart';
import 'discovery_view.dart';

class DiscoveryHub extends StatefulWidget {
  const DiscoveryHub({
    super.key,
    required this.discovery,
    required this.library,
    required this.onImported,
    required this.onAccount,
    this.following,
    this.initialFollowing = false,
  });
  final DiscoveryController discovery;
  final LibraryController library;
  final FollowingController? following;
  final VoidCallback onImported;
  final VoidCallback onAccount;
  final bool initialFollowing;
  @override
  State<DiscoveryHub> createState() => _DiscoveryHubState();
}

class _DiscoveryHubState extends State<DiscoveryHub> {
  late bool _following = widget.initialFollowing;
  bool _previewing = false;
  Future<void> _preview(String source, {CoverUri? cover, String? title}) async {
    if (_previewing || widget.discovery.busy) return;
    setState(() => _previewing = true);
    try {
      await widget.discovery.import(source, cover: cover, title: title);
      if (mounted) setState(() => _following = false);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final following = widget.following;
    final search = DiscoveryView(
      discovery: widget.discovery,
      library: widget.library,
      onImported: widget.onImported,
    );
    if (following == null) return search;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text(context.l10n.searchAndImport),
                  selected: !_following,
                  onSelected: (_) => setState(() => _following = false),
                ),
                ChoiceChip(
                  label: Text(context.l10n.followingHeading),
                  selected: _following,
                  onSelected: (_) => setState(() => _following = true),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _following
              ? FollowingView(
                  controller: following,
                  onAccount: widget.onAccount,
                  previewBusy: _previewing,
                  onVideo: (item) => _preview(
                    item.source,
                    cover: item.cover,
                    title: item.title,
                  ),
                  onCollection: (item) => _preview(
                    item.source,
                    cover: item.cover,
                    title: item.title,
                  ),
                )
              : search,
        ),
      ],
    );
  }
}
