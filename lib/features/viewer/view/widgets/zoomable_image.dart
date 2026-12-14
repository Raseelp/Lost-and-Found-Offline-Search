import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/widgets/lift_tip.dart';
import 'package:lost_and_found/features/cutout/view/widgets/loop_line.dart';
import 'package:lost_and_found/features/viewer/view/widgets/photo_faces_layer.dart';
import 'package:lost_and_found/features/people/models/person.dart';
import 'package:lost_and_found/features/people/models/photo_face.dart';

const double _minScale = 1.0;
const double _maxScale = 5.0;
const double _doubleTapScale = 3.0;

/// Pinch-to-zoom, using the [InteractiveViewer]'s own gesture handling, plus double-tap-to-zoom toward wherever was
/// tapped, which [InteractiveViewer] does not provide on its own. The double tap animates the transform matrix
/// instead of snapping. A zoom percentage pill fades in while zoomed and fades out shortly after the gesture
/// settles, and a light haptic tick marks crossing back to 1x or hitting the zoom ceiling.
class ZoomableImage extends StatefulWidget {
  const ZoomableImage({
    super.key,
    required this.imageBytes,
    required this.onSingleTap,
    this.faces = const [],
    this.onOpenPerson,
    this.onHold,
    this.onLift,
    this.captionInset = 0,
  });

  /// A finger has come to rest on the photo, before it is let go: the moment to start reading it for [onLift].
  final VoidCallback? onHold;

  /// A finger held on the picture, or on a face in it, and let go: the places on screen it went through. One place for
  /// a finger that stayed still, more for a loop drawn round something. See [ZoomableImageState.liftTarget].
  final ValueChanged<List<Offset>>? onLift;

  /// Extra room kept clear along the bottom for the "tap a face" line (the viewer's own buttons).
  final double captionInset;

  final Uint8List imageBytes;
  final VoidCallback onSingleTap;

  /// Recognised people in the photo: each can be tapped to reveal who it is.
  final List<PhotoFace> faces;
  final ValueChanged<Person>? onOpenPerson;

  @override
  State<ZoomableImage> createState() => ZoomableImageState();
}

/// What is to be lifted, as fractions of the photo: the thing at [point], or with a [loop] everything inside it.
/// [photo] is where the whole photo is on screen.
class LiftTarget {
  const LiftTarget({required this.point, required this.photo, this.loop});

  final Offset point;
  final List<Offset>? loop;
  final Rect photo;
}

/// Where a head is on screen (centre in global coordinates, and its radius).
class HeadOnScreen {
  const HeadOnScreen(this.center, this.radius);

  final Offset center;
  final double radius;
}

/// A tap on empty photo first puts away a picked face, then behaves as usual. When the people are looked up again,
/// the same face stays picked with fresh details. A photo already in memory shows at once. Otherwise it fades in when
/// its first frame is ready, and nothing shows until then, so the underlay stays visible.
class ZoomableImageState extends State<ZoomableImage> with TickerProviderStateMixin {
  final TransformationController _transformController = TransformationController();
  late final AnimationController _animController;
  Animation<Matrix4>? _zoomAnimation;

  double _currentScale = 1.0;
  bool _showZoomPill = false;
  Timer? _hidePillTimer;

  /// The previous photo, kept under the incoming one while that is decoded and fades in, so there is never a blank
  /// frame or a jump between a thumbnail and the sharp version.
  Uint8List? _underlay;

  /// The places the finger has been through since it was held, within this widget.
  final List<Offset> _stroke = [];

  /// Opens the ring under a finger once its hold is felt.
  late final AnimationController _arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  /// Repaints the line under the finger without rebuilding anything.
  final ValueNotifier<int> _strokeChanged = ValueNotifier<int>(0);

  /// Where a finger that has waited is told to let go. Null until then.
  final ValueNotifier<Offset?> _letGo = ValueNotifier<Offset?>(null);
  Timer? _waiting;

  /// Counts the holds, so that one that has ended is not told anything.
  int _holds = 0;

  /// How long a finger stays put, once its hold is felt, before it is told.
  static const _patience = Duration(milliseconds: 1200);

  /// A finger that stays this close to where it was held is a hold; further and it is drawing.
  static const double _drawFrom = 28;

  /// The face currently picked (ring and name chip showing), if any.
  PhotoFace? _selectedFace;
  /// Set when a face was picked from outside and a flight lands on it.
  RingEntry? _ringEntry;

