import 'package:flutter/material.dart';

import '../../core/api/terms_models.dart';
import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import 'app_dialog.dart';

/// How the Terms & Agreements dialog ended.
enum TermsOutcome {
  /// Accepted: the account is confirmed.
  accepted,

  /// Cancelled or closed: nothing was accepted, the account keeps waiting.
  cancelled,

  /// The page timed out on the server: the code has to be entered again.
  expired,
}

/// Shows the Terms & Agreements after the sign-up code, matching the
/// website's dialog (TermsAgreementDialog.jsx): the text scrolls, the tick
/// box sits under it, and "Accept & Create Account" stays off until it is
/// ticked. [accept] runs when it is pressed; it throws [ApiException] when
/// the backend refuses. [reload] fetches the text again when it changed
/// while the dialog was open.
Future<TermsOutcome> showTermsAgreementDialog(
  BuildContext context, {
  required TermsDocument terms,
  required Future<void> Function(TermsDocument terms) accept,
  required Future<TermsDocument> Function() reload,
}) async {
  final outcome = await showAppDialog<TermsOutcome>(
    context: context,
    builder: (dialogContext) =>
        TermsAgreementDialog(terms: terms, accept: accept, reload: reload),
  );
  return outcome ?? TermsOutcome.cancelled;
}

class TermsAgreementDialog extends StatefulWidget {
  const TermsAgreementDialog({
    super.key,
    required this.terms,
    required this.accept,
    required this.reload,
  });

  final TermsDocument terms;
  final Future<void> Function(TermsDocument terms) accept;
  final Future<TermsDocument> Function() reload;

  @override
  State<TermsAgreementDialog> createState() => _TermsAgreementDialogState();
}

