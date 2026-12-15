import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import '../../l10n/l10n.dart';

class ArtworkScope extends InheritedWidget {
  const ArtworkScope({super.key, required this.provider, required super.child});
  final ArtworkProvider provider;
  static ArtworkProvider? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArtworkScope>()?.provider;
  @override
  bool updateShouldNotify(ArtworkScope oldWidget) =>
      provider != oldWidget.provider;
}

class AlbumArtwork extends StatelessWidget {
  const AlbumArtwork({
    super.key,
    this.size = 64,
    this.width,
    this.index = 0,
    this.cover,
  });
  final double size;
  final double? width;
  final int index;
  final CoverUri? cover;

  Widget _fallback(BuildContext context, String label) => Semantics(
    image: true,
    label: label,
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: size * .45,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final source = cover;
    final provider = ArtworkScope.maybeOf(context);
    return SizedBox(
      width: width ?? size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: source == null || provider == null
            ? _fallback(context, context.l10n.artworkUnavailable)
            : Image(
                image: provider.image(
                  source,
                  pixels:
                      ((width ?? size) * MediaQuery.devicePixelRatioOf(context))
                          .ceil()
                          .clamp(1, 512),
                ),
                width: width ?? size,
                height: size,
                fit: BoxFit.cover,
                semanticLabel: context.l10n.coverImage,
                frameBuilder: (context, child, frame, sync) => frame == null
                    ? _fallback(context, context.l10n.artworkLoading)
                    : child,
                errorBuilder: (context, error, stack) =>
                    _fallback(context, context.l10n.artworkUnavailable),
              ),
      ),
    );
  }
}
