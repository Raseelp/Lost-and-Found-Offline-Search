import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';

/// The photo while a cut-out is changed: faded, with what is kept bright and edged in white, what was taken out tinted
/// red, and the line under the finger.
class RefinePainter extends CustomPainter {
  RefinePainter({
    required this.photo,
    required this.start,
    required this.mask,
    required this.dest,
    required this.stroke,
    required this.brush,
    required this.adding,
    required Listenable changed,
  }) : super(repaint: changed);

  final ui.Image photo;

  /// The mask as it was when the screen opened, and as it is now.
  final ui.Image Function() start;
  final ui.Image Function() mask;

  /// Where the whole photo goes.
  final Rect Function() dest;

  /// The finger's places, read when painting.
  final List<Offset> stroke;

  /// The brush's width, or null when the line is a loop being drawn.
  final double? Function() brush;
  final bool Function() adding;

  @override
  void paint(Canvas canvas, Size size) {
    final to = dest();
    final whole = Offset.zero & Size(photo.width.toDouble(), photo.height.toDouble());
    canvas.drawImageRect(photo, whole, to, Paint()..color = const Color.fromRGBO(255, 255, 255, 0.28));

    // What was taken out: the old shape less the new one.
    canvas.saveLayer(to, Paint());
    _draw(canvas, start(), to, Paint()..colorFilter = const ColorFilter.mode(Color(0xB3D64E3C), BlendMode.srcIn));
    canvas.saveLayer(to, Paint()..blendMode = BlendMode.dstOut);
    _kept(canvas, to);
    canvas
      ..restore()
      ..restore();

    // The white edge is left off while brushing, where drawing the shape eight times a frame would lag.
    if (stroke.isEmpty || brush() == null) {
      final around = to.inflate(3);
      canvas.saveLayer(around, Paint()..colorFilter = const ColorFilter.mode(AppColors.onMedia, BlendMode.srcIn));
      for (var i = 0; i < 8; i++) {
        _draw(canvas, mask(), to.shift(Offset.fromDirection(i * pi / 4, 1.6)), Paint());
      }
      canvas.restore();
    }

    canvas.saveLayer(to, Paint());
    _kept(canvas, to);
    canvas
      ..drawImageRect(
        photo,
        whole,
        to,
        Paint()
          ..blendMode = BlendMode.srcIn
          ..filterQuality = FilterQuality.medium,
      )
      ..restore();

    if (brush() == null) _loop(canvas);
  }

  void _draw(Canvas canvas, ui.Image image, Rect to, Paint paint) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    to,
    paint..filterQuality = FilterQuality.low,
  );

  /// The shape that is kept, with what the brush under the finger is doing to it.
  void _kept(Canvas canvas, Rect to) {
    _draw(canvas, mask(), to, Paint());
    final width = brush();
    if (width == null || stroke.isEmpty) return;
    final paint = Paint()
      ..color = AppColors.onMedia
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..blendMode = adding() ? BlendMode.srcOver : BlendMode.dstOut;
    if (stroke.length == 1) {
      canvas.drawCircle(stroke.first, width / 2, paint..style = PaintingStyle.fill);
    } else {
      canvas.drawPath(Path()..addPolygon(stroke, false), paint);
    }
  }

  void _loop(Canvas canvas) {
    if (stroke.length < 2) return;
    final path = Path()..addPolygon(stroke, false);
    canvas.drawPath(Path()..addPolygon(stroke, true), Paint()..color = AppColors.onMedia.withValues(alpha: 0.1));
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.onMedia
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(RefinePainter old) => true;
}
