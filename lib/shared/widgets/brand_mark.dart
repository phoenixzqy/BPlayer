import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

enum BrandVariant { symbol, lockup }

class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.variant = BrandVariant.symbol,
    this.width = 40,
  });

  final BrandVariant variant;
  final double width;

  @override
  Widget build(BuildContext context) {
    final (file, ratio) = switch (variant) {
      BrandVariant.symbol => ('symbol', 1.0),
      BrandVariant.lockup => ('lockup', 3.08),
    };
    final theme = Theme.of(context);
    final tone = theme.brightness == Brightness.dark ? 'dark' : 'light';
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: ratio,
        child: Image.asset(
          'assets/branding/undertow-$file-$tone.png',
          fit: BoxFit.contain,
          semanticLabel: context.l10n.appTitle,
          cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
              .ceil()
              .clamp(1, 512),
        ),
      ),
    );
  }
}
