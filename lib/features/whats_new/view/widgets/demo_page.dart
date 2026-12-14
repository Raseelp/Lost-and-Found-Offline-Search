import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_chrome_button.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_guides.dart';

/// The steps that have a bar at the top, without the page after them.
const demoSteps = 4;

/// What every page of the demo is made of: the step bars, the name and the close button, a title and a line under it,
/// the [stage] and the [foot]. On a wide screen the words and the foot stand beside the stage.
class DemoPage extends StatelessWidget {
  const DemoPage({
    super.key,
    required this.title,
    required this.text,
    required this.stage,
    required this.foot,
    this.step,
    this.progress = 0,
    this.otherTitle,
    this.otherText,
  });

  /// Null on the last page, which has no bar.
  final int? step;
  final double progress;
  final String title;

  /// The line under the title. What is to be done by hand is between asterisks, and stands out in colour.
  final String text;

  /// The words this page shows at another moment. Room is kept for the longer ones, so that the stage does not change
  /// size in the middle of a lift.
  final String? otherTitle;
  final String? otherText;
  final Widget stage;
  final Widget foot;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth <= box.maxHeight) {
          return Column(
            children: [
              _bars(),
              _name(context),
              _words(),
              Expanded(child: stage),
              foot,
            ],
          );
        }
        return Column(
          children: [
            _bars(),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Column(
                      children: [
                        _name(context),
                        Expanded(child: SingleChildScrollView(child: _words())),
                        foot,
                      ],
                    ),
                  ),
                  Expanded(flex: 3, child: stage),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _bars() {
    final step = this.step;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.base, AppSpacing.sm, AppSpacing.base, 0),
      child: SizedBox(
        height: 3,
        child: step == null
            ? null
            : Semantics(
                label: 'Step ${step + 1} of $demoSteps',
                // Each bar would otherwise read out its own percentage.
                excludeSemantics: true,
                child: Row(
                  children: [
                    for (var i = 0; i < demoSteps; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(child: _Bar(i < step ? 1 : (i == step ? progress : 0))),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _name(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.md, 0),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome_rounded, size: 15, color: AppColors.mediaAccent),
          const SizedBox(width: 6),
          const Expanded(
            child: Text(
              "What's new",
              style: TextStyle(color: AppColors.onMedia70, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          MediaChromeButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
        ],
      ),
    );
  }

  Widget _words() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.sm),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: _sized(_heading(title), otherTitle == null ? null : _heading(otherTitle!))),
            const SizedBox(height: 6),
            _sized(_line(text), otherText == null ? null : _line(otherText!)),
          ],
        ),
      ),
    );
  }

  Widget _heading(String words) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        words,
        style: const TextStyle(
          color: AppColors.onMedia,
          fontSize: 30,
          height: 1.1,
          letterSpacing: -0.6,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _line(String words) {
    final parts = words.split('*');
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style: i.isOdd ? const TextStyle(color: AppColors.mediaAccent, fontWeight: FontWeight.w700) : null,
            ),
        ],
      ),
      style: const TextStyle(color: AppColors.onMedia70, fontSize: 17, height: 1.35),
    );
  }

  /// [shown], in a room that also fits [other].
  Widget _sized(Widget shown, Widget? other) {
    if (other == null) return shown;
    return Stack(
      children: [
        Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: other),
        shown,
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.value);

  final double value;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: calm(context) ? Duration.zero : const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      builder: (context, filled, _) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: filled,
          backgroundColor: AppColors.onMedia.withValues(alpha: 0.18),
          color: AppColors.onMedia,
        ),
      ),
    );
  }
}

/// What is under the stage: the button that goes on, or what a touch that was not enough is told, or a way past the
/// step. It keeps one height, so that the stage does not jump between them.
class DemoFoot extends StatelessWidget {
  const DemoFoot({super.key, this.onNext, this.nudge, this.onSkip});

  static const height = 112.0;

  final VoidCallback? onNext;
  final String? nudge;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final nudge = this.nudge;
    return SizedBox(
      height: height,
      child: AnimatedSwitcher(
        duration: calm(context) ? Duration.zero : const Duration(milliseconds: 250),
        child: onNext != null
            ? DemoNext(key: const ValueKey('next'), onTap: onNext!)
            : Column(
                key: ValueKey(nudge),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (nudge != null) Flexible(child: _Nudge(nudge)),
                  if (onSkip != null)
                    TextButton(
                      onPressed: onSkip,
                      style: TextButton.styleFrom(foregroundColor: AppColors.onMedia70),
                      child: const Text('Skip this step'),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Nudge extends StatelessWidget {
  const _Nudge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.base),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: Color.alphaBlend(AppColors.honey.withValues(alpha: 0.16), AppColors.mediaBackdrop),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: AppColors.honey.withValues(alpha: 0.7)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            children: [
              const Icon(Icons.touch_app_rounded, color: AppColors.honey, size: 18),
              const SizedBox(width: AppSpacing.sm),
              Text(text, style: const TextStyle(color: AppColors.onMedia, fontSize: 13.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round button with a light going round it.
class DemoNext extends StatefulWidget {
  const DemoNext({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<DemoNext> createState() => _DemoNextState();
}

class _DemoNextState extends State<DemoNext> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    loopUnlessCalm(context, _turn, rest: 0.1);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        button: true,
        label: 'Next',
        onTap: widget.onTap,
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                foregroundPainter: RimPainter(_turn),
                child: Material(
                  color: AppColors.onMedia.withValues(alpha: 0.1),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onTap,
                    child: const SizedBox.square(
                      dimension: 64,
                      child: Icon(Icons.arrow_forward_rounded, size: 27, color: AppColors.onMedia),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text('Next', style: TextStyle(color: AppColors.onMedia, fontSize: 13, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
