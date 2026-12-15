import 'package:flutter/material.dart';

import '../../core/artwork.dart';
import '../../core/preferences.dart';
import 'artwork.dart';

class MediaLayoutScope extends InheritedWidget {
  const MediaLayoutScope({
    super.key,
    required this.layout,
    required super.child,
  });

  final MediaLayout layout;

  static MediaLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaLayoutScope>()?.layout ??
      MediaLayout.wideList;

  @override
  bool updateShouldNotify(MediaLayoutScope oldWidget) =>
      layout != oldWidget.layout;
}

class MediaRows extends StatelessWidget {
  const MediaRows({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.adaptive = true,
  });

  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final bool adaptive;

  static const double inset = 16;
  static const double gap = 10;

  static int columns(BuildContext context, double availableWidth) {
    if (MediaLayoutScope.of(context) != MediaLayout.gallery ||
        MediaQuery.textScalerOf(context).scale(16) > 21) {
      return 1;
    }
    return ((availableWidth + gap) / (150 + gap)).floor().clamp(1, 3);
  }

  static Widget row(
    BuildContext context,
    int index,
    int columns,
    int count,
    IndexedWidgetBuilder builder,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: gap),
    child: Row(
      spacing: gap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var column = 0; column < columns; column++)
          Expanded(
            child: index * columns + column < count
                ? builder(context, index * columns + column)
                : const SizedBox.shrink(),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => !adaptive
      ? SliverList.builder(itemCount: count, itemBuilder: itemBuilder)
      : SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: inset),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final columnCount = columns(context, constraints.crossAxisExtent);
              return SliverList.builder(
                itemCount: (count + columnCount - 1) ~/ columnCount,
                itemBuilder: (context, index) =>
                    row(context, index, columnCount, count, itemBuilder),
              );
            },
          ),
        );
}

class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.title,
    this.cover,
    this.subtitle,
    this.details,
    this.duration,
    this.onOpen,
    this.selected = false,
    this.selectionControl,
    this.actions = const [],
  });

  final String title;
  final CoverUri? cover;
  final Widget? subtitle;
  final Widget? details;
  final String? duration;
  final VoidCallback? onOpen;
  final bool selected;
  final Widget? selectionControl;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final gallery = MediaLayoutScope.of(context) == MediaLayout.gallery;
        final width = constraints.maxWidth;
        final stacked =
            gallery ||
            width < 190 ||
            MediaQuery.textScalerOf(context).scale(16) > 25;
        final coverWidth = stacked ? width : (width * .34).clamp(92.0, 214.0);
        final coverHeight = stacked
            ? (coverWidth / 1.65).clamp(92.0, 160.0)
            : (coverWidth / 1.45).clamp(88.0, 120.0);
        final artwork = Stack(
          alignment: AlignmentDirectional.bottomEnd,
          children: [
            AlbumArtwork(cover: cover, width: coverWidth, size: coverHeight),
            if (duration case final label?)
              Padding(
                padding: const EdgeInsets.all(6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.inverseSurface,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: Text(
                      label,
                      style: TextStyle(color: colors.onInverseSurface),
                    ),
                  ),
                ),
              ),
          ],
        );
        final body = Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              ?subtitle,
              ?details,
              if (selectionControl != null || actions.isNotEmpty)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [?selectionControl, ...actions],
                ),
            ],
          ),
        );
        return Semantics(
          selected: selected ? true : null,
          child: Material(
            color: selected
                ? colors.secondaryContainer
                : colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
              side: BorderSide(
                color: selected ? colors.primary : colors.outlineVariant,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpen,
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [artwork, body],
                    )
                  : Padding(
                      padding: const EdgeInsets.all(7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          artwork,
                          Expanded(child: body),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}
