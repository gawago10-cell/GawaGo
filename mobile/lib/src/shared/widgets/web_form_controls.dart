import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

// The website's form controls at phone width (Bootstrap's form-control,
// form-select and btn in the workspace theme), shared by the household's
// Post a Job and both roles' Get Verified.

/// The theme's red border on a field that failed its check.
const webFormRed = Color(0xFFC44747);

/// Body text with the web's 1.5 line height, the leading split evenly above
/// and below the way CSS does it.
TextStyle webFormText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  String family = GawaGoColors.fontBody,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.5,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: 0,
);

/// The browser's file input in a form-control: "Choose File | No file
/// chosen" in a 38 px beige box, the button part on the card colour.
/// [multiple] reads "Choose Files"; [names] are the files picked, shown the
/// way a browser shows them (the name, or "3 files").
class WebFileBox extends StatelessWidget {
  const WebFileBox({
    super.key,
    required this.label,
    required this.names,
    required this.onPick,
    this.multiple = false,
  });

  /// The field's label, read out with the box.
  final String label;
  final List<String> names;

  /// Null while the form is busy.
  final VoidCallback? onPick;
  final bool multiple;

  @override
  Widget build(BuildContext context) {
    final button = multiple ? 'Choose Files' : 'Choose File';
    final chosen = names.isEmpty
        ? 'No file chosen'
        : names.length == 1
        ? names.first
        : '${names.length} files';
    return Semantics(
      // Its own node, or the label merges into the panel around it.
      container: true,
      button: true,
      enabled: onPick != null,
      label: '$label, $button, $chosen',
      // excludeSemantics drops the InkWell's action too, so it is given here.
      onTap: onPick,
      excludeSemantics: true,
      child: Material(
        color: GawaGoColors.input,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: GawaGoColors.inputBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: SizedBox(
            height: 38,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: GawaGoColors.surface,
                    border: Border(
                      right: BorderSide(color: GawaGoColors.inputBorder),
                    ),
                  ),
                  child: Text(button, style: webFormText(16)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      chosen,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: webFormText(16),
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

/// The web's input box: 38 px, beige fill, 10 px corners; red with a soft
/// ring when invalid.
class WebTextBox extends StatelessWidget {
  const WebTextBox({
    super.key,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.lines = 1,
    this.maxLength,
    this.invalid = false,
    this.minHeight,
  });

  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final int lines;
  final int? maxLength;
  final bool invalid;

  /// A textarea's CSS min-height. Post a Job's are 76 px, so its two-line
  /// box is taller than two lines and shows a third line of a long hint,
  /// cut off at the edge, as the website does.
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    // The box draws the fill, border and ring; the field inside is bare, so
    // its lines are the web's 24 px (16 px text at 1.5) and one line makes
    // the box 38 px, three make it 86 px.
    final natural = lines * 24.0 + 12 + 2;
    final fixedHeight = minHeight != null && minHeight! > natural
        ? minHeight
        : null;
    return Container(
      height: fixedHeight,
      clipBehavior: fixedHeight == null ? Clip.none : Clip.antiAlias,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid ? webFormRed : GawaGoColors.inputBorder,
        ),
        boxShadow: invalid
            ? const [BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88)]
            : null,
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        // A box taller than its lines fills its height and scrolls, like a
        // textarea.
        minLines: fixedHeight == null ? lines : null,
        maxLines: fixedHeight == null ? lines : null,
        expands: fixedHeight != null,
        textAlignVertical: fixedHeight == null ? null : TextAlignVertical.top,
        maxLength: maxLength,
        style: webFormText(16),
        strutStyle: const StrutStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 16,
          height: 1.5,
          leadingDistribution: TextLeadingDistribution.even,
          forceStrutHeight: true,
        ),
        // Every border, fill and padding off, or the app theme's input
        // style draws a second box inside this one.
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          counterText: '',
          hintText: hint,
          hintMaxLines: fixedHeight == null ? null : lines + 1,
          hintStyle: webFormText(16, color: GawaGoColors.textFaint),
        ),
      ),
    );
  }
}

/// The web's select box. It keeps a small arrow, which the website's
/// theme dropped, so it still reads as a list on a phone.
class WebSelectBox extends StatelessWidget {
  const WebSelectBox({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.invalid = false,
  });

  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;
  final String? hint;
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.only(left: 13, right: 6),
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid ? webFormRed : GawaGoColors.inputBorder,
        ),
        boxShadow: invalid
            ? const [BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88)]
            : null,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          isDense: true,
          menuMaxHeight: 360,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: GawaGoColors.surface,
          icon: const Icon(Icons.arrow_drop_down, color: GawaGoColors.inkMuted),
          style: webFormText(16),
          hint: hint == null ? null : Text(hint!, style: webFormText(16)),
          items: items
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// A web Bootstrap button: leaf green when [filled], otherwise outlined in
/// the theme's line colour; faded to 65% when disabled, as Bootstrap does.
ButtonStyle webButtonStyle({
  required bool filled,
  required EdgeInsets padding,
  required Size minimumSize,
  required double fontSize,
}) {
  final foreground = filled ? GawaGoColors.onPrimary : GawaGoColors.ink;
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => !filled
          ? Colors.transparent
          : states.contains(WidgetState.disabled)
          ? GawaGoColors.primary.withValues(alpha: 0.65)
          : GawaGoColors.primary,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? foreground.withValues(alpha: 0.65)
          : foreground,
    ),
    overlayColor: WidgetStatePropertyAll(foreground.withValues(alpha: 0.08)),
    side: WidgetStatePropertyAll(
      BorderSide(
        color: filled ? GawaGoColors.primary : GawaGoColors.lineStrong,
      ),
    ),
    padding: WidgetStatePropertyAll(padding),
    minimumSize: WidgetStatePropertyAll(minimumSize),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    elevation: const WidgetStatePropertyAll(0),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    textStyle: WidgetStatePropertyAll(
      webFormText(fontSize, weight: FontWeight.w700),
    ),
  );
}
