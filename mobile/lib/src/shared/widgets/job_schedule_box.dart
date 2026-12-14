import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';
import '../utils/display_formatters.dart';

/// "3 working days", or "1 working day out of 2" when the household set
/// fewer working days than the dates span (the old Post a Job form allowed
/// that, and reports pay by the count), so "Dec 8 to Dec 9 (1 working day)"
/// no longer reads as a mistake -- the web's workingDaysText. "" without a
/// count.
String workingDaysText(String? startDate, String? endDate, int? workingDays) {
  final days = workingDays ?? 0;
  if (days < 1) return '';
  final text = '$days working day${days == 1 ? '' : 's'}';
  final span = _calendarSpan(startDate, endDate);
  return span != null && days < span ? '$text out of $span' : text;
}

/// "08:30" -> "8:30 AM"; '' for anything that isn't a time.
String formatClock(String? value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch((value ?? '').trim());
  if (match == null) return '';
  final hour = int.parse(match.group(1)!);
  final twelve = hour % 12 == 0 ? 12 : hour % 12;
  return '$twelve:${match.group(2)} ${hour < 12 ? 'AM' : 'PM'}';
}

/// "8:00 AM to 5:00 PM", or '' unless the job has both times -- the web's
/// describeJobHours.
String jobHoursText(String? startTime, String? endTime) {
  final start = formatClock(startTime);
  final end = formatClock(endTime);
  return start.isNotEmpty && end.isNotEmpty ? '$start to $end' : '';
}

/// Calendar days from start to end, both counted; null without both dates.
int? _calendarSpan(String? startDate, String? endDate) {
  final start = (startDate ?? '').trim();
  final end = (endDate ?? '').trim();
  if (start.isEmpty || end.isEmpty) return null;
  final from = DateTime.tryParse('${start}T00:00:00Z');
  final to = DateTime.tryParse('${end}T00:00:00Z');
  if (from == null || to == null || to.isBefore(from)) return null;
  return to.difference(from).inDays + 1;
}

/// A job's schedule in words, shared by the box (My Jobs, dashboard) and the
/// compact lines (My Applications), like the web's describeJobSchedule.
class JobScheduleWords {
  const JobScheduleWords._({
    required this.start,
    required this.end,
    required this.startWord,
    required this.endWord,
    required this.workingDays,
    required this.dayWord,
  });

  final String start;
  final String end;
  final String startWord;
  final String endWord;
  final int? workingDays;

  /// The word for a one-day job's single date ("Date", or "Planned date"
  /// once cancelled).
  final String dayWord;

  /// Starts and ends on the same day: one date, not "Starts Wed, Dec 2 /
  /// Ends Wed, Dec 2" (mobile worker audit, 2026-11-23).
  bool get oneDay => start.isNotEmpty && start == end;

  String get daysText => workingDaysText(start, end, workingDays);

  static String _iso(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Null when the job has no dates.
  static JobScheduleWords? of({
    required String? startDate,
    required String? endDate,
    int? workingDays,
    bool finished = false,
    bool cancelled = false,
    DateTime? today,
  }) {
    final start = (startDate ?? '').trim();
    final given = (endDate ?? '').trim();
    if (start.isEmpty && given.isEmpty) return null;
    final days = (workingDays ?? 0) > 0 ? workingDays : null;
    final end = given.isNotEmpty ? given : (days == 1 ? start : '');
    final now = _iso(today ?? DateTime.now());
    return JobScheduleWords._(
      start: start,
      end: end,
      // A cancelled job never took place: its dates are the planned ones,
      // not "Started" (mobile household audit, 2026-11-23).
      startWord: start.isEmpty
          ? 'Start'
          : cancelled
          ? 'Planned start'
          : start.compareTo(now) > 0
          ? 'Starts'
          : 'Started',
      endWord: end.isEmpty
          ? 'End'
          : cancelled
          ? 'Planned end'
          : finished || end.compareTo(now) < 0
          ? 'Ended'
          : 'Ends',
      workingDays: days,
      dayWord: cancelled ? 'Planned date' : 'Date',
    );
  }
}

/// A job's start and end, each with the day of the week, and its working
/// days -- the mobile twin of the web's JobScheduleBox.jsx, with the same
/// words: Starts / Started, Ends / Ended. A one-day job with no end date
/// ends the day it starts.
class JobScheduleBox extends StatelessWidget {
  const JobScheduleBox({
    super.key,
    required this.startDate,
    required this.endDate,
    this.workingDays,
    this.startTime,
    this.endTime,
    this.finished = false,
    this.cancelled = false,
    this.today,
  });

  final String? startDate;
  final String? endDate;
  final int? workingDays;

  /// "HH:MM" hours of the job, shown beside the working days when both exist.
  final String? startTime;
  final String? endTime;
  final bool finished;

