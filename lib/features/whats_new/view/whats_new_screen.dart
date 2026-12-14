import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_chrome_button.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';
import 'package:lost_and_found/features/whats_new/services/whats_new_store.dart';
import 'package:lost_and_found/features/whats_new/view/steps/finish_step.dart';
import 'package:lost_and_found/features/whats_new/view/steps/lift_step.dart';
import 'package:lost_and_found/features/whats_new/view/steps/share_step.dart';
import 'package:lost_and_found/features/whats_new/view/steps/sticker_step.dart';

/// Opens "What's new", growing out of [origin] when it was opened from a ring. It does nothing while something else is
/// opening over the screen it was asked from, so a second tap does not open it twice, nor over a story.
void openWhatsNew(BuildContext context, {Offset? origin, double originRadius = 30}) {
  if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
  final still = calm(context);
  final route = PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (_, _, _) => const WhatsNewScreen(),
    transitionsBuilder: (_, animation, _, child) {
      if (still || origin == null) return FadeTransition(opacity: animation, child: child);
      final grown = CurvedAnimation(parent: animation, curve: Curves.easeInOutCubic);
      return AnimatedBuilder(
        animation: grown,
        builder: (_, _) => ClipPath(clipper: _Grow(origin, originRadius, grown.value), child: child),
      );
    },
  );
  Navigator.of(context).push(route);
}

class _Grow extends CustomClipper<Path> {
  const _Grow(this.from, this.radius, this.grown);

  final Offset from;
  final double radius;
  final double grown;

  @override
  Path getClip(Size size) {
    final farthest = Offset(max(from.dx, size.width - from.dx), max(from.dy, size.height - from.dy)).distance;
    return Path()..addOval(Rect.fromCircle(center: from, radius: radius + (farthest - radius) * grown));
  }

  @override
  bool shouldReclip(_Grow old) => old.grown != grown || old.from != from;
}

/// The demo of what the latest version can do, one thing to try after another.
class WhatsNewScreen extends StatefulWidget {
  const WhatsNewScreen({super.key});

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  DemoArt? _art;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    unawaited(WhatsNew.markSeen());
    unawaited(_load());
  }

  @override
  void dispose() {
    _art?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final art = await DemoArt.load();
      if (!mounted) {
        art.dispose();
        return;
      }
      for (final photo in [dogPhoto, friendsPhoto]) {
        await precacheImage(AssetImage(photo.asset), context);
        if (!mounted) {
          art.dispose();
          return;
        }
      }
      setState(() => _art = art);
    } catch (e) {
      debugPrint('loading whats new failed: $e');
      // Not when it is already on its way out, which would close the screen under it.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
    }
  }

  /// The page being left stays on screen while it fades, and can still be tapped: only the page shown may go on.
  Widget _step(DemoArt art) {
    final page = _page;
    void next() {
      if (page == _page) setState(() => _page++);
    }

    return switch (page) {
      0 => LiftStep(art: art, onNext: next),
      1 => LiftStep(art: art, draw: true, onNext: next),
      2 => StickerStep(art: art, onNext: next),
      3 => ShareStep(onNext: next),
      _ => FinishStep(art: art),
    };
  }

  @override
  Widget build(BuildContext context) {
    final art = _art;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kMediaOverlayStyle,
      child: Scaffold(
        backgroundColor: AppColors.mediaBackdrop,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.1),
              radius: 1.05,
              colors: [AppColors.primary.withValues(alpha: 0.22), AppColors.primary.withValues(alpha: 0)],
            ),
          ),
          child: SafeArea(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: AnimatedSwitcher(
                duration: calm(context) ? Duration.zero : const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: art == null
                    ? const SizedBox.expand()
                    : KeyedSubtree(key: ValueKey(_page), child: _step(art)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
