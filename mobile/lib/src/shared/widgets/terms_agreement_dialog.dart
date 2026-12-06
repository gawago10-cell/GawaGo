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

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: height * 0.9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 6, 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFE3E3E3))),
                ),
                child: Row(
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
                            color: GawaGoColors.ink,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy ? null : _cancel,
                      icon: const Icon(Icons.close, color: Color(0xFF4B5563)),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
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
                        const SizedBox(height: 12),
                        const Divider(height: 1, color: Color(0xFFC9C9C9)),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: _busy
                              ? null
                              : () => setState(() => _agreed = !_agreed),
                          child: Row(
                            children: [
                              Checkbox(
                                value: _agreed,
                                onChanged: _busy
                                    ? null
                                    : (value) => setState(
                                        () => _agreed = value ?? false,
                                      ),
                                activeColor: const Color(0xFF2563EB),
                              ),
                              Expanded(
                                child: Text(
                                  _terms.agreementLabel,
                                  style: appDialogText(
                                    15,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: appDialogText(
                              13,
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
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFE3E3E3))),
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _cancel,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF6B7280),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xA66B7280),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: (_agreed && !_busy) ? _accept : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: GawaGoColors.leafDeep,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: GawaGoColors.leafDeep
                            .withValues(alpha: 0.5),
                        disabledForegroundColor: Colors.white70,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        _busy ? 'Creating...' : 'Accept & Create Account',
                      ),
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

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section, required this.first});

  final TermsSection section;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final body = appDialogText(14, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: first ? 0 : 14, bottom: 6),
          child: Text(
            section.heading,
            style: appDialogText(15.5, weight: FontWeight.w800),
          ),
        ),
        for (final paragraph in section.paragraphs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(paragraph, style: body),
          ),
        for (final bullet in section.bullets)
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•  ', style: body),
                Expanded(child: Text(bullet, style: body)),
              ],
            ),
          ),
      ],
    );
  }
}
