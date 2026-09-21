import 'package:flutter/material.dart';
import '../../core/album_source.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'library_controller.dart';

Future<void> previewAlbumSource(
  BuildContext context,
  LibraryController library,
  SourceSyncPreview preview,
) => showDialog<void>(
  context: context,
  builder: (_) => _SourceSyncDialog(library: library, preview: preview),
);

class _SourceSyncDialog extends StatefulWidget {
  const _SourceSyncDialog({required this.library, required this.preview});
  final LibraryController library;
  final SourceSyncPreview preview;
  @override
  State<_SourceSyncDialog> createState() => _SourceSyncDialogState();
}

class _SourceSyncDialogState extends State<_SourceSyncDialog> {
  bool removeMissing = false;
  bool sourceOrder = false;
  bool applying = false;
  bool showOrder = false;

  String metadataDescription(BuildContext context, Track track) {
    final old = widget.preview.baseline.tracks.firstWhere(
      (item) => sourceTrackIdentity(item) == sourceTrackIdentity(track),
    );
    return [
      if (old.title != track.title)
        context.l10n.sourceSyncFieldChange(
          context.l10n.sourceSyncTitle,
          old.title,
          track.title,
        ),
      if (old.author != track.author)
        context.l10n.sourceSyncFieldChange(
          context.l10n.sourceSyncAuthor,
          old.author,
          track.author,
        ),
      if (old.duration != track.duration)
        context.l10n.sourceSyncFieldChange(
          context.l10n.sourceSyncDuration,
          clock(old.duration),
          clock(track.duration),
        ),
      if ('${old.cover}' != '${track.cover}') context.l10n.sourceSyncArtwork,
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final changes = [
      for (final track in preview.additions)
        (context.l10n.sourceSyncAddition, track, false),
      for (final track in preview.removals)
        (context.l10n.sourceSyncRemoval, track, false),
      for (final track in preview.metadataChanges)
        (context.l10n.sourceSyncMetadata, track, true),
    ];
    return AlertDialog(
      title: Text(context.l10n.sourceSyncPreview),
      content: SizedBox(
        width: 520,
        height: MediaQuery.sizeOf(context).height * .6,
        child: ListView.builder(
          itemCount:
              changes.length +
              1 +
              (showOrder ? preview.upstream.tracks.length : 0),
          itemBuilder: (context, index) {
            if (index > changes.length) {
              final order = index - changes.length;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text('$order'),
                title: Text(preview.upstream.tracks[order - 1].title),
                subtitle: Text(context.l10n.sourceSyncSourceOrder),
              );
            }
            if (index > 0) {
              final (label, track, metadata) = changes[index - 1];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(track.title),
                subtitle: Text(
                  metadata
                      ? '$label\n${metadataDescription(context, track)}'
                      : '$label · ${track.author}',
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.sourceSyncHelp),
                const SizedBox(height: 12),
                Text(context.l10n.sourceSyncPlaybackNotice),
                const SizedBox(height: 12),
                SelectableText(preview.upstream.source.canonicalUrl),
                const SizedBox(height: 12),
                Text(
                  context.l10n.sourceSyncSummary(
                    preview.additions.length,
                    preview.removals.length,
                    preview.metadataChanges.length,
                  ),
                ),
                if (preview.albumMetadataChanged) ...[
                  const SizedBox(height: 12),
                  Text(context.l10n.sourceSyncAlbumMetadata),
                  if (preview.baseline.title != preview.upstream.title)
                    Text(
                      context.l10n.sourceSyncFieldChange(
                        context.l10n.sourceSyncTitle,
                        preview.baseline.title ?? '',
                        preview.upstream.title ?? '',
                      ),
                    ),
                  if ('${preview.baseline.cover}' !=
                      '${preview.upstream.cover}')
                    Text(context.l10n.sourceSyncArtwork),
                ],
                if (preview.orderChanged)
                  Text(context.l10n.sourceSyncOrderChanged),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.sourceSyncRemoveMissing),
                  subtitle: Text(context.l10n.sourceSyncRemoveHelp),
                  value: removeMissing,
                  onChanged: applying || preview.removals.isEmpty
                      ? null
                      : (v) => setState(() => removeMissing = v!),
                ),
                TextButton(
                  onPressed: () => setState(() => showOrder = !showOrder),
                  child: Text(context.l10n.sourceSyncSourceOrder),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.sourceSyncUseOrder),
                  value: sourceOrder,
                  onChanged: applying
                      ? null
                      : (v) => setState(() => sourceOrder = v!),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: applying ? null : () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: applying
              ? null
              : () async {
                  setState(() => applying = true);
                  await perform(context, () async {
                    await widget.library.applySourceSync(
                      preview,
                      removeMissing: removeMissing,
                      useSourceOrder: sourceOrder,
                    );
                    if (context.mounted) Navigator.pop(context);
                  });
                  if (mounted) setState(() => applying = false);
                },
          child: Text(context.l10n.sourceSyncApply),
        ),
      ],
    );
  }
}
