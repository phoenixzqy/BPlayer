import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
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
                    context.l10n.discoveryHeading,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        label: Text(context.l10n.demo),
                        icon: const Icon(Icons.science_outlined),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text(context.l10n.bilibiliLive),
                        icon: const Icon(Icons.public),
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
                        ? context.l10n.demoNotice
                        : context.l10n.liveNotice,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: query,
                    decoration: InputDecoration(
                      labelText: context.l10n.searchSource,
                      hintText: context.l10n.searchHint,
                      border: const OutlineInputBorder(),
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
                        label: Text(context.l10n.search),
                      ),
                      OutlinedButton.icon(
                        onPressed: controller.busy
                            ? null
                            : () => controller.import(query.text),
                        icon: const Icon(Icons.playlist_add),
                        label: Text(context.l10n.previewSource),
                      ),
                    ],
                  ),
                  if (controller.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: LinearProgressIndicator(),
                    ),
                  if (controller.errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        context.message(controller.errorMessage!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (controller.preview.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      context.l10n.selectedChapters(controller.selected.length),
                    ),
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
                                    context.l10n.importAsAlbum,
                                    initial: controller.useDemo
                                        ? context.l10n.demoListening
                                        : context.l10n.bilibiliListening,
                                  );
                                  if (name != null && context.mounted) {
                                    await perform(context, () async {
                                      await widget.library.create(
                                        name.trim().isEmpty
                                            ? context.l10n.untitledAlbum
                                            : name,
                                        controller.selectedTracks,
                                      );
                                      widget.onImported();
                                    });
                                  }
                                },
                          child: Text(context.l10n.newAlbum),
                        ),
                        if (widget.library.albums.isNotEmpty)
                          PopupMenuButton<String>(
                            tooltip: context.l10n.mergeExisting,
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
                                    child: Text(
                                      a.title.isEmpty
                                          ? context.l10n.untitledAlbum
                                          : a.title,
                                    ),
                                  ),
                                )
                                .toList(),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(context.l10n.mergeAlbum),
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
                title: Text(context.trackTitle(track)),
                subtitle: Text(context.trackAuthor(track)),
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
                  context.trackTitle(track),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(context.trackAuthor(track)),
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
                child: Text(context.l10n.loadNextPage),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      );
    },
  );
}
