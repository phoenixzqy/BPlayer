import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/tide_surface.dart';
import 'cache_controller.dart';

class CachePanel extends StatelessWidget {
  const CachePanel({
    super.key,
    required this.controller,
    required this.savedBytes,
    this.onClearDownloads,
  });

  final CacheController? controller;
  final int savedBytes;
  final VoidCallback? onClearDownloads;

  Future<void> _clear(BuildContext context, CacheController cache) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.cacheClear),
        content: Text(context.l10n.cacheConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.cacheClear),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await perform(context, () async {
      await cache.clear();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.cacheCleared)));
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller?.downloads]),
    builder: (context, _) {
      final cache = controller;
      final usage = cache?.usage;
      final busy = cache?.busy ?? false;
      final theme = Theme.of(context);
      final l10n = context.l10n;
      Widget metric(String label, int? bytes) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            bytes == null
                ? '—'
                : l10n.cacheBytes((bytes / (1024 * 1024)).toStringAsFixed(2)),
            style: theme.textTheme.titleLarge,
          ),
        ],
      );
      return TidePanel(
        radius: 16,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.storageHeading, style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 24,
                runSpacing: 8,
                children: [
                  metric(l10n.cacheOffline, usage?.offlineBytes ?? savedBytes),
                  if (cache != null) ...[
                    metric(l10n.cacheArtwork, usage?.artworkBytes),
                    metric(l10n.cacheIncomplete, usage?.incompleteBytes),
                  ],
                ],
              ),
              if (busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : onClearDownloads,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: Text(l10n.clearAllDownloads),
                  ),
                  if (cache != null)
                    FilledButton.tonalIcon(
                      onPressed: busy || cache.downloads.busy
                          ? null
                          : () => _clear(context, cache),
                      icon: const Icon(Icons.cleaning_services_outlined),
                      label: Text(l10n.cacheClear),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
