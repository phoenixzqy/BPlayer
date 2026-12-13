import 'package:flutter/material.dart';

class TideNavigationRail extends StatelessWidget {
  const TideNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.destinations,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final List<NavigationRailDestination> destinations;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = theme.textTheme.labelMedium!;
    final scaledLabel = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    final railWidth = (80 + (scaledLabel - style.fontSize!) * 4).clamp(
      80.0,
      144.0,
    );
    return SizedBox(
      width: railWidth,
      height: double.infinity,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            for (final (index, destination) in destinations.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Semantics(
                  button: true,
                  selected: index == selectedIndex,
                  child: Material(
                    color: index == selectedIndex
                        ? colors.secondaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(13),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onDestinationSelected(index),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 3,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            children: [
                              ExcludeSemantics(
                                child: IconTheme(
                                  data: IconThemeData(
                                    color: index == selectedIndex
                                        ? colors.onSecondaryContainer
                                        : colors.onSurfaceVariant,
                                  ),
                                  child: destination.icon,
                                ),
                              ),
                              const SizedBox(height: 4),
                              DefaultTextStyle(
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: style.copyWith(
                                  color: index == selectedIndex
                                      ? colors.onSecondaryContainer
                                      : colors.onSurfaceVariant,
                                ),
                                child: destination.label,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
