import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/storage/preferences.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/widgets/loop_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _seenKey = 'lift_tip_seen';
const _letGoKey = 'lift_let_go_hints';

/// How many times a waiting finger is told to let go. After that the person knows.
const _letGoHints = 3;

/// Whether a finger that waits is still to be told to let go, which counts as telling it.
Future<bool> takeLetGoHint() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final told = prefs.getInt(_letGoKey) ?? 0;
    if (told >= _letGoHints) return false;
    await prefs.setInt(_letGoKey, told + 1);
    return true;
  } catch (_) {
    return false;
  }
}

/// "Let go to lift" over a finger that is still holding, so that nobody waits for the lift to start by itself.
class LetGoHint extends StatelessWidget {
  const LetGoHint({super.key, required this.at});

  /// Where the finger is. Null when there is nothing to say.
  final Offset? at;

  @override
  Widget build(BuildContext context) {
    final at = this.at;
    return AnimatedSwitcher(
      duration: calm(context) ? Duration.zero : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, shown) => FadeTransition(
        opacity: shown,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(shown),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: at == null
          ? const SizedBox.expand()
          : CustomSingleChildLayout(
              delegate: _OverFinger(at),
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.mediaSurface,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: AppColors.onMedia.withValues(alpha: 0.18)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.gesture_rounded, color: AppColors.mediaAccent, size: 18),
                      SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          'Let go to lift, or draw round',
                          style: TextStyle(
                            color: AppColors.onMedia,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// Over the finger, or under it near the top of the screen, and never off the sides.
class _OverFinger extends SingleChildLayoutDelegate {
  const _OverFinger(this.finger);

  final Offset finger;

  /// Clear of the ring round the finger.
  static const _gap = 52.0;

  /// Where the buttons at the top of a viewer end.
  static const _top = 96.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.max(0, constraints.maxWidth - AppSpacing.base * 2));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (finger.dx - childSize.width / 2).clamp(
      AppSpacing.base,
      math.max(AppSpacing.base, size.width - AppSpacing.base - childSize.width),
    ).toDouble();
    final over = finger.dy - _gap - childSize.height;
    return Offset(left, over < _top ? finger.dy + _gap : over);
  }

  @override
  bool shouldRelayout(_OverFinger old) => old.finger != finger;
}

/// Tells the person that holding a photo lifts things out of it, the first time they open one and never again. Nothing
/// is shown when the choice cannot be read, so the tip never comes back on every photo.
Future<void> showLiftTipOnce(BuildContext context) async {
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_seenKey) ?? false) return;
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  // Saved as it opens, so that closing it any way counts as seen.
  unawaited(prefs.setBool(_seenKey, true).catchError((_) => false));
  await showDialog<void>(
    context: context,
    barrierColor: AppColors.scrim.withValues(alpha: 0.45),
    builder: (_) => const _LiftTipDialog(),
  );
}

/// For a person who has lifted something without being told.
void markLiftTipSeen() => unawaited(persistBool(_seenKey, true));

class _LiftTipDialog extends StatelessWidget {
  const _LiftTipDialog();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      backgroundColor: AppColors.canvas,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
      insetPadding: const EdgeInsets.all(AppSpacing.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.base),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Good to know',
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Hold on a person or thing to lift it out of the photo. '
                'To lift several together, hold, then draw round them.',
                style: text.bodyMedium?.copyWith(color: AppColors.ink80, height: 1.5),
              ),
              const SizedBox(height: AppSpacing.base),
              const _Demo(),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A finger holds one person, who lifts off the photo, then draws round the other two, who lift together. It is a
/// picture, so a screen reader skips it: the text says the same. With motion off it stands on the loop's result.
class _Demo extends StatefulWidget {
  const _Demo();

  @override
  State<_Demo> createState() => _DemoState();
}

