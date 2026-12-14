import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_painter.dart';

/// One button of the dark bar over a picked thing.
class StickerTool {
  const StickerTool(this.icon, this.label, this.onTap, {this.on = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool on;
}

/// What can be done with the picked thing, each with its name under it. When the screen is too narrow for them all, the
/// tools scroll, with half of one showing at the edge, and [delete] stays in sight beside them.
class StickerToolBar extends StatelessWidget {
  const StickerToolBar({super.key, required this.tools, this.delete});

  final List<StickerTool> tools;
  final VoidCallback? delete;

  /// The narrowest a tool can be at the normal text size and still hold its name.
  static const _narrowest = 42.0;

  /// How far the names grow with the system text size. Larger ones would not fit the height the board leaves them.
  static const _largestText = 1.6;

  @override
  Widget build(BuildContext context) {
    final textScale = min(MediaQuery.textScalerOf(context).scale(10) / 10, _largestText);
    final narrowest = _narrowest * textScale;
    final height = 30 + 26 * textScale;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Material(
          color: AppColors.mediaSurface,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          elevation: 6,
          shadowColor: AppColors.shadow.withValues(alpha: 0.4),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: LayoutBuilder(
              builder: (context, box) {
                final count = tools.length + (delete == null ? 0 : 1);
                final fits = box.maxWidth >= narrowest * count;
                // Delete and the whole ones take a tool's width each, and the one cut at the edge half of one.
                final width = fits
                    ? min(box.maxWidth / count, narrowest * 1.3)
                    : box.maxWidth / ((box.maxWidth / narrowest - 1.5).floor() + 1.5);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [for (final tool in tools) _button(context, tool, width, height)],
                        ),
                      ),
                    ),
                    if (delete != null)
                      _button(
                        context,
                        StickerTool(Icons.delete_outline_rounded, 'Delete', delete!),
                        width,
                        height,
                        colour: const Color(0xFFFF9C8C),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, StickerTool tool, double width, double height, {Color colour = AppColors.onMedia}) {
    return Semantics(
      button: true,
      toggled: tool.label == 'Border' ? tool.on : null,
      label: tool.label,
      excludeSemantics: true,
      onTap: tool.onTap,
      child: InkWell(
        onTap: tool.onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.xxs),
              Container(
                width: 32,
                height: 26,
                decoration: BoxDecoration(
                  color: tool.on ? AppColors.mediaAccent : null,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Icon(tool.icon, size: 20, color: tool.on ? AppColors.mediaInk : colour),
              ),
              const SizedBox(height: AppSpacing.xxs),
              // A name of two words takes two lines, which keeps the buttons narrow.
              Text(
                tool.label.replaceFirst(' ', '\n'),
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _largestText),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.fade,
                style: TextStyle(color: colour, fontSize: 10, height: 1.15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The white pill of background circles at the bottom of the board.
class BackgroundPill extends StatelessWidget {
  const BackgroundPill({super.key, required this.current, required this.onPick});

  final StickerBackground current;
  final ValueChanged<StickerBackground> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.dividerSoft),
        boxShadow: [
          BoxShadow(color: AppColors.shadow.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [for (final back in StickerBackground.values) _swatch(back)],
        ),
      ),
    );
  }

  Widget _swatch(StickerBackground back) {
    final on = back == current;
    return Semantics(
      button: true,
      selected: on,
      label: '${back.label} background',
      child: InkResponse(
        onTap: () => onPick(back),
        radius: 24,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: on ? AppColors.primary : AppColors.transparent, width: 2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: back.colour ?? AppColors.parchment,
                  border: back == StickerBackground.teal || back == StickerBackground.honey
                      ? null
                      : Border.all(color: AppColors.hairline),
                ),
                child: back.colour != null
                    ? null
                    : Icon(
                        back == StickerBackground.photo ? Icons.image_outlined : Icons.grid_4x4_rounded,
                        size: 15,
                        color: AppColors.ink80,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round button that adds to the board, and the three things it opens into, over a pale veil. It fills the screen
/// and only catches touches on its buttons, and on the veil while open.
class AddMenu extends StatelessWidget {
  const AddMenu({super.key, required this.open, required this.onToggle, required this.choices});

  final bool open;
  final VoidCallback onToggle;
  final List<(IconData, String, VoidCallback)> choices;

  /// How far the button sits from the screen's right and bottom edges.
  static const inset = AppSpacing.md;
  static const size = 58.0;

  @override
  Widget build(BuildContext context) {
    final duration = calm(context) ? Duration.zero : const Duration(milliseconds: 280);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !open,
            child: ExcludeSemantics(
              excluding: !open,
              child: Semantics(
                button: true,
                label: 'Close',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onToggle,
                  child: AnimatedOpacity(
                    duration: duration,
                    opacity: open ? 1 : 0,
                    child: ColoredBox(color: AppColors.canvas.withValues(alpha: 0.82)),
                  ),
                ),
              ),
            ),
          ),
        ),
        for (final (i, (icon, label, onTap)) in choices.indexed)
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeOutCubic,
            right: inset,
            bottom: open ? inset + size + AppSpacing.md + i * 62 : inset,
            child: IgnorePointer(
              ignoring: !open,
              child: ExcludeSemantics(
                excluding: !open,
                child: AnimatedOpacity(
                  duration: duration,
                  opacity: open ? 1 : 0,
                  child: FilledButton.icon(
                    onPressed: onTap,
                    style: FilledButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size(64, 52)),
                    icon: Icon(icon, size: 20),
                    label: Text(label),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          right: inset,
          bottom: inset,
          child: SizedBox.square(
            dimension: size,
            child: IconButton(
              onPressed: onToggle,
              tooltip: open ? 'Close' : 'Add',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                elevation: 6,
                shadowColor: AppColors.primary.withValues(alpha: 0.6),
              ),
              icon: AnimatedRotation(
                duration: duration,
                curve: Curves.easeOutCubic,
                turns: open ? 0.125 : 0,
                child: const Icon(Icons.add_rounded, size: 28),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
