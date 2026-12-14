import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/cutout_overlay.dart';
import 'package:lost_and_found/features/cutout/view/widgets/lifted_subject.dart';
import 'package:lost_and_found/features/cutout/view/widgets/loop_line.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_guides.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_page.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/hold_area.dart';

/// Where the dotted line round the friends goes, in fractions of their photo.
const _roundFriends = [
  Offset(0.045, 0.86), Offset(0.07, 0.55), Offset(0.19, 0.30), Offset(0.25, 0.045), Offset(0.36, 0.06),
  Offset(0.40, 0.24), Offset(0.52, 0.20), Offset(0.60, 0.06), Offset(0.70, 0.05), Offset(0.80, 0.14),
  Offset(0.95, 0.13), Offset(0.985, 0.40), Offset(0.985, 0.97), Offset(0.75, 1.05), Offset(0.45, 1.06),
  Offset(0.20, 1.05), Offset(0.06, 0.98), //
];

/// A step done by hand on a sample photo: holding the dog, or with [draw] drawing round the friends.
class LiftStep extends StatefulWidget {
  const LiftStep({super.key, required this.art, required this.onNext, this.draw = false});

  final DemoArt art;
  final bool draw;
  final VoidCallback onNext;

  @override
  State<LiftStep> createState() => _LiftStepState();
}

class _LiftStepState extends State<LiftStep> with SingleTickerProviderStateMixin {
  static const _corners = BorderRadius.all(Radius.circular(22));

  /// Under the photo, so that the line round it and the label have room.
  static const _below = 44.0;

  /// How much of the friends a loop has to go round.
  static const _enough = 0.55;

  late final AnimationController _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  DemoPhoto get _sample => widget.draw ? friendsPhoto : dogPhoto;

