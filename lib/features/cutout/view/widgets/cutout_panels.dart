import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_tray.dart';

enum CutoutAction { copy, share, save, sticker, search, refine }

/// What can be done with a lifted object, on the viewer's frosted tray. [shown] goes from 0 to 1 as the menu comes in, one button after another.
class CutoutMenu extends StatelessWidget {
  const CutoutMenu({super.key, required this.shown, required this.copied, required this.onAction});

  final double shown;

  /// True for a moment after copying, which lights the Copy button.
  final bool copied;
  final ValueChanged<CutoutAction> onAction;

  static const _buttons = [
    (CutoutAction.copy, Icons.content_copy_rounded, 'Copy'),
    (CutoutAction.share, Icons.ios_share_rounded, 'Share'),
    (CutoutAction.save, Icons.save_alt_rounded, 'Save'),
    (CutoutAction.sticker, Icons.auto_awesome_rounded, 'Sticker'),
    (CutoutAction.search, Icons.image_search_rounded, 'Search'),
  ];

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    return Material(
      type: MaterialType.transparency,
      child: MediaTray(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _header(),
              const SizedBox(height: AppSpacing.md),
              LayoutBuilder(
                builder: (context, constraints) {
                  // All in one row where the labels fit, else three to a row.
                  final five = constraints.maxWidth / _buttons.length;
                  final width = five >= 58 * textScale ? five : constraints.maxWidth / 3;
                  return Wrap(
                    alignment: WrapAlignment.center,
                    runSpacing: AppSpacing.md,
                    children: [
                      for (final (i, (action, icon, label)) in _buttons.indexed)
                        SizedBox(
                          width: width.floorToDouble(),
                          child: _button(
                            action,
                            icon,
                            label,
                            Curves.easeOutCubic.transform(((shown - i * 0.1) / 0.6).clamp(0.0, 1.0)),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        const Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: AppSpacing.xs),
            child: Text(
              'Lifted',
              style: TextStyle(color: AppColors.onMedia, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        FilledButton.icon(
          onPressed: () => onAction(CutoutAction.refine),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.mediaAccent,
            foregroundColor: AppColors.mediaInk,
            shape: const StadiumBorder(),
            minimumSize: const Size(64, 44),
          ),
          icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
          label: const Text('Refine'),
        ),
      ],
    );
  }

  Widget _button(CutoutAction action, IconData icon, String label, double t) {
    final lit = action == CutoutAction.copy && copied;
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, 12 * (1 - t)),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => onAction(action),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: lit ? AppColors.mediaAccent : AppColors.onMedia.withValues(alpha: 0.12),
                  ),
                  child: Icon(icon, size: 23, color: lit ? AppColors.ink : AppColors.onMedia),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.onMedia70, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The one choice when an object is lifted to go on a sticker.
class CutoutAddButton extends StatelessWidget {
  const CutoutAddButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.mediaAccent,
        foregroundColor: AppColors.mediaInk,
        shape: const StadiumBorder(),
        minimumSize: const Size(200, 52),
      ),
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add to sticker'),
    );
  }
}
