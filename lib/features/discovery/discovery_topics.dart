import 'package:flutter/material.dart';

import '../../core/catalog.dart';
import '../../l10n/l10n.dart';
import 'discovery_controller.dart';

class DiscoveryTopics extends StatelessWidget {
  const DiscoveryTopics({
    super.key,
    required this.controller,
    required this.focus,
    required this.onKeyword,
    required this.onCategory,
  });

  final DiscoveryController controller;
  final FocusNode focus;
  final ValueChanged<String> onKeyword;
  final ValueChanged<DiscoveryCategory> onCategory;

  String _label(AppLocalizations strings, DiscoveryCategory category) =>
      switch (category) {
        DiscoveryCategory.recommended => strings.topicRecommended,
        DiscoveryCategory.novels => strings.topicNovels,
        DiscoveryCategory.music => strings.topicMusic,
        DiscoveryCategory.film => strings.topicFilm,
        DiscoveryCategory.crosstalk => strings.topicCrosstalk,
        DiscoveryCategory.storytelling => strings.topicStorytelling,
        DiscoveryCategory.podcasts => strings.topicPodcasts,
        DiscoveryCategory.history => strings.topicHistory,
        DiscoveryCategory.knowledge => strings.topicKnowledge,
        DiscoveryCategory.sleep => strings.topicSleep,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: focus,
    builder: (context, _) {
      if (focus.hasFocus) {
        if (controller.keywordFailure case final failure?) {
          return TextFieldTapRegion(
            child: IconButton(
              tooltip:
                  '${context.message(failure)} · ${context.l10n.accountRetry}',
              onPressed: controller.loadKeywords,
              icon: const Icon(Icons.refresh),
            ),
          );
        }
        if (controller.keywords.isNotEmpty) {
          return TextFieldTapRegion(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final word in controller.keywords)
                    TextButton(
                      onPressed: controller.busy ? null : () => onKeyword(word),
                      child: Text(word, maxLines: 1),
                    ),
                ],
              ),
            ),
          );
        }
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 6,
          children: [
            for (final category in DiscoveryCategory.values)
              _TopicChip(
                key: ValueKey(category),
                label: _label(context.l10n, category),
                selected:
                    controller.query.isEmpty && category == controller.category,
                onPressed: controller.busy ? null : () => onCategory(category),
              ),
          ],
        ),
      );
    },
  );
}

class _TopicChip extends StatefulWidget {
  const _TopicChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  State<_TopicChip> createState() => _TopicChipState();
}

class _TopicChipState extends State<_TopicChip> {
  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal();
  }

  @override
  void didUpdateWidget(_TopicChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) _reveal();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && widget.selected) {
      Scrollable.of(
        context,
      ).position.ensureVisible(context.findRenderObject()!, alignment: .5);
    }
  });

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(widget.label),
    selected: widget.selected,
    onSelected: widget.onPressed == null ? null : (_) => widget.onPressed!(),
  );
}
