import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/core/widgets/app_toast.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';
import 'package:lost_and_found/features/cutout/view/lift_screen.dart';
import 'package:lost_and_found/features/search/controllers/search_controller.dart';
import 'package:lost_and_found/features/whats_new/services/demo_art.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_collage.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_guides.dart';
import 'package:lost_and_found/features/whats_new/view/widgets/demo_page.dart';

/// The last page, which sends them to a photo of their own.
class FinishStep extends StatefulWidget {
  const FinishStep({super.key, required this.art, this.service = const CutoutService()});

  final DemoArt art;
  final CutoutService service;

  @override
  State<FinishStep> createState() => _FinishStepState();
}

class _FinishStepState extends State<FinishStep> with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _picking = false;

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

  Future<void> _tryOwn() async {
    if (_picking) return;
    _picking = true;
    try {
      final picked = await widget.service.pickPhoto();
      if (picked == null || !mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => LiftScreen(picked: picked, forSticker: false, onSearch: _search, service: widget.service),
        ),
      );
    } catch (e) {
      debugPrint('picking a photo to try failed: $e');
      AppToast.show("Couldn't open your photos.", kind: ToastKind.failure);
    } finally {
      _picking = false;
    }
  }

  static void _search(String uri, Uint8List bytes) {
    Get.until((route) => route.isFirst);
    Get.find<AppSearchController>().searchWithImage(uri: uri, bytes: bytes);
  }

  @override
  Widget build(BuildContext context) {
    return DemoPage(
      title: 'Now yours',
      text: 'Pick a photo of your own and lift something out of it.',
      // The promise is under the pictures, so that on a low screen it takes no room from the words.
      stage: Column(
        children: [
          Expanded(child: DemoCollage(widget.art)),
          _promise(),
        ],
      ),
      // Only as tall as it is, so that the words keep their room on a low screen.
      foot: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _button()),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(foregroundColor: AppColors.onMedia70),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  /// Said where a photo of one's own is about to be asked for.
  Widget _promise() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.mediaAccent),
              ),
            ),
            TextSpan(text: 'All of this happens on your phone. No internet needed, and nothing is uploaded.'),
          ],
        ),
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.onMedia70, fontSize: 13, height: 1.4),
      ),
    );
  }

  Widget _button() {
    return Semantics(
      button: true,
      label: 'Try it on your photo',
      onTap: _tryOwn,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: CustomPaint(
          foregroundPainter: RimPainter(_turn),
          child: Material(
            color: AppColors.mediaSurface,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _tryOwn,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 22, 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      _fan(),
                      const SizedBox(width: 12),
                      const Text(
                        'Try it on your photo',
                        style: TextStyle(color: AppColors.onMedia, fontSize: 16.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _print(DemoPhoto photo, {required double turn, required double left, required Alignment shows}) {
    return Positioned(
      left: left,
      top: 5,
      child: Transform.rotate(
        angle: turn,
        child: Container(
          width: 34,
          height: 34,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(9)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: AppColors.onMedia, width: 2),
          ),
          child: Image.asset(photo.asset, fit: BoxFit.cover, alignment: shows, cacheWidth: 200),
        ),
      ),
    );
  }

  Widget _fan() {
    return SizedBox(
      width: 58,
      height: 44,
      child: Stack(
        children: [
          _print(friendsPhoto, turn: -0.2, left: 2, shows: Alignment.center),
          _print(dogPhoto, turn: 0.16, left: 22, shows: const Alignment(-0.1, 0.5)),
        ],
      ),
    );
  }
}
