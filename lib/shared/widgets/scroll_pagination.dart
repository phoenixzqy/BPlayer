import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

class ScrollPagination extends StatefulWidget {
  const ScrollPagination({super.key, this.onLoad, required this.child});

  final VoidCallback? onLoad;
  final Widget child;

  @override
  State<ScrollPagination> createState() => _ScrollPaginationState();
}

class _ScrollPaginationState extends State<ScrollPagination> {
  double? _extentAfter;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (event) {
      if (event is PointerScrollEvent &&
          event.scrollDelta.dy > 0 &&
          _extentAfter == 0) {
        widget.onLoad?.call();
      }
    },
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _extentAfter = notification.metrics.extentAfter;
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0) return false;
          _extentAfter = notification.metrics.extentAfter;
          final forward = switch (notification) {
            ScrollUpdateNotification(:final scrollDelta) =>
              (scrollDelta ?? 0) > 0,
            OverscrollNotification(:final overscroll) => overscroll > 0,
            _ => false,
          };
          if (forward && notification.metrics.extentAfter < 320) {
            widget.onLoad?.call();
          }
          return false;
        },
        child: widget.child,
      ),
    ),
  );
}

class PaginationFooter extends StatelessWidget {
  const PaginationFooter({super.key, this.loading = false, this.onRetry});

  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: loading
          ? LinearProgressIndicator(semanticsLabel: context.l10n.loadingMore)
          : Center(
              child: TextButton(
                onPressed: onRetry,
                child: Text(context.l10n.accountRetry),
              ),
            ),
    ),
  );
}
