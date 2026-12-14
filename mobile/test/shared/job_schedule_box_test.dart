import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/utils/display_formatters.dart';
import 'package:gawago_mobile/src/shared/widgets/job_schedule_box.dart';

Future<void> _pump(WidgetTester tester, Widget box) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: box)));

void main() {
  final today = DateTime(2026, 10, 31);

  test('formatJobDay adds the day of the week', () {
    expect(formatJobDay('2026-10-30'), 'Fri, Oct 30, 2026');
    expect(formatJobDay(''), 'Not set');
  });

  testWidgets('words a job that has not started yet', (tester) async {
    await _pump(
      tester,
      JobScheduleBox(
        startDate: '2026-11-03',
        endDate: '2026-11-05',
        workingDays: 3,
        today: today,
      ),
    );
    expect(find.text('STARTS'), findsOneWidget);
    expect(find.text('Tue, Nov 3, 2026'), findsOneWidget);
    expect(find.text('ENDS'), findsOneWidget);
    expect(find.text('Thu, Nov 5, 2026'), findsOneWidget);
    expect(find.text('3 working days'), findsOneWidget);
  });

  testWidgets('words a job under way and a finished one', (tester) async {
    await _pump(
      tester,
      JobScheduleBox(
        startDate: '2026-10-30',
        endDate: '2026-11-01',
        today: today,
      ),
    );
    expect(find.text('STARTED'), findsOneWidget);
    expect(find.text('ENDS'), findsOneWidget);

    await _pump(
      tester,
      JobScheduleBox(
        startDate: '2026-10-30',
        endDate: '2026-11-01',
        finished: true,
        today: today,
      ),
    );
    expect(find.text('ENDED'), findsOneWidget);
  });

  testWidgets('a one-day job with no end date ends on its start day', (
    tester,
  ) async {
    await _pump(
      tester,
      JobScheduleBox(
        startDate: '2026-10-22',
        endDate: '',
        workingDays: 1,
        today: today,
      ),
    );
    // One date, not the same day as both start and end (mobile worker
    // audit, 2026-11-23).
    expect(find.text('Thu, Oct 22, 2026'), findsOneWidget);
    expect(find.text('DATE'), findsOneWidget);
    expect(find.text('STARTED'), findsNothing);
    expect(find.text('1 working day'), findsOneWidget);
  });

  testWidgets('a one-day job in a list reads one date', (tester) async {
    await _pump(
      tester,
      JobScheduleLines(
        startDate: '2026-12-02',
        endDate: '2026-12-02',
        workingDays: 1,
        scheduleLabel: 'One-Time',
        today: today,
      ),
    );
    // The web's small upper-case word beside the date.
    expect(find.text('DATE'), findsOneWidget);
    expect(find.text('Wed, Dec 2, 2026'), findsOneWidget);
    expect(find.text('ENDS'), findsNothing);
  });

  testWidgets('a cancelled job in a list reads its planned dates', (
    tester,
  ) async {
    await _pump(
      tester,
      JobScheduleLines(
        startDate: '2026-10-22',
        endDate: '2026-10-23',
        cancelled: true,
        today: today,
      ),
    );
    expect(find.text('PLANNED START'), findsOneWidget);
    expect(find.text('Thu, Oct 22, 2026'), findsOneWidget);
    expect(find.text('PLANNED END'), findsOneWidget);
    expect(find.text('Fri, Oct 23, 2026'), findsOneWidget);
  });

  testWidgets('shows nothing without dates', (tester) async {
    await _pump(
      tester,
      JobScheduleBox(startDate: null, endDate: '', today: today),
    );
    expect(find.text('STARTED'), findsNothing);
    expect(find.text('START'), findsNothing);
  });

  testWidgets('lists the schedule as lines for My Applications', (
    tester,
  ) async {
    await _pump(
      tester,
      JobScheduleLines(
        startDate: '2026-11-08',
        endDate: '2026-11-10',
        workingDays: 3,
        scheduleLabel: 'One-Time',
        today: today,
      ),
    );
    expect(find.text('STARTS'), findsOneWidget);
    expect(find.text('Sun, Nov 8, 2026'), findsOneWidget);
    expect(find.text('ENDS'), findsOneWidget);
    expect(find.text('Tue, Nov 10, 2026'), findsOneWidget);
    expect(find.text('One-Time · 3 working days'), findsOneWidget);
  });

  testWidgets('lines show the schedule wording alone without dates', (
    tester,
  ) async {
    await _pump(
      tester,
      JobScheduleLines(
        startDate: '',
        endDate: '',
        scheduleLabel: 'Part-Time',
        today: today,
      ),
    );
    expect(find.text('Part-Time'), findsOneWidget);
    expect(find.text('Not set'), findsNothing);
  });

  testWidgets('lines say Started and Ended for a finished job', (tester) async {
    await _pump(
      tester,
      JobScheduleLines(
        startDate: '2026-10-20',
        endDate: '2026-11-02',
        finished: true,
        today: today,
      ),
    );
    expect(find.text('STARTED'), findsOneWidget);
    expect(find.text('Tue, Oct 20, 2026'), findsOneWidget);
    expect(find.text('ENDED'), findsOneWidget);
    expect(find.text('Mon, Nov 2, 2026'), findsOneWidget);
  });
  test('formatClock and jobHoursText read times like the web', () {
    expect(formatClock('08:30'), '8:30 AM');
    expect(formatClock('00:05:00'), '12:05 AM');
    expect(formatClock('17:00'), '5:00 PM');
    expect(formatClock(''), '');
    expect(jobHoursText('08:00', '17:00'), '8:00 AM to 5:00 PM');
    expect(jobHoursText('08:00', null), '');
  });

  testWidgets('shows the hours beside the working days', (tester) async {
    await _pump(
      tester,
      JobScheduleBox(
        startDate: '2026-11-03',
        endDate: '2026-11-05',
        workingDays: 3,
        startTime: '08:00',
        endTime: '17:00',
        today: today,
      ),
    );
    expect(find.text('8:00 AM to 5:00 PM · 3 working days'), findsOneWidget);
  });
}
