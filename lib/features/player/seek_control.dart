import 'package:flutter/material.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/common.dart';
import 'player_controller.dart';

class SeekControl extends StatefulWidget {
  const SeekControl({super.key, required this.player, this.enabled = true});
  final PlayerController player;
  final bool enabled;
  @override
  State<SeekControl> createState() => _SeekControlState();
}

class _SeekControlState extends State<SeekControl> {
  double? _dragPosition;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_playbackChanged);
  }

  @override
  void didUpdateWidget(SeekControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_playbackChanged);
      widget.player.addListener(_playbackChanged);
      _dragPosition = null;
    }
  }

  void _playbackChanged() {
    if (_dragPosition != null && widget.player.loading) {
      setState(() => _dragPosition = null);
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_playbackChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.player.duration,
    builder: (context, duration, _) => ValueListenableBuilder(
      valueListenable: widget.player.position,
      builder: (context, position, _) {
        final max = duration.inMilliseconds
            .toDouble()
            .clamp(1.0, double.infinity)
            .toDouble();
        final value = (_dragPosition ?? position.inMilliseconds.toDouble())
            .clamp(0.0, max)
            .toDouble();
        return Column(
          children: [
            Semantics(
              label: context.l10n.seekPosition,
              child: Slider(
                label: clock(Duration(milliseconds: value.round())),
                value: value,
                max: max,
                semanticFormatterCallback: (value) => context.l10n.seekValue(
                  clock(Duration(milliseconds: value.round())),
                  clock(duration),
                ),
                onChanged:
                    widget.enabled &&
                        !widget.player.loading &&
                        duration > Duration.zero
                    ? (v) => setState(() => _dragPosition = v)
                    : null,
                onChangeEnd: !widget.enabled || widget.player.loading
                    ? null
                    : (v) {
                        setState(() => _dragPosition = null);
                        perform(
                          context,
                          () => widget.player.seek(
                            Duration(milliseconds: v.round()),
                          ),
                        );
                      },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(clock(Duration(milliseconds: value.round()))),
                Text(clock(duration)),
              ],
            ),
          ],
        );
      },
    ),
  );
}