class _TermsAgreementDialogState extends State<TermsAgreementDialog> {
  late TermsDocument _terms = widget.terms;
  bool _agreed = false;
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.accept(_terms);
      if (mounted) Navigator.pop(context, TermsOutcome.accepted);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'terms_expired') {
        Navigator.pop(context, TermsOutcome.expired);
        return;
      }
      if (error.code == 'terms_changed') {
        // The text was updated while this was open: show the new one.
        try {
          final fresh = await widget.reload();
          if (!mounted) return;
          setState(() {
            _terms = fresh;
            _agreed = false;
            _error =
                'The Terms & Agreements were updated. Please read them again.';
          });
        } catch (reloadError) {
          if (mounted) setState(() => _error = friendlyApiError(reloadError));
        }
        return;
      }
      setState(() => _error = friendlyApiError(error));
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cancel() {
    if (!_busy) Navigator.pop(context, TermsOutcome.cancelled);
  }

  // Sizes are the website's at phone width (main.css, .terms-dialog-*): a
  // cream panel, a white footer with the two buttons stacked full width,
  // "Accept & Create Account" on top.
  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final canAccept = _agreed && !_busy;
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        backgroundColor: GawaGoColors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 760, maxHeight: height * 0.9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The web's head is 17.6px by 16px around a 32px "×"; the
              // button here is 48px tall and 47.4px wide with the same "×"
              // centred, so the padding gives back what the button adds.
              Container(
                padding: const EdgeInsets.fromLTRB(16, 9.6, 6, 9.6),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _rule)),
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          _terms.title,
                          style: const TextStyle(
                            fontFamily: GawaGoColors.fontHeading,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            letterSpacing: -0.2,
                            leadingDistribution: TextLeadingDistribution.even,
                            color: GawaGoColors.ink,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy ? null : _cancel,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 47.4,
                        height: 48,
                      ),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Text(
                        '×',
                        style: TextStyle(
                          fontFamily: GawaGoColors.fontBody,
                          fontSize: 32,
                          height: 1,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Scrollbar(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 17.6, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (
                          var index = 0;
                          index < _terms.sections.length;
                          index++
                        )
                          _SectionView(
                            section: _terms.sections[index],
                            first: index == 0,
                          ),
                        const SizedBox(height: 17.6),
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFC9C9C9),
                        ),
                        const SizedBox(height: 14.4),
                        MergeSemantics(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _busy
                                ? null
                                : () => setState(() => _agreed = !_agreed),
                            child: Row(
                              spacing: 9.6,
                              children: [
                                _AgreeBox(
                                  value: _agreed,
                                  onChanged: _busy
                                      ? null
                                      : (value) => setState(
                                          () => _agreed = value ?? false,
                                        ),
                                ),
                                Expanded(
                                  child: Text(
                                    _terms.agreementLabel,
                                    style: appDialogText(
                                      16.8,
                                      weight: FontWeight.w700,
                                      height: 1.55,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: appDialogText(
                              14,
                              weight: FontWeight.w600,
                              color: appDialogErrorInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14.4,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: _rule)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 9.6,
                  children: [
                    _FootButton(
                      label: _busy ? 'Creating...' : 'Accept & Create Account',
                      color: GawaGoColors.primaryStrong,
                      onPressed: canAccept ? _accept : null,
                    ),
                    _FootButton(
                      label: 'Cancel',
                      color: const Color(0xFF6B7280),
                      onPressed: _busy ? null : _cancel,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The web's head and footer rules, #e3e3e3.
const _rule = Color(0xFFE3E3E3);

/// The web's 16px bold white-on-colour button, 43.2px tall; a button that
/// can't be pressed fades to 55% like `.terms-btn:disabled`.
class _FootButton extends StatelessWidget {
  const _FootButton({
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color,
          disabledForegroundColor: Colors.white,
          minimumSize: const Size.fromHeight(43.2),
          padding: const EdgeInsets.symmetric(horizontal: 17.6, vertical: 9.6),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontFamily: GawaGoColors.fontBody,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            height: 1.5,
            letterSpacing: 0,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

/// The browser's tick box the web shows: 19.2px, white with a 1px grey
/// edge, filled with the web's accent blue once ticked.
class _AgreeBox extends StatelessWidget {
  const _AgreeBox({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool?>? onChanged;

  static const _accent = Color(0xFF2563EB);

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 19.2,
      child: OverflowBox(
        maxWidth: 24,
        maxHeight: 24,
        child: Transform.scale(
          scale: 19.2 / 18,
          child: Checkbox(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(2.5),
            ),
            side: WidgetStateBorderSide.resolveWith(
              (states) => BorderSide(
                color: states.contains(WidgetState.selected)
                    ? _accent
                    : const Color(0xFF767676),
                width: 1,
              ),
            ),
            fillColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? _accent
                  : Colors.white,
            ),
            checkColor: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section, required this.first});

  final TermsSection section;
  final bool first;

  // The web's .terms-section: 15.52px text on 1.55 lines; a heading has
  // 17.6px over it (CSS folds the paragraph's own margin into that) and
  // 7.2px under it; paragraphs and the list sit 11.2px apart, list items
  // 4.8px apart.
  static final _body = appDialogText(15.52, height: 1.55);

  @override
  Widget build(BuildContext context) {
    final paragraphs = section.paragraphs;
    final bullets = section.bullets;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: first ? 0 : 17.6, bottom: 7.2),
          child: Semantics(
            header: true,
            child: Text(
              section.heading,
              style: const TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                fontSize: 16.8,
                fontWeight: FontWeight.w800,
                height: 1.2,
                letterSpacing: -0.168,
                leadingDistribution: TextLeadingDistribution.even,
                color: GawaGoColors.ink,
              ),
            ),
          ),
        ),
        for (var index = 0; index < paragraphs.length; index++)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 11.2),
            child: Text(paragraphs[index], style: _body),
          ),
        for (var index = 0; index < bullets.length; index++)
          Padding(
            padding: EdgeInsets.only(
              top: index == 0 ? (paragraphs.isEmpty ? 0 : 11.2) : 4.8,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The list's 22.4px indent with the browser's disc, 4.8px
                // across, centred 7.5px in and just under the first line's
                // middle.
                const SizedBox(
                  width: 22.4,
                  height: 24,
                  child: Padding(
                    padding: EdgeInsets.only(left: 5.1, top: 11.3),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: GawaGoColors.ink,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox.square(dimension: 4.8),
                      ),
                    ),
                  ),
                ),
                Expanded(child: Text(bullets[index], style: _body)),
              ],
            ),
          ),
      ],
    );
  }
}