  /// A cancelled job: its dates read "Planned start" / "Planned end".
  final bool cancelled;

  /// For tests; defaults to now.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final schedule = JobScheduleWords.of(
      startDate: startDate,
      endDate: endDate,
      workingDays: workingDays,
      finished: finished,
      cancelled: cancelled,
      today: today,
    );
    if (schedule == null) return const SizedBox.shrink();
    final start = schedule.start;
    final end = schedule.end;
    final startWord = schedule.startWord;
    final endWord = schedule.endWord;
    final strip = [
      jobHoursText(startTime, endTime),
      schedule.daysText,
    ].where((part) => part.isNotEmpty).join(' · ');

    // Sizes and colours of the web's .job-schedule-box (main.css).
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFFBF8F1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (schedule.oneDay)
            _Cell(label: schedule.dayWord, date: start)
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _Cell(label: startWord, date: start),
                  ),
                  Container(width: 1, color: GawaGoColors.line),
                  Expanded(
                    child: _Cell(label: endWord, date: end),
                  ),
                ],
              ),
            ),
          if (strip.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 6.4,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFFF1F4E6),
                border: Border(top: BorderSide(color: GawaGoColors.line)),
              ),
              child: Text(
                strip,
                style: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  color: GawaGoColors.leafText,
                  fontSize: 12.48,
                  fontWeight: FontWeight.w700,
                  height: 1.5,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The same schedule as short lines for a list row (My Applications), with
/// the schedule type ("One-Time") beside the working days -- the twin of the
/// web's JobScheduleLines. Without dates it shows the schedule wording alone.
class JobScheduleLines extends StatelessWidget {
  const JobScheduleLines({
    super.key,
    required this.startDate,
    required this.endDate,
    this.workingDays,
    this.startTime,
    this.endTime,
    this.finished = false,
    this.cancelled = false,
    this.scheduleLabel = '',
    this.today,
  });

  final String? startDate;
  final String? endDate;
  final int? workingDays;
  final String? startTime;
  final String? endTime;
  final bool finished;

  /// A cancelled job: its dates read "Planned start" / "Planned end" (they
  /// read "Started" in My Applications; mobile worker audit, 2026-11-23).
  final bool cancelled;
  final String scheduleLabel;

  /// For tests; defaults to now.
  final DateTime? today;

  // The web's .job-schedule-lines: a small upper-case word in a fixed
  // column, the date in bold, and the schedule type in green below.
  static const _valueStyle = TextStyle(
    color: GawaGoColors.ink,
    fontSize: 13.76,
    height: 1.5,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    final schedule = JobScheduleWords.of(
      startDate: startDate,
      endDate: endDate,
      workingDays: workingDays,
      finished: finished,
      cancelled: cancelled,
      today: today,
    );
    if (schedule == null) {
      return Text(
        scheduleLabel.isEmpty ? 'Not set' : scheduleLabel,
        style: _valueStyle,
      );
    }
    final extra = [
      scheduleLabel,
      jobHoursText(startTime, endTime),
      schedule.daysText,
    ].where((part) => part.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (schedule.oneDay)
          _line(schedule.dayWord, schedule.start)
        else ...[
          _line(schedule.startWord, schedule.start),
          const SizedBox(height: 1.6),
          _line(schedule.endWord, schedule.end),
        ],
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 1.6),
          Text(
            extra,
            style: const TextStyle(
              color: GawaGoColors.leafText,
              fontSize: 12.16,
              height: 1.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }

  Widget _line(String word, String date) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 62.4),
          child: Text(
            word.toUpperCase(),
            style: const TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 10.56,
              height: 1.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.63,
            ),
          ),
        ),
        const SizedBox(width: 6.4),
        // One line, as on the web: a narrow column shrinks the date a
        // little rather than splitting it.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatJobDay(date),
              maxLines: 1,
              style: date.isEmpty
                  ? _valueStyle.copyWith(
                      color: GawaGoColors.inkMuted,
                      fontWeight: FontWeight.w600,
                    )
                  : _valueStyle,
            ),
          ),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.date});

  final String label;
  final String date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontFamily: GawaGoColors.fontBody,
              color: GawaGoColors.inkMuted,
              fontSize: 10.88,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.87,
              height: 1.5,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
          const SizedBox(height: 1.6),
          Text(
            formatJobDay(date),
            style: TextStyle(
              fontFamily: GawaGoColors.fontBody,
              color: date.isEmpty ? GawaGoColors.inkMuted : GawaGoColors.ink,
              fontSize: 14.4,
              fontWeight: date.isEmpty ? FontWeight.w600 : FontWeight.w700,
              height: 1.5,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ],
      ),
    );
  }
}
