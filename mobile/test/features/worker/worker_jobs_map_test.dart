import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/features/worker/data/worker_models.dart';
import 'package:gawago_mobile/src/features/worker/presentation/worker_jobs_map.dart';
import 'package:gawago_mobile/src/shared/widgets/map_filter_widgets.dart';
import 'package:latlong2/latlong.dart';

WorkerJob _job(
  int id,
  String title,
  String household,
  double? lat,
  double? lng, {
  String blockedReason = '',
  String blockedTitle = '',
}) {
  return WorkerJob.fromJson({
    'id': id,
    'title': title,
    'household_username': household.toLowerCase().replaceAll(' ', '_'),
    'household_name': household,
    'household_verification_status': 'verified',
    'job_type': 'House Cleaning',
    'required_skill': 'House Cleaning',
    'location_label': 'Poblacion, Tayabas City',
    'service_rate': '700.00',
    'rate_type_label': 'Per Day',
    'status': 'open',
    'can_apply': blockedReason.isEmpty,
    'apply_blocked_reason': blockedReason,
    'apply_blocked_title': blockedTitle,
    'latitude': null,
    'longitude': null,
    'approximate_latitude': lat,
    'approximate_longitude': lng,
  });
}

void main() {
  test('jobs keep only the approximate map area, not the exact site', () {
    final job = _job(1, 'Aircon Cleaning', 'Mila Reyes', 14.03, 121.59);

    expect(job.latitude, isNull);
    expect(job.approximateLatitude, 14.03);
    expect(job.approximateLongitude, 121.59);
  });

  test('jobs in the same ~1 km cell share one map area', () {
    final grouped = groupJobsByMapArea([
      _job(1, 'Aircon Cleaning', 'Mila Reyes', 14.03, 121.59),
      _job(2, 'Garden Cleanup', 'Mila Reyes', 14.03, 121.59),
      _job(3, 'Repairman', 'Household One', 13.94, 121.59),
      _job(4, 'No pin yet', 'Liza Tan', null, null),
    ]);

    expect(grouped.areas, hasLength(2));
    expect(grouped.areas.first.jobs.map((job) => job.title), [
      'Aircon Cleaning',
      'Garden Cleanup',
    ]);
    expect(grouped.unmapped.single.title, 'No pin yet');
  });

  test('a job is pinned where it is, not at the ~1 km grid', () {
    final exact = WorkerJob.fromJson({
      'id': 9,
      'title': 'Cleaner',
      'household_name': 'Ramon Villanueva',
      'status': 'open',
      'latitude': 14.0239424,
      'longitude': 121.589092,
      'approximate_latitude': 14.02,
      'approximate_longitude': 121.59,
    });
    final grouped = groupJobsByMapArea([exact]);

    expect(grouped.areas.single.point.latitude, 14.0239424);
    expect(grouped.areas.single.point.longitude, 121.589092);
  });

  testWidgets('tapping a far, non-matching pin still opens its jobs', (
    tester,
  ) async {
    WorkerJob? viewed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: WorkerJobsMap(
              jobs: [
                _job(1, 'Aircon Cleaning', 'Mila Reyes', 14.03, 121.59),
                _job(2, 'Garden Cleanup', 'Mila Reyes', 14.03, 121.59),
                _job(3, 'Repairman', 'Household One', 14.0, 121.57),
              ],
              matchesSkills: (job) => job.id != 3,
              distanceLabel: (_) => '5.1 km away',
              onViewDetails: (job) => viewed = job,
              onApply: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('HO'));
    await tester.pumpAndSettle();

    expect(find.text('1 job in this area'), findsOneWidget);
    expect(find.text('Repairman'), findsOneWidget);
    expect(find.text('Other Job'), findsOneWidget);

    // The panel scrolls; its height is capped at 42% of the screen.
    await tester.ensureVisible(find.text('View Details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Details'));
    expect(viewed?.title, 'Repairman');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    // The Match / Non-match toggles show counts too, so pick the pin's "2".
    await tester.tap(
      find.descendant(of: find.byType(MarkerLayer), matching: find.text('2')),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 jobs in this area'), findsOneWidget);
    expect(find.text('Aircon Cleaning'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Garden Cleanup'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Garden Cleanup'), findsOneWidget);
  });

  testWidgets(
    'a worker already hired on these days sees why they cannot apply',
    (tester) async {
      const reason =
          "You're already hired for Aircon Repair (Mila Reyes) on Sun, Nov 8 "
          '\u2013 Mon, Nov 9, 2026. You can apply to jobs on other days.';
      final job = _job(
        5,
        'Garden Cleanup',
        'Liza Tan',
        14.03,
        121.59,
        blockedReason: reason,
        blockedTitle: 'Already hired on these days.',
      );
      expect(job.canApply, isFalse);
      expect(job.applyBlockedReason, reason);
      expect(job.applyBlockedTitle, 'Already hired on these days.');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: WorkerJobsMap(
                jobs: [job],
                matchesSkills: (_) => true,
                distanceLabel: (_) => '1.2 km away',
                onViewDetails: (_) {},
                onApply: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('LT'));
      await tester.pumpAndSettle();

      expect(find.text('Not available'), findsOneWidget);
      expect(find.text('Apply Now'), findsNothing);
      expect(
        find.text('Already hired on these days. $reason', findRichText: true),
        findsOneWidget,
      );
    },
  );

  test(
    'Find Jobs lists jobs to apply to, held from, or applied to and waiting',
    () {
      WorkerJob withApplication(String status) => WorkerJob.fromJson({
        'id': 9,
        'title': 'Aircon repair',
        'status': 'assigned',
        'can_apply': false,
        'current_worker_application': {'id': 3, 'job_id': 9, 'status': status},
      });

      expect(
        _job(1, 'Open', 'Mila Reyes', null, null).listedInFindJobs,
        isTrue,
      );
      expect(
        _job(
          2,
          'Held',
          'Mila Reyes',
          null,
          null,
          blockedReason: 'Busy.',
        ).listedInFindJobs,
        isTrue,
      );
      expect(withApplication('pending').listedInFindJobs, isTrue);
      expect(withApplication('rejected').listedInFindJobs, isFalse);
      expect(withApplication('hired').listedInFindJobs, isFalse);
    },
  );

  group('search radius and Match / Non-match on the worker map', () {
    const worker = LatLng(14.0269, 121.5926);

    // Around 0.5 km by road, ~3 km straight line, ~8 km straight line, and
    // one nowhere on the map.
    WorkerJob placed(int id, double? lat, double? lng, {double? road}) =>
        WorkerJob.fromJson({
          'id': id,
          'title': 'Job $id',
          'household_name': 'Household $id',
          'household_username': 'household_$id',
          'status': 'open',
          'can_apply': true,
          'latitude': lat,
          'longitude': lng,
          'route_distance_km': road,
        });

    final jobs = [
      placed(1, 14.0289, 121.5926, road: 0.5),
      placed(2, 14.0539, 121.5926),
      placed(3, 14.1, 121.5926),
      placed(4, null, null),
    ];

    test('every job is in range on All; a limit keeps those within it', () {
      List<int> ids(String radius) => jobsWithinRadius(
        jobs,
        radius,
        worker,
      ).map((job) => job.id).toList();

      expect(ids('unlimited'), [1, 2, 3, 4]);
      expect(ids('1km'), [1]);
      expect(ids('5km'), [1, 2]);
      expect(ids('10km'), [1, 2, 3]);
    });

    test('road distance wins over the straight line, and no place means no distance', () {
      expect(jobDistanceKm(jobs[0], worker), 0.5);
      expect(jobDistanceKm(jobs[1], worker)!, closeTo(3, 0.1));
      expect(jobDistanceKm(jobs[3], worker), isNull);
      expect(jobDistanceKm(jobs[1], null), isNull);
      expect(radiusLimitKm('5km'), 5);
      expect(radiusLimitKm('unlimited'), isNull);
    });

    Future<void> pump(WidgetTester tester, {LatLng? at = worker}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: WorkerJobsMap(
                jobs: jobs,
                matchesSkills: (job) => job.id <= 2,
                distanceLabel: (_) => '',
                onViewDetails: (_) {},
                onApply: (_) {},
                workerLatitude: at?.latitude,
                workerLongitude: at?.longitude,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the toggles count jobs by skill fit and follow the radius', (
      tester,
    ) async {
      await pump(tester);
      expect(find.bySemanticsLabel('Match, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Non-match, 2'), findsOneWidget);
      expect(find.text('Search radius'), findsOneWidget);

      await tester.tap(find.text('Search radius'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 km').last);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Match, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Non-match, 0'), findsOneWidget);
    });

    testWidgets('the last toggle left on cannot be switched off', (
      tester,
    ) async {
      await pump(tester);
      // Switch Non-match off: pins for jobs 3 and 4 go, Match stays.
      await tester.tap(find.text('Non-match'));
      await tester.pumpAndSettle();
      // Match is now the last one on and ignores the tap.
      await tester.tap(find.text('Match'));
      await tester.pumpAndSettle();

      final match = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'Match, 2',
        ),
      );
      expect(match.properties.selected, isTrue);
    });

    testWidgets('without a pinned location the radius is disabled', (
      tester,
    ) async {
      await pump(tester, at: null);
      final dropdown = tester.widget<MapRadiusDropdown>(
        find.byType(MapRadiusDropdown),
      );
      expect(dropdown.enabled, isFalse);
    });
  });
}
