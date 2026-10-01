import 'package:flutter/material.dart';

/// Starts page navigation at the top of the containing list, including while
/// the request is loading or displaying an error.
class PageNavigationButton extends StatelessWidget {
  const PageNavigationButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.outlined = true,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final action = onPressed;
    final VoidCallback? navigate = action == null
        ? null
        : () {
            final position = Scrollable.of(context).position;
            position.jumpTo(position.minScrollExtent);
            action();
          };
    return outlined
        ? OutlinedButton(onPressed: navigate, child: child)
        : TextButton(onPressed: navigate, child: child);
  }
}
