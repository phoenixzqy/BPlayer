import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';
import 'artwork.dart';
export 'artwork.dart';

String clock(Duration value) {
  final seconds = value.inSeconds.clamp(0, 1 << 31);
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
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

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onPlay,
    this.trailing,
    this.selected = false,
  });
  final Track track;
  final VoidCallback? onPlay;
  final Widget? trailing;
  final bool selected;
  @override
  Widget build(BuildContext context) => ListTile(
    selected: selected,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    leading: IconButton(
      tooltip: context.l10n.playTrack(context.trackTitle(track)),
      icon: Stack(
        children: [
          AlbumArtwork(cover: track.cover, size: 40),
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow_rounded, size: 20),
            ),
          ),
        ],
      ),
      onPressed: onPlay,
    ),
    title: Text(
      context.trackTitle(track),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      '${track.kind == SourceKind.demo ? '${context.l10n.sourceDemo} · ' : ''}${context.trackAuthor(track)}${track.duration > Duration.zero ? ' · ${clock(track.duration)}' : ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: trailing,
    onTap: onPlay,
  );
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.cover,
    this.leading,
  });
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final CoverUri? cover;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(14),
        leading: leading ?? AlbumArtwork(cover: cover),
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    ),
  );
}
