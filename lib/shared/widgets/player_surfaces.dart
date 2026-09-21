import 'package:flutter/material.dart';
import '../../core/artwork.dart';
import 'artwork.dart';

/// Shared geometry for quiet, artwork-led surfaces. No expensive backdrop effects.
abstract final class PlayerStyle {
  static const radius = 24.0;
  static const controlRadius = 18.0;
  static const gap = 16.0;
  static const pagePadding = EdgeInsets.all(24);
}

class SoftSurface extends StatelessWidget {
  const SoftSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.selected = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    return Container(
      decoration: BoxDecoration(
        color: selected
            ? colors.secondaryContainer
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(PlayerStyle.radius),
        border: Border.all(
          color: selected
              ? colors.primary
              : highContrast
              ? colors.outline
              : colors.outlineVariant,
          width: highContrast || selected ? 2 : 1,
        ),
        boxShadow: highContrast
            ? const []
            : [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: .08),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class ArtworkDisc extends StatelessWidget {
  static const frameExtent = 18.0;
  const ArtworkDisc({super.key, required this.size, this.cover});
  final double size;
  final CoverUri? cover;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    child: Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ClipOval(
        child: AlbumArtwork(size: size, cover: cover),
      ),
    ),
  );
}
