import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/core/theme/motion.dart';
import 'package:lost_and_found/core/widgets/app_toast.dart';
import 'package:lost_and_found/core/widgets/confirm_dialog.dart';
import 'package:lost_and_found/features/cutout/models/sticker_item.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';
import 'package:lost_and_found/features/cutout/view/lift_screen.dart';
import 'package:lost_and_found/features/cutout/view/refine_screen.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_controls.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_painter.dart';
import 'package:lost_and_found/features/cutout/view/widgets/sticker_sheets.dart';

/// A board to make a sticker on: objects lifted from photos, words, emoji and a background. A thing is moved with one
/// finger, and pinched and turned with two. The result is shared or saved as a PNG.
class StickerScreen extends StatefulWidget {
  const StickerScreen({super.key, this.first, this.onReplaced, this.service = const CutoutService()});

  /// Called when this screen lifts or cuts again, after which the object lifted before it opened is no longer held.
  final VoidCallback? onReplaced;

  /// What was lifted, which the board starts with. This screen disposes it. Null for an empty board.
  final LiftedPiece? first;
  final CutoutService service;

  @override
  State<StickerScreen> createState() => _StickerScreenState();
}

class _StickerScreenState extends State<StickerScreen> {
  /// The longest side of the saved picture.
  static const _exported = 2048.0;

  late final List<StickerItem> _items = [
    if (widget.first case final first?) StickerItem.picture(first.image, source: first.source),
  ];
  late StickerItem? _picked = _items.isEmpty ? null : _items.first;
  StickerBackground _background = StickerBackground.clear;
  ui.Image? _photo;

  /// Whether the add button is open.
  bool _adding = false;

  /// Repaints the board without rebuilding the screen, while a thing is being dragged.
  final ValueNotifier<int> _changed = ValueNotifier<int>(0);

  Size _board = Size.zero;

  /// Set once the first object has been sized to the board, which is only known after layout.
  late bool _placed = widget.first == null;

  /// Set once something was done that leaving would lose.
  bool _unsaved = false;

  /// Set while saving or fetching a photo, so a second tap does nothing.
  bool _busy = false;

  /// Set while the sticker is being made to save (true) or to share (false), which takes a moment.
  bool? _sending;

  /// What a two-finger gesture started from.
  double _fromWidth = 0;
  double _fromAngle = 0;
  StickerItem? _held;

  /// What was deleted and can still be put back, the last one at the end, each with the place it had.
  final List<(int, StickerItem)> _deleted = [];
  Timer? _undoTimer;

  @override
  void dispose() {
    _undoTimer?.cancel();
    for (final (_, item) in _deleted) {
      item.dispose();
    }
    for (final item in _items) {
      item.dispose();
    }
    _photo?.dispose();
    _changed.dispose();
    super.dispose();
  }

  void _edit(VoidCallback change) {
    setState(() {
      change();
      _unsaved = true;
    });
    _changed.value++;
  }

  void _pick(StickerItem? item) {
    setState(() => _picked = item);
    _changed.value++;
  }

  StickerItem? _at(Offset point) {
    for (final item in _items.reversed) {
      if (item.holds(point, _board)) return item;
    }
    return null;
  }

  void _add(StickerItem item) {
    _edit(() {
      _items.add(item);
      _picked = item;
    });
  }

  void _delete(StickerItem item) {
    _edit(() {
      final at = _items.indexOf(item);
      _items.removeAt(at);
      _deleted.add((at, item));
      _picked = null;
    });
    _keepUndo();
  }

  void _undo() {
    if (_deleted.isEmpty) return;
    HapticFeedback.selectionClick();
    final (at, item) = _deleted.removeLast();
    _edit(() {
      _items.insert(min(at, _items.length), item);
      _picked = item;
    });
    _keepUndo();
  }

