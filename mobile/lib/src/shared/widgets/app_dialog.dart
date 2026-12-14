import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

// The website's own dialogs (AppDialogs.jsx and the .gg-modal-panel forms):
// a dark green head with the question, a cream body, and the choices centred
// in a footer. Sizes are the web's at phone width (main.css, .gg-modal-*).

/// The web's backdrop, rgba(15, 45, 31, 0.55).
const _barrier = Color(0x8C0F2D1F);

/// Bootstrap's danger red, the web's btn-danger.
const _dangerRed = Color(0xFFDC3545);

/// Bootstrap's invalid-feedback red.
const appDialogErrorInk = Color(0xFFDC3545);

/// A form label in the web's dialogs: `.worker-dashboard .form-label` paints
/// it navy, 16px semibold.
TextStyle get appDialogLabel => appDialogText(
  16,
  weight: FontWeight.w600,
  color: const Color(0xFF10224D),
);

/// The web's form-control in a dialog: the cream fill, its 1px border, 10px
/// corners, 6px by 12px padding and 16px text (38px tall on one line).
InputDecoration appDialogFieldDecoration({String hintText = '', Widget? suffixIcon}) =>
    InputDecoration(
      isDense: true,
      filled: true,
      fillColor: GawaGoColors.input,
      hintText: hintText,
      hintStyle: appDialogText(16, color: GawaGoColors.textFaint),
      counterText: '',
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GawaGoColors.inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GawaGoColors.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GawaGoColors.primary),
      ),
    );

/// Shows [builder]'s dialog over the web's green-tinted backdrop.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(context: context, barrierColor: _barrier, builder: builder);

/// Asks a yes-or-no question the web asks with confirmDialog. True only when
/// [confirmLabel] was pressed.
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  String message = '',
  required String confirmLabel,
  String cancelLabel = 'Go back',
  bool danger = false,
}) async {
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialogPanel(
      title: title,
      body: message.isEmpty
          ? null
          : Text(message, style: appDialogText(16, color: GawaGoColors.ink)),
      actions: [
        AppDialogCancelButton(
          label: cancelLabel,
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
        AppDialogActionButton(
          label: confirmLabel,
          danger: danger,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Body text with CSS's line box: the leading split evenly above and below.
TextStyle appDialogText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  double height = 1.5,
}) => TextStyle(
  fontFamily: GawaGoColors.fontBody,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  leadingDistribution: TextLeadingDistribution.even,
);

/// The dialog itself: the head, an optional [body], and the [actions] in
/// the footer. [kicker] is the small line over a larger title ("RATE
/// HOUSEHOLD" over the household's name).
class AppDialogPanel extends StatelessWidget {
  const AppDialogPanel({
    super.key,
    required this.title,
    this.kicker,
    this.body,
    required this.actions,
  });

  final String title;
  final String? kicker;
  final Widget? body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: GawaGoColors.surface,
            borderRadius: BorderRadius.circular(18),
            // 0 30px 70px rgba(0, 0, 0, 0.32).
            boxShadow: const [
              BoxShadow(
                color: Color(0x52000000),
                blurRadius: 59.8,
                offset: Offset(0, 30),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AppDialogHead(title: title, kicker: kicker),
                  if (body != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 17.6,
                      ),
                      child: body,
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28.8,
                      vertical: 16,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: GawaGoColors.line)),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 8,
                      children: actions,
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
}

class _AppDialogHead extends StatelessWidget {
  const _AppDialogHead({required this.title, this.kicker});

  final String title;
  final String? kicker;

  @override
  Widget build(BuildContext context) {
    final large = kicker != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 17.6, vertical: 19.2),
      decoration: const BoxDecoration(
        // linear-gradient(180deg, --gg-brand-end, --gg-brand-start).
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [GawaGoColors.cardGreen, GawaGoColors.deepGreen],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (kicker != null) ...[
            Text(
              kicker!.toUpperCase(),
              style: appDialogText(
                11.52,
                weight: FontWeight.w800,
                color: GawaGoColors.mutedText,
              ).copyWith(letterSpacing: 0.92),
            ),
            const SizedBox(height: 4.8),
          ],
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                // A question reads at 1.15rem; a name under a kicker at the
                // modal's 1.45rem.
                fontSize: large ? 23.2 : 18.4,
                fontWeight: FontWeight.w800,
                height: 1.2,
                letterSpacing: large ? -0.232 : -0.184,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The footer's plain text button (the web's .gg-modal-foot-btn).
class AppDialogCancelButton extends StatelessWidget {
  const AppDialogCancelButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: GawaGoColors.inkMuted,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(0, 38),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: appDialogText(14.4, weight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}

/// The footer's main button: red for something that can't be taken back
/// (btn-danger), leaf green otherwise (the theme's btn-success).
class AppDialogActionButton extends StatelessWidget {
  const AppDialogActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: danger ? _dangerRed : GawaGoColors.primary,
        foregroundColor: danger ? Colors.white : GawaGoColors.onPrimary,
        // Bootstrap's disabled button: the same colours at 65%.
        disabledBackgroundColor: (danger ? _dangerRed : GawaGoColors.primary)
            .withValues(alpha: 0.65),
        disabledForegroundColor:
            (danger ? Colors.white : GawaGoColors.onPrimary).withValues(
              alpha: 0.65,
            ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(0, 38),
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(danger ? 6 : 10),
        ),
        textStyle: appDialogText(
          16,
          weight: danger ? FontWeight.w400 : FontWeight.w700,
        ),
      ),
      child: Text(label),
    );
  }
}

/// A web form-control box for a dialog: the input cream with a hairline
/// border, leaf green with its soft ring while focused, red after a failed
/// send.
class AppDialogTextArea extends StatefulWidget {
  const AppDialogTextArea({
    super.key,
    required this.controller,
    this.hintText = '',
    this.maxLength = 300,
    this.autofocus = false,
    this.invalid = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final int maxLength;
  final bool autofocus;
  final bool invalid;
  final ValueChanged<String>? onChanged;

  @override
  State<AppDialogTextArea> createState() => _AppDialogTextAreaState();
}

class _AppDialogTextAreaState extends State<AppDialogTextArea> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    final borderColor = widget.invalid
        ? appDialogErrorInk
        : focused
        ? GawaGoColors.primary
        : GawaGoColors.inputBorder;
    final ring = widget.invalid
        ? const Color(0x40DC3545)
        : const Color(0x409EBF5E);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
        boxShadow: focused
            ? [BoxShadow(color: ring, spreadRadius: 3.2)]
            : const [],
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focus,
        autofocus: widget.autofocus,
        minLines: 3,
        maxLines: 3,
        maxLength: widget.maxLength,
        onChanged: widget.onChanged,
        style: appDialogText(16),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          // The web shows no counter; the limit still holds.
          counterText: '',
          hintText: widget.hintText,
          hintStyle: appDialogText(16, color: GawaGoColors.textFaint),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          hintMaxLines: 3,
        ),
      ),
    );
  }
}
