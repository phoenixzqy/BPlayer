import 'package:flutter/material.dart';

import 'player_surfaces.dart';

class TidePanel extends StatelessWidget {
  const TidePanel({
    super.key,
    required this.child,
    this.radius = 24,
    this.framed = true,
  });

  final Widget child;
  final double radius;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: framed ? colors.surfaceContainerLow : Colors.transparent,
      shape: framed
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(
                color: MediaQuery.highContrastOf(context)
                    ? colors.outline
                    : colors.outlineVariant,
              ),
            )
          : const RoundedRectangleBorder(),
      clipBehavior: framed ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}

class TideBackdrop extends ThemeExtension<TideBackdrop> {
  const TideBackdrop(this.asset, this.scrim);

  final String asset;
  final Color scrim;

  @override
  TideBackdrop copyWith({String? asset, Color? scrim}) =>
      TideBackdrop(asset ?? this.asset, scrim ?? this.scrim);

  @override
  TideBackdrop lerp(TideBackdrop? other, double t) =>
      other == null || t < .5 ? this : other;
}

class TideStage extends StatelessWidget {
  const TideStage({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final backdrop = Theme.of(context).extension<TideBackdrop>();
    final scrim = backdrop?.scrim ?? const Color(0xff102824);
    return ClipRRect(
      borderRadius: BorderRadius.circular(PlayerStyle.radius),
      child: ColoredBox(
        color: backdrop?.scrim ?? const Color(0xff122f2d),
        child: Stack(
          children: [
            if (!highContrast)
              Positioned.fill(
                child: Image.asset(
                  backdrop?.asset ?? 'assets/appearance/still-current.webp',
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  cacheWidth: 800,
                ),
              ),
            if (!highContrast)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [scrim.withAlpha(0xe5), scrim.withAlpha(0xaa)],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: padding ?? PlayerStyle.pagePadding,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Color(0xfff3fff8)),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TideTitle extends StatelessWidget {
  const TideTitle(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => TideStage(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(color: const Color(0xfff3fff8)),
        ),
        if (subtitle != null) ...[const SizedBox(height: 8), Text(subtitle!)],
      ],
    ),
  );
}

class TideNotice extends StatelessWidget {
  const TideNotice(
    this.message, {
    super.key,
    this.error = false,
    this.compact = false,
  });

  final String message;
  final bool error;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: error ? colors.errorContainer : colors.secondaryContainer,
          borderRadius: BorderRadius.circular(PlayerStyle.controlRadius),
        ),
        child: Padding(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 8)
              : const EdgeInsets.all(14),
          child: Text(
            message,
            style: TextStyle(
              color: error
                  ? colors.onErrorContainer
                  : colors.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
