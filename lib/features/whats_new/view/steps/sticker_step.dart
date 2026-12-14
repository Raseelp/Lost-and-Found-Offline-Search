import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/features/cutout/models/sticker_item.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_controls.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_painter.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_guides.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_page.dart';

/// A small sticker board to try: the dog and a few words to move, and a colour to pick.
class StickerStep extends StatefulWidget {
  const StickerStep({super.key, required this.art, required this.onNext});

  final DemoArt art;
  final VoidCallback onNext;

  @override
  State<StickerStep> createState() => _StickerStepState();
}

class _StickerStepState extends State<StickerStep> {
  static const _from = Offset(0.38, 0.70);

  /// The least card that has room for a board and a tool bar. In less, the bar is left out.
  static const _roomForTools = 320.0;

  late final StickerItem _dog = StickerItem.picture(widget.art.dogImage.clone(), centre: _from, width: 0.74)
    ..angle = -0.06;
  late final StickerItem _words = StickerItem.words('Good boy', centre: const Offset(0.5, 0.16), width: 0.66)
    ..angle = -0.04;
  late final List<StickerItem> _items = [_dog, _words];

  final ValueNotifier<int> _changed = ValueNotifier(0);
  StickerBackground _background = StickerBackground.clear;
  StickerItem? _picked;
  StickerItem? _dragged;
  Size _board = Size.zero;
  double _startWidth = 0;
  bool _moved = false;
  bool _coloured = false;
  String? _nudge;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _changed.dispose();
    _dog.dispose();
    _words.dispose();
    super.dispose();
  }

  void _start(ScaleStartDetails details) {
    for (final item in _items.reversed) {
      if (item.holds(details.localFocalPoint, _board)) {
        HapticFeedback.selectionClick();
        _dragged = item;
        _startWidth = item.width;
        setState(() => _picked = item);
        _changed.value++;
        return;
      }
    }
    _dragged = null;
  }

  void _update(ScaleUpdateDetails details) {
    final item = _dragged;
    if (item == null || _board.isEmpty) return;
    final step = details.focalPointDelta;
    final moved = item.centre + Offset(step.dx / _board.width, step.dy / _board.height);
    item.centre = Offset(moved.dx.clamp(0.0, 1.0), moved.dy.clamp(0.0, 1.0));
    if (details.pointerCount > 1) item.resize(_startWidth * details.scale);
    _changed.value++;
  }

  void _end(ScaleEndDetails details) {
    if (_dragged != null && !_moved && (_dog.centre - _from).distance > 0.04) setState(() => _moved = true);
    _dragged = null;
  }

  void _change(VoidCallback change) {
    HapticFeedback.selectionClick();
    change();
    setState(() => _moved = true);
    _changed.value++;
  }

  void _pick(StickerBackground back) {
    HapticFeedback.selectionClick();
    if (back == StickerBackground.photo) {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 3), () => setState(() => _nudge = null));
      setState(() => _nudge = 'Use your own photo in the sticker maker.');
      return;
    }
    setState(() {
      _background = back;
      _coloured = true;
      _nudge = null;
    });
    _changed.value++;
  }

  @override
  Widget build(BuildContext context) {
    final started = _moved || _coloured;
    return DemoPage(
      step: 2,
      progress: (_moved ? 0.5 : 0) + (_coloured ? 0.5 : 0),
      title: 'Make it yours',
      text: '*Drag the dog* into place, then *pick a colour*.',
      stage: _card(),
      foot: DemoFoot(
        onNext: started && _nudge == null ? widget.onNext : null,
        nudge: _nudge,
        onSkip: started ? null : widget.onNext,
      ),
    );
  }

  Widget _card() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(color: AppColors.canvas, borderRadius: BorderRadius.circular(AppRadius.xl + 4)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                Expanded(child: _boardArea()),
                if (box.maxHeight >= _roomForTools) SizedBox(height: 80, child: _tools()),
                const SizedBox(height: 6),
                BackgroundPill(current: _background, onPick: _pick),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _boardArea() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.biggest != _board) {
              _board = box.biggest;
              // A short, wide board would otherwise be filled by the dog, over the words.
              if (!_moved) _dog.fit(_board, across: 0.74, down: 0.75);
            }
            return Semantics(
              image: true,
              label: 'Sticker of the dog with the words Good boy',
              onTapHint: 'move the dog',
              onTap: () => _change(() => _dog.centre = const Offset(0.5, 0.58)),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onScaleStart: _start,
                onScaleUpdate: _update,
                onScaleEnd: _end,
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: box.biggest,
                        painter: StickerPainter(
                          items: _items,
                          background: () => _background,
                          photo: () => null,
                          picked: () => _picked,
                          changed: _changed,
                        ),
                      ),
                    ),
                    if (!_moved)
                      DemoTag(
                        'Drag me',
                        at: Offset(_dog.centre.dx * box.maxWidth, _dog.centre.dy * box.maxHeight - 16),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _tools() {
    final item = _picked;
    if (item == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'Tap a thing to change it. Drag to move, pinch to resize.',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.ink48, fontSize: 13),
          ),
        ),
      );
    }
    return StickerToolBar(
      tools: [
        StickerTool(Icons.remove_circle_outline_rounded, 'Smaller', () => _change(() => item.resize(item.width * 0.87))),
        StickerTool(Icons.add_circle_outline_rounded, 'Bigger', () => _change(() => item.resize(item.width * 1.15))),
        StickerTool(Icons.rotate_left_rounded, 'Turn left', () => _change(() => item.angle -= pi / 12)),
        StickerTool(Icons.rotate_right_rounded, 'Turn right', () => _change(() => item.angle += pi / 12)),
        StickerTool(
          Icons.circle_outlined,
          'Border',
          () => _change(() => item.outline = !item.outline),
          on: item.outline,
        ),
      ],
    );
  }
}
