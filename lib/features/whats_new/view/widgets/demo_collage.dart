import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/models/sticker_item.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';

/// The two cut-outs of the demo as stickers, rising into place.
class DemoCollage extends StatefulWidget {
  const DemoCollage(this.art, {super.key});

  final DemoArt art;

  @override
  State<DemoCollage> createState() => _DemoCollageState();
}

class _DemoCollageState extends State<DemoCollage> with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final StickerItem _friends = StickerItem.picture(widget.art.friendsImage.clone())..angle = -0.03;
  late final StickerItem _dog = StickerItem.picture(widget.art.dogImage.clone())..angle = 0.07;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (calm(context)) {
      _rise.value = 1;
    } else if (_rise.isDismissed) {
      _rise.forward();
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    _friends.dispose();
    _dog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _CollagePainter(_friends, _dog, _rise)),
      ),
    );
  }
}

class _CollagePainter extends CustomPainter {
  _CollagePainter(this.friends, this.dog, this.rise) : super(repaint: rise);

  final StickerItem friends;
  final StickerItem dog;
  final Animation<double> rise;

  /// The shape of the room the stickers are laid out for, width over height.
  static const _shape = 0.82;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width < size.height * _shape ? size.width : size.height * _shape;
    final board = Size(width, width / _shape);
    double risen(double from, double to) =>
        Curves.easeOutCubic.transform(((rise.value - from) / (to - from)).clamp(0.0, 1.0));
    final first = risen(0, 0.75);
    final second = risen(0.25, 1);
    friends
      ..centre = Offset(0.5, 0.32 + 0.1 * (1 - first))
      ..width = 0.9 * (0.92 + 0.08 * first);
    dog
      ..centre = Offset(0.64, 0.73 + 0.16 * (1 - second))
      ..width = 0.52 * (0.9 + 0.1 * second);
    canvas
      ..save()
      ..translate((size.width - board.width) / 2, (size.height - board.height) / 2);
    if (first > 0.02) friends.paint(canvas, board);
    if (second > 0.02) dog.paint(canvas, board);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CollagePainter old) => false;
}
