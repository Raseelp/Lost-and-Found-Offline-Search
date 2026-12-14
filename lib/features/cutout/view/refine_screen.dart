import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/widgets/app_toast.dart';
import 'package:lost_and_found/core/widgets/confirm_dialog.dart';
import 'package:lost_and_found/features/cutout/models/refine_mask.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';
import 'package:lost_and_found/features/cutout/view/widgets/refine_painter.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_chrome_button.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_tray.dart';

/// A changed cut-out, for the receiver to cut again from the full photo.
class RefineResult {
  const RefineResult({required this.mask, required this.widthChange});

  final Uint8List mask;

  /// How wide the cut-out now is as a part of what it was.
  final double widthChange;
}

enum _Tool { tap, draw, brush }

/// Takes things out of a cut-out, or brings back what was missed: by tapping them, by drawing round them, or by
/// painting with a brush. Two fingers zoom and move the photo. Pops with a [RefineResult], or with nothing when the
/// cut-out was left as it was.
class RefineScreen extends StatefulWidget {
  const RefineScreen({super.key, required this.source, this.service = const CutoutService()});

  final CutoutSource source;
  final CutoutService service;

  @override
  State<RefineScreen> createState() => _RefineScreenState();
}

class _RefineScreenState extends State<RefineScreen> {
  static const _undoLimit = 30;
  static const _maxZoom = 6.0;

  /// How far from a finger something kept still counts as tapped.
  static const _tapReach = 10.0;

  late final RefineMask _masks = RefineMask(widget.source.width, widget.source.height);
  late final List<Uint8List> _history = [widget.source.mask];
  int _at = 0;

  Uint8List get _mask => _history[_at];

  ui.Image? _photo;
  ui.Image? _maskImage;
  ui.Image? _startImage;

  _Tool _tool = _Tool.tap;
  bool _adding = false;

  /// Set while a change is being made, so that the next one waits for it.
  bool _busy = false;

  /// Set while the model is asked, which can take seconds.
  bool _searching = false;

  /// Counts the masks put on screen, so that a slow one does not replace a newer one.
  int _shown = 0;

  /// The brush's width on screen.
  double _brush = 32;

  double _zoom = 1;
  Offset _pan = Offset.zero;
  double _fromZoom = 1;
  Offset _fromPan = Offset.zero;
  Offset _fromFocal = Offset.zero;

  /// Fingers on the photo. Once there have been two, nothing is drawn until all are up.
  int _fingers = 0;
  bool _zooming = false;

  /// The finger's line on the photo area while drawing or brushing.
  final List<Offset> _stroke = [];

