import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';

/// One thing on a sticker: a lifted object, some words or an emoji. Where it is and how big are kept as parts of the
/// board, so that a board of another size shows the same sticker.
class StickerItem {
  /// Takes [picture] over and disposes it. [source] is what it was lifted from, when it can still be changed.
  StickerItem.picture(ui.Image picture, {this.source, this.centre = const Offset(0.5, 0.5), this.width = 0.7})
    : _picture = picture,
      _text = null,
      isEmoji = false;

  StickerItem.words(String text, {int colour = 0, this.centre = const Offset(0.5, 0.2), this.width = 0.6})
    : _picture = null,
      _text = text,
      _colour = colour,
      isEmoji = false,
      source = null;

  StickerItem.emoji(String emoji, {this.centre = const Offset(0.5, 0.5), this.width = 0.22})
    : _picture = null,
      _text = emoji,
      isEmoji = true,
      source = null;

  static const colours = [
    AppColors.primary,
    AppColors.ink,
    AppColors.onMedia,
    AppColors.honey,
    AppColors.danger,
    AppColors.faceAccent,
  ];

  /// The narrowest and widest a thing can be made, as parts of the board's width.
  static const smallest = 0.1;
  static const largest = 1.6;

  ui.Image? _picture;
  String? _text;
  CutoutSource? source;
  final bool isEmoji;

  Offset centre;
  double width;
  double angle = 0;

  /// Whether an object or words have the line of a sticker round them.
  bool outline = true;
  int _colour = 0;

  bool get isPicture => _picture != null;
  bool get isWords => _text != null && !isEmoji;
  String get text => _text ?? '';

  set text(String value) {
    _text = value;
    _forgetText();
  }

  int get colour => _colour;

  set colour(int value) {
    _colour = value;
    _forgetText();
  }

  /// Puts a changed cut-out in the place of the picture, at the same scale on the board. It is [widthChange] as wide
  /// as what it replaces.
  void replace(ui.Image picture, CutoutSource from, double widthChange) {
    _forgetPicture();
    _picture = picture;
    source = from;
    resize(width * widthChange);
  }

  void resize(double to) => width = to.clamp(smallest, largest);

  /// Makes an object as wide as [across] of the board, or less where it would then be taller than [down] of it.
  void fit(Size board, {required double across, required double down}) {
    final picture = _picture;
    if (picture == null || board.isEmpty) return;
    resize(min(across, down * board.height / board.width * picture.width / picture.height));
  }

  Size sizeOn(Size board) {
    final across = board.width * width;
    final picture = _picture;
    if (picture != null) return Size(across, across * picture.height / picture.width);
    final painter = _painter;
    return Size(across, across * painter.height / max(1, painter.width));
  }

  /// Whether the point [at] of [board] is on this thing.
  bool holds(Offset at, Size board) {
    final from = at - Offset(centre.dx * board.width, centre.dy * board.height);
    final turned = Offset(
      from.dx * cos(-angle) - from.dy * sin(-angle),
      from.dx * sin(-angle) + from.dy * cos(-angle),
    );
    final size = sizeOn(board);
    // Never smaller than a finger.
    return turned.dx.abs() <= max(24, size.width / 2) && turned.dy.abs() <= max(24, size.height / 2);
  }

  void paint(Canvas canvas, Size board) {
    final size = sizeOn(board);
    canvas
      ..save()
      ..translate(centre.dx * board.width, centre.dy * board.height)
      ..rotate(angle);
    final rect = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
    final picture = _picture;
    if (picture != null) {
      final made = outline ? (_lined ??= _Made(picture, lined: true)) : (_plain ??= _Made(picture, lined: false));
      final around = size.width * made.margin / picture.width;
      canvas.drawImageRect(
        made.image,
        Offset.zero & Size(made.image.width.toDouble(), made.image.height.toDouble()),
        rect.inflate(around),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      final painter = _painter;
      final scale = size.width / max(1, painter.width);
      canvas
        ..translate(rect.left, rect.top)
        ..scale(scale);
      if (outline && !isEmoji) _linePainter.paint(canvas, Offset.zero);
      painter.paint(canvas, Offset.zero);
    }
    canvas.restore();
  }

  _Made? _plain;
  _Made? _lined;
  TextPainter? _laid;
  TextPainter? _laidLine;

  /// The words at one size, which is then scaled to the item's width.
  TextPainter get _painter => _laid ??= _layOut(
    TextStyle(
      color: colours[_colour],
      shadows: const [Shadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 4))],
    ),
  );

  /// The line round the words: dark round white ones, else white.
  TextPainter get _linePainter => _laidLine ??= _layOut(
    TextStyle(
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeJoin = StrokeJoin.round
        ..color = colours[_colour] == AppColors.onMedia ? AppColors.ink : AppColors.onMedia,
    ),
  );

  TextPainter _layOut(TextStyle style) => TextPainter(
    text: TextSpan(
      text: text,
      style: GoogleFonts.spaceGrotesk(textStyle: style.copyWith(fontSize: 96, height: 1.15, fontWeight: FontWeight.w700)),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout();

  void _forgetText() {
    _laid?.dispose();
    _laid = null;
    _laidLine?.dispose();
    _laidLine = null;
  }

  void _forgetPicture() {
    _plain?.image.dispose();
    _plain = null;
    _lined?.image.dispose();
    _lined = null;
    _picture?.dispose();
    _picture = null;
  }

  void dispose() {
    _forgetText();
    _forgetPicture();
  }
}

/// An object with its shadow, and with the white line round it when [lined], drawn once.
class _Made {
  _Made(ui.Image picture, {required bool lined}) : margin = max(picture.width, picture.height) * 0.08 {
    final longest = max(picture.width, picture.height).toDouble();
    final at = Offset(margin, margin);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawImage(
        picture,
        at.translate(0, longest * 0.018),
        Paint()
          ..colorFilter = ColorFilter.mode(AppColors.shadow.withValues(alpha: 0.35), BlendMode.srcIn)
          ..imageFilter = ui.ImageFilter.blur(sigmaX: longest * 0.014, sigmaY: longest * 0.014, tileMode: TileMode.decal),
      );
    if (lined) {
      final white = Paint()
        ..colorFilter = const ColorFilter.mode(AppColors.onMedia, BlendMode.srcIn)
        ..filterQuality = FilterQuality.low;
      // The shape is stamped round two rings, so that thin parts do not leave gaps inside the line.
      final line = longest * 0.022;
      for (final reach in [line, line / 2]) {
        for (var step = 0; step < 36; step++) {
          final angle = step * 2 * pi / 36;
          canvas.drawImage(picture, at + Offset(cos(angle), sin(angle)) * reach, white);
        }
      }
    }
    canvas.drawImage(picture, at, Paint());
    final drawing = recorder.endRecording();
    image = drawing.toImageSync((picture.width + margin * 2).ceil(), (picture.height + margin * 2).ceil());
    drawing.dispose();
  }

  /// How far [image] reaches past the object on each side, in the object's pixels.
  final double margin;
  late final ui.Image image;
}
