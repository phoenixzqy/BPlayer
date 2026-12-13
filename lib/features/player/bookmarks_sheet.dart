import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/tide_surface.dart';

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
  AppMessage? _error;

  Future<void> _delete(Bookmark bookmark) async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.onDelete(bookmark);
      if (mounted) setState(() => _bookmarks.remove(bookmark));
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is AppFailure
              ? error.presentation
              : const AppMessage(MessageKey.operationFailed);
        });
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.bookmarks_outlined),
          title: Text(
            context.l10n.bookmarks,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TideNotice(
              context.message(_error!),
              error: true,
              compact: true,
            ),
          ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: _bookmarks.isEmpty ? 1 : _bookmarks.length,
            itemBuilder: (context, index) {
              if (_bookmarks.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: TideNotice(context.l10n.noBookmarks),
                );
              }
              final bookmark = _bookmarks[index];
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
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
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
        ),
      ],
    ),
  );
}
