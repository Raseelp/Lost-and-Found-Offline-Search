import 'package:flutter/material.dart';
import 'package:lost_and_found/core/theme/app_colors.dart';
import 'package:lost_and_found/core/theme/app_radius.dart';
import 'package:lost_and_found/core/theme/app_spacing.dart';
import 'package:lost_and_found/features/cutout/models/sticker_item.dart';

/// The words to put on a sticker and their colour. Null when the sheet is closed without them.
Future<({String text, int colour})?> showWordsSheet(BuildContext context, {String text = '', int colour = 0}) {
  return _sheet(context, _WordsSheet(text: text, colour: colour));
}

/// The emoji picked, or null.
Future<String?> showEmojiSheet(BuildContext context) => _sheet(context, const _EmojiSheet());

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: AppColors.canvas,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
  builder: (context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      AppSpacing.base,
      AppSpacing.md,
      AppSpacing.base,
      AppSpacing.base + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(color: AppColors.hairline, borderRadius: BorderRadius.circular(AppRadius.sm)),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        child,
      ],
    ),
  ),
);

class _WordsSheet extends StatefulWidget {
  const _WordsSheet({required this.text, required this.colour});

  final String text;
  final int colour;

  @override
  State<_WordsSheet> createState() => _WordsSheetState();
}

class _WordsSheetState extends State<_WordsSheet> {
  static const _names = ['Teal', 'Black', 'White', 'Honey', 'Red', 'Violet'];

  late final TextEditingController _text = TextEditingController(text: widget.text);
  late int _colour = widget.colour;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop((text: _text.text, colour: _colour));

  @override
  Widget build(BuildContext context) {
    final colour = StickerItem.colours[_colour];
    final white = colour == AppColors.onMedia;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.text.isEmpty ? 'Add words' : 'Edit words',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            FilledButton(
              onPressed: _done,
              style: FilledButton.styleFrom(shape: const StadiumBorder(), minimumSize: const Size(72, 44)),
              child: Text(widget.text.isEmpty ? 'Add' : 'Done'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _text,
          autofocus: true,
          maxLength: 40,
          textAlign: TextAlign.center,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _done(),
          style: TextStyle(color: colour, fontSize: 32, fontWeight: FontWeight.w700),
          cursorColor: white ? AppColors.onMedia : AppColors.primary,
          decoration: InputDecoration(
            hintText: 'Your words',
            hintStyle: TextStyle(color: white ? AppColors.onMedia70 : AppColors.ink48),
            counterText: '',
            filled: true,
            // White words are typed on a dark field, where they can be seen.
            fillColor: white ? AppColors.ink80 : AppColors.parchment,
            contentPadding: const EdgeInsets.all(AppSpacing.lg),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (i, swatch) in StickerItem.colours.indexed)
              Semantics(
                button: true,
                selected: i == _colour,
                label: '${_names[i]} words',
                child: InkResponse(
                  onTap: () => setState(() => _colour = i),
                  radius: 24,
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Container(
                        width: 30,
                        height: 30,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: i == _colour ? AppColors.primary : AppColors.transparent,
                            width: 2,
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: swatch,
                            border: swatch == AppColors.onMedia ? Border.all(color: AppColors.hairline) : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _EmojiSheet extends StatelessWidget {
  const _EmojiSheet();

  static const _emoji = ['❤️', '😂', '🎉', '✨', '🔥', '👑', '😍', '😎', '🥳', '👍', '⭐', '🌸'];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Emoji', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: AppSpacing.sm),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final emoji in _emoji)
              Semantics(
                button: true,
                label: 'Add $emoji',
                excludeSemantics: true,
                onTap: () => Navigator.of(context).pop(emoji),
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(emoji),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(emoji, style: const TextStyle(fontSize: 28)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