  final ValueNotifier<int> _changed = ValueNotifier<int>(0);
  Size _area = Size.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(widget.service.rest(widget.source.uri).catchError((_) {}));
    _photo?.dispose();
    _maskImage?.dispose();
    _startImage?.dispose();
    _changed.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final photo = await (await widget.service.photo(widget.source.uri)).decode();
      final start = await _imageOf(widget.source.mask);
      final current = await _imageOf(widget.source.mask);
      if (!mounted) {
        photo.dispose();
        start.dispose();
        current.dispose();
        return;
      }
      setState(() {
        _photo = photo;
        _startImage = start;
        _maskImage = current;
      });
    } catch (e) {
      debugPrint('opening the cut-out to refine failed: $e');
      if (!mounted) return;
      AppToast.show("Couldn't open this cut-out.", kind: ToastKind.failure);
      Navigator.of(context).pop();
    }
  }

  /// The mask as a white picture that is as solid as the mask says.
  Future<ui.Image> _imageOf(Uint8List mask) {
    final pixels = Uint8List(mask.length * 4);
    for (var i = 0; i < mask.length; i++) {
      final a = mask[i];
      pixels[i * 4] = a;
      pixels[i * 4 + 1] = a;
      pixels[i * 4 + 2] = a;
      pixels[i * 4 + 3] = a;
    }
    final image = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, widget.source.width, widget.source.height, ui.PixelFormat.rgba8888, image.complete);
    return image.future;
  }

  /// Puts the mask at [_at] on screen.
  Future<void> _show() async {
    final shown = ++_shown;
    final image = await _imageOf(_mask);
    if (!mounted || shown != _shown) {
      image.dispose();
      return;
    }
    final old = _maskImage;
    setState(() {
      _maskImage = image;
      _stroke.clear();
    });
    _changed.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  Future<void> _push(Uint8List mask) async {
    if (listEquals(mask, _mask)) return;
    _history
      ..removeRange(_at + 1, _history.length)
      ..add(mask);
    if (_history.length > _undoLimit + 1) _history.removeAt(0);
    _at = _history.length - 1;
    await _show();
  }

  /// Runs [change] on its own, with a message when it fails.
  Future<void> _run(Future<void> Function() change) async {
    if (_busy || _photo == null) return;
    setState(() => _busy = true);
    try {
      await change();
    } catch (e) {
      debugPrint('refining the cut-out failed: $e');
      if (mounted) AppToast.show("That didn't work. Try again.", kind: ToastKind.failure);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stroke.clear();
        });
        _changed.value++;
      }
    }
  }

  void _step(int by) {
    final to = _at + by;
    if (_busy || to < 0 || to >= _history.length) return;
    HapticFeedback.selectionClick();
    _at = to;
    unawaited(_show());
  }

  /// Where the whole photo is on the photo area, zoomed and moved.
  Rect get _dest {
    final photo = _photo!;
    final fitted = applyBoxFit(BoxFit.contain, Size(photo.width.toDouble(), photo.height.toDouble()), _area).destination;
    return Rect.fromCenter(
      center: _area.center(Offset.zero) + _pan,
      width: fitted.width * _zoom,
      height: fitted.height * _zoom,
    );
  }

  /// [at] on the photo area, as fractions of the photo.
  Offset _fraction(Offset at) {
    final dest = _dest;
    return Offset((at.dx - dest.left) / dest.width, (at.dy - dest.top) / dest.height);
  }

  /// [at] on the photo area, in the mask's pixels.
  Offset _onMask(Offset at) {
    final p = _fraction(at);
    return Offset(p.dx * widget.source.width, p.dy * widget.source.height);
  }

  void _tap(TapUpDetails details) {
    if (_photo == null || _busy) return;
    final at = details.localPosition;
    final p = _fraction(at);
    if (p.dx < 0 || p.dx > 1 || p.dy < 0 || p.dy > 1) return;
    switch (_tool) {
      case _Tool.tap:
        unawaited(_tapThing(p));
      case _Tool.brush:
        _stroke
          ..clear()
          ..add(at);
        unawaited(_paintStroke());
      case _Tool.draw:
        break;
    }
  }

  Future<void> _tapThing(Offset at) => _run(() async {
    final adding = _adding;
    // Nothing can be taken out where nothing is kept, which is known without asking the model.
    if (!adding && !_keptNear(at)) {
      AppToast.show('That is not part of the cut-out.', kind: ToastKind.nothingNew);
      return;
    }
    HapticFeedback.selectionClick();
    final object = await _ask(() => widget.service.objectAt(widget.source.withMask(_mask), at, removing: !adding));
    if (!mounted) return;
    if (object == null) {
      AppToast.show('Nothing found there.', kind: ToastKind.nothingNew);
      return;
    }
    final next = adding ? _masks.add(_mask, object) : _masks.remove(_mask, object);
    await _change(next, adding: adding);
  });

  /// Whether something of the cut-out is at [at], in fractions of the photo, or within a finger of it.
  bool _keptNear(Offset at) {
    final width = widget.source.width;
    final height = widget.source.height;
    final reach = (_tapReach / _dest.width * width).ceil();
    final x = (at.dx * width).floor();
    final y = (at.dy * height).floor();
    for (var row = max(0, y - reach); row <= min(height - 1, y + reach); row++) {
      for (var column = max(0, x - reach); column <= min(width - 1, x + reach); column++) {
        if (_mask[row * width + column] > 127) return true;
      }
    }
    return false;
  }

  /// Puts [next] in place, or says why nothing happened.
  Future<void> _change(Uint8List next, {required bool adding}) async {
    if (listEquals(next, _mask)) {
      AppToast.show(
        adding ? 'That is already in the cut-out.' : 'There is nothing to take out there.',
        kind: ToastKind.nothingNew,
      );
      return;
    }
    await _push(next);
  }

  Future<T> _ask<T>(Future<T> Function() question) async {
    setState(() => _searching = true);
    try {
      return await question();
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _paintStroke() => _run(() async {
    final radius = _brush / 2 / _dest.width * widget.source.width;
    await _push(_masks.paint(_mask, [for (final at in _stroke) _onMask(at)], radius, adding: _adding));
  });

  Future<void> _finishLoop() => _run(() async {
    if (_stroke.length < 3) return;
    HapticFeedback.selectionClick();
    if (!_adding) {
      await _change(_masks.erase(_mask, [for (final at in _stroke) _onMask(at)]), adding: false);
      return;
    }
    final loop = [
      for (final at in _stroke) Offset(_fraction(at).dx.clamp(0.0, 1.0), _fraction(at).dy.clamp(0.0, 1.0)),
    ];
    final found = await _ask(() => widget.service.objectsInside(widget.source.withMask(_mask), loop));
    if (!mounted) return;
    if (found == null) {
      AppToast.show('Nothing found in there.', kind: ToastKind.nothingNew);
      return;
    }
    await _change(_masks.add(_mask, found), adding: true);
  });

  void _start(ScaleStartDetails details) {
    if (details.pointerCount > 1) {
      _zooming = true;
      _fromZoom = _zoom;
      _fromPan = _pan;
      _fromFocal = details.localFocalPoint;
      return;
    }
    if (_zooming || _busy || _tool == _Tool.tap || _photo == null) return;
    _stroke
      ..clear()
      ..add(details.localFocalPoint);
    _changed.value++;
  }

  void _update(ScaleUpdateDetails details) {
    if (_photo == null) return;
    if (details.pointerCount > 1) {
      final zoom = (_fromZoom * details.scale).clamp(1.0, _maxZoom);
      final centre = _area.center(Offset.zero);
      // What was between the fingers stays between them.
      final pan = details.localFocalPoint - centre - (_fromFocal - centre - _fromPan) * (zoom / _fromZoom);
      final dest = _dest;
      final reach = Offset(dest.width / _zoom * (zoom - 1) / 2, dest.height / _zoom * (zoom - 1) / 2);
      _zoom = zoom;
      _pan = Offset(pan.dx.clamp(-reach.dx, reach.dx), pan.dy.clamp(-reach.dy, reach.dy));
      _changed.value++;
      return;
    }
    if (_zooming || _busy || _stroke.isEmpty) return;
    if ((details.localFocalPoint - _stroke.last).distance < 3) return;
    _stroke.add(details.localFocalPoint);
    _changed.value++;
  }

  void _end(ScaleEndDetails details) {
    if (_zooming || _busy || _stroke.isEmpty) return;
    // A second finger coming down ends the stroke. A short one was the start of a pinch.
    final short = _stroke.length < 8;
    if (details.pointerCount > 1 && short) {
      _stroke.clear();
      _changed.value++;
      return;
    }
    unawaited(_tool == _Tool.brush ? _paintStroke() : _finishLoop());
  }

  void _lifted() {
    _fingers = max(0, _fingers - 1);
    if (_fingers == 0) _zooming = false;
  }

  void _done() {
    // A second tap while this screen is leaving must not close the one under it.
    if (_busy || _photo == null || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (listEquals(_mask, widget.source.mask)) {
      Navigator.of(context).pop();
      return;
    }
    final bounds = _masks.bounds(_mask);
    final before = _masks.bounds(widget.source.mask);
    if (bounds == null) {
      AppToast.show('Nothing is left to keep.', kind: ToastKind.nothingNew);
      return;
    }
    Navigator.of(context).pop(
      RefineResult(mask: _mask, widthChange: bounds.width / max(1, before?.width ?? bounds.width)),
    );
  }

  void _leave() {
    showConfirmDialog(
      context,
      title: 'Leave without these changes?',
      message: 'The cut-out stays as it was.',
      confirmLabel: 'Leave',
      onConfirm: () {
        if (mounted) Navigator.of(context).pop();
      },
    );
  }

  String get _hint {
    if (_searching) return 'Working';
    return switch (_tool) {
      _Tool.tap => _adding ? 'Tap what was missed' : 'Tap anything you did not want',
      _Tool.draw => _adding ? 'Draw round what was missed' : 'Draw round the extras to drop them',
      _Tool.brush => _adding ? 'Paint what should stay. Two fingers zoom' : 'Rub away small bits. Two fingers zoom',
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kMediaOverlayStyle,
      child: PopScope(
        // Only the very mask it opened with: after many steps the oldest one kept is not it.
        canPop: identical(_mask, widget.source.mask),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          backgroundColor: AppColors.mediaBackdrop,
          body: SafeArea(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final photo = Column(children: [_top(), _hintLine(), Expanded(child: _photoArea())]);
                  final tray = Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: SingleChildScrollView(child: _tools()),
                  );
                  // On its side the tools go beside the photo, which would otherwise have no height left.
                  return constraints.maxWidth > constraints.maxHeight
                      ? Row(children: [Expanded(child: photo), SizedBox(width: 320, child: Center(child: tray))])
                      : Column(children: [Expanded(child: photo), tray]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _top() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      child: Row(
        children: [
          MediaChromeButton(
            icon: Icons.close_rounded,
            tooltip: 'Cancel',
            onTap: () => unawaited(Navigator.of(context).maybePop()),
          ),
          const Expanded(
            child: Text(
              'Refine',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.onMedia, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          FilledButton(
            onPressed: _done,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.mediaAccent,
              foregroundColor: AppColors.mediaInk,
              shape: const StadiumBorder(),
              minimumSize: const Size(72, 44),
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _hintLine() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Semantics(
        liveRegion: true,
        child: Text(
          _hint,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.onMedia70, fontSize: 13),
        ),
      ),
    );
  }

  Widget _photoArea() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _area = constraints.biggest;
        final photo = _photo;
        if (photo == null) return const Center(child: CircularProgressIndicator(color: AppColors.mediaAccent));
        return Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                image: true,
                label: 'Photo with the cut-out',
                child: Listener(
                  onPointerDown: (_) => _fingers++,
                  onPointerUp: (_) => _lifted(),
                  onPointerCancel: (_) => _lifted(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onTapUp: _tap,
                    onScaleStart: _start,
                    onScaleUpdate: _update,
                    onScaleEnd: _end,
                    child: ClipRect(
                      child: CustomPaint(
                        size: constraints.biggest,
                        painter: RefinePainter(
                          photo: photo,
                          start: () => _startImage!,
                          mask: () => _maskImage!,
                          dest: () => _dest,
                          stroke: _stroke,
                          brush: () => _tool == _Tool.brush ? _brush : null,
                          adding: () => _adding,
                          changed: _changed,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<int>(
                  valueListenable: _changed,
                  builder: (context, _, _) => Stack(
                    children: [
                      if (_tool == _Tool.brush && _stroke.isNotEmpty && !_busy)
                        _magnifier(_stroke.last, constraints.biggest),
                    ],
                  ),
                ),
              ),
            ),
            if (_searching)
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(child: CircularProgressIndicator(color: AppColors.mediaAccent)),
                ),
              ),
          ],
        );
      },
    );
  }

  /// What is under the finger, larger, in the corner the finger is not in.
  Widget _magnifier(Offset finger, Size area) {
    const side = 112.0;
    final onLeft = finger.dx > area.width / 2 && finger.dy < area.height / 2;
    final centre = Offset(onLeft ? side / 2 + AppSpacing.md : area.width - side / 2 - AppSpacing.md, side / 2);
    return Positioned(
      left: centre.dx - side / 2,
      top: 0,
      child: ExcludeSemantics(
        child: RawMagnifier(
          size: const Size(side, side),
          magnificationScale: 2,
          focalPointOffset: finger - centre,
          decoration: const MagnifierDecoration(
            shape: CircleBorder(side: BorderSide(color: AppColors.onMedia, width: 2)),
          ),
        ),
      ),
    );
  }

  Widget _tools() {
    return MediaTray(
      frosted: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _round(Icons.undo_rounded, 'Undo', _at > 0 && !_searching ? () => _step(-1) : null),
                const SizedBox(width: AppSpacing.sm),
                _round(Icons.redo_rounded, 'Redo', _at < _history.length - 1 && !_searching ? () => _step(1) : null),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _switch([
                    (null, 'Remove', !_adding, () => setState(() => _adding = false)),
                    (null, 'Add back', _adding, () => setState(() => _adding = true)),
                  ], selected: AppColors.onMedia),
                ),
              ],
            ),
            // One height for every tool, so that the photo above does not move when the tool changes.
            SizedBox(
              height: 48,
              child: _tool != _Tool.brush
                  ? null
                  : Row(
                      children: [
                        const Text('Size', style: TextStyle(color: AppColors.onMedia70, fontSize: 13)),
                        Expanded(
                          child: Slider(
                            value: _brush,
                            min: 10,
                            max: 80,
                            activeColor: AppColors.mediaAccent,
                            inactiveColor: AppColors.onMedia24,
                            thumbColor: AppColors.mediaAccent,
                            semanticFormatterCallback: (v) => 'Brush size ${v.round()}',
                            onChanged: (v) => setState(() => _brush = v),
                          ),
                        ),
                      ],
                    ),
            ),
            _switch([
              for (final (tool, icon, label) in const [
                (_Tool.tap, Icons.touch_app_rounded, 'Tap'),
                (_Tool.draw, Icons.gesture_rounded, 'Draw'),
                (_Tool.brush, Icons.brush_rounded, 'Brush'),
              ])
                (icon, label, _tool == tool, () => setState(() => _tool = tool)),
            ], selected: AppColors.mediaAccent),
          ],
        ),
      ),
    );
  }

  Widget _round(IconData icon, String label, VoidCallback? onTap) {
    return IconButton(
      onPressed: onTap,
      tooltip: label,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.onMedia.withValues(alpha: 0.1),
        disabledBackgroundColor: AppColors.onMedia.withValues(alpha: 0.05),
        foregroundColor: AppColors.onMedia,
        disabledForegroundColor: AppColors.onMedia24,
        minimumSize: const Size(46, 46),
      ),
      icon: Icon(icon, size: 21),
    );
  }

  /// A pill of choices of which one is filled with [selected].
  Widget _switch(List<(IconData?, String, bool, VoidCallback)> choices, {required Color selected}) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.scrim.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        children: [
          for (final (icon, label, on, onTap) in choices)
            Expanded(
              child: Semantics(
                button: true,
                selected: on,
                child: Material(
                  color: on ? selected : AppColors.transparent,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    onTap: onTap,
                    customBorder: const StadiumBorder(),
                    child: SizedBox(
                      height: 44,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (icon != null) ...[
                                Icon(icon, size: 18, color: on ? AppColors.mediaInk : AppColors.onMedia),
                                const SizedBox(width: AppSpacing.xs),
                              ],
                              Text(
                                label,
                                style: TextStyle(
                                  color: on ? AppColors.mediaInk : AppColors.onMedia,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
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
