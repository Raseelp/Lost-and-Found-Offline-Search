import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/widgets/app_toast.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';
import 'package:lost_and_found/features/cutout/view/cutout_overlay.dart';
import 'package:lost_and_found/features/viewer/view/widgets/media_chrome_button.dart';
import 'package:lost_and_found/features/viewer/view/widgets/zoomable_image.dart';

/// A picture on its own, waiting to be held. It is what "Lift subject" shows for a picture shared from another app,
/// where back returns to that app after putting down what is lifted. With [picked] it shows a photo chosen in the app
/// instead: for a sticker, where it pops with the object to add, or to lift from when [forSticker] is false.
///
/// It is not the photo viewer, which looks for faces in what it shows and offers what only fits photos of the library.
class LiftScreen extends StatefulWidget {
  const LiftScreen({super.key, this.picked, this.forSticker, this.onSearch, this.service = const CutoutService()});

  /// The photo chosen in the app. Null for a shared picture.
  final String? picked;
  final bool? forSticker;

  /// Runs a search by what was lifted. Without it the app is opened to run it.
  final void Function(String uri, Uint8List bytes)? onSearch;
  final CutoutService service;

  @override
  State<LiftScreen> createState() => _LiftScreenState();
}

class _LiftScreenState extends State<LiftScreen> {
  final GlobalKey<ZoomableImageState> _zoomKey = GlobalKey<ZoomableImageState>();
  final GlobalKey<CutoutOverlayState> _cutoutKey = GlobalKey<CutoutOverlayState>();

  ({String uri, Uint8List bytes})? _photo;
  bool _failed = false;

  LiftTarget? _held;
  bool _measuring = false;

  bool get _forSticker => widget.forSticker ?? widget.picked != null;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    final photo = _photo;
    if (photo != null) widget.service.release(photo.uri).catchError((_) {});
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final photo = await widget.service.open(widget.picked);
      if (!mounted) return;
      setState(() => _photo = photo);
      // Nothing but a lift happens here, so the picture is read at once.
      widget.service.prepare(photo.uri).catchError((_) {});
    } catch (e) {
      debugPrint('opening the picture to lift from failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _lift(List<Offset> stroke) async {
    final zoom = _zoomKey.currentState;
    if (_held != null || _measuring || zoom == null) return;
    _measuring = true;
    try {
      final target = await zoom.liftTarget(stroke);
      if (mounted && target != null) setState(() => _held = target);
    } finally {
      _measuring = false;
    }
  }

  void _close() => widget.picked != null ? Navigator.of(context).pop() : SystemNavigator.pop();

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final held = _held;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The app's own light style would otherwise leave its white divider above the navigation buttons.
      value: kMediaOverlayStyle.copyWith(
        systemNavigationBarColor: Colors.black,
        systemNavigationBarDividerColor: Colors.black,
      ),
      child: PopScope(
        canPop: held == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _cutoutKey.currentState?.close();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              if (photo != null)
                Positioned.fill(
                  child: ZoomableImage(key: _zoomKey, imageBytes: photo.bytes, onSingleTap: () {}, onLift: _lift),
                )
              else
                Center(child: _failed ? _message("Couldn't open this picture.") : const CircularProgressIndicator()),
              Positioned(
                top: MediaQuery.paddingOf(context).top + AppSpacing.sm,
                left: AppSpacing.md,
                right: AppSpacing.md,
                child: Row(
                  children: [
                    MediaChromeButton(icon: Icons.close_rounded, tooltip: 'Close', onTap: _close),
                    Expanded(
                      child: held != null
                          ? const SizedBox.shrink()
                          : Text(
                              _forSticker ? 'Add an object' : 'Lift subject',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.onMedia, fontSize: 17, fontWeight: FontWeight.w600),
                            ),
                    ),
                    // Keeps the title in the middle.
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              if (photo != null && held == null)
                Positioned(
                  left: AppSpacing.xl,
                  right: AppSpacing.xl,
                  bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.xl,
                  child: const IgnorePointer(child: Center(child: LiftHint())),
                ),
              if (photo != null && held != null)
                Positioned.fill(
                  child: CutoutOverlay(
                    key: _cutoutKey,
                    uri: photo.uri,
                    point: held.point,
                    loop: held.loop,
                    photoRect: held.photo,
                    service: widget.service,
                    onClosed: () => setState(() => _held = null),
                    onAdd: _forSticker ? (LiftedPiece object) => Navigator.of(context).pop(object) : null,
                    // The search lives in the app, so this hands over to it and leaves.
                    onSearch:
                        widget.onSearch ??
                        (_, _) => widget.service.openSearch().catchError((Object e) {
                          debugPrint('opening the search failed: $e');
                          AppToast.show("Couldn't open the search.", kind: ToastKind.failure);
                        }),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _message(String text) {
    return DecoratedBox(
      decoration: BoxDecoration(color: AppColors.mediaSurface, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.sm),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.onMedia, fontSize: 13, decoration: TextDecoration.none),
        ),
      ),
    );
  }
}

/// How to lift, at the bottom of the picture until something is held.
class LiftHint extends StatelessWidget {
  const LiftHint({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.mediaSurface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.onMedia.withValues(alpha: 0.14)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.gesture_rounded, color: AppColors.mediaAccent, size: 28),
          SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              'Hold what you want to lift, or hold and draw round it',
              style: TextStyle(color: AppColors.onMedia, fontSize: 14, height: 1.4, decoration: TextDecoration.none),
            ),
          ),
        ],
      ),
    );
  }
}