class _DemoState extends State<_Demo> with SingleTickerProviderStateMixin {
  static const _cycle = 8000;
  static const _rest = 6800 / _cycle;

  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _cycle),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // All three ahead of the loop, so that nobody pops in late the first time round.
    for (final name in const ['photo.jpg', 'one.png', 'pair.png']) {
      unawaited(precacheImage(AssetImage('assets/tips/lift/$name'), context));
    }
    loopUnlessCalm(context, _clock, rest: _rest);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  /// 0 until [from] milliseconds into the loop, 1 from [to] on.
  double _span(double from, double to) =>
      Curves.easeInOutCubic.transform(((_clock.value * _cycle - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: AspectRatio(
          aspectRatio: 600 / 388,
          child: RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, box) => AnimatedBuilder(
                animation: _clock,
                builder: (context, _) => _frame(box.biggest),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(Size size) {
    final one = _span(1400, 2000) - _span(3200, 3700);
    final pair = _span(5700, 6300) - _span(7400, 7900);
    final drawn = _span(4200, 5600);
    final line = 1 - _span(5700, 6100);
    final held = _span(500, 800) - _span(1500, 1800);
    final drawing = _span(3900, 4200) - _span(5700, 6000);
    final second = _span(3500, 3900) - _span(7700, 8000);

    final loop = [
      for (var i = 0; i <= 40; i++)
        Offset(
          (0.555 + 0.33 * math.cos(math.pi * (1.15 + i / 20))) * size.width,
          (0.60 + 0.43 * math.sin(math.pi * (1.15 + i / 20))) * size.height,
        ),
    ];
    final along = drawn * (loop.length - 1);
    final at = along.floor().clamp(0, loop.length - 2);
    final tip = Offset.lerp(loop[at], loop[at + 1], along - at)!;

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/tips/lift/photo.jpg', fit: BoxFit.cover),
        ColoredBox(color: AppColors.scrim.withValues(alpha: 0.55 * math.max(one, pair))),
        _lifted('assets/tips/lift/one.png', one),
        _lifted('assets/tips/lift/pair.png', pair),
        if (drawn > 0 && line > 0)
          Opacity(
            opacity: line,
            child: CustomPaint(painter: LoopLine([...loop.take(at + 1), tip], const AlwaysStoppedAnimation(1))),
          ),
        if (held > 0) _finger(Offset(0.14 * size.width, 0.62 * size.height), held, ring: _span(800, 1400)),
        if (drawing > 0) _finger(tip, drawing),
        Positioned(
          left: 0,
          right: 0,
          top: AppSpacing.sm,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(opacity: 1 - second, child: _caption('Hold')),
                Opacity(opacity: second, child: _caption('Hold and draw round')),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The people of [asset] raised by [by] off the photo, with the white edge of a lifted object.
  Widget _lifted(String asset, double by) {
    if (by <= 0) return const SizedBox.shrink();
    final white = Image.asset(asset, fit: BoxFit.cover, color: AppColors.onMedia);
    return Opacity(
      opacity: math.min(1, by * 3),
      child: Transform.translate(
        offset: Offset(0, -6 * by),
        child: Transform.scale(
          scale: 1 + 0.03 * by,
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (var i = 0; i < 8; i++)
                Transform.translate(offset: Offset.fromDirection(i * math.pi / 4, 2 * by), child: white),
              Image.asset(asset, fit: BoxFit.cover),
            ],
          ),
        ),
      ),
    );
  }

  Widget _finger(Offset at, double opacity, {double ring = 0}) {
    return Positioned(
      left: at.dx - 28,
      top: at.dy - 28,
      width: 56,
      height: 56,
      child: Opacity(
        opacity: opacity,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (ring > 0)
              Container(
                width: 56 - 24 * ring,
                height: 56 - 24 * ring,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.onMedia.withValues(alpha: ring), width: 2),
                ),
              ),
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.onMedia,
                boxShadow: [BoxShadow(color: AppColors.shadow.withValues(alpha: 0.35), blurRadius: 6)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _caption(String words) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      decoration: BoxDecoration(color: AppColors.mediaSurface, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(
        words,
        // The picture does not grow with the system text size, so neither do the words on it.
        textScaler: TextScaler.noScaling,
        style: const TextStyle(color: AppColors.onMedia, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
