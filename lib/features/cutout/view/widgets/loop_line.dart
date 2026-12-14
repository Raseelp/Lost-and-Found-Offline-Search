import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';

/// A curve through [points] with the corners rounded off, joined end to start when [closed].
Path roundedPath(List<Offset> points, {bool closed = false}) {
  final path = Path();
  if (points.length < 2) return path;
  Offset between(int a, int b) => Offset.lerp(points[a], points[b], 0.5)!;
  final count = points.length;
  if (closed && count > 2) {
    final start = between(count - 1, 0);
    path.moveTo(start.dx, start.dy);
    for (var i = 0; i < count; i++) {
      final next = between(i, (i + 1) % count);
      path.quadraticBezierTo(points[i].dx, points[i].dy, next.dx, next.dy);
    }
    return path..close();
  }
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < count - 1; i++) {
    final next = between(i, i + 1);
    path.quadraticBezierTo(points[i].dx, points[i].dy, next.dx, next.dy);
  }
  return path..lineTo(points.last.dx, points.last.dy);
}

/// [count] points at equal steps round the closed line through [points].
List<Offset> resample(List<Offset> points, int count) {
  final lengths = [for (var i = 0; i < points.length; i++) (points[(i + 1) % points.length] - points[i]).distance];
  final step = lengths.fold(0.0, (sum, length) => sum + length) / count;
  if (step <= 0) return List.filled(count, points.first);
  final out = <Offset>[];
  var at = 0;
  var before = 0.0;
  for (var i = 0; i < count; i++) {
    final along = step * i;
    while (at < points.length - 1 && before + lengths[at] < along) {
      before += lengths[at++];
    }
    final t = lengths[at] <= 0 ? 0.0 : ((along - before) / lengths[at]).clamp(0.0, 1.0);
    out.add(Offset.lerp(points[at], points[(at + 1) % points.length], t)!);
  }
  return out;
}

/// Where the line [from] settles once the object is found: on each ray from [centre] through one of its points, just
/// past the farthest place within [reach] that is [solid]. A ray that meets nothing solid keeps its point.
List<Offset> settleRound(List<Offset> from, Offset centre, bool Function(Offset) solid, {required double reach}) {
  const past = 6.0;
  const step = 3.0;
  final ways = <Offset>[];
  var radii = <double>[];
  for (final point in from) {
    final ray = point - centre;
    final length = ray.distance;
    final way = length == 0 ? const Offset(0, -1) : ray / length;
    var found = length;
    for (var r = reach; r > 0; r -= step) {
      if (solid(centre + way * r)) {
        found = r + past;
        break;
      }
    }
    ways.add(way);
    radii.add(found);
  }
  // Evened out, so that a gap between two arms does not leave a spike in the line.
  for (var pass = 0; pass < 2; pass++) {
    final count = radii.length;
    radii = [for (var i = 0; i < count; i++) (radii[(i + count - 1) % count] + 2 * radii[i] + radii[(i + 1) % count]) / 4];
  }
  return [for (var i = 0; i < from.length; i++) centre + ways[i] * radii[i]];
}

/// A thin white line with a soft edge. A blur would be worked out again on every frame.
void _line(Canvas canvas, Path path, double strength) {
  Paint stroke(double width, double alpha) => Paint()
    ..color = AppColors.onMedia.withValues(alpha: (alpha * strength).clamp(0.0, 1.0))
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(path, stroke(9, 0.08));
  canvas.drawPath(path, stroke(5, 0.16));
  canvas.drawPath(path, stroke(2, 0.95));
}

/// What is drawn under a finger that lifts: a ring where it was held, then the line round what is to be lifted, with
/// a faint line showing where it will close.
class LoopLine extends CustomPainter {
  LoopLine(this.points, this.arrive) : super(repaint: arrive);

  /// The list the finger's places are added to, read when painting.
  final List<Offset> points;

