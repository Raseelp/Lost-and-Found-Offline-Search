import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';

/// A marching dotted line: something to hold or to trace.
class DashPainter extends CustomPainter {
  DashPainter(this.path, this.march, {this.strength = 1}) : super(repaint: march);

  final Path path;
  final Animation<double> march;
  final double strength;

  static const _step = 16.0;
  static const _dash = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    Paint stroke(double width, Color colour) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = colour;
    final under = stroke(5, AppColors.scrim.withValues(alpha: 0.35 * strength));
    final over = stroke(2.6, AppColors.onMedia.withValues(alpha: strength));
    for (final metric in path.computeMetrics()) {
      for (var at = march.value * _step - _step; at < metric.length; at += _step) {
        final from = max(0.0, at);
        final to = min(metric.length, at + _dash);
        if (to <= from) continue;
        final dash = metric.extractPath(from, to);
        canvas
          ..drawPath(dash, under)
          ..drawPath(dash, over);
      }
    }
  }

  @override
  bool shouldRepaint(DashPainter old) => old.path != path || old.strength != strength;
}

/// Where to put a finger: a dot with rings going out from it.
class TargetPainter extends CustomPainter {
  TargetPainter(this.at, this.beat) : super(repaint: beat);

  final Offset at;
  final Animation<double> beat;

  @override
  void paint(Canvas canvas, Size size) {
    for (final start in const [0.0, 0.5]) {
      final out = (beat.value + start) % 1;
      canvas.drawCircle(
        at,
        14 + 30 * out,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = AppColors.onMedia.withValues(alpha: 1 - out),
      );
    }
    canvas
      ..drawCircle(at, 13, Paint()..color = AppColors.scrim.withValues(alpha: 0.28))
      ..drawCircle(at, 9, Paint()..color = AppColors.onMedia);
  }

  @override
  bool shouldRepaint(TargetPainter old) => old.at != at;
}

/// A light going round the edge of something to tap.
class RimPainter extends CustomPainter {
  RimPainter(this.turn) : super(repaint: turn);

  final Animation<double> turn;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final edge = RRect.fromRectAndRadius(rect.deflate(1), Radius.circular(size.height / 2));
    Paint stroke(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawRRect(edge, stroke(1.5)..color = AppColors.onMedia.withValues(alpha: 0.26));
    final clear = AppColors.onMedia.withValues(alpha: 0);
    final light = SweepGradient(
      colors: [clear, clear, AppColors.mediaAccent, AppColors.onMedia, clear],
      stops: const [0, 0.55, 0.86, 0.97, 1],
      transform: GradientRotation(turn.value * 2 * pi),
    ).createShader(rect);
    canvas
      ..drawRRect(
        edge,
        stroke(5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
          ..shader = light,
      )
      ..drawRRect(edge, stroke(2.2)..shader = light);
  }

  @override
  bool shouldRepaint(RimPainter old) => false;
}

/// A short white label, centred under [at].
class DemoTag extends StatelessWidget {
  const DemoTag(this.text, {super.key, required this.at});

  final String text;
  final Offset at;

  static const _room = 220.0;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: at.dx - _room / 2,
      top: at.dy,
      width: _room,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: AppColors.onMedia, borderRadius: BorderRadius.circular(AppRadius.pill)),
              child: Text(
                text,
                maxLines: 1,
                style: const TextStyle(color: AppColors.mediaInk, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