  ({Offset point, List<Offset>? loop, Rect photo, DemoCutoutService service})? _held;
  Size? _screen;
  bool _done = false;
  bool _holding = false;
  double _traced = 0;
  String? _nudge;
  bool _missed = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopUnlessCalm(context, _beat);
    // A turned or resized screen moves the photo, and the page builds its stage anew, so a lift under way is put down.
    final screen = MediaQuery.sizeOf(context);
    if (_screen != null && _screen != screen) {
      _held = null;
      _holding = false;
      if (!_done) _traced = 0;
    }
    _screen = screen;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _beat.dispose();
    super.dispose();
  }

  void _tell(String nudge) {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 3), () => setState(() => _nudge = null));
    setState(() {
      _nudge = nudge;
      _missed = true;
      _traced = 0;
    });
  }

  void _brush() {
    if (_held != null || _done) return;
    _tell(widget.draw ? "A tap won't do it. Hold, then trace." : "A tap won't lift it. Hold a little longer.");
  }

  void _stroke(List<Offset> places, Rect photo) {
    if (_held != null || _done) return;
    Offset part(Offset at) => Offset((at.dx - photo.left) / photo.width, (at.dy - photo.top) / photo.height);
    final points = [for (final at in places) part(at)];
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final at in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(at, at));
    }
    final wanted = _sample.part;
    if (widget.draw) {
      if (points.length == 1) return _tell('Keep your finger down and trace round them.');
      final inside = bounds.intersect(wanted);
      final covered = inside.width <= 0 || inside.height <= 0
          ? 0.0
          : inside.width * inside.height / (wanted.width * wanted.height);
      if (covered < _enough) return _tell('Go all the way round them.');
    } else if (!(points.length == 1 ? wanted.inflate(0.06).contains(points.first) : bounds.overlaps(wanted))) {
      return _tell('Try holding on the dog.');
    }
    _lift(
      point: points.first,
      loop: widget.draw ? [for (final p in points) Offset(p.dx.clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0))] : null,
      photo: photo,
    );
  }

  void _lift({required Offset point, required List<Offset>? loop, required Rect photo}) {
    _timer?.cancel();
    final art = widget.art;
    setState(() {
      _nudge = null;
      _traced = 1;
      _held = (
        point: point,
        loop: loop,
        photo: photo,
        service: widget.draw ? DemoCutoutService(art.friends, layers: art.found) : DemoCutoutService(art.dog),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final draw = widget.draw;
    final ask = draw
        ? (title: 'Draw round them', text: '*Hold* until a ring shows, *trace the dotted line*, then *let go*.')
        : (title: 'Hold the dog', text: '*Press on the dog* until a ring shows, then *let go*.');
    final after = draw
        ? (title: 'All of them, in one', text: 'Your line can be rough.')
        : (title: 'You lifted it', text: 'That works on people, pets and things.');
    final shown = _done ? after : ask;
    final hidden = _done ? ask : after;
    return DemoPage(
      step: draw ? 1 : 0,
      progress: _done ? 1 : _traced * 0.8,
      title: shown.title,
      text: shown.text,
      otherTitle: hidden.title,
      otherText: hidden.text,
      stage: LayoutBuilder(builder: (context, box) => _stage(box.biggest)),
      foot: DemoFoot(
        onNext: _done ? widget.onNext : null,
        nudge: _nudge,
        onSkip: _missed && !_done ? widget.onNext : null,
      ),
    );
  }

  Rect _photoIn(Size stage) {
    final room = Size(max(1, stage.width - 24), max(1, stage.height - _below - 8));
    final shown = applyBoxFit(BoxFit.contain, _sample.size, room).destination;
    return Offset((stage.width - shown.width) / 2, 4 + (room.height - shown.height) / 2) & shown;
  }

  Widget _stage(Size stage) {
    final held = _held;
    // The photo stays where it was lifted from, whatever the words above it do.
    final photo = held?.photo ?? _photoIn(stage);
    Offset on(Offset part) => photo.topLeft + Offset(part.dx * photo.width, part.dy * photo.height);
    final waiting = held == null && !_done;
    final guide = waiting && !_holding;
    return HoldArea(
      enabled: waiting,
      letGoHint: !widget.draw,
      onStroke: (places) => _stroke(places, photo),
      onBrush: _brush,
      onHolding: (holding) => setState(() => _holding = holding),
      onPath: widget.draw ? (line) => _follow(line, photo) : null,
      child: Semantics(
        image: true,
        label: widget.draw ? 'Photo of friends taking a picture' : 'Photo of a dog on a sofa',
        onTapHint: widget.draw ? 'lift the friends' : 'lift the dog',
        onTap: waiting
            ? () => _lift(
                point: _sample.part.center,
                loop: widget.draw ? _roundFriends : null,
                photo: photo,
              )
            : null,
        child: SizedBox.fromSize(
          size: stage,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(
                rect: photo,
                child: ClipRRect(
                  borderRadius: _corners,
                  child: Image.asset(_sample.asset, fit: BoxFit.fill, excludeFromSemantics: true),
                ),
              ),
              if (widget.draw && waiting) ..._traceGuide(on, dots: true, start: guide),
              if (!widget.draw && guide) ..._holdGuide(on(const Offset(0.42, 0.71))),
              if (held != null) Positioned.fill(child: _overlay(held)),
              if (held == null && _done) _lifted(photo),
            ],
          ),
        ),
      ),
    );
  }

  void _follow(List<Offset> line, Rect photo) {
    var drawn = 0.0;
    for (var i = 1; i < line.length; i++) {
      drawn += (line[i] - line[i - 1]).distance;
    }
    final traced = (drawn / (2 * (photo.width + photo.height) * 0.9)).clamp(0.0, 1.0);
    if ((traced - _traced).abs() > 0.05) setState(() => _traced = traced);
  }

  List<Widget> _holdGuide(Offset at) => [
    Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(painter: TargetPainter(at, _beat))),
      ),
    ),
    DemoTag('Hold here', at: at + const Offset(0, 50)),
  ];

  List<Widget> _traceGuide(Offset Function(Offset) on, {required bool dots, required bool start}) {
    final line = [for (final p in _roundFriends) on(p)];
    final first = line.first;
    return [
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: DashPainter(roundedPath(line, closed: true), _beat, strength: 0.9)),
          ),
        ),
      ),
      if (start) ...[
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(child: CustomPaint(painter: TargetPainter(first, _beat))),
          ),
        ),
        DemoTag('Hold here, then trace', at: Offset(max(first.dx, 110), on(const Offset(0, 1.1)).dy)),
      ],
    ];
  }

  Widget _overlay(({Offset point, List<Offset>? loop, Rect photo, DemoCutoutService service}) held) {
    return CutoutOverlay(
      uri: '',
      point: held.point,
      loop: held.loop,
      photoRect: held.photo,
      service: held.service,
      demo: _corners,
      onLifted: () => setState(() => _done = true),
      onClosed: () => setState(() => _held = null),
      onSearch: (_, _) {},
    );
  }

  /// The lifted object as it rests, for when the stage has changed size under the overlay.
  Widget _lifted(Rect photo) {
    final part = _sample.part;
    final image = widget.draw ? widget.art.friendsImage : widget.art.dogImage;
    return Positioned.fromRect(
      rect: Rect.fromLTRB(
        photo.left + part.left * photo.width,
        photo.top + part.top * photo.height,
        photo.left + part.right * photo.width,
        photo.top + part.bottom * photo.height,
      ),
      child: IgnorePointer(child: LiftedSubject(picture: image, glow: 1, sheen: 1, lift: 1)),
    );
  }
}
