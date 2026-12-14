import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/core/widgets/app_toast.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';
import 'package:lost_and_found/features/cutout/view/refine_screen.dart';
import 'package:lost_and_found/features/cutout/view/sticker_screen.dart';
import 'package:lost_and_found/features/cutout/view/widgets/cutout_panels.dart';
import 'package:lost_and_found/features/cutout/view/widgets/lifted_subject.dart';
import 'package:lost_and_found/features/cutout/view/widgets/loop_line.dart';

/// What happens when a photo is held: a ring at the finger (or the loop that was drawn) while what to lift is found,
/// then it lifts off the dimmed photo and a menu comes up. The things inside a loop light up one by one as they are
/// found.
///
/// It fills the screen over the viewer. It goes away on a tap outside, on back (the viewer calls
/// [CutoutOverlayState.close]) and when the screen changes size, since [photoRect] is then out of date. While another
/// screen it opened covers it, a change of size moves the object instead, so that what was done there is kept.
class CutoutOverlay extends StatefulWidget {
  const CutoutOverlay({
    super.key,
    required this.uri,
    required this.point,
    required this.photoRect,
    required this.onClosed,
    required this.onSearch,
    this.loop,
    this.onAdd,
    this.demo,
    this.onLifted,
    this.service = const CutoutService(),
  });

  final String uri;

  /// Where the photo was held, in fractions of its width and height.
  final Offset point;

  /// The loop drawn instead, in the same fractions: everything inside it is lifted.
  final List<Offset>? loop;

  /// Where the whole photo is on screen.
  final Rect photoRect;

  /// Set when lifting for a sticker: the menu is then the one button that hands the object over. The receiver
  /// disposes the picture.
  final ValueChanged<LiftedPiece>? onAdd;

  /// Set for a demonstration over a picture with these corners: there is no menu, a tap does not close, and only
  /// the picture is dimmed.
  final BorderRadius? demo;

  /// Told once, as the object leaves the photo.
  final VoidCallback? onLifted;

  final VoidCallback onClosed;
  final void Function(String uri, Uint8List bytes) onSearch;
  final CutoutService service;

  @override
  State<CutoutOverlay> createState() => CutoutOverlayState();
}

class CutoutOverlayState extends State<CutoutOverlay> with TickerProviderStateMixin {
  static const _liftAt = 0.42;

  /// Quick off the mark and slow to settle, with no overshoot.
  static const _liftCurve = Cubic(0.22, 1, 0.36, 1);

  /// How far into the lift the search line has gone.
  static const _searchGone = 0.28;

  /// Points of the line that closes in.
  static const _linePoints = 96;

  /// The ring round a held finger.
  static const _ringRadius = 56.0;

  /// How often a loop lift is asked what it has found.
  static const _askEvery = Duration(milliseconds: 250);

  /// Tells the lifts apart, so that one still running for a closed overlay is not shown in the next.
  static int _tickets = 0;

  /// The light passing inside the line while the object is found.
  late final AnimationController _light = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  /// The end of a drawn loop reaching its start.
  late final AnimationController _close = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  /// The line closing in. Longer than any lift, so it is still moving when the object is found.
  late final AnimationController _drawIn = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  /// The line going round what was found.
  late final AnimationController _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  /// 1 while searching, down to 0 as the object lifts, and down to 0 on closing.
  late final Animation<double> _searchFade = _SearchFade(_intro, _out, _searchGone);
  late final AnimationController _dim = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..addListener(_followTheLift);
  late final AnimationController _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  /// The finger's line on screen, and the closed line it starts the search as.
  late final List<Offset> _drawn = [for (final p in widget.loop ?? const <Offset>[]) _onScreen(p)];
  late final List<Offset> _outline = resample(
    _drawn.length >= 3
        ? _drawn
        : [
            for (var i = 0; i < 32; i++) _onScreen(widget.point) + Offset.fromDirection(i * pi / 16, _ringRadius),
          ],
    _linePoints,
  );
  List<Offset>? _target;

  CutoutPicture? _plain;
  ui.Image? _plainImage;

  late final int _ticket = ++_tickets;

  /// Says that it is still looking, once a lift has taken long enough to wonder.
  Timer? _slow;
  bool _sayFinding = false;
  Timer? _asker;
  bool _asking = false;
  bool _gaveUp = false;

