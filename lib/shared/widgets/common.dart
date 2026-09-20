import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../l10n/l10n.dart';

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

class AlbumArtwork extends StatelessWidget {
  const AlbumArtwork({super.key, this.size = 64, this.index = 0});
  final double size;
  final int index;
  @override
  Widget build(BuildContext context) {
    final colors = [
      const Color(0xffa9c6b7),
      const Color(0xffc1b7d9),
      const Color(0xffe2c8a6),
    ];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors[index % colors.length],
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        Icons.graphic_eq_rounded,
        size: size * .5,
        color: const Color(0xff233a33),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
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
  final VoidCallback onPlay;
  final Widget? trailing;
  final bool selected;
  @override
  Widget build(BuildContext context) => ListTile(
    selected: selected,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    leading: IconButton(
      tooltip: context.l10n.playTrack(context.trackTitle(track)),
      icon: const Icon(Icons.play_arrow_rounded),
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
