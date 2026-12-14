import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import 'app_dialog.dart';

/// Posts a cancelled job again with its details; the household only picks
/// the new dates (panel feedback, 2026-12-07). Laid out as the website's
/// RepostJobDialog: a start date and an optional end date side by side, then
/// Cancel / Post job again. [onRepost] throws to keep the dialog open with
/// the reason; true comes back once the job was posted.
Future<bool> showRepostJobDialog(
  BuildContext context, {
  required String jobTitle,
  required Future<void> Function({
    required String startDate,
    required String endDate,
  })
  onRepost,
}) async {
  final posted = await showAppDialog<bool>(
    context: context,
    builder: (_) => _RepostJobDialog(jobTitle: jobTitle, onRepost: onRepost),
  );
  return posted == true;
}

class _RepostJobDialog extends StatefulWidget {
  const _RepostJobDialog({required this.jobTitle, required this.onRepost});

  final String jobTitle;
  final Future<void> Function({
    required String startDate,
    required String endDate,
  })
  onRepost;

  @override
  State<_RepostJobDialog> createState() => _RepostJobDialogState();
}

class _RepostJobDialogState extends State<_RepostJobDialog> {
  DateTime? _start;
  DateTime? _end;
  String? _error;
  bool _sending = false;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static String _iso(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _boxText(DateTime? date) => date == null
      ? 'mm/dd/yyyy'
      : '${date.month.toString().padLeft(2, '0')}/'
            '${date.day.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _pick({required bool end}) async {
    // The website's min=: today for the start, the start (or today) for the
    // end date.
    final first = end ? (_start ?? _today) : _today;
    final last = _today.add(const Duration(days: 730));
    var initial = (end ? _end : _start) ?? first;
    if (initial.isBefore(first)) initial = first;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (end) {
        _end = picked;
      } else {
        _start = picked;
      }
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_sending) return;
    final start = _start;
    final end = _end;
    // The website's checks, in its words.
    if (start == null) {
      setState(() => _error = 'Choose the day the job starts.');
      return;
    }
    if (start.isBefore(_today)) {
      setState(() => _error = 'Choose today or a later date.');
      return;
    }
    if (end != null && end.isBefore(start)) {
      setState(() => _error = "The end date can't be before the start date.");
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onRepost(
        startDate: _iso(start),
        endDate: end == null ? '' : _iso(end),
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

  Widget _dateField({
    required String label,
    required DateTime? value,
    required bool end,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: appDialogLabel),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          label: value == null
              ? '$label, not chosen'
              : '$label, ${_iso(value)}',
          excludeSemantics: true,
          child: InkWell(
            onTap: _sending ? null : () => _pick(end: end),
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
                      _boxText(value),
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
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
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogPanel(
      kicker: 'Post again',
      title: widget.jobTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'A new job is posted with the same details, rate and job site. '
            'Pick when it should start. Leave the end date empty to keep the '
            'job as long as it was.',
            style: appDialogText(14, color: GawaGoColors.inkMuted),
          ),
          const SizedBox(height: 32),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _dateField(
                  label: 'Start date',
                  value: _start,
                  end: false,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _dateField(
                  label: 'End date (optional)',
                  value: _end,
                  end: true,
                ),
              ),
            ],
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
          label: _sending ? 'Posting...' : 'Post job again',
          onPressed: _sending ? null : _submit,
        ),
      ],
    );
  }
}