  /// Brings the whole picture back into view (so every head is on screen); done when it has.
  Future<void> resetZoom() async {
    if (_transformController.value.getMaxScaleOnAxis() <= 1.02) return;
    _zoomAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: Matrix4.identity(),
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic));
    await _animController.forward(from: 0).orCancel.then((_) {}, onError: (_) {});
  }

  /// Where [face]'s head is on screen, following the zoom and pan.
  HeadOnScreen? headOnScreen(PhotoFace face) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final spot = headSpotFor(face, box.size);
    if (spot == null) return null;
    final m = _transformController.value;
    return HeadOnScreen(box.localToGlobal(MatrixUtils.transformPoint(m, spot.center)), spot.radius * m.getMaxScaleOnAxis());
  }

  /// Where [global] falls on a photo of size [photo], as fractions of its width and height, following the zoom and
  /// pan. Outside 0 to 1 beside the photo. Null before the widget is laid out.
  Offset? photoPoint(Offset global, Size photo) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || photo.isEmpty) return null;
    final at = _transformController.toScene(box.globalToLocal(global));
    final shown = _contain(photo, box.size);
    return Offset((at.dx - shown.left) / shown.width, (at.dy - shown.top) / shown.height);
  }

  /// Where the whole photo of size [photo] is on screen when it is not zoomed.
  Rect? photoRect(Size photo) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || photo.isEmpty) return null;
    final shown = _contain(photo, box.size);
    return box.localToGlobal(shown.topLeft) & shown.size;
  }

  Rect _contain(Size photo, Size box) =>
      Alignment.center.inscribe(applyBoxFit(BoxFit.contain, photo, box).destination, Offset.zero & box);

  /// What a finger's [stroke] over the screen asks to lift. Zoomed in, the whole picture is brought back first, so
  /// what is lifted is all on screen. Null for a hold beside the photo, or a loop that misses it.
  Future<LiftTarget?> liftTarget(List<Offset> stroke) async {
    final size = await _photoSize();
    if (!mounted || stroke.isEmpty) return null;

    final points = [for (final at in stroke) photoPoint(at, size)].nonNulls.toList();
    if (points.length != stroke.length) return null;
    final onPhoto = _onPhoto;
    final loop = stroke.length == 1
        ? null
        : [for (final p in points) Offset(p.dx.clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0))];
    if (loop == null ? !onPhoto(points.first) : !points.any(onPhoto)) return null;

    await resetZoom();
    if (!mounted) return null;
    final photo = photoRect(size);
    return photo == null ? null : LiftTarget(point: points.first, loop: loop, photo: photo);
  }

  static bool _onPhoto(Offset at) => at.dx >= 0 && at.dx <= 1 && at.dy >= 0 && at.dy <= 1;

  Future<Size> _photoSize() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(widget.imageBytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    descriptor.dispose();
    buffer.dispose();
    return size;
  }

  /// Calls [ZoomableImage.onHold] when the finger at [global] is on the photo and not beside it.
  Future<void> _tellHold(Offset global) async {
    final size = await _photoSize();
    if (!mounted) return;
    final at = photoPoint(global, size);
    if (at != null && _onPhoto(at)) widget.onHold?.call();
  }

  void _startStroke(LongPressStartDetails details) {
    if (widget.onHold != null) unawaited(_tellHold(details.globalPosition));
    final box = context.findRenderObject() as RenderBox;
    HapticFeedback.selectionClick();
    _stroke
      ..clear()
      ..add(box.globalToLocal(details.globalPosition));
    final hold = ++_holds;
    _waiting?.cancel();
    _waiting = Timer(_patience, () => unawaited(_sayLetGo(hold, details.globalPosition)));
    if (calm(context)) {
      _arrive.value = 1;
    } else {
      _arrive.forward(from: 0);
    }
    _strokeChanged.value++;
  }

  Future<void> _sayLetGo(int hold, Offset global) async {
    final size = await _photoSize();
    if (!mounted || hold != _holds) return;
    // Letting go beside the photo lifts nothing.
    final at = photoPoint(global, size);
    if (at == null || !_onPhoto(at) || !await takeLetGoHint()) return;
    if (mounted && hold == _holds && _stroke.length == 1) _letGo.value = _stroke.first;
  }

  /// The finger is drawing or gone.
  void _stopWaiting() {
    _waiting?.cancel();
    _letGo.value = null;
  }

  void _extendStroke(LongPressMoveUpdateDetails details) {
    if (_stroke.isEmpty) return;
    final box = context.findRenderObject() as RenderBox;
    final at = box.globalToLocal(details.globalPosition);
    // Nothing is a loop until the finger has clearly left, and then only real movement is noted.
    final from = _stroke.length == 1 ? _drawFrom : 5.0;
    if ((at - _stroke.last).distance < from) return;
    _stopWaiting();
    _stroke.add(at);
    _strokeChanged.value++;
  }

  void _endStroke() {
    if (_stroke.isEmpty) return;
    final box = context.findRenderObject() as RenderBox;
    var places = [for (final at in _stroke) box.localToGlobal(at)];
    // A scribble too small to go round anything is taken as a hold where it began.
    var bounds = Rect.fromPoints(places.first, places.first);
    for (final at in places) {
      bounds = bounds.expandToInclude(Rect.fromPoints(at, at));
    }
    if (places.length < 4 || bounds.shortestSide < _drawFrom) places = [places.first];
    _clearStroke();
    widget.onLift?.call(places);
  }

  void _clearStroke() {
    _holds++;
    _stopWaiting();
    _stroke.clear();
    _strokeChanged.value++;
  }

  /// Picks [face] from outside (the people panel): the outline draws in the band [entry] a flight
  /// is landing with.
  void pointAt(PhotoFace face, RingEntry entry) {
    setState(() {
      _ringEntry = entry;
      _selectedFace = face;
    });
  }

  @override
  void didUpdateWidget(covariant ZoomableImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.imageBytes, widget.imageBytes)) _underlay = oldWidget.imageBytes;

    if (!identical(oldWidget.faces, widget.faces) && _selectedFace != null) {
      final id = _selectedFace!.faceId;
      _selectedFace = widget.faces.where((f) => f.faceId == id).firstOrNull;
    }
  }

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
      final anim = _zoomAnimation;
      if (anim != null) _transformController.value = anim.value;
    });
    _transformController.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _hidePillTimer?.cancel();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _animController.dispose();
    _strokeChanged.dispose();
    _waiting?.cancel();
    _letGo.dispose();
    _arrive.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    final previous = _currentScale;
    if ((scale - previous).abs() < 0.01) return;

    final backToFit = scale <= 1.01 && previous > 1.01;
    final hitCeiling = scale >= _maxScale - 0.01 && previous < _maxScale - 0.01;
    if (backToFit || hitCeiling) {
      HapticFeedback.selectionClick();
    }

    setState(() {
      _currentScale = scale;
      _showZoomPill = scale > 1.05;
    });

    _hidePillTimer?.cancel();
    _hidePillTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _showZoomPill = false);
    });
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    final position = details.localPosition;
    final isZoomedIn = _transformController.value.getMaxScaleOnAxis() > 1.5;
    final targetScale = isZoomedIn ? _minScale : _doubleTapScale;

    final target = targetScale == _minScale
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translate(-position.dx * (targetScale - 1), -position.dy * (targetScale - 1))
            ..scale(targetScale));

    _zoomAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic));
    _animController.forward(from: 0);
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final lifts = widget.onLift != null;
    // Round everything, so that holding a face works like holding any other part of the photo.
    return GestureDetector(
      excludeFromSemantics: true,
      onLongPressStart: lifts ? _startStroke : null,
      onLongPressMoveUpdate: lifts ? _extendStroke : null,
      onLongPressEnd: lifts ? (_) => _endStroke() : null,
      onLongPressCancel: lifts ? _clearStroke : null,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          _photo(),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: ValueListenableBuilder<int>(
                  valueListenable: _strokeChanged,
                  builder: (context, _, _) => CustomPaint(painter: LoopLine(_stroke, _arrive)),
                ),
              ),
            ),
          ),
          if (lifts)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<Offset?>(
                  valueListenable: _letGo,
                  builder: (context, at, _) => LetGoHint(at: at),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _photo() {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () {
              if (_selectedFace != null) {
                setState(() {
                  _selectedFace = null;
                  _ringEntry = null;
                });
              } else {
                widget.onSingleTap();
              }
            },
            onDoubleTapDown: _handleDoubleTapDown,
            // Flutter only recognises the double tap with this set. The position comes from onDoubleTapDown.
            onDoubleTap: () {},
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: _minScale,
              maxScale: _maxScale,
              child: SizedBox.expand(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_underlay != null)
                      Image.memory(_underlay!, fit: BoxFit.contain, gaplessPlayback: true),
                    Image.memory(
                      widget.imageBytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                        if (wasSynchronouslyLoaded || _underlay == null) return child;
                        return AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOut,
                          child: child,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (widget.faces.isNotEmpty && widget.onOpenPerson != null)
          Positioned.fill(
            child: PhotoFacesLayer(
              faces: widget.faces,
              transform: _transformController,
              selected: _selectedFace,
              onSelect: (face) => setState(() {
                _ringEntry = null;
                _selectedFace = face;
              }),
              onOpen: widget.onOpenPerson!,
              entry: _ringEntry,
              bottomInset: widget.captionInset,
            ),
          ),
        IgnorePointer(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
              child: AnimatedOpacity(
                opacity: _showZoomPill ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.scrim.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    '${(_currentScale * 100).round()}%',
                    style: const TextStyle(
                      color: AppColors.onMedia,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
