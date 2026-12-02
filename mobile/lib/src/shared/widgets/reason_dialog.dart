import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';
import 'app_dialog.dart';

/// Asks for a reason the other person will read (a certificate rejection,
/// a cancelled job, backing out of a hire), in the web's askReason dialog.
/// Sending it empty says what is missing ([requiredMessage]), as on the web.
/// The reason comes back with its spaces tidied; null means it was
/// dismissed.
Future<String?> showReasonDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String actionLabel,
  String message = '',
  String cancelLabel = 'Back',
  String hintText = '',
  String requiredMessage = 'Give a reason first.',
}) {
  return showAppDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: title,
      label: label,
      actionLabel: actionLabel,
      message: message,
      cancelLabel: cancelLabel,
      hintText: hintText,
      requiredMessage: requiredMessage,
    ),
  );
}

// Its own widget so the text controller lives exactly as long as the
// dialog, including its closing animation.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.label,
    required this.actionLabel,
    required this.message,
    required this.cancelLabel,
    required this.hintText,
    required this.requiredMessage,
  });

  final String title;
  final String label;
  final String actionLabel;
  final String message;
  final String cancelLabel;
  final String hintText;
  final String requiredMessage;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _send() {
    // The web's value.replace(/\s+/g, " ").trim().
    final reason = _reason.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (reason.isEmpty) {
      setState(() => _error = widget.requiredMessage);
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogPanel(
      title: widget.title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.message.isNotEmpty) ...[
            Text(
              widget.message,
              style: appDialogText(14, color: GawaGoColors.inkMuted),
            ),
            const SizedBox(height: 32),
          ],
          Text(widget.label, style: appDialogText(16, weight: FontWeight.w600)),
          const SizedBox(height: 24),
          AppDialogTextArea(
            controller: _reason,
            hintText: widget.hintText,
            autofocus: true,
            invalid: _error != null,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 20),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: appDialogText(14, color: appDialogErrorInk),
              ),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogCancelButton(
          label: widget.cancelLabel,
          onPressed: () => Navigator.pop(context),
        ),
        AppDialogActionButton(
          label: widget.actionLabel,
          danger: true,
          onPressed: _send,
        ),
      ],
    );
  }
}