  /// What a loop has found so far, and what it had found before that, which stays under the newer one as it fades in.
  ({ui.Image image, int number})? _sofar;
  ui.Image? _earlier;

  /// Set while an action runs, so a second tap does nothing.
  bool _busy = false;
  bool _closing = false;
  bool _felt = false;

  /// The line above or below the menu that says what an action did.
  String? _note;
  bool _noteFailed = false;
  bool _copied = false;
  Timer? _noteTimer;

  Size? _screen;

  /// Where the whole photo is now.
  late Rect _photo = widget.photoRect;

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
    _slow = Timer(const Duration(seconds: 2), () {
      if (!_gone && _plain == null) setState(() => _sayFinding = true);
    });
    _lift();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_plain == null || _intro.value < _searchGone) loopUnlessCalm(context, _light);
    if (calm(context)) {
      _close.value = 1;
    } else if (_close.value == 0) {
      _close.forward();
      _drawIn.forward();
    }
    final screen = MediaQuery.sizeOf(context);
    final before = _screen;
    _screen = screen;
    if (before != null && before != screen) _resized(before, screen);
  }

  /// The screen changed size. Under a screen this one opened, the photo's new place is worked out from where it was,
  /// when it filled the screen as far as its shape allows. Otherwise this closes.
  void _resized(Size before, Size screen) {
    Rect fitted(Size box) => Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, _photo.size, box).destination,
      Offset.zero & box,
    );
    final covered = !(ModalRoute.of(context)?.isCurrent ?? true);
    final was = fitted(before);
    if (covered && _plain != null && (was.topLeft - _photo.topLeft).distance < 2 && (was.width - _photo.width).abs() < 2) {
      _photo = fitted(screen);
      return;
    }
    // Closing calls the viewer back, which must not happen while this frame is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) close();
    });
  }

  @override
  void dispose() {
    _noteTimer?.cancel();
    _slow?.cancel();
    _giveUpSearch();
    _sofar?.image.dispose();
    _earlier?.dispose();
    _plainImage?.dispose();
    _light.dispose();
    _close.dispose();
    _drawIn.dispose();
    _settle.dispose();
    _dim.dispose();
    _intro.dispose();
    _out.dispose();
    super.dispose();
  }

  bool get _gone => !mounted || _closing;

  Future<void> _lift() async {
    _dim.animateTo(0.5);
    try {
      final loop = widget.loop;
      if (loop != null) _asker = Timer.periodic(_askEvery, (_) => _askWhatIsFound());
      final picture = loop == null
          ? await widget.service.lift(widget.uri, widget.point)
          : await widget.service.liftInside(widget.uri, loop, ticket: _ticket);
      _asker?.cancel();
      if (_gone) return;
      if (picture == null) {
        AppToast.show(
          loop == null
              ? 'Nothing to lift there. Try holding on something else.'
              : 'Nothing to lift in there. Try a wider loop.',
          kind: ToastKind.nothingNew,
        );
        close();
        return;
      }
      // Decoded before it is shown, so it does not pop in part of the way through.
      final image = await picture.decode();
      if (_gone) {
        image.dispose();
        return;
      }
      _slow?.cancel();
      setState(() {
        _plain = picture;
        _plainImage = image;
        _target = _roundThe(picture);
      });
      _dim.animateTo(1);
      if (!mounted) return;
      if (calm(context)) {
        _light.stop();
        _intro.value = 1;
      } else {
        _drawIn.stop();
        _settle.forward();
        _intro.forward();
      }
    } catch (e) {
      debugPrint('cutout lift failed: $e');
      _asker?.cancel();
      _giveUp();
    }
  }

  /// Stops asking, and the search itself when it is a loop's and still running: it takes seconds, which the next lift
  /// would wait for.
  void _giveUpSearch() {
    _asker?.cancel();
    if (widget.loop == null || _plain != null || _gaveUp) return;
    _gaveUp = true;
    unawaited(widget.service.stop(_ticket).catchError((_) {}));
  }

  Future<void> _askWhatIsFound() async {
    if (_asking || _gone) return;
    _asking = true;
    try {
      final found = await widget.service.found(_ticket, after: _sofar?.number ?? 0);
      if (found == null) return;
      final image = await found.picture.decode();
      if (_gone || _plain != null) {
        image.dispose();
        return;
      }
      final old = _earlier;
      setState(() {
        _earlier = _sofar?.image;
        _sofar = (image: image, number: found.number);
      });
      // Darker round what has been found, so that it stands out.
      _dim.animateTo(0.8);
      // Kept until the frame that no longer paints it has been drawn.
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    } catch (e) {
      // Only the showing along the way is lost.
      debugPrint('asking what a loop has found failed: $e');
    } finally {
      _asking = false;
    }
  }

  Offset _onScreen(Offset fraction) =>
      _photo.topLeft + Offset(fraction.dx * _photo.width, fraction.dy * _photo.height);

  /// The line round what was lifted, to where the search line goes.
  List<Offset> _roundThe(CutoutPicture picture) {
    final area = Rect.fromPoints(_onScreen(picture.part.topLeft), _onScreen(picture.part.bottomRight));
    bool solid(Offset at) {
      if (!area.contains(at)) return false;
      final x = ((at.dx - area.left) / area.width * picture.width).floor().clamp(0, picture.width - 1);
      final y = ((at.dy - area.top) / area.height * picture.height).floor().clamp(0, picture.height - 1);
      return picture.pixels[(y * picture.width + x) * 4 + 3] > 127;
    }

    var centre = Offset.zero;
    for (final point in _outline) {
      centre += point;
    }
    centre /= _outline.length.toDouble();
    return settleRound(_outline, centre, solid, reach: area.size.bottomRight(Offset.zero).distance);
  }

  void _giveUp() {
    if (_gone) return;
    AppToast.show("Couldn't lift anything out of this photo.", kind: ToastKind.failure);
    close();
  }

  void _followTheLift() {
    if (_intro.value >= _searchGone && _light.isAnimating) _light.stop();
    if (_felt || _intro.value < _liftAt) return;
    _felt = true;
    HapticFeedback.lightImpact();
    widget.onLifted?.call();
  }

  /// Fades everything away and lets the object settle back, then tells the viewer.
  void close() {
    if (_closing) return;
    _closing = true;
    _giveUpSearch();
    if (calm(context)) {
      widget.onClosed();
    } else {
      _out.forward().whenComplete(() {
        if (mounted) widget.onClosed();
      });
    }
  }

  Future<void> _act(CutoutAction action) async {
    if (_busy || _closing) return;
    _busy = true;
    HapticFeedback.selectionClick();
    try {
      switch (action) {
        case CutoutAction.copy:
          await widget.service.copy();
          _say('Copied with a transparent background', copied: true);
        case CutoutAction.share:
          await widget.service.share();
        case CutoutAction.save:
          if (await widget.service.save()) {
            _say('Saved to the Cut-outs folder in your gallery');
          } else {
            _say('Allow storage access to save it.', failed: true);
          }
        case CutoutAction.sticker:
          final piece = await _piece();
          if (piece == null) return;
          if (!mounted || _closing) {
            piece.image.dispose();
            return;
          }
          var replaced = false;
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  StickerScreen(first: piece, service: widget.service, onReplaced: () => replaced = true),
            ),
          );
          // Something lifted or changed there is held in the place of this one, which the buttons here would act on.
          if (replaced) close();
        case CutoutAction.refine:
          await _refine();
        case CutoutAction.search:
          final picture = await widget.service.searchImage();
          if (_gone) return;
          widget.onSearch(picture.uri, picture.bytes);
      }
    } catch (e) {
      debugPrint('cutout $action failed: $e');
      _say("That didn't work. Try again.", failed: true);
    } finally {
      _busy = false;
    }
  }

  /// What is lifted, the right way up, with what it was made from.
  Future<LiftedPiece?> _piece() async {
    final piece = await widget.service.piece();
    if (piece == null) return null;
    final source = await widget.service.source();
    return (image: await piece.decode(), source: source);
  }

  /// Opens the screen that changes the cut-out, and puts the changed one in the place of this one.
  Future<void> _refine() async {
    final source = await widget.service.source();
    if (source == null || !mounted || _closing) return;
    final result = await Navigator.of(context).push<RefineResult>(
      MaterialPageRoute(builder: (_) => RefineScreen(source: source, service: widget.service)),
    );
    if (result == null || _gone) return;
    final picture = await widget.service.apply(source.withMask(result.mask));
    if (picture == null || _gone) return;
    final image = await picture.decode();
    if (_gone) {
      image.dispose();
      return;
    }
    final old = _plainImage;
    setState(() {
      _plain = picture;
      _plainImage = image;
    });
    // Kept until the frame that no longer paints it has been drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// Hands the object to the sticker it was lifted for.
  Future<void> _add() async {
    if (_busy || _closing) return;
    _busy = true;
    HapticFeedback.selectionClick();
    try {
      final piece = await _piece();
      if (piece == null) return;
      if (_gone) {
        piece.image.dispose();
        return;
      }
      widget.onAdd!(piece);
    } catch (e) {
      debugPrint('cutout add failed: $e');
      _say("That didn't work. Try again.", failed: true);
    } finally {
      _busy = false;
    }
  }

  void _say(String message, {bool failed = false, bool copied = false}) {
    if (_gone) return;
    _noteTimer?.cancel();
    setState(() {
      _note = message;
      _noteFailed = failed;
      _copied = copied;
    });
    _noteTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() {
          _note = null;
          _copied = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final plain = _plain;
    final picture = plain;
    final image = _plainImage;
    final photo = _photo;

    return Stack(
      children: [
        _barrier(),
        if (plain == null && _sofar != null) _foundSoFar(context),
        Positioned.fill(
          child: _searchLayer(plain == null),
        ),
        if (picture != null && image != null)
          Positioned.fromRect(
            rect: Rect.fromLTRB(
              photo.left + picture.part.left * photo.width,
              photo.top + picture.part.top * photo.height,
              photo.left + picture.part.right * photo.width,
              photo.top + picture.part.bottom * photo.height,
            ),
            child: Semantics(
              image: true,
              label: 'Lifted object',
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  // A tap on the object itself is not a tap outside. Around it, within its rectangle, it is.
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTapUp: (tap) {
                    if (widget.demo == null && !_solidAt(picture, tap.localPosition, box.biggest)) close();
                  },
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_intro, _out]),
                    builder: (context, _) {
                      final t = _intro.value;
                      final part = picture.part;
                      // Where it was held, within the object. A loop's glow starts in the middle.
                      final origin = widget.loop != null || part.isEmpty
                          ? Alignment.center
                          : Alignment(
                              ((widget.point.dx - part.left) / part.width * 2 - 1).clamp(-1.0, 1.0),
                              ((widget.point.dy - part.top) / part.height * 2 - 1).clamp(-1.0, 1.0),
                            );
                      final stay = 1 - _out.value;
                      return Opacity(
                        opacity: stay,
                        child: LiftedSubject(
                          picture: image,
                          glow: Curves.easeInOut.transform((t / 0.4).clamp(0.0, 1.0)),
                          origin: origin,
                          sheen: ((t - 0.05) / 0.65).clamp(0.0, 1.0),
                          lift: _liftCurve.transform(((t - _liftAt) / 0.45).clamp(0.0, 1.0)) * stay,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        _finding(context, plain == null),
        if (plain != null && widget.demo == null) _panel(context),
      ],
    );
  }

  /// The dim behind the object, which closes on a tap. A demonstration dims only its picture.
  Widget _barrier() {
    final dim = AnimatedBuilder(
      animation: Listenable.merge([_dim, _out]),
      builder: (context, _) =>
          ColoredBox(color: AppColors.scrim.withValues(alpha: 0.62 * _dim.value * (1 - _out.value))),
    );
    final demo = widget.demo;
    if (demo != null) {
      return Positioned.fromRect(
        rect: _photo,
        child: ClipRRect(borderRadius: demo, child: dim),
      );
    }
    return Positioned.fill(
      child: Semantics(
        button: true,
        label: 'Close',
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: close, child: dim),
      ),
    );
  }

  /// Heard already from the search line, so left out for a screen reader.
  Widget _finding(BuildContext context, bool searching) {
    return Positioned(
      left: AppSpacing.base,
      right: AppSpacing.base,
      bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xl,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: FadeTransition(
            opacity: ReverseAnimation(_out),
            child: Center(
              child: AnimatedSwitcher(
                duration: calm(context) ? Duration.zero : const Duration(milliseconds: 250),
                child: !_sayFinding || !searching
                    ? const SizedBox.shrink()
                    : Material(
                        color: AppColors.mediaSurface,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.sm),
                          child: Text('Finding it', style: TextStyle(color: AppColors.onMedia, fontSize: 13)),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What a loop has found so far, bright over the dimmed photo.
  Widget _foundSoFar(BuildContext context) {
    final sofar = _sofar!;
    final earlier = _earlier;
    return Positioned.fromRect(
      rect: _photo,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: ReverseAnimation(_out),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (earlier != null) RawImage(image: earlier, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              TweenAnimationBuilder<double>(
                key: ValueKey(sofar.number),
                tween: Tween(begin: calm(context) ? 1 : 0, end: 1),
                duration: const Duration(milliseconds: 220),
                builder: (context, shown, _) => RawImage(
                  image: sofar.image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  opacity: AlwaysStoppedAnimation(shown),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Whether [picture], shown [size] big, has something of the object at [at].
  static bool _solidAt(CutoutPicture picture, Offset at, Size size) {
    if (size.isEmpty) return false;
    final x = (at.dx / size.width * picture.width).floor().clamp(0, picture.width - 1);
    final y = (at.dy / size.height * picture.height).floor().clamp(0, picture.height - 1);
    return picture.pixels[(y * picture.width + x) * 4 + 3] > 16;
  }

  /// What moves while the object is being found: the drawn loop, or a ring round the finger, closing in.
  Widget _searchLayer(bool searching) {
    return Semantics(
      liveRegion: searching,
      label: searching ? (widget.loop == null ? 'Finding the object' : 'Finding what is inside') : null,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: LiftSearch(
              drawn: _drawn,
              outline: _outline,
              target: _target,
              close: _close,
              drawIn: _drawIn,
              light: _light,
              settle: _settle,
              fade: _searchFade,
              still: calm(context),
            ),
          ),
        ),
      ),
    );
  }

  /// The menu, at the bottom, or at the top when the object would sit under it there.
  Widget _panel(BuildContext context) {
    final media = MediaQuery.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final room = 150 + 30 * textScale;
    final part = _plain?.part;
    final photo = _photo;
    var atTop = false;
    if (part != null) {
      final bottom = photo.top + part.bottom * photo.height;
      final top = photo.top + part.top * photo.height;
      atTop =
          bottom > media.size.height - media.padding.bottom - room - AppSpacing.xl &&
          top > media.padding.top + room + AppSpacing.xl;
    }

    final card = AnimatedBuilder(
      animation: _intro,
      builder: (context, _) => widget.onAdd != null
          ? CutoutAddButton(onPressed: _add)
          : CutoutMenu(
              shown: ((_intro.value - 0.6) / 0.4).clamp(0.0, 1.0),
              copied: _copied,
              onAction: _act,
            ),
    );

    final children = [
      _noteLine(),
      const SizedBox(height: AppSpacing.sm),
      Flexible(child: SingleChildScrollView(child: card)),
    ];

    return Positioned(
      left: AppSpacing.base + media.padding.left,
      right: AppSpacing.base + media.padding.right,
      top: atTop ? media.padding.top + AppSpacing.sm : null,
      bottom: atTop ? null : media.padding.bottom + AppSpacing.base,
      child: AnimatedBuilder(
        animation: Listenable.merge([_intro, _out]),
        builder: (context, child) {
          // The menu comes in with the end of the lift.
          final raw = ((_intro.value - 0.6) / 0.25).clamp(0.0, 1.0);
          final t = Curves.easeOutCubic.transform(raw) * (1 - _out.value);
          return IgnorePointer(
            ignoring: t < 0.5,
            child: Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, (atTop ? -24 : 24) * (1 - t)),
                child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
              ),
            ),
          );
        },
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 420, maxHeight: media.size.height * 0.6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: atTop ? children.reversed.toList() : children,
            ),
          ),
        ),
      ),
    );
  }

  Widget _noteLine() {
    final note = _note;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: note == null
          ? const SizedBox.shrink()
          : Semantics(
              key: ValueKey(note),
              liveRegion: true,
              child: Material(
                color: AppColors.mediaSurface,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.sm),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          _noteFailed ? ToastKind.failure.icon : Icons.check_rounded,
                          size: 18,
                          color: _noteFailed ? ToastKind.failure.color : AppColors.mediaAccent,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(note, style: const TextStyle(color: AppColors.onMedia, fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// 1 until the lift starts, gone by [by] of the way through it, and gone on closing.
class _SearchFade extends CompoundAnimation<double> {
  _SearchFade(Animation<double> intro, Animation<double> out, this.by) : super(first: intro, next: out);

  final double by;

  @override
  double get value => (1 - first.value / by).clamp(0.0, 1.0) * (1 - next.value);
}
