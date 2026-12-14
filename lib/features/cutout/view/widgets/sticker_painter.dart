import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/features/cutout/models/sticker_item.dart';

enum StickerBackground {
  clear('See-through', null),
  teal('Teal', AppColors.primary),
  honey('Honey', AppColors.honey),
  white('White', AppColors.canvas),
  photo('A photo', null);

  const StickerBackground(this.label, this.colour);

  final String label;
  final Color? colour;
}

/// The background and everything on it, which is also what is saved. [photo] is the picture for
/// [StickerBackground.photo].
void paintSticker(Canvas canvas, Size size, List<StickerItem> items, StickerBackground background, ui.Image? photo) {
  canvas
    ..save()
    ..clipRect(Offset.zero & size);
  final colour = background.colour;
  if (colour != null) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colour);
  } else if (background == StickerBackground.photo && photo != null) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: photo, fit: BoxFit.cover);
  }
  for (final item in items) {
    item.paint(canvas, size);
  }
  canvas.restore();
}

/// The board on screen: what will be saved, over a chequer where it is see-through, with a line round the thing that is
/// picked.
class StickerPainter extends CustomPainter {
  StickerPainter({
    required this.items,
    required this.background,
    required this.photo,
    required this.picked,
    required Listenable changed,
  }) : super(repaint: changed);

  final List<StickerItem> items;
  final StickerBackground Function() background;
  final ui.Image? Function() photo;
  final StickerItem? Function() picked;

  static const _square = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (background() == StickerBackground.clear) {
      canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.canvas);
      final other = Paint()..color = AppColors.dividerSoft;
      for (var y = 0; y * _square < size.height; y++) {
        for (var x = y % 2; x * _square < size.width; x += 2) {
          canvas.drawRect(Rect.fromLTWH(x * _square, y * _square, _square, _square), other);
        }
      }
    }
    paintSticker(canvas, size, items, background(), photo());
    final item = picked();
    if (item != null) _ring(canvas, size, item);
  }

  void _ring(Canvas canvas, Size board, StickerItem item) {
    final size = item.sizeOn(board);
    canvas
      ..save()
      ..translate(item.centre.dx * board.width, item.centre.dy * board.height)
      ..rotate(item.angle);
    final around = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: size.width + 14, height: size.height + 14),
          const Radius.circular(10),
        ),
      );
    // White under the teal, so that the line shows on every background.
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = AppColors.onMedia;
    canvas
      ..drawPath(around, line)
      ..drawPath(
        around,
        line
          ..strokeWidth = 2
          ..color = AppColors.primaryFocus,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(StickerPainter old) => true;
}
