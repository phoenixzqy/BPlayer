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
      const AppearancePreferences().mediaLayout;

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
    child: columns == 1
        ? builder(context, index)
        : Table(
            defaultVerticalAlignment:
                TableCellVerticalAlignment.intrinsicHeight,
            columnWidths: {
              for (var column = 1; column < columns; column++)
                column * 2 - 1: const FixedColumnWidth(gap),
            },
            children: [
              TableRow(
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox.shrink(),
                    if (index * columns + column < count)
                      builder(context, index * columns + column)
                    else
                      const SizedBox.shrink(),
                  ],
                ],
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
    this.coverAction,
    this.cornerAction,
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
  final Widget? coverAction;
  final Widget? cornerAction;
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
          fit: stacked ? StackFit.loose : StackFit.expand,
          alignment: AlignmentDirectional.bottomEnd,
          children: [
            AlbumArtwork(cover: cover, width: coverWidth, size: coverHeight),
            if (cornerAction != null)
              PositionedDirectional(end: 4, top: 4, child: cornerAction!),
            if (coverAction != null)
              PositionedDirectional(start: 0, top: 0, child: coverAction!),
            if (duration case final label?)
              PositionedDirectional(
                bottom: 6,
                end: 6,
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
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  title,
                  maxLines: stacked || actions.isEmpty ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: subtitle,
                ),
              if (details != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: details,
                ),
              if (stacked && constraints.hasTightHeight) const Spacer(),
              if (selectionControl != null || actions.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [?selectionControl, ...actions],
                  ),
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
                      children: [
                        artwork,
                        if (constraints.hasTightHeight)
                          Expanded(child: body)
                        else
                          body,
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.all(7),
                      child: Stack(
                        alignment: AlignmentDirectional.centerStart,
                        children: [
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              start: coverWidth,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: coverHeight,
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                heightFactor: 1,
                                child: body,
                              ),
                            ),
                          ),
                          PositionedDirectional(
                            start: 0,
                            top: 0,
                            bottom: 0,
                            width: coverWidth,
                            child: artwork,
                          ),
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
