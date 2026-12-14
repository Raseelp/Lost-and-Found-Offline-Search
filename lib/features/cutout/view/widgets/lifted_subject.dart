import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';

/// The cut-out object over the dimmed photo: a white edge spreads round it from where it was held, one sweep of light
/// crosses it, and it rises off the photo with a shadow under it. [glow], [sheen] and [lift] go from 0 to 1.
///
/// The shadow and the two glows are blurred once into pictures of their own and then only drawn, faded as needed.
/// Blurring them again for every frame made the animation stutter.
class LiftedSubject extends StatefulWidget {
  const LiftedSubject({
    super.key,
    required this.picture,
    required this.glow,
    required this.sheen,
    required this.lift,
    this.origin = Alignment.center,
  });

  final ui.Image picture;

  /// Where on the object the glow starts from.
  final Alignment origin;
  final double glow;
  final double sheen;
  final double lift;

  @override
  State<LiftedSubject> createState() => _LiftedSubjectState();
}

class _LiftedSubjectState extends State<LiftedSubject> {
  _Blurs? _blurs;

  @override
  void dispose() {
    _blurs?.dispose();
    super.dispose();
  }

  _Blurs _blursFor(Size size) {
    final made = _blurs;
    if (made != null && made.picture == widget.picture && made.size == size) return made;
    made?.dispose();
    return _blurs = _Blurs(widget.picture, size);
  }

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: Offset(0, -8 * widget.lift),
      child: Transform.scale(
        scale: 1 + 0.03 * widget.lift,
        child: LayoutBuilder(
          builder: (context, constraints) => RepaintBoundary(
            child: CustomPaint(
              size: constraints.biggest,
              painter: _LiftedPainter(
                blurs: _blursFor(constraints.biggest),
                glow: widget.glow,
                sheen: widget.sheen,
                lift: widget.lift,
                origin: widget.origin,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The object's shape in one colour, blurred, and how far the blur reaches past the object on each side.
class _Silhouette {
  _Silhouette(ui.Image picture, Size size, Color color, double blur, {required double pixels})
    : margin = blur * 3 {
    final spread = Size(size.width + margin * 2, size.height + margin * 2);
    // A blurred shape has no fine detail, so it is kept small.
    final scale = min(3.0, pixels / max(spread.width, spread.height));
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(scale)
      ..drawImageRect(
        picture,
        Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
        Offset(margin, margin) & size,
        Paint()
          ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn)
          ..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.decal),
      );
    final drawing = recorder.endRecording();
    image = drawing.toImageSync(max(1, (spread.width * scale).ceil()), max(1, (spread.height * scale).ceil()));
    drawing.dispose();
  }

  final double margin;
  late final ui.Image image;

  void paint(Canvas canvas, Size size, double opacity, [Offset at = Offset.zero]) {
    if (opacity <= 0) return;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      (at - Offset(margin, margin)) & Size(size.width + margin * 2, size.height + margin * 2),
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0))
        ..filterQuality = FilterQuality.low,
    );
  }
}

class _Blurs {
  _Blurs(this.picture, this.size)
    : shadow = _Silhouette(picture, size, Colors.black, 14, pixels: 256),
      halo = _Silhouette(picture, size, AppColors.onMedia, 12, pixels: 256),
      rim = _Silhouette(picture, size, AppColors.onMedia, 2.5, pixels: 768);

  final ui.Image picture;
  final Size size;
  final _Silhouette shadow;
  final _Silhouette halo;
  final _Silhouette rim;

  void dispose() {
    shadow.image.dispose();
    halo.image.dispose();
    rim.image.dispose();
  }
}

class _LiftedPainter extends CustomPainter {
  _LiftedPainter({
    required this.blurs,
    required this.glow,
    required this.sheen,
    required this.lift,
    required this.origin,
  });

  final Alignment origin;

  final _Blurs blurs;
  final double glow;
  final double sheen;
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    blurs.shadow.paint(canvas, size, 0.55 * lift, const Offset(0, 20));
    final bounds = Offset.zero & size;
    final spread = bounds.inflate(blurs.halo.margin);
    _edge(canvas, size, spread);

    final sweeping = sheen > 0 && sheen < 1;
    _picture(canvas, bounds);
    if (!sweeping) return;
    // The light falls on the object only, so it is drawn inside a layer that holds nothing but the object.
    canvas.saveLayer(bounds, Paint());
    _picture(canvas, bounds);
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.srcIn
        ..shader = LinearGradient(
          begin: const Alignment(-1, -0.35),
          end: const Alignment(1, 0.35),
          colors: [AppColors.transparent, AppColors.onMedia.withValues(alpha: 0.55), AppColors.transparent],
          stops: const [0.34, 0.5, 0.66],
          transform: _Slide(sheen * 2 - 1),
        ).createShader(bounds),
    );
    canvas.restore();
  }

  /// The white edge round the object. At first it only reaches as far from [origin] as it has spread.
  void _edge(Canvas canvas, Size size, Rect spread) {
    if (glow <= 0) return;
    final spreading = glow < 1;
    if (spreading) canvas.saveLayer(spread, Paint());
    // The soft part settles away once the object is up, where the shadow takes over.
    blurs.halo.paint(canvas, size, 0.5 - 0.3 * lift);
    blurs.rim.paint(canvas, size, 1);
    blurs.rim.paint(canvas, size, 1 - 0.3 * lift);
    if (!spreading) return;
    final from = origin.withinRect(Offset.zero & size);
    final reach = max(1.0, (size.bottomRight(Offset.zero).distance + blurs.halo.margin) * glow);
    canvas
      ..drawRect(
        spread,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(
            from,
            reach,
            [AppColors.onMedia, AppColors.onMedia, AppColors.transparent],
            const [0, 0.75, 1],
          ),
      )
      ..restore();
  }

  void _picture(Canvas canvas, Rect bounds) {
    final picture = blurs.picture;
    canvas.drawImageRect(
      picture,
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
      bounds,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_LiftedPainter old) =>
      old.blurs != blurs || old.glow != glow || old.sheen != sheen || old.lift != lift;
}

/// Moves a gradient sideways by [by] times the width of what it paints.
class _Slide extends GradientTransform {
  const _Slide(this.by);

  final double by;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * by, 0, 0);
}
