import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

enum BrandVariant { symbol, television, stacked, play }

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
      BrandVariant.television => ('wordmark-tv', 433 / 158),
      BrandVariant.stacked => ('wordmark-stacked', 268 / 296),
      BrandVariant.play => ('wordmark-play', 413 / 180),
    };
    final symbol = variant == BrandVariant.symbol;
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: symbol ? Colors.transparent : const Color(0xff252b37),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: symbol
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: AspectRatio(
            aspectRatio: ratio,
            child: Image.asset(
              'assets/branding/$file.png',
              fit: BoxFit.contain,
              semanticLabel: context.l10n.appTitle,
              cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                  .ceil()
                  .clamp(1, 512),
            ),
          ),
        ),
      ),
    );
  }
}
