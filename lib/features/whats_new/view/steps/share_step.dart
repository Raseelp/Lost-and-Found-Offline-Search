import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/features/cutout/view/lift_screen.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_chrome_button.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_page.dart';

/// Lifting from another app, which cannot be tried here: a moving picture of sharing a photo and picking
/// "Lift subject". A tap on it plays it again.
class ShareStep extends StatefulWidget {
  const ShareStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  State<ShareStep> createState() => _ShareStepState();
}

class _ShareStepState extends State<ShareStep> with SingleTickerProviderStateMixin {
  static const _phone = Size(270, 540);
  static const _length = 5.0;

  /// The moment shown with motion off: the share sheet with "Lift subject" marked.
  static const _still = 2.6;

  late final AnimationController _play = AnimationController(vsync: this, duration: const Duration(seconds: 5))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(() => _over = true);
    });
  bool _over = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (calm(context)) {
      _play.stop();
      _over = true;
    } else if (_play.isDismissed) {
      _play.forward();
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DemoPage(
      step: 3,
      progress: _over ? 1 : 0.5,
      title: 'From other apps',
      text: 'Share a photo from your gallery or chats and pick Lift subject.',
      stage: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: FittedBox(
            child: Semantics(
              image: true,
              label: 'A photo is shared from the gallery, Lift subject is picked, and the photo opens ready to lift.',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (!calm(context)) _play.forward(from: 0);
                },
                // The pictured buttons take no taps of their own.
                child: IgnorePointer(child: _frame()),
              ),
            ),
          ),
        ),
      ),
      foot: DemoFoot(onNext: _over ? widget.onNext : null),
    );
  }

  Widget _frame() {
    return MediaQuery.withNoTextScaling(
      child: Container(
        width: _phone.width,
        height: _phone.height,
        decoration: BoxDecoration(
          color: AppColors.mediaBackdrop,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: AppColors.onMedia.withValues(alpha: 0.22), width: 1.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(29),
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) => _moment(calm(context) ? _still : _play.value * _length),
          ),
        ),
      ),
    );
  }

  Widget _moment(double s) {
    double between(double from, double to) =>
        Curves.easeInOutCubic.transform(((s - from) / (to - from)).clamp(0.0, 1.0));
    final sheet = between(1.0, 1.5);
    final opened = between(3.2, 3.7);
    return Stack(
      fit: StackFit.expand,
      children: [
        _gallery(),
        ColoredBox(color: AppColors.scrim.withValues(alpha: 0.4 * sheet)),
        Positioned(left: 0, right: 0, bottom: -170 * (1 - sheet), child: _sheet(picked: s > 2.3)),
        if (opened > 0) Opacity(opacity: opened, child: _lifting()),
        _finger(const Offset(48, 512), at: 0.8, s: s),
        _finger(const Offset(40, 472), at: 2.3, s: s),
      ],
    );
  }

  Widget _gallery() {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 16, 14, 10),
          child: Row(
            children: [
              Icon(Icons.arrow_back_rounded, color: AppColors.onMedia, size: 18),
              SizedBox(width: 10),
              Text('Gallery', style: TextStyle(color: AppColors.onMedia, fontSize: 13)),
            ],
          ),
        ),
        Expanded(child: Image.asset(dogPhoto.asset, fit: BoxFit.contain)),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Icon(Icons.share_rounded, color: AppColors.onMedia, size: 20),
              Icon(Icons.edit_outlined, color: AppColors.onMedia70, size: 20),
              Icon(Icons.delete_outline_rounded, color: AppColors.onMedia70, size: 20),
            ],
          ),
        ),
      ],
    );
  }

  /// An app in the share sheet. Without [icon] it is this one, shown with its own icon.
  Widget _app(IconData? icon, String name, {bool marked = false}) {
    final mine = icon == null;
    return SizedBox(
      width: 58,
      child: Column(
        children: [
          Container(
            width: 42,
            height: 42,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.parchment),
            foregroundDecoration: marked
                ? BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary, width: 2.5),
                  )
                : null,
            child: mine
                ? Image.asset('assets/whats_new/app_icon.png', fit: BoxFit.cover)
                : Icon(icon, size: 20, color: AppColors.ink80),
          ),
          const SizedBox(height: 4),
          Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 9.5,
              height: 1.2,
              fontWeight: mine ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheet({required bool picked}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 18),
      decoration: const BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Share photo', style: TextStyle(color: AppColors.ink, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _app(null, 'Lift subject', marked: picked),
              _app(Icons.chat_bubble_outline_rounded, 'Messages'),
              _app(Icons.mail_outline_rounded, 'Email'),
              _app(Icons.bluetooth_rounded, 'Bluetooth'),
            ],
          ),
        ],
      ),
    );
  }

  /// The screen "Lift subject" opens.
  Widget _lifting() {
    return ColoredBox(
      color: AppColors.mediaBackdrop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dogPhoto.asset, fit: BoxFit.contain),
          Positioned(
            top: 14,
            left: 10,
            right: 10,
            child: Row(
              children: [
                MediaChromeButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: () {}),
                const Expanded(
                  child: Text(
                    'Lift subject',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.onMedia, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
          const Positioned(left: 14, right: 14, bottom: 16, child: Center(child: LiftHint())),
        ],
      ),
    );
  }

  /// A finger tapping at [spot] around the second [at].
  Widget _finger(Offset spot, {required double at, required double s}) {
    double between(double from, double to) => ((s - from) / (to - from)).clamp(0.0, 1.0);
    final come = Curves.easeOutCubic.transform(between(at - 0.5, at - 0.05));
    final down = between(at, at + 0.1) * (1 - between(at + 0.15, at + 0.25));
    final shown = come * (1 - between(at + 0.3, at + 0.5));
    if (shown <= 0) return const SizedBox.shrink();
    final where = spot + const Offset(30, 60) * (1 - come);
    return Positioned(
      left: where.dx - 22,
      top: where.dy - 22,
      child: Opacity(
        opacity: shown,
        child: Transform.scale(
          scale: 1.1 - 0.25 * down,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.onMedia.withValues(alpha: 0.3),
              border: Border.all(color: AppColors.onMedia, width: 1.5),
              boxShadow: [BoxShadow(color: AppColors.shadow.withValues(alpha: 0.35), blurRadius: 12)],
            ),
          ),
        ),
      ),
    );
  }
}
