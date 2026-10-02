import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';

class BookmarksSheet extends StatefulWidget {
  const BookmarksSheet({
    super.key,
    required this.bookmarks,
    required this.onDelete,
    required this.onSeek,
  });

  final List<Bookmark> bookmarks;
  final Future<void> Function(Bookmark) onDelete;
  final ValueChanged<Duration> onSeek;

  @override
  State<BookmarksSheet> createState() => _BookmarksSheetState();
}

class _BookmarksSheetState extends State<BookmarksSheet> {
  late final _bookmarks = List<Bookmark>.of(widget.bookmarks);
  bool _deleting = false;

  Future<void> _delete(Bookmark bookmark) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      await perform(context, () async {
        await widget.onDelete(bookmark);
        if (mounted) setState(() => _bookmarks.remove(bookmark));
      });
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView.builder(
      shrinkWrap: true,
      itemCount: _bookmarks.isEmpty ? 2 : _bookmarks.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return ListTile(title: Text(context.l10n.bookmarks));
        }
        if (_bookmarks.isEmpty) {
          return ListTile(title: Text(context.l10n.noBookmarks));
        }
        final bookmark = _bookmarks[index - 1];
        return ListTile(
          key: ValueKey(bookmark.id),
          title: Text(
            bookmark.label.isEmpty
                ? context.l10n.bookmarkAt(clock(bookmark.position))
                : bookmark.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(clock(bookmark.position)),
          trailing: IconButton(
            tooltip: context.l10n.deleteBookmark,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _deleting ? null : () => _delete(bookmark),
            icon: Icon(
              Icons.delete_outline_rounded,
              semanticLabel: context.l10n.deleteBookmark,
            ),
          ),
          onTap: () => widget.onSeek(bookmark.position),
        );
      },
    ),
  );
}
