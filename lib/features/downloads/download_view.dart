import 'package:flutter/material.dart';
import '../../shared/widgets/common.dart';
import 'download_controller.dart';

class DownloadView extends StatelessWidget {
  const DownloadView({super.key, required this.downloads});
  final DownloadController downloads;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: downloads,
    builder: (context, _) {
      final items = downloads.items.values.toList();
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Keep a chapter close',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Save original demo audio or files you have permission to copy. One active copy · 1 GB storage limit.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Bilibili downloads: unsupported (rights not established). Network download/resume is not enabled in this prototype.',
                  ),
                  if (downloads.busy)
                    TextButton.icon(
                      onPressed: downloads.cancel,
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Cancel active copy'),
                    ),
                ],
              ),
            ),
          ),
          if (items.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.offline_pin_outlined,
                title: 'Ready for offline listening',
                message:
                    'Open an album, then use a chapter’s menu → Save offline.',
              ),
            ),
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              return ListTile(
                leading: Icon(
                  item.state == DownloadState.ready
                      ? Icons.offline_pin
                      : Icons.downloading,
                ),
                title: Text(item.track.title),
                subtitle: Text(
                  item.error ??
                      '${item.state.name} · ${(item.bytes / 1024 / 1024).toStringAsFixed(1)} MB',
                ),
                trailing: item.state != DownloadState.copying
                    ? IconButton(
                        tooltip: 'Remove offline copy',
                        onPressed: () => perform(
                          context,
                          () => downloads.remove(item.track.id),
                        ),
                        icon: const Icon(Icons.delete_outline),
                      )
                    : null,
              );
            },
          ),
        ],
      );
    },
  );
}
