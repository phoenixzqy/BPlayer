import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'cache_controller.dart';

class CachePanel extends StatefulWidget {
  const CachePanel({super.key, required this.controller});
  final CacheController controller;

  @override
  State<CachePanel> createState() => _CachePanelState();
}

class _CachePanelState extends State<CachePanel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) perform(context, widget.controller.refresh);
    });
  }

  Future<void> _clear() async {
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
    if (confirmed != true || !mounted) return;
    await perform(context, () async {
      await widget.controller.clear();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.cacheCleared)));
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controller,
      widget.controller.downloads,
    ]),
    builder: (context, _) {
      final controller = widget.controller;
      final usage = controller.usage;
      final busy = controller.busy || controller.downloads.busy;
      String size(int bytes) =>
          context.l10n.cacheBytes((bytes / (1024 * 1024)).toStringAsFixed(2));
      return Card(
        margin: const EdgeInsets.only(top: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.cacheHeading,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(context.l10n.cacheDescription),
              if (usage != null) ...[
                const SizedBox(height: 12),
                Text(
                  '${context.l10n.cacheArtwork}: ${size(usage.artworkBytes)}',
                ),
                Text(
                  '${context.l10n.cacheIncomplete}: ${size(usage.incompleteBytes)}',
                ),
                Text(
                  '${context.l10n.cacheOffline}: ${size(usage.offlineBytes)}',
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => perform(context, controller.refresh),
                    icon: const Icon(Icons.refresh),
                    label: Text(context.l10n.cacheRefresh),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: busy ? null : _clear,
                    icon: const Icon(Icons.cleaning_services_outlined),
                    label: Text(context.l10n.cacheClear),
                  ),
                ],
              ),
              if (controller.busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      );
    },
  );
}
