import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import '../utils/display_formatters.dart';
import 'app_dialog.dart';

/// The worker proposes a different rate and/or start date on their
/// application or invitation, laid out as the web's CounterOfferDialog: each
/// label over its field, the start date in a date box. [onSend] throws to
/// keep the dialog open with the reason; true comes back once it was sent.
Future<bool> showCounterOfferDialog(
  BuildContext context, {
  required String jobTitle,
  required String rateTypeLabel,
  required double serviceRate,
  String jobStartDate = '',
  String jobEndDate = '',
  required Future<void> Function({
    String rate,
    String startDate,
    String message,
  })
  onSend,
}) async {
  final sent = await showAppDialog<bool>(
    context: context,
    builder: (_) => _CounterOfferDialog(
      jobTitle: jobTitle,
      rateTypeLabel: rateTypeLabel,
      serviceRate: serviceRate,
      jobStartDate: jobStartDate,
      jobEndDate: jobEndDate,
      onSend: onSend,
    ),
  );
  return sent == true;
}

class _CounterOfferDialog extends StatefulWidget {
  const _CounterOfferDialog({
    required this.jobTitle,
    required this.rateTypeLabel,
    required this.serviceRate,
    required this.jobStartDate,
    required this.jobEndDate,
    required this.onSend,
  });

  final String jobTitle;
  final String rateTypeLabel;
  final double serviceRate;
  final String jobStartDate;
  final String jobEndDate;
  final Future<void> Function({String rate, String startDate, String message})
  onSend;

  @override
  State<_CounterOfferDialog> createState() => _CounterOfferDialogState();
}

class _CounterOfferDialogState extends State<_CounterOfferDialog> {
  final _rate = TextEditingController();
  final _message = TextEditingController();
  DateTime? _start;
  String? _error;
  bool _sending = false;

  /// "per day", "per hour", "fixed rate": the web lower-cases the rate type.
  String get _unit {
    final label = widget.rateTypeLabel.trim();
    return (label.isEmpty ? 'Per Day' : label).toLowerCase();
  }

  @override
  void dispose() {
    _rate.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // No later than the job's last day, as the web's max= does; the server
    // refuses a start after it.
    final end = DateTime.tryParse(widget.jobEndDate);
    var last = end != null && !end.isBefore(today)
        ? end
        : today.add(const Duration(days: 365));
    if (last.isBefore(today)) last = today;
    var initial = _start ?? today;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: last,
    );
    if (picked != null && mounted) {
      setState(() {
        _start = picked;
        _error = null;
      });
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final rate = _rate.text.trim();
    if (rate.isEmpty && _start == null) {
      setState(() => _error = 'Propose a different rate or start date.');
      return;
    }
    if (rate.isNotEmpty && !((double.tryParse(rate) ?? 0) >= 1)) {
      setState(() => _error = 'Enter a rate of at least PHP 1.00.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final start = _start;
    try {
      await widget.onSend(
        rate: rate,
        startDate: start == null ? '' : _iso(start),
        message: _message.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = friendlyApiError(error);
      });
    }
  }

  static String _iso(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final offered = widget.serviceRate > 0
        ? 'PHP ${widget.serviceRate.toStringAsFixed(2)} $_unit'
        : 'its posted rate';
    final starting = widget.jobStartDate.isEmpty
        ? ''
        : ', starting ${formatJobDate(widget.jobStartDate)}';
    final start = _start;
    return AppDialogPanel(
      kicker: 'Propose different terms',
      title: widget.jobTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'The job offers $offered$starting. Fill in only what you want to '
            'change. The household accepts or declines; nothing changes for '
            'other workers.',
            style: appDialogText(14, color: GawaGoColors.inkMuted),
          ),
          const SizedBox(height: 32),
          Text('Your rate (PHP $_unit)', style: appDialogLabel),
          const SizedBox(height: 24),
          TextField(
            controller: _rate,
            enabled: !_sending,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: appDialogText(16),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: appDialogFieldDecoration(),
          ),
          const SizedBox(height: 32),
          Text('Your start date', style: appDialogLabel),
          const SizedBox(height: 24),
          Semantics(
            button: true,
            label: start == null
                ? 'Your start date, not chosen'
                : 'Your start date, ${formatJobDate(_iso(start))}',
            excludeSemantics: true,
            child: InkWell(
              onTap: _sending ? null : _pickStart,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: GawaGoColors.input,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: GawaGoColors.inputBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        // The web's date box: mm/dd/yyyy until one is chosen.
                        start == null
                            ? 'mm/dd/yyyy'
                            : '${start.month.toString().padLeft(2, '0')}/'
                                  '${start.day.toString().padLeft(2, '0')}/'
                                  '${start.year}',
                        style: appDialogText(16),
                      ),
                    ),
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                      color: GawaGoColors.ink,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text('Message (optional)', style: appDialogLabel),
          const SizedBox(height: 24),
          TextField(
            controller: _message,
            enabled: !_sending,
            minLines: 2,
            maxLines: 2,
            maxLength: 300,
            style: appDialogText(16),
            decoration: appDialogFieldDecoration(hintText: 'Why these terms'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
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
          label: 'Cancel',
          onPressed: _sending ? null : () => Navigator.pop(context, false),
        ),
        AppDialogActionButton(
          label: _sending ? 'Sending...' : 'Send offer',
          onPressed: _sending ? null : _send,
        ),
      ],
    );
  }
}
