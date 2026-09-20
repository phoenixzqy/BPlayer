import 'package:flutter/material.dart';
import '../../shared/widgets/common.dart';
import '../library/library_controller.dart';
import 'discovery_controller.dart';

class DiscoveryView extends StatefulWidget {
  const DiscoveryView({
    super.key,
    required this.discovery,
    required this.library,
    required this.onImported,
  });
  final DiscoveryController discovery;
  final LibraryController library;
  final VoidCallback onImported;
  @override
  State<DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends State<DiscoveryView> {
  final query = TextEditingController();
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.discovery,
    builder: (context, _) {
      final controller = widget.discovery;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Find your next chapter',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('Demo'),
                        icon: Icon(Icons.science_outlined),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('Bilibili live'),
                        icon: Icon(Icons.public),
                      ),
                    ],
                    selected: {controller.useDemo},
                    onSelectionChanged: controller.busy
                        ? null
                        : (v) => controller.provider(v.first),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.useDemo
                        ? 'Explicit demo · Original audio, no account required.'
                        : 'Unofficial web API · availability and account restrictions apply. Never replaced by demo data.',
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: query,
                    decoration: const InputDecoration(
                      labelText: 'Search or paste a source',
                      hintText: 'Title, BV ID, or full Bilibili URL',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => controller.search(v),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.search(query.text),
                        icon: const Icon(Icons.search),
                        label: const Text('Search'),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.import(query.text),
                        icon: const Icon(Icons.playlist_add),
                        label: const Text('Preview source'),
                      ),
                    ],
                  ),
                  if (controller.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: LinearProgressIndicator(),
                    ),
                  if (controller.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        controller.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (controller.preview.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text('${controller.selected.length} selected chapters'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: controller.selected.isEmpty
                              ? null
                              : () async {
                                  final name = await askName(
                                    context,
                                    'Import as album',
                                    initial: controller.useDemo
                                        ? 'Demo listening'
                                        : 'Bilibili listening',
                                  );
                                  if (name != null && context.mounted) {
                                    await perform(context, () async {
                                      await widget.library.create(
                                        name,
                                        controller.selectedTracks,
                                      );
                                      widget.onImported();
                                    });
                                  }
                                },
                          child: const Text('New album'),
                        ),
                        if (widget.library.albums.isNotEmpty)
                          PopupMenuButton<String>(
                            tooltip: 'Merge into existing album',
                            onSelected: (id) => perform(context, () async {
                              final album = widget.library.albums.firstWhere(
                                (a) => a.id == id,
                              );
                              await widget.library.merge(
                                album,
                                controller.selectedTracks,
                              );
                              widget.library.select(
                                widget.library.albums.firstWhere(
                                  (a) => a.id == id,
                                ),
                              );
                              widget.onImported();
                            }),
                            itemBuilder: (_) => widget.library.albums
                                .map(
                                  (a) => PopupMenuItem(
                                    value: a.id,
                                    child: Text(a.title),
                                  ),
                                )
                                .toList(),
                            child: const Padding(
                              padding: EdgeInsets.all(14),
                              child: Text('Merge into album'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: controller.preview.length,
            itemBuilder: (context, i) {
              final track = controller.preview[i];
              return CheckboxListTile(
                value: controller.selected.contains(track.id),
                onChanged: (v) => controller.toggle(track.id, v ?? false),
                title: Text(track.title),
                subtitle: Text(track.author),
              );
            },
          ),
          SliverList.builder(
            itemCount: controller.results.length,
            itemBuilder: (context, i) {
              final track = controller.results[i];
              return ListTile(
                leading: const Icon(Icons.audio_file_outlined),
                title: Text(
                  track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(track.author),
                trailing: const Icon(Icons.chevron_right),
                onTap: controller.busy
                    ? null
                    : () => controller.import(track.source),
              );
            },
          ),
          if (controller.hasMore)
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: controller.busy
                    ? null
                    : () => controller.search(query.text, more: true),
                child: const Text('Load next page'),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      );
    },
  );
}