  /// From 0 to 1 as the ring appears.
  final Animation<double> arrive;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    if (points.length == 1) {
      final open = Curves.easeOutCubic.transform(arrive.value);
      _line(canvas, Path()..addOval(Rect.fromCircle(center: points.first, radius: 40 - 12 * open)), open);
      return;
    }
    canvas.drawPath(roundedPath(points, closed: true), Paint()..color = AppColors.onMedia.withValues(alpha: 0.06));
    canvas.drawLine(
      points.last,
      points.first,
      Paint()
        ..color = AppColors.onMedia.withValues(alpha: 0.28)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );
    _line(canvas, roundedPath(points), 1);
  }

  @override
  bool shouldRepaint(LoopLine old) => true;
}

/// While the object is being found: the loop that was drawn, or a ring round the finger, closes in slowly on what is
/// inside it, with a soft light passing across. When the object is found the line settles round it.
class LiftSearch extends CustomPainter {
  LiftSearch({
    required this.drawn,
    required this.outline,
    required this.target,
    required this.close,
    required this.drawIn,
    required this.light,
    required this.settle,
    required this.fade,
    required this.still,
  }) : super(repaint: Listenable.merge([close, drawIn, light, settle, fade]));

  /// The line as the finger left it, open. Empty when the photo was only held.
  final List<Offset> drawn;

  /// The closed line to start from, at equal steps.
  final List<Offset> outline;

  /// Where each point of [outline] ends up, or null while the object is not found.
  final List<Offset>? target;

  /// From 0 to 1 as the end of [drawn] reaches its start.
  final Animation<double> close;

  /// From 0 to 1, once, as the line closes in.
  final Animation<double> drawIn;

  /// Loops from 0 to 1, once for each pass of the light.
  final Animation<double> light;

  /// From 0 to 1 as the line goes to [target].
  final Animation<double> settle;

  /// From 1 down to 0 as the line leaves.
  final Animation<double> fade;

  /// With animations off: the closed line and nothing that moves.
  final bool still;

  /// How much of the way to its middle the line goes while waiting.
  static const _closing = 0.14;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = fade.value;
    if (strength <= 0 || outline.length < 3) return;
    final closed = drawn.length < 3 ? 1.0 : Curves.easeInOutCubic.transform(close.value);

    var centre = Offset.zero;
    for (final point in outline) {
      centre += point;
    }
    centre /= outline.length.toDouble();
    final inwards = still ? 0.0 : _closing * Curves.easeOutCubic.transform(drawIn.value);
    final to = target;
    final s = to == null ? 0.0 : Curves.easeInOutCubic.transform(settle.value);
    final points = [
      for (var i = 0; i < outline.length; i++)
        Offset.lerp(Offset.lerp(outline[i], centre, inwards), to?[i] ?? outline[i], s)!,
    ];
    final shape = roundedPath(points, closed: true);

    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPath(shape, Offset.zero);
    canvas.drawPath(outside, Paint()..color = AppColors.scrim.withValues(alpha: 0.42 * closed * strength));

    if (closed < 1) {
      final end = Offset.lerp(drawn.last, drawn.first, closed)!;
      _line(canvas, roundedPath(drawn)..lineTo(end.dx, end.dy), strength);
      return;
    }
    if (!still) _light(canvas, shape, strength * (1 - s));
    _line(canvas, shape, strength);
  }

  /// A soft band of light, which starts and ends outside the shape so that the loop has no seam.
  void _light(Canvas canvas, Path shape, double strength) {
    final bounds = shape.getBounds();
    final shift = (Curves.easeInOut.transform(light.value) * 2.4 - 1.2) * bounds.width;
    canvas
      ..save()
      ..clipPath(shape)
      ..drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.linear(
            bounds.centerLeft + Offset(shift, -min(bounds.height, bounds.width) * 0.2),
            bounds.centerRight + Offset(shift, min(bounds.height, bounds.width) * 0.2),
            [AppColors.transparent, AppColors.onMedia.withValues(alpha: 0.3 * strength), AppColors.transparent],
            const [0.26, 0.5, 0.74],
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(LiftSearch old) => old.outline != outline || old.target != target || old.still != still;
}