  /// Offers the undo for a while longer, after which what was deleted is let go. With a screen reader or switch access
  /// on, which take longer to reach it, it stays.
  void _keepUndo() {
    _undoTimer?.cancel();
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _undoTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted) return;
      setState(() {
        for (final (_, item) in _deleted) {
          item.dispose();
        }
        _deleted.clear();
      });
    });
  }

  void _toggle() => setState(() => _adding = !_adding);

  void _tap(TapUpDetails details) {
    final item = _at(details.localPosition);
    // A second tap on words edits them.
    if (item != null && item == _picked && item.isWords) {
      unawaited(_editWords(item));
    } else {
      _pick(item);
    }
  }

  void _start(ScaleStartDetails details) {
    // Two fingers resize what is already picked, wherever they are, and pick something only when nothing is.
    final item = details.pointerCount > 1 ? _picked ?? _at(details.localFocalPoint) : _at(details.localFocalPoint);
    _held = item;
    if (item == null) return;
    _fromWidth = item.width;
    _fromAngle = item.angle;
    if (item != _picked) _pick(item);
  }

  void _update(ScaleUpdateDetails details) {
    final item = _held;
    if (item == null || _board.isEmpty) return;
    final moved = item.centre + Offset(details.focalPointDelta.dx / _board.width, details.focalPointDelta.dy / _board.height);
    // Kept where it can still be got hold of.
    item.centre = Offset(moved.dx.clamp(0.0, 1.0), moved.dy.clamp(0.0, 1.0));
    if (details.pointerCount > 1) {
      item.resize(_fromWidth * details.scale);
      item.angle = _fromAngle + details.rotation;
    }
    if (!_unsaved) setState(() => _unsaved = true);
    _changed.value++;
  }

  Future<void> _editWords(StickerItem? item) async {
    // New words are white where the background would swallow teal ones.
    final dark = _background == StickerBackground.teal || _background == StickerBackground.photo;
    final words = await showWordsSheet(context, text: item?.text ?? '', colour: item?.colour ?? (dark ? 2 : 0));
    if (!mounted || words == null) return;
    final text = words.text.trim();
    if (text.isEmpty) return;
    if (item == null) {
      _add(StickerItem.words(text, colour: words.colour, width: min(0.85, 0.12 + 0.06 * text.length)));
    } else {
      _edit(() {
        item.text = text;
        item.colour = words.colour;
      });
    }
  }

  Future<void> _addEmoji() async {
    final emoji = await showEmojiSheet(context);
    if (mounted && emoji != null) _add(StickerItem.emoji(emoji));
  }

  /// Runs [work] on its own, with a message when it fails.
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    _busy = true;
    try {
      await work();
    } catch (e) {
      debugPrint('sticker: $e');
      if (mounted) AppToast.show("That didn't work. Try again.", kind: ToastKind.failure);
    } finally {
      _busy = false;
    }
  }

  /// Another object, lifted from a photo chosen from the phone.
  Future<void> _addObject() => _run(() async {
    final picked = await widget.service.pickPhoto();
    if (picked == null || !mounted) return;
    widget.onReplaced?.call();
    final object = await Navigator.of(context).push<LiftedPiece>(
      MaterialPageRoute(builder: (_) => LiftScreen(picked: picked, service: widget.service)),
    );
    if (object == null) return;
    if (!mounted) {
      object.image.dispose();
      return;
    }
    _add(StickerItem.picture(object.image, source: object.source)..fit(_board, across: 0.5, down: 0.5));
  });

  Future<void> _refine(StickerItem item) => _run(() async {
    final source = item.source;
    if (source == null) return;
    final result = await Navigator.of(context).push<RefineResult>(
      MaterialPageRoute(builder: (_) => RefineScreen(source: source, service: widget.service)),
    );
    if (result == null || !mounted) return;
    // Cut again from the full photo, so that a refined object is as sharp as a lifted one.
    final changed = source.withMask(result.mask);
    widget.onReplaced?.call();
    final applied = await widget.service.apply(changed);
    final piece = applied == null ? null : await widget.service.piece();
    if (piece == null) throw StateError('nothing was cut');
    final image = await piece.decode();
    if (!mounted || !_items.contains(item)) {
      image.dispose();
      return;
    }
    _edit(() => item.replace(image, changed, result.widthChange));
  });

  Future<void> _usePhoto() => _run(() async {
    final picked = await widget.service.pickPhoto();
    if (picked == null) return;
    final photo = await widget.service.open(picked);
    final codec = await ui.instantiateImageCodec(photo.bytes, targetWidth: 1440, allowUpscaling: false);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted) {
      image.dispose();
      return;
    }
    _edit(() {
      _photo?.dispose();
      _photo = image;
      _background = StickerBackground.photo;
    });
  });

  /// The finished sticker as a PNG, or null when there is nothing on it. A see-through one is cut to what is on it.
  Future<Uint8List?> _export() async {
    if (_board.isEmpty) return null;
    final scale = _exported / _board.longestSide;
    final width = (_board.width * scale).round();
    final height = (_board.height * scale).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    paintSticker(canvas, _board, _items, _background, _photo);
    final drawing = recorder.endRecording();
    var image = await drawing.toImage(width, height);
    drawing.dispose();
    try {
      if (_background == StickerBackground.clear) {
        final area = await _opaque(image);
        if (area == null) return null;
        final cut = ui.PictureRecorder();
        Canvas(cut).drawImageRect(image, area, Offset.zero & area.size, Paint());
        final trimmed = cut.endRecording();
        final whole = image;
        image = await trimmed.toImage(area.width.round(), area.height.round());
        whole.dispose();
        trimmed.dispose();
      }
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// The smallest rectangle round what can be seen of [image].
  static Future<Rect?> _opaque(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final pixels = data.buffer.asUint8List();
    var left = image.width;
    var right = -1;
    var top = image.height;
    var bottom = -1;
    for (var y = 0; y < image.height; y++) {
      final row = y * image.width * 4;
      for (var x = 0; x < image.width; x++) {
        if (pixels[row + x * 4 + 3] < 8) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        bottom = y;
      }
    }
    if (right < 0) return null;
    return Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
  }

  Future<void> _send({required bool save}) => _run(() async {
    HapticFeedback.selectionClick();
    setState(() => _sending = save);
    try {
      final png = _items.isEmpty && _background == StickerBackground.clear ? null : await _export();
      if (png == null) {
        AppToast.show('There is nothing on the sticker yet.', kind: ToastKind.nothingNew);
        return;
      }
      if (!save) {
        await widget.service.shareSticker(png);
      } else if (await widget.service.saveSticker(png)) {
        if (mounted) setState(() => _unsaved = false);
        AppToast.show('Saved to the Cut-outs folder', kind: ToastKind.saved);
      } else {
        AppToast.show('Allow storage access to save it.', kind: ToastKind.warning);
      }
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  });

  void _leave() {
    showConfirmDialog(
      context,
      title: 'Leave this sticker?',
      message: 'It has not been saved.',
      confirmLabel: 'Leave',
      onConfirm: () {
        if (!mounted) return;
        setState(() => _unsaved = false);
        // After the frame, which is when the screen has heard that it may be left.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: AppColors.transparent,
        systemNavigationBarColor: AppColors.canvas,
        // A dark screen under this one would otherwise leave its dark divider above the navigation buttons.
        systemNavigationBarDividerColor: AppColors.canvas,
      ),
      child: PopScope(
        canPop: !_unsaved && !_adding,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_adding) {
            _toggle();
          } else {
            _leave();
          }
        },
        child: Scaffold(
          backgroundColor: AppColors.canvas,
          // The keyboard of the words sheet covers the board and does not squeeze it.
          resizeToAvoidBottomInset: false,
          // The names on the buttons grow with the system text size only so far, so that the board keeps its room.
          body: SafeArea(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Stack(
                children: [
                  Column(
                    children: [
                      _top(),
                      Expanded(child: _boardArea()),
                      SizedBox(height: 80, child: _tools()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AddMenu.inset,
                          0,
                          AddMenu.inset + AddMenu.size + AppSpacing.sm,
                          AddMenu.inset,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: BackgroundPill(
                            current: _background,
                            onPick: (back) {
                              // A photo already chosen is shown again. A tap on it while it shows chooses another.
                              if (back == StickerBackground.photo &&
                                  (_photo == null || _background == StickerBackground.photo)) {
                                unawaited(_usePhoto());
                              } else {
                                _edit(() => _background = back);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  Positioned.fill(
                    child: AddMenu(
                      open: _adding,
                      onToggle: _toggle,
                      choices: [
                        for (final (icon, label, add) in <(IconData, String, Future<void> Function())>[
                          (Icons.add_photo_alternate_outlined, 'From a photo', _addObject),
                          (Icons.title_rounded, 'Words', () => _editWords(null)),
                          (Icons.emoji_emotions_outlined, 'Emoji', _addEmoji),
                        ])
                          (
                            icon,
                            label,
                            () {
                              _toggle();
                              unawaited(add());
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _top() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xs, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      child: Row(
        children: [
          IconButton(
            onPressed: () => unawaited(Navigator.of(context).maybePop()),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.ink, size: 20),
          ),
          const Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('Sticker maker', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          IconButton(
            onPressed: () => _send(save: false),
            tooltip: 'Share',
            style: IconButton.styleFrom(backgroundColor: AppColors.parchment),
            icon: _sending == false
                ? _spinner(AppColors.primary)
                : const Icon(Icons.ios_share_rounded, color: AppColors.ink, size: 20),
          ),
          const SizedBox(width: AppSpacing.sm),
          FilledButton(
            onPressed: () => _send(save: true),
            style: FilledButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size(68, 44)),
            child: _sending == true ? _spinner(AppColors.onPrimary) : const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _spinner(Color colour) => SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2, color: colour, semanticsLabel: 'Working'),
  );

  Widget _boardArea() {
    final dark = _background == StickerBackground.teal || _background == StickerBackground.photo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.canvas,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(color: AppColors.shadow.withValues(alpha: 0.1), blurRadius: 24, offset: const Offset(0, 8)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _board = constraints.biggest;
              if (!_placed && !_board.isEmpty) {
                _placed = true;
                _items.first.fit(_board, across: 0.72, down: 0.75);
              }
              return Stack(
                children: [
                  Positioned.fill(
                    child: Semantics(
                      image: true,
                      label: 'Sticker, ${_items.length} ${_items.length == 1 ? 'thing' : 'things'} on it',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: _tap,
                        onScaleStart: _start,
                        onScaleUpdate: _update,
                        onScaleEnd: (_) => _held = null,
                        child: CustomPaint(
                          size: constraints.biggest,
                          painter: StickerPainter(
                            items: _items,
                            background: () => _background,
                            photo: () => _photo,
                            picked: () => _picked,
                            changed: _changed,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_items.isEmpty) Positioned.fill(child: IgnorePointer(child: _empty(dark))),
                  Positioned(left: 0, right: 0, bottom: AppSpacing.md, child: Center(child: _undoButton())),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _empty(bool dark) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Nothing here yet',
              textAlign: TextAlign.center,
              style: TextStyle(color: dark ? AppColors.onMedia : AppColors.ink, fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Tap + to add from a photo, words or an emoji.',
              textAlign: TextAlign.center,
              style: TextStyle(color: dark ? AppColors.onMedia70 : AppColors.ink80, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  /// What can be done with the picked thing.
  Widget _tools() {
    final item = _picked;
    if (item == null) {
      if (_items.isEmpty) return const SizedBox.shrink();
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.base),
          child: Text(
            'Tap a thing to change it. Drag to move, pinch to resize.',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors.ink48, fontSize: 13),
          ),
        ),
      );
    }
    return StickerToolBar(
      tools: [
        // First, so that it is in sight however narrow the screen is.
        if (item.source != null) StickerTool(Icons.auto_fix_high_rounded, 'Refine', () => _refine(item)),
        if (item.isWords) StickerTool(Icons.edit_rounded, 'Edit words', () => _editWords(item)),
        StickerTool(Icons.remove_circle_outline_rounded, 'Smaller', () => _edit(() => item.resize(item.width * 0.87))),
        StickerTool(Icons.add_circle_outline_rounded, 'Bigger', () => _edit(() => item.resize(item.width * 1.15))),
        StickerTool(Icons.rotate_left_rounded, 'Turn left', () => _edit(() => item.angle -= pi / 12)),
        StickerTool(Icons.rotate_right_rounded, 'Turn right', () => _edit(() => item.angle += pi / 12)),
        StickerTool(
          Icons.flip_to_front_rounded,
          'To front',
          () => _edit(() {
            _items.remove(item);
            _items.add(item);
          }),
        ),
        if (item.isPicture || item.isWords)
          StickerTool(
            Icons.circle_outlined,
            'Border',
            () => _edit(() => item.outline = !item.outline),
            on: item.outline,
          ),
      ],
      delete: () => _delete(item),
    );
  }

  Widget _undoButton() {
    return AnimatedSwitcher(
      duration: calm(context) ? Duration.zero : const Duration(milliseconds: 200),
      child: _deleted.isEmpty
          ? const SizedBox.shrink()
          : Material(
              color: AppColors.mediaSurface,
              shape: const StadiumBorder(),
              child: InkWell(
                onTap: _undo,
                customBorder: const StadiumBorder(),
                child: Semantics(
                  button: true,
                  liveRegion: true,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpacing.base, vertical: AppSpacing.md),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.undo_rounded, color: AppColors.mediaAccent, size: 20),
                        SizedBox(width: AppSpacing.sm),
                        Text(
                          'Undo delete',
                          style: TextStyle(color: AppColors.onMedia, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
