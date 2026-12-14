import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/widgets/lift_tip.dart';
import 'package:lost_and_found/features/cutout/view/widgets/loop_line.dart';

/// The gesture that lifts, for the demo: hold, then let go or draw round. It behaves as on a photo in the viewer, and
/// says when a touch was too short to be a hold.
class HoldArea extends StatefulWidget {
  const HoldArea({
    super.key,
    required this.onStroke,
    required this.onBrush,
    required this.child,
    this.onPath,
    this.onHolding,
    this.letGoHint = true,
    this.enabled = true,
  });

  /// The places a finger went through, one for a finger that stayed still, more for a loop.
  final ValueChanged<List<Offset>> onStroke;

  /// A tap or a swipe without holding first.
  final VoidCallback onBrush;

  /// The line so far, while it is being drawn.
  final ValueChanged<List<Offset>>? onPath;
  final ValueChanged<bool>? onHolding;
  final bool letGoHint;
  final bool enabled;
  final Widget child;

  @override
  State<HoldArea> createState() => _HoldAreaState();
}

class _HoldAreaState extends State<HoldArea> with SingleTickerProviderStateMixin {
  static const _drawFrom = 28.0;
  static const _patience = Duration(milliseconds: 700);

  late final AnimationController _arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  final List<Offset> _stroke = [];
  final ValueNotifier<int> _changed = ValueNotifier(0);
  final ValueNotifier<Offset?> _letGo = ValueNotifier(null);
  Timer? _waiting;

  @override
  void dispose() {
    _waiting?.cancel();
    _arrive.dispose();
    _changed.dispose();
    _letGo.dispose();
    super.dispose();
  }

  void _start(LongPressStartDetails details) {
    HapticFeedback.selectionClick();
    _stroke
      ..clear()
      ..add(details.localPosition);
    _waiting?.cancel();
    if (widget.letGoHint) {
      _waiting = Timer(_patience, () {
        if (_stroke.length == 1) _letGo.value = _stroke.first;
      });
    }
    if (calm(context)) {
      _arrive.value = 1;
    } else {
      _arrive.forward(from: 0);
    }
    _changed.value++;
    widget.onHolding?.call(true);
  }

  void _extend(LongPressMoveUpdateDetails details) {
    if (_stroke.isEmpty) return;
    final at = details.localPosition;
    if ((at - _stroke.last).distance < (_stroke.length == 1 ? _drawFrom : 5.0)) return;
    _waiting?.cancel();
    _letGo.value = null;
    _stroke.add(at);
    _changed.value++;
    widget.onPath?.call(_stroke);
  }

  void _end() {
    if (_stroke.isEmpty) return;
    var places = List.of(_stroke);
    var bounds = Rect.fromPoints(places.first, places.first);
    for (final at in places) {
      bounds = bounds.expandToInclude(Rect.fromPoints(at, at));
    }
    // A scribble too small to go round anything is a hold where it began.
    if (places.length < 4 || bounds.shortestSide < _drawFrom) places = [places.first];
    _clear();
    widget.onStroke(places);
  }

  void _clear() {
    _waiting?.cancel();
    _letGo.value = null;
    _stroke.clear();
    _changed.value++;
    widget.onHolding?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: on ? widget.onBrush : null,
      onPanEnd: on ? (_) => widget.onBrush() : null,
      onLongPressStart: on ? _start : null,
      onLongPressMoveUpdate: on ? _extend : null,
      onLongPressEnd: on ? (_) => _end() : null,
      onLongPressCancel: on
          ? () {
              if (_stroke.isNotEmpty) _clear();
            }
          : null,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: ValueListenableBuilder<int>(
                  valueListenable: _changed,
                  builder: (context, _, _) => CustomPaint(painter: LoopLine(_stroke, _arrive)),
                ),
              ),
            ),
          ),
          if (widget.letGoHint)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<Offset?>(
                  valueListenable: _letGo,
                  builder: (context, at, _) => LetGoHint(at: at),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
