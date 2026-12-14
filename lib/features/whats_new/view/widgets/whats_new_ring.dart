import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';

/// The ring of "What's new" among the stories: the lifted dog stands out of the top of it, so that it is not taken
/// for a memory.
class WhatsNewRingAvatar extends StatelessWidget {
  const WhatsNewRingAvatar({super.key, required this.size, required this.seen, this.hop = 0, this.tilt = 0});

  final double size;
  final bool seen;

  /// How far the dog is off its seat, and how far it leans, in radians.
  final double hop;
  final double tilt;

  /// The height of the dog's cut-out over its width.
  static const _shape = 452 / 450;

  /// The width the dog is decoded at, that of the largest ring while it greets. It does not follow [size], which changes with every
  /// frame while the row shrinks: the dog would be decoded again each time, and blink.
  static const _decoded = 84.0;

  @override
  Widget build(BuildContext context) {
    final inner = size - 12;
    final width = size * 1.01;
    final height = width * _shape;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _RingPainter(seen: seen)),
          ),
          Positioned.fill(
            child: ClipPath(
              clipper: _OutOfTheTop(inner / 2),
              child: OverflowBox(
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: Transform.translate(
                  offset: Offset(0, inner / 2 + 2 - height / 2 - hop),
                  child: Transform.rotate(
                    angle: tilt,
                    alignment: Alignment.bottomCenter,
                    child: Image.asset(
                      dogCutAsset,
                      width: width,
                      height: height,
                      cacheWidth: (_decoded * MediaQuery.devicePixelRatioOf(context)).round(),
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.seen});

  final bool seen;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.width / 2 - 1.5;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = seen ? 1.5 : 3;
    if (seen) {
      ring.color = AppColors.hairline;
    } else {
      ring.shader = const SweepGradient(
        colors: [AppColors.primary, AppColors.mediaAccent, AppColors.primary],
        transform: GradientRotation(-pi / 2),
      ).createShader(Rect.fromCircle(center: centre, radius: radius));
    }
    canvas
      ..drawCircle(centre, radius, ring)
      ..drawCircle(centre, size.width / 2 - 6, Paint()..color = AppColors.primary);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.seen != seen;
}

/// The inside of the ring, and everything above its middle.
class _OutOfTheTop extends CustomClipper<Path> {
  const _OutOfTheTop(this.radius);

  final double radius;

  @override
  Path getClip(Size size) {
    final centre = size.center(Offset.zero);
    return Path.combine(
      PathOperation.union,
      Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
      Path()..addRect(Rect.fromLTRB(centre.dx - radius, -size.height, centre.dx + radius, centre.dy)),
    );
  }

  @override
  bool shouldReclip(_OutOfTheTop old) => old.radius != radius;
}
