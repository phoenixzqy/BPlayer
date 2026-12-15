import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
export 'artwork.dart';

String clock(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class AutoDismissActionSnackBar extends SnackBar {
  AutoDismissActionSnackBar({
    super.key,
    required super.content,
    required String actionLabel,
    required VoidCallback onAction,
    super.duration = const Duration(seconds: 5),
  }) : super(
         action: SnackBarAction(label: actionLabel, onPressed: onAction),
         persist: false,
       );
}

Future<void> perform(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.failure(error))));
    }
  }
}

Future<String?> askName(
  BuildContext context,
  String title, {
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 120,
        decoration: InputDecoration(labelText: context.l10n.albumName),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(context.l10n.save),
        ),
      ],
    ),
  );
  // The dialog route finishes its transition after its result completes.
  Future<void>.delayed(const Duration(seconds: 1), controller.dispose);
  return result;
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.illustration,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final Widget? illustration;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          illustration ??
              Icon(
                icon,
                size: 56,
                color: Theme.of(context).colorScheme.primary,
              ),
          const SizedBox(height: 20),
          Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 24), action!],
        ],
      ),
    ),
  );
}

class BulkSelectionToolbar extends StatelessWidget {
  const BulkSelectionToolbar({
    super.key,
    required this.active,
    required this.selectedCount,
    required this.totalCount,
    required this.onBegin,
    required this.onClose,
    required this.onSelectAll,
    required this.onClear,
    required this.primaryActionLabel,
    required this.onPrimaryAction,
    required this.onRemove,
    required this.canPrimaryAction,
    required this.canRemove,
    this.onPause,
    this.canPause = false,
  });
  final bool active;
  final int selectedCount;
  final int totalCount;
  final VoidCallback onBegin;
  final VoidCallback onClose;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final String primaryActionLabel;
  final VoidCallback onPrimaryAction;
  final VoidCallback onRemove;
  final bool canPrimaryAction;
  final bool canRemove;
  final VoidCallback? onPause;
  final bool canPause;

  @override
  Widget build(BuildContext context) {
    if (!active) {
      return OutlinedButton.icon(
        onPressed: totalCount == 0 ? null : onBegin,
        icon: const Icon(Icons.checklist),
        label: Text(context.l10n.bulkOperations),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(context.l10n.selectedChapters(selectedCount)),
        TextButton(
          onPressed: selectedCount == totalCount ? onClear : onSelectAll,
          child: Text(
            selectedCount == totalCount
                ? context.l10n.clearSelection
                : context.l10n.selectAll,
          ),
        ),
        PopupMenuButton<String>(
          tooltip: context.l10n.bulkActions,
          icon: const Icon(Icons.more_horiz),
          onSelected: (value) {
            if (value == 'primary') {
              onPrimaryAction();
            } else if (value == 'pause') {
              onPause?.call();
            } else {
              onRemove();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'primary',
              enabled: canPrimaryAction,
              child: Text(primaryActionLabel),
            ),
            if (onPause != null)
              PopupMenuItem(
                value: 'pause',
                enabled: canPause,
                child: Text(context.l10n.pauseSelectedDownloads),
              ),
            PopupMenuItem(
              value: 'remove',
              enabled: canRemove,
              child: Text(context.l10n.removeSelectedDownloads),
            ),
          ],
        ),
        IconButton(
          tooltip: context.l10n.exitBulkOperations,
          onPressed: onClose,
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}
