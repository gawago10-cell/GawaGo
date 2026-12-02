import 'package:flutter/material.dart';

import '../../core/api/gawago_api.dart';
import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';

/// Change the signed-in account's password. There was no way to do this
/// except Forgot password, though a new admin is told to change the
/// temporary one (third scan, 2026-11-01).
Future<void> showChangePasswordDialog(BuildContext context) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => const ChangePasswordDialog(),
  );
  if (changed == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Your password was updated.')));
  }
}

class ChangePasswordDialog extends StatelessWidget {
  const ChangePasswordDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change Password'),
      content: SingleChildScrollView(
        child: ChangePasswordForm(
          onCancel: () => Navigator.pop(context),
          onChanged: () => Navigator.pop(context, true),
        ),
      ),
    );
  }
}

/// The password fields and buttons, used in the dialog and in the Password
/// tab of My Profile. With no [onChanged], it confirms with a snackbar and
/// clears itself.
class ChangePasswordForm extends StatefulWidget {
  const ChangePasswordForm({super.key, this.onChanged, this.onCancel});

  final VoidCallback? onChanged;
  final VoidCallback? onCancel;

  @override
  State<ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<ChangePasswordForm> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_current.text.isEmpty) {
      setState(() => _error = 'Enter your current password.');
      return;
    }
    if (_next.text.length < 8) {
      setState(
        () => _error = 'Use at least 8 characters for the new password.',
      );
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() => _error = "The new passwords don't match.");
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await GawaGoApi.changePassword(
        currentPassword: _current.text,
        newPassword: _next.text,
      );
      if (!mounted) return;
      if (widget.onChanged != null) {
        widget.onChanged!();
      } else {
        // The web clears the form and says so in a green line.
        setState(() {
          _current.clear();
          _next.clear();
          _confirm.clear();
          _notice = 'Your password was updated.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Labels, 38 px boxes, alerts and button as on the web's
  /// ChangePasswordCard.
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PasswordLabel('Current password'),
        const SizedBox(height: 8),
        _PasswordBox(controller: _current, autofill: AutofillHints.password),
        const SizedBox(height: 8),
        const _PasswordLabel('New password'),
        const SizedBox(height: 8),
        _PasswordBox(
          controller: _next,
          hint: 'At least 8 characters',
          autofill: AutofillHints.newPassword,
        ),
        const SizedBox(height: 8),
        const _PasswordLabel('Confirm new password'),
        const SizedBox(height: 8),
        _PasswordBox(controller: _confirm, autofill: AutofillHints.newPassword),
        if (_error != null) ...[
          const SizedBox(height: 8),
          _PasswordAlert(message: _error!, success: false),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 8),
          _PasswordAlert(message: _notice!, success: true),
        ],
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: widget.onCancel != null
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (widget.onCancel != null) ...[
              TextButton(
                onPressed: _saving ? null : widget.onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton(
              onPressed: _saving ? null : _submit,
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? GawaGoColors.primary.withValues(alpha: 0.65)
                      : GawaGoColors.primary,
                ),
                foregroundColor: const WidgetStatePropertyAll(
                  GawaGoColors.onPrimary,
                ),
                minimumSize: const WidgetStatePropertyAll(Size(0, 38)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12),
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                elevation: const WidgetStatePropertyAll(0),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                textStyle: const WidgetStatePropertyAll(
                  TextStyle(
                    fontFamily: GawaGoColors.fontBody,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              child: Text(_saving ? 'Updating...' : 'Update Password'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PasswordLabel extends StatelessWidget {
  const _PasswordLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: GawaGoColors.fontHeading,
          fontSize: 13,
          height: 1.5,
          fontWeight: FontWeight.w700,
          color: GawaGoColors.ink,
        ),
      ),
    );
  }
}

class _PasswordBox extends StatelessWidget {
  const _PasswordBox({required this.controller, this.hint, this.autofill});

  final TextEditingController controller;
  final String? hint;
  final String? autofill;

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      fontSize: 16,
      height: 1.5,
      leadingDistribution: TextLeadingDistribution.even,
      color: GawaGoColors.ink,
    );
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GawaGoColors.inputBorder),
      ),
      child: TextField(
        controller: controller,
        obscureText: true,
        autofillHints: autofill == null ? null : [autofill!],
        style: text,
        // Every border, fill and padding off, or the app theme's input style
        // draws a second box inside this one.
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          hintText: hint,
          hintStyle: text.copyWith(color: GawaGoColors.textFaint),
        ),
      ),
    );
  }
}

/// Bootstrap's small alert, red for a problem and green once updated.
class _PasswordAlert extends StatelessWidget {
  const _PasswordAlert({required this.message, required this.success});

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: success ? const Color(0xFFD1E7DD) : const Color(0xFFF8D7DA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: success ? const Color(0xFFBADBCC) : const Color(0xFFF5C2C7),
          ),
        ),
        child: Text(
          message,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: success ? const Color(0xFF0F5132) : const Color(0xFF842029),
          ),
        ),
      ),
    );
  }
}
