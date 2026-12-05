import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/otp_models.dart';
import '../../core/theme/gawago_colors.dart';

/// "Where should we send your code?": one radio card per way the backend says
/// the account can be reached, each with its masked address or number
/// ("Email  jo***@gmail.com", "Text message  0999****1"). Mirrors the web's
/// OtpChannelPicker. An account with no phone simply has no text card.
class OtpChannelPicker extends StatelessWidget {
  const OtpChannelPicker({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final List<OtpOption> options;
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final option in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ChoiceCard(
              key: ValueKey('otp-channel-${option.channel}'),
              title: option.label,
              subtitle: option.masked,
              selected: option.channel == value,
              radio: true,
              onTap: enabled ? () => onChanged(option.channel) : null,
            ),
          ),
      ],
    );
  }
}

/// "Which account?": the accounts a lookup found, each a radio card with its
/// display name, @username and a Worker / Household badge. Mirrors the web's
/// OtpAccountPicker. The masked email or number is in the heading the backend
/// sends, never a whole one.
class OtpAccountPicker extends StatelessWidget {
  const OtpAccountPicker({
    super.key,
    required this.accounts,
    required this.selectedRef,
    required this.onChanged,
    this.enabled = true,
  });

  final List<OtpAccount> accounts;
  final String selectedRef;
  final ValueChanged<OtpAccount> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final account in accounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ChoiceCard(
              key: ValueKey('otp-account-${account.accountRef}'),
              title: account.displayName,
              subtitle: '@${account.username}',
              badge: account.label,
              selected: account.accountRef == selectedRef,
              radio: true,
              onTap: enabled ? () => onChanged(account) : null,
            ),
          ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.radio,
    required this.onTap,
    this.badge = '',
  });

  final String title;
  final String subtitle;
  final String badge;
  final bool selected;
  final bool radio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: !radio,
      inMutuallyExclusiveGroup: radio,
      checked: radio ? selected : null,
      selected: radio ? selected : null,
      enabled: onTap != null,
      label: badge.isEmpty ? '$title, $subtitle' : '$title, $subtitle, $badge',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? GawaGoColors.primary.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? GawaGoColors.primary
                : GawaGoColors.borderGreen,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                if (radio) ...[
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected
                        ? GawaGoColors.primary
                        : GawaGoColors.mutedText,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: GawaGoColors.mutedText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (badge.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: GawaGoColors.primary.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                if (!radio)
                  const Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: GawaGoColors.mutedText,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 75 -> "1:15", 300 -> "5:00": the form the code timers use.
String formatClock(int totalSeconds) {
  final seconds = totalSeconds < 0 ? 0 : totalSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// Under the code boxes: "Didn't get a code? Resend in 0:30", which becomes a
/// "Resend code" button (same channel) when the wait is over, and, when the
/// account has another way to get a code, "Send to email instead" / "Send by
/// text message instead". Both wait out the backend's cooldown.
class OtpResendControls extends StatefulWidget {
  const OtpResendControls({
    super.key,
    required this.options,
    required this.channel,
    required this.resendAt,
    required this.busy,
    required this.onSend,
  });

  final List<OtpOption> options;
  final String channel;

  /// When another code may be asked for; null or past means now.
  final DateTime? resendAt;
  final bool busy;
  final ValueChanged<String> onSend;

  @override
  State<OtpResendControls> createState() => _OtpResendControlsState();
}

class _OtpResendControlsState extends State<OtpResendControls> {
  Timer? _timer;

  int get _secondsLeft {
    final at = widget.resendAt;
    if (at == null) return 0;
    final millis = at.difference(DateTime.now()).inMilliseconds;
    return millis <= 0 ? 0 : (millis / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant OtpResendControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    if (_secondsLeft > 0 && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (_secondsLeft == 0) {
          _timer?.cancel();
          _timer = null;
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secondsLeft = _secondsLeft;
    final blocked = widget.busy || secondsLeft > 0;
    OtpOption? other;
    for (final option in widget.options) {
      if (option.channel != widget.channel) {
        other = option;
        break;
      }
    }
    return Column(
      children: [
        if (secondsLeft > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              "Didn't get a code? Resend in ${formatClock(secondsLeft)}",
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: GawaGoColors.mutedText,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else
          TextButton(
            onPressed: blocked ? null : () => widget.onSend(widget.channel),
            child: const Text("Didn't get a code? Resend code"),
          ),
        if (other != null)
          TextButton(
            onPressed: blocked ? null : () => widget.onSend(other!.channel),
            child: Text(
              other.isEmail
                  ? 'Send to email instead'
                  : 'Send by text message instead',
            ),
          ),
      ],
    );
  }
}

/// "We emailed it to jo***@gmail.com. Expires in 5:00.", counting down once a
/// second; "This code has expired." after. The backend decides when the code
/// really dies.
class OtpExpiresLine extends StatefulWidget {
  const OtpExpiresLine({
    super.key,
    required this.sentLine,
    required this.expiresAt,
    this.style,
  });

  final String sentLine;
  final DateTime? expiresAt;
  final TextStyle? style;

  @override
  State<OtpExpiresLine> createState() => _OtpExpiresLineState();
}

class _OtpExpiresLineState extends State<OtpExpiresLine> {
  Timer? _timer;

  int get _secondsLeft {
    final at = widget.expiresAt;
    if (at == null) return 0;
    final millis = at.difference(DateTime.now()).inMilliseconds;
    return millis <= 0 ? 0 : (millis / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant OtpExpiresLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    if (_secondsLeft > 0 && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (_secondsLeft == 0) {
          _timer?.cancel();
          _timer = null;
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = _secondsLeft;
    final tail = left > 0
        ? 'Expires in ${formatClock(left)}.'
        : 'This code has expired. Ask for a new one below.';
    return Text('${widget.sentLine} $tail', style: widget.style);
  }
}
