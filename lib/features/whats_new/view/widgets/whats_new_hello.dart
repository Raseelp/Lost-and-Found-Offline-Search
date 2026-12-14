import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/home/features/splash/view/splash_overlay.dart';
import 'package:lost_and_found/features/whats_new/services/whats_new_store.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/whats_new_ring.dart';

/// The ring of "What's new" among the stories. Each time the app is opened it grows where it is, the dog hops and says
/// hello, and it settles. It covers nothing and nothing waits for it.
class WhatsNewHello extends StatefulWidget {
  const WhatsNewHello({super.key, required this.size, required this.seen, required this.still});

  final double size;
  final bool seen;

  /// The stories are the small row above search results, where the ring keeps quiet.
  final bool still;

  @override
  State<WhatsNewHello> createState() => _WhatsNewHelloState();
}

class _WhatsNewHelloState extends State<WhatsNewHello> with SingleTickerProviderStateMixin {
  late final AnimationController _hello = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    WhatsNew.openings.addListener(_greet);
    SplashGate.gone.addListener(_greet);
    _greet();
  }

  @override
  void didUpdateWidget(WhatsNewHello old) {
    super.didUpdateWidget(old);
    // A search made while it greets: the bubble would be left over the results.
    if (widget.still && !old.still) _hello.value = 0;
  }

  @override
  void dispose() {
    WhatsNew.openings.removeListener(_greet);
    SplashGate.gone.removeListener(_greet);
    _wait?.cancel();
    _hello.dispose();
    super.dispose();
  }

  void _greet() {
    if (!SplashGate.gone.value || !WhatsNew.takeIntro()) return;
    _wait?.cancel();
    // A moment for the screen to be seen first.
    _wait = Timer(const Duration(milliseconds: 500), () {
      if (mounted && !widget.still && !calm(context)) _hello.forward(from: 0);
    });
  }

  static double _part(double t, double from, double to) => ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return AnimatedBuilder(
      animation: _hello,
      builder: (context, _) {
        final t = _hello.value;
        final grown =
            Curves.easeOutBack.transform(_part(t, 0, 0.16)) *
            (1 - Curves.easeInOutCubic.transform(_part(t, 0.82, 1)));
        final hops = _part(t, 0.22, 0.62);
        final said = _part(t, 0.12, 0.24);
        final unsaid = _part(t, 0.78, 0.88);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Transform.scale(
              scale: 1 + 0.18 * grown,
              // Mostly upwards, away from the name under it, but not as far as the title over it.
              alignment: const Alignment(0, 0.5),
              child: WhatsNewRingAvatar(
                size: size,
                seen: widget.seen,
                hop: sin(hops * 2 * pi).abs() * size * 0.04,
                tilt: sin(hops * 4 * pi) * 0.07,
              ),
            ),
            if (said > 0 && unsaid < 1)
              Positioned(
                left: size * 0.9,
                top: -size * 0.4,
                child: Opacity(
                  opacity: said * (1 - unsaid),
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * Curves.easeOutBack.transform(said),
                    alignment: Alignment.bottomLeft,
                    child: const _Bubble('Hello!'),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Words in a bubble with its tail towards the bottom left.
class _Bubble extends StatelessWidget {
  const _Bubble(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _BubblePainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 11),
        child: Text(
          words,
          softWrap: false,
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: AppColors.onMedia,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter();

  static const _tail = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final body = size.height - _tail;
    canvas.drawPath(
      Path()
        ..addRRect(RRect.fromLTRBR(0, 0, size.width, body, Radius.circular(body / 2)))
        // The same way round as the body, or where the two overlap would be left unfilled.
        ..moveTo(18, body - 1)
        ..lineTo(1, size.height)
        ..lineTo(6, body - 6)
        ..close(),
      Paint()..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}
