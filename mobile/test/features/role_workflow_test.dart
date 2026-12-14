import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/app/gawago_app.dart';
import 'package:gawago_mobile/src/features/household/presentation/household_home_screen.dart';
import 'package:gawago_mobile/src/features/worker/presentation/worker_home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  _matchFilterTests();

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.clear();
  });

  tearDown(GawaGoApi.resetClient);

  testWidgets('worker dashboard renders live profile and activity data', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('OPEN JOBS'), findsOneWidget);
    expect(find.text('SKILL MATCHES'), findsOneWidget);
    // All four of the web's tiles, two by two on screen (they used to
    // scroll sideways, hiding these two).
    expect(find.text('YOUR RATING'), findsOneWidget);
    expect(find.text('VERIFICATION'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('YOUR RATING')).dy,
      greaterThan(tester.getTopLeft(find.text('OPEN JOBS')).dy),
    );
    expect(
      tester.getTopLeft(find.text('YOUR RATING')).dx,
      tester.getTopLeft(find.text('OPEN JOBS')).dx,
    );
    // No "DASHBOARD" eyebrow, as on the web.
    expect(find.text('DASHBOARD'), findsNothing);
    // A job posted under a type outside the skill catalog gets its own
    // category, as on the web ("Cleaning" was left out).
    await tester.scrollUntilVisible(
      find.text('Cleaning'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cleaning'), findsOneWidget);
    // On the dashboard (the closed menu has a "Verified" item too).
    expect(find.text('Verified'), findsWidgets);
    expect(find.text('1'), findsWidgets);
    final badges = tester.widgetList<Badge>(find.byType(Badge)).toList();
    expect(badges.length, 1);
    expect(badges.every((badge) => (badge.label as Text).data == '1'), isTrue);
  });

  testWidgets('Retry on Find Jobs actually reloads after a failed load', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    // The job list fails until the "network" comes back.
    var jobsAvailable = false;
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        final isJobList =
            path.endsWith('/jobs/') && !path.endsWith('/applications/');
        if (isJobList && !jobsAvailable) {
          return http.Response('{"detail":"Server error."}', 500);
        }
        return _workerResponses(request);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsWidgets);

    jobsAvailable = true;
    await tester.tap(find.text('Retry').last);
    await tester.pumpAndSettle();

    // Retry used to only rebuild around the same failed future, so the error
    // stayed on screen until the app was restarted.
    expect(find.text('Retry'), findsNothing);
    final jobsList = find
        .ancestor(
          of: find.text('Filter by Job Type'),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('House cleaning'),
      320,
      scrollable: jobsList,
    );
    expect(find.text('House cleaning'), findsWidgets);
  });

  testWidgets('worker job filters survive bottom navigation', (tester) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Poblacion');

    await _openWorkerPage(tester, 'My Applications');
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    expect(find.text('Poblacion'), findsOneWidget);
  });

  testWidgets('find jobs cards identify the household and the skill fit', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    final jobsList = find
        .ancestor(
          of: find.text('Filter by Job Type'),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('House cleaning'),
      320,
      scrollable: jobsList,
    );
    await tester.pumpAndSettle();

    // The household panel: monogram, name, and verified standing.
    expect(find.text('MH'), findsOneWidget);
    expect(find.text('Maria Household'), findsOneWidget);
    expect(find.text('Verified'), findsWidgets);

    // The worker's skills include Cleaning, so this job is a match.
    expect(find.text('Matches Skills'), findsOneWidget);
    expect(find.text('Other Job'), findsNothing);

    // Rate, schedule and distance as the card lays them out.
    expect(find.text('Cleaning'), findsWidgets);
    expect(find.text('One-Time'), findsOneWidget);
    // One date line: the start date used to show there and again in a
    // period line below it.
    expect(
      find.textContaining('Jun 12, 2026 (1 working day)', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('2026-06-12'), findsNothing);
  });

  testWidgets('worker job detail matches the website card order and rows', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    // The job card sits below the AI hero and the filter card, so it is not
    // built until the list scrolls down to it. The scrollable is pinned to
    // the Find Jobs list: the drawer's IndexedStack keeps the dashboard and
    // its horizontal metric strip alive, so several Scrollables are live.
    final jobsList = find
        .ancestor(
          of: find.text('Filter by Job Type'),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('View Details'),
      320,
      scrollable: jobsList,
    );
    await tester.ensureVisible(find.text('View Details'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'View Details'));
    await tester.pumpAndSettle();

    // The detail route's own list; the pushed route sits above the Find Jobs
    // list, which is still in the tree.
    final detailList = find.byType(Scrollable).last;
    Future<void> scrollTo(String text) async {
      await tester.scrollUntilVisible(
        find.text(text),
        300,
        scrollable: detailList,
      );
      await tester.pumpAndSettle();
    }

    // The four cards the website renders, in the website's order.
    expect(find.text('Household Profile'), findsOneWidget);
    expect(find.text('House cleaning'), findsWidgets);

    // Contact details stay withheld until the worker is actually hired.
    expect(
      find.text('Contact details become available after you are hired.'),
      findsOneWidget,
    );

    // Rows that only exist once the scheduling fields are read back.
    expect(find.text('FULL-TIME'), findsOneWidget);
    expect(find.text('Job Period'), findsOneWidget);
    expect(
      // Readable dates, like the web (full audit, 2026-11-16).
      find.text('JUN 12, 2026 TO JUN 15, 2026 (3 WORKING DAYS OUT OF 4)'),
      findsOneWidget,
    );
    expect(find.text('Working Days'), findsOneWidget);
    expect(find.text('3 DAYS'), findsOneWidget);
    expect(find.text('0/2 HIRED'), findsOneWidget);

    // Back names where the page was opened from -- here Find Jobs, even with
    // a hire request waiting (mobile worker audit, 2026-11-23).
    await scrollTo('Back to Find Jobs');
    expect(find.text('Back to Find Jobs'), findsOneWidget);
    expect(find.text('Back to Notifications'), findsNothing);

    await scrollTo('Distance & Locations');
    expect(find.text('Distance & Locations'), findsOneWidget);
    // A distance must not be title-cased the way a status label is.
    expect(find.text('Distance unavailable'), findsOneWidget);
    // No coordinates in the fixture, so the map falls back to its panel.
    expect(find.text('Location coordinates unavailable.'), findsOneWidget);

    await scrollTo('Photos of Work Area');
    expect(find.text('Photos of Work Area'), findsOneWidget);
    expect(find.text('No photos uploaded yet.'), findsOneWidget);
  });

  testWidgets('worker notifications put a waiting hire request first, as on '
      'the web', (tester) async {
    final decisions = <String>[];
    var status = 'hire_requested';
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/jobs/applications/1/decision/')) {
          expect(request.method, 'PATCH');
          decisions.add(jsonDecode(request.body)['decision'] as String);
          status = 'hired';
          return _json({});
        }
        if (path.endsWith('/jobs/applications/')) {
          return _json([
            {
              'id': 1,
              'job_id': 8,
              'job_title': 'House cleaning',
              'job_type': 'Cleaning',
              'job_start_date': '2026-06-12',
              'job_description': 'Clean the living room.',
              'household_username': 'maria',
              'household_name': 'Maria Household',
              'location_label': 'Isabang, Tayabas City',
              'service_rate': '500.00',
              'rate_type_label': 'Per Day',
              'distance_label': 'Within 1 km',
              'status': status,
              'status_label': status == 'hired'
                  ? 'Hired'
                  : 'Hire request received',
              'can_accept_hire_request': status == 'hire_requested',
              'applied_at': '2026-06-09T10:00:00+08:00',
            },
          ]);
        }
        if (path.endsWith('/notifications/')) {
          return _json([
            {
              'id': 2,
              'title': 'Application accepted',
              'message': 'Review the household request.',
              'notification_type': 'hiring',
              'is_read': false,
              'requires_action': true,
              'related_job_id': 8,
              'related_application_id': 1,
              'actor_username': 'maria',
              'action_type': 'hire_request',
              'created_at': '2026-06-09T10:01:00+08:00',
            },
            {
              'id': 3,
              'title': 'New review',
              'message': 'Maria Household rated your work.',
              'notification_type': 'review',
              'is_read': true,
              'created_at': '2026-06-08T09:00:00+08:00',
            },
          ]);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    // The request is a card of its own at the top, with the job's facts.
    expect(find.text('Hire request'), findsOneWidget);
    expect(find.text('Needs your response'), findsOneWidget);
    expect(find.text('Review the household request.'), findsOneWidget);
    expect(find.text('Jun 9, 2026 · 10:01 AM'), findsOneWidget);
    for (final value in [
      'Cleaning',
      'Jun 12, 2026',
      'Isabang',
      'Within 1 km',
      'PHP 500.00 / day',
      'Maria Household',
      'Clean the living room.',
    ]) {
      expect(find.text(value), findsOneWidget, reason: value);
    }
    // Its notice isn't listed a second time; the rest sit under their day.
    expect(find.text('Application accepted'), findsNothing);
    expect(find.text('EARLIER'), findsOneWidget);
    expect(find.text('New review'), findsOneWidget);
    expect(find.text('Jun 8, 2026 · 9:00 AM'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Hire request')).dy,
      lessThan(tester.getTopLeft(find.text('EARLIER')).dy),
    );
    // The web has no date filter or second actions menu.
    expect(find.byTooltip('Filter notifications by date'), findsNothing);
    expect(find.byTooltip('Notification actions'), findsNothing);

    // Its menu: View details and Delete.
    await tester.tap(find.byTooltip('Actions for hire request'));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();
    expect(find.text('Hire request details'), findsOneWidget);
    expect(
      find.text(
        'Maria Household wants to hire you for House cleaning.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('Job title'), findsOneWidget);
    expect(find.text('House cleaning'), findsOneWidget);
    expect(find.text('Reference images'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
    expect(find.text('View Details'), findsOneWidget);

    // Rejecting asks first; going back leaves the request as it was.
    await tester.tap(find.text('Reject Request'));
    await tester.pumpAndSettle();
    expect(find.text('Reject this hire request?'), findsOneWidget);
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(decisions, isEmpty);
    expect(find.text('Hire request details'), findsOneWidget);

    // Accepting answers it and moves on to My Applications, as the web does.
    await tester.tap(find.text('Accept Request'));
    await tester.pumpAndSettle();
    expect(decisions, ['accept']);
    expect(find.text('Hire request accepted.'), findsOneWidget);
    expect(find.text('Showing 1 of 1'), findsOneWidget);
  });

  testWidgets('worker notifications open where the web sends them', (
    tester,
  ) async {
    var allRead = false;
    var markReadRequests = 0;
    var readAllRequests = 0;
    final deleted = <String>[];
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/notifications/read-all/')) {
          readAllRequests += 1;
          expect(request.method, 'POST');
          allRead = true;
          return _json({'updated': 2});
        }
        if (RegExp(r'/notifications/\d+/read/$').hasMatch(path)) {
          markReadRequests += 1;
          return _json({});
        }
        if (request.method == 'DELETE') {
          deleted.add(path);
          return http.Response('', 204);
        }
        if (path.endsWith('/notifications/unread-count/')) {
          return _json({'unread': allRead ? 0 : 2});
        }
        if (path.endsWith('/notifications/')) {
          final now = DateTime.now();
          return _json([
            {
              'id': 3,
              'title': 'New review',
              'message': 'Maria Household rated your work.',
              'notification_type': 'review',
              'is_read': allRead,
              'created_at': now.toUtc().toIso8601String(),
            },
            {
              'id': 4,
              'title': 'Password changed',
              'message': 'Your password was changed.',
              'notification_type': 'account_activity',
              'is_read': allRead,
              'created_at': now
                  .subtract(const Duration(days: 1))
                  .toUtc()
                  .toIso8601String(),
            },
          ]);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    expect(find.text('2 unread'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('New'), findsNWidgets(2));
    // No hire request waiting, so no request card.
    expect(find.text('Hire request'), findsNothing);

    // One request for all of them, and no message: the list says it.
    await tester.tap(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    expect(readAllRequests, 1);
    expect(markReadRequests, 0);
    expect(find.text("You're all caught up."), findsOneWidget);
    expect(find.text('New'), findsNothing);
    expect(find.text('All notifications marked as read.'), findsNothing);

    // A notice with nowhere to go shows its details, with only Close.
    await tester.tap(find.byTooltip('Actions for Password changed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();
    expect(find.text('Your password was changed.'), findsNWidgets(2));
    expect(find.text('Close'), findsOneWidget);
    expect(find.text('See the review'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Delete asks first, then removes it on the server.
    await tester.tap(find.byTooltip('Actions for Password changed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this notification?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(deleted, hasLength(1));
    expect(deleted.single, endsWith('/notifications/4/'));

    // A review's details offer the way to it ...
    await tester.tap(find.byTooltip('Actions for New review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();
    expect(find.text('See the review'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // ... and the card itself goes straight there.
    await tester.tap(find.text('New review'));
    await tester.pumpAndSettle();
    expect(find.text('Feedback & Ratings from Households'), findsOneWidget);
    expect(find.textContaining('Excellent cleaning.'), findsOneWidget);
  });

  testWidgets('an unverified worker with no notifications sees the web note '
      'and empty card', (tester) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/accounts/me/')) {
          final response = await _workerResponses(request);
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          (body['profile'] as Map<String, dynamic>)['verification_status'] =
              'pending';
          return _json(body);
        }
        if (path.endsWith('/jobs/applications/') ||
            path.endsWith('/notifications/')) {
          return _json([]);
        }
        if (path.endsWith('/notifications/unread-count/')) {
          return _json({'unread': 0});
        }
        return _workerResponses(request);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    expect(find.text("You're all caught up."), findsOneWidget);
    expect(
      find.textContaining('Your account is not verified yet.'),
      findsOneWidget,
    );
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(
      find.text('Hire requests and job updates will appear here.'),
      findsOneWidget,
    );
    // Nothing to mark: the button is there but off, as on the web.
    final markAll = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Mark all as read'),
    );
    expect(markAll.onPressed, isNull);
  });

  testWidgets('worker Get Verified shows the three web states', (tester) async {
    var status = 'verified';
    var requests = <Map<String, dynamic>>[];
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/common/verification-requests/')) {
          return _json(requests);
        }
        if (path.endsWith('/accounts/me/')) {
          final response = await _workerResponses(request);
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final profile = body['profile'] as Map<String, dynamic>;
          profile['verification_status'] = status;
          if (requests.isNotEmpty) {
            profile['verification_request'] = {
              'status': requests.first['status'],
            };
          }
          return _json(body);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open(String menu) async {
      await tester.pumpWidget(
        MaterialApp(
          home: WorkerHomeScreen(key: UniqueKey(), onLogout: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await _openWorkerPage(tester, menu);
      await tester.pumpAndSettle();
    }

    await open('Verified');
    expect(find.text("You're verified"), findsOneWidget);
    expect(find.text('Approved by the admin team.'), findsOneWidget);
    expect(find.text('Submit Documents'), findsNothing);

    status = 'pending';
    requests = [
      {
        'id': 4,
        'status': 'pending',
        'primary_id_name': 'National ID (PhilSys)',
        'secondary_doc_name': 'Barangay clearance',
        'submitted_at': '2026-12-02T22:27:00+08:00',
        'review_note': '',
      },
    ];
    await open('Under Review');
    expect(find.text('Verification Under Review'), findsOneWidget);
    expect(find.text('National ID (PhilSys)'), findsOneWidget);
    expect(
      find.textContaining('Submitted December 2, 2026 at 10:27 PM.'),
      findsOneWidget,
    );

    // Rejected: the form again with the reason and the worker's own why.
    status = 'rejected';
    requests = [
      {...requests.first, 'status': 'rejected', 'review_note': 'Blurry.'},
    ];
    await open('Verify Again');
    expect(find.text('Submit Verification Documents'), findsOneWidget);
    expect(
      find.textContaining('Reason: “Blurry.”', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Verified workers appear higher in smart matching',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('---Select ID Type---'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Welcome'), findsWidgets);
  });

  testWidgets('worker drawer follows website account navigation', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));
    // Tall enough for the whole menu, so the order can be read off it.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    // The drawer's item list grew (Reports, My Complaints), so the Account
    // section can sit below the initially-built viewport/cache extent --
    // scroll the sidebar's own ListView to bring it into the element tree.
    // The mocked profile is verified, so the item reads "Verified" like the
    // website's menu instead of inviting the worker to verify again.
    final drawer = find.byType(AnimatedPositioned);
    // Each item is scrolled to on its own: the list builds lazily, so one
    // scroll position doesn't hold them all.
    // The web's order: My Profile right after Find Jobs, then only Verified
    // and Notifications under ACCOUNT.
    final order = [
      'Dashboard',
      'Find Jobs',
      'My Profile',
      'My Applications',
      'My Jobs',
      'My Complaints',
      'Verified',
      'Notifications',
    ];
    var lastTop = double.negativeInfinity;
    for (final label in order) {
      final item = find.descendant(of: drawer, matching: find.text(label));
      expect(item, findsOneWidget);
      final top = tester.getTopLeft(item).dy;
      expect(top, greaterThan(lastTop), reason: '$label is out of order');
      lastTop = top;
    }
    expect(find.text('Get Verified'), findsNothing);
    // Reviews & Feedback isn't in the web's menu.
    expect(
      find.descendant(of: drawer, matching: find.text('Reviews & Feedback')),
      findsNothing,
    );
    // Notifications is the last item, under ACCOUNT after Verified.
    expect(
      tester
          .getTopLeft(
            find.descendant(of: drawer, matching: find.text('Notifications')),
          )
          .dy,
      greaterThan(
        tester
            .getTopLeft(
              find.descendant(of: drawer, matching: find.text('Verified')),
            )
            .dy,
      ),
    );
    // Chat is the floating button, as on the web, not a menu page.
    expect(
      find.descendant(of: drawer, matching: find.text('Messages')),
      findsNothing,
    );
    await _expectNoChangePasswordInDrawer(tester, drawer);
  });

  testWidgets(
    'household drawer has no Change Password; My Profile has the tab',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      GawaGoApi.setClient(
        MockClient((request) => _householdProfileResponses(request, [])),
      );
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final drawer = find.byType(AnimatedPositioned);
      await _expectNoChangePasswordInDrawer(tester, drawer);

      // The password is changed from My Profile's Password tab, as on the web.
      await tester.tap(
        find.descendant(of: drawer, matching: find.text('My Profile')),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.text('Password'));
      await tester.pumpAndSettle();
      expect(find.text('Change Password'), findsOneWidget);
    },
  );

  testWidgets('unverified household sees the posting restriction', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(MockClient(_householdResponses));

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome, Maria Household'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'Post a Job');
    await tester.pumpAndSettle();

    // As on the web: told why, and taken to Get Verified, not the form.
    expect(
      find.text(
        'Your household account must be verified before you can post a job.',
      ),
      findsOneWidget,
    );
    expect(find.text('Fields marked * are required.'), findsNothing);
  });

  testWidgets(
    'household dashboard has no in-process jobs once everything is finished',
    (tester) async {
      // Every job in this fixture is completed or cancelled, so the
      // Dashboard's "IN PROCESS" section -- which now only shows jobs still
      // in motion, mirroring web's inProcessHouseholdJobs split -- should be
      // empty; the finished jobs live on My Jobs instead.
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      GawaGoApi.setClient(MockClient(_householdDashboardResponses));

      await tester.pumpWidget(
        MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome, juan dela cruz'), findsOneWidget);
      expect(find.text('IN PROCESS · 0'), findsOneWidget);
      // The web's empty card, the same whether or not jobs were ever posted.
      expect(
        find.textContaining(
          'No jobs in process right now.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Driver'), findsNothing);
      expect(find.text('laundry'), findsNothing);
    },
  );

  testWidgets(
    'household dashboard with no jobs matches the web: one Post button and '
    'an inline link',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      GawaGoApi.setClient(MockClient(_householdResponses));

      await tester.pumpWidget(
        MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Jobs that are still in motion — waiting on applicants, '
          'in progress, or waiting on you.',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, '+ Post a New Job'),
        findsOneWidget,
      );
      // The card's own "Post a Job" button is gone; the web has a link.
      expect(find.widgetWithText(FilledButton, 'Post a Job'), findsNothing);
      expect(find.text('IN PROCESS · 0'), findsOneWidget);
      expect(
        find.textContaining(
          'No jobs in process right now.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('No posted jobs yet.'), findsNothing);

      // The link is a tappable span inside the sentence.
      await tester.tapOnText(find.textRange.ofSubstring('Post a new job'));
      await tester.pumpAndSettle();
      // The fixture household isn't verified, so the link explains why and
      // opens Get Verified instead of the form.
      expect(
        find.text(
          'Your household account must be verified before you can post a '
          'job.',
        ),
        findsOneWidget,
      );
      expect(find.text('Fields marked * are required.'), findsNothing);
    },
  );

  testWidgets(
    'dashboard cards fit 320 and 360 wide phones, buttons paired like the web',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      addTearDown(tester.view.reset);
      for (final width in [320.0, 360.0]) {
        for (final responses in [
          _openingsLeftResponses,
          _scanFixResponses,
          _householdDashboardResponses,
          _householdResponses,
        ]) {
          // An overflowing row fails the test on its own.
          tester.view.physicalSize = Size(width, 3000);
          tester.view.devicePixelRatio = 1;
          GawaGoApi.setClient(MockClient(responses));
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              home: HouseholdHomeScreen(onLogout: () {}),
            ),
          );
          await tester.pumpAndSettle();
        }
        // The hired job with an applicant waiting: View Worker & Route and
        // View Applicants share a row, as two outline buttons do on the web.
        GawaGoApi.setClient(MockClient(_openingsLeftResponses));
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: HouseholdHomeScreen(onLogout: () {}),
          ),
        );
        await tester.pumpAndSettle();
        final worker = tester.getRect(
          find.byKey(const ValueKey('household-dashboard-view-worker')),
        );
        final applicants = tester.getRect(
          find.ancestor(
            of: find.text('View Applicants (1)'),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(applicants.top, worker.top);
        expect(applicants.height, worker.height);
        expect(applicants.left, greaterThan(worker.right));
      }
    },
  );

  testWidgets(
    'a job with openings left keeps showing applicants after its first hire',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      GawaGoApi.setClient(MockClient(_openingsLeftResponses));

      await tester.pumpWidget(
        MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aircon repair'), findsOneWidget);
      expect(
        find.text('In progress \u00B7 1 of 3 hired \u00B7 1 applicant waiting'),
        findsOneWidget,
      );
      expect(find.text('Mark as done'), findsOneWidget);
      expect(find.text('View Applicants (1)'), findsOneWidget);
    },
  );

  testWidgets(
    'household cards list every hired worker and say when a job lapsed',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'household-token', role: 'household'),
      );
      GawaGoApi.setClient(MockClient(_scanFixResponses));

      await tester.pumpWidget(
        MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Louise Reyes, Mery Santos'), findsOneWidget);
      expect(find.text('2 of 3 hired'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Start date passed \u2014 nobody was hired'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text(
          'This job was set for Tue, Oct 20, 2026. Workers no longer see it. '
          'Edit the dates to post it again, or cancel it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Browse Workers'), findsNothing);

      // A suspended worker's hire still stands, and an ended job waits on
      // the household -- in the backend's words, not "In progress".
      await tester.scrollUntilVisible(
        find.text('Pedro Cruz'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Not available right now'), findsOneWidget);
      expect(find.text('Waiting to be marked done'), findsOneWidget);
    },
  );

  testWidgets('household My Jobs estimates the spend, skips the automatic '
      'rating, and says who a cancelled job had hired', (tester) async {
    // Household My Jobs audit (2026-11-13).
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/reviews/')) {
          return _json([
            {
              'id': 1,
              'author_username': 'juan',
              'target_username': 'maria',
              'job_id': 41,
              'rating': '5.0',
              'is_automatic': false,
            },
            {
              'id': 2,
              'author_username': 'juan',
              'target_username': 'maria',
              'job_id': 42,
              'rating': '3.5',
              'is_automatic': true,
            },
          ]);
        }
        if (path.endsWith('/jobs/')) {
          Map<String, dynamic> job(
            int id,
            String title,
            String status, {
            Object? value,
            String reason = '',
            String rateLabel = 'Per Day',
          }) => {
            'id': id,
            'household_username': 'juan',
            'title': title,
            'job_type': 'Cleaning',
            'required_skill': 'Cleaning',
            'location_label': 'Calumpang',
            'latitude': 13.95,
            'longitude': 121.59,
            'service_rate': '700.00',
            'rate_type_label': rateLabel,
            'workers_needed': 1,
            'hired_count': 1,
            'status': status,
            'estimated_value': value,
            'cancel_reason': reason,
            'can_review': false,
            'applications': [
              {
                'id': id * 10,
                'worker_username': 'maria',
                'worker_name': 'Maria Santos',
                'status': status == 'cancelled' ? 'hired' : 'completed',
              },
            ],
            'images': [],
          };
          return _json([
            job(41, 'Deep clean', 'completed', value: '7000.00'),
            job(42, 'Ironing', 'completed', rateLabel: 'Per Hour'),
            job(43, 'Garden', 'cancelled', reason: 'We moved house.'),
          ]);
        }
        return _householdDashboardResponses(request);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();

    expect(find.text('PHP 7000.00'), findsOneWidget);
    // The web's note under Estimated Spend.
    expect(
      find.text('At the agreed rates; 1 hourly job not counted'),
      findsOneWidget,
    );
    expect(find.text('5.0'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Cancelled after hiring Maria Santos'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Your reason: “We moved house.”'), findsOneWidget);
  });

  testWidgets('household profile asks for the password to change the email '
      'and shows +63', (tester) async {
    // Household My Profile audit (2026-11-13).
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    final patches = <Map<String, dynamic>>[];
    GawaGoApi.setClient(
      MockClient((request) => _householdProfileResponses(request, patches)),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'My Profile');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(
      find.textContaining('+63 9248273643', findRichText: true),
      findsOneWidget,
    );
    // Locked until Edit Profile, as on the web.
    expect(
      find.text('Press Edit Profile to change these details.'),
      findsOneWidget,
    );
    expect(find.text('Save Changes'), findsNothing);
    final emailField = find.widgetWithText(TextField, 'juan@example.com');
    expect(tester.widget<TextField>(emailField).enabled, isFalse);
    // The photo box is named for screen readers and opens only once editing.
    final semantics = tester.ensureSemantics();
    final photoBox = find.semantics.byLabel(
      RegExp(r'^Profile Photo, Choose File, '),
    );
    expect(photoBox, findsOne);
    expect(
      photoBox.evaluate().single,
      isSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
      ),
    );
    await tester.ensureVisible(find.text('Edit Profile'));
    await tester.tap(find.text('Edit Profile'));
    await tester.pump();
    expect(
      photoBox.evaluate().single,
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
    );
    semantics.dispose();
    expect(find.text('Save Changes'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Needed to change your email.'), findsNothing);

    await tester.enterText(emailField, 'juan.new@example.com');
    await tester.pump();
    expect(find.text('Needed to change your email.'), findsOneWidget);

    // Without the password nothing is sent.
    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(patches, isEmpty);
    expect(
      find.text('Enter your current password to change your email.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('household-email-password')),
        matching: find.byType(TextField),
      ),
      'Secret123',
    );
    await tester.tap(find.text('Save Changes'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(patches, hasLength(1));
    expect(patches.single['email'], 'juan.new@example.com');
    expect(patches.single['current_password'], 'Secret123');
    expect(patches.single['phone'], '9248273643');
    // No map pin is sent from here, as on the web.
    expect(patches.single.containsKey('latitude'), isFalse);
    // Saved: locked again with the web's green line.
    expect(find.text('Profile saved.'), findsOneWidget);
    expect(find.text('Edit Profile'), findsOneWidget);
  });

  testWidgets('household reviews: only ones written, named by worker and '
      'job, View All shows all, and an automatic 3.5 can be replaced', (
    tester,
  ) async {
    // Household Feedback & Reviews audit (2026-11-13).
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    final patches = <Map<String, dynamic>>[];
    Map<String, dynamic> review(
      int id,
      String job,
      double rating, {
      bool automatic = false,
    }) => {
      'id': id,
      'author_username': 'juan',
      'author_name': 'Juan Cruz',
      'target_username': 'maria',
      'target_name': 'Maria Santos',
      'job': id,
      'job_title': job,
      'rating': '$rating',
      'feedback': 'Thanks',
      'is_automatic': automatic,
      'created_at': '2026-11-0${id}T09:00:00+08:00',
    };
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/reviews/')) {
          if (request.url.queryParameters.containsKey('author_username')) {
            return _json([
              review(3, 'Window washing', 4.0),
              review(2, 'Laundry', 3.5, automatic: true),
              review(1, 'Deep clean', 5.0),
            ]);
          }
          return _json([]);
        }
        if (path.endsWith('/jobs/')) {
          return _json([
            {
              'id': 2,
              'household_username': 'juan',
              'title': 'Laundry',
              'job_type': 'Laundry',
              'required_skill': 'Laundry',
              'location_label': 'Calumpang',
              'latitude': 13.95,
              'longitude': 121.59,
              'service_rate': '500.00',
              'workers_needed': 1,
              'hired_count': 1,
              'status': 'completed',
              'can_review': true,
              'applications': [
                {
                  'id': 20,
                  'worker_username': 'maria',
                  'worker_name': 'Maria Santos',
                  'status': 'completed',
                },
              ],
              'images': [],
            },
          ]);
        }
        return _householdProfileResponses(request, patches);
      }),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    // My Jobs: the automatic 3.5 no longer hides the Rate button, worded
    // "Rate now" as on the web.
    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();
    expect(find.text('AUTOMATIC RATING'), findsOneWidget);
    expect(find.textContaining('Given automatically because'), findsOneWidget);
    expect(find.text('Rate now'), findsOneWidget);

    await _openDashboardPage(tester, 'My Profile');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Feedback & Reviews'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    // The job the automatic 3.5 stands in for waits for a real rating.
    expect(find.text('Waiting for your rating'), findsOneWidget);
    expect(find.textContaining('An automatic 3.5 stands in'), findsOneWidget);
    // The two latest written reviews, named by the worker and the job.
    expect(find.text('For Window washing'), findsOneWidget);
    expect(find.text('For Deep clean'), findsOneWidget);
    expect(find.text('Juan Cruz'), findsNothing);
    expect(find.text('Nov 3, 2026'), findsOneWidget);
    // The automatic one isn't listed as written.
    expect(find.text('For Laundry'), findsNothing);

    await tester.tap(find.text('View All').last);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('For Window washing'), findsWidgets);
    expect(find.text('For Deep clean'), findsWidgets);
    expect(find.text('For Laundry'), findsNothing);
  });

  testWidgets('household My Jobs shows the finished job history', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(MockClient(_householdDashboardResponses));

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();

    expect(find.text('Jobs Completed'), findsOneWidget);
    expect(find.text('Estimated Spend'), findsOneWidget);
    expect(find.text('Avg Rating Given'), findsOneWidget);
    expect(find.textContaining('All Jobs'), findsOneWidget);
    expect(find.textContaining('Completed'), findsWidgets);
    expect(find.textContaining('Cancelled'), findsWidgets);

    expect(find.text('Driver'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('laundry'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('laundry'), findsOneWidget);
    expect(find.text('Israel Cruz'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('cleaner'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('cleaner'), findsOneWidget);
    expect(find.text('No worker was hired'), findsWidgets);
  });

  testWidgets('a completed job lists every hired worker, each one tappable', (
    tester,
  ) async {
    Map<String, dynamic> hire(
      int id,
      String username,
      String name,
      bool owes,
    ) => {
      'id': id,
      'worker_id': id * 10,
      'worker_username': username,
      'worker_name': name,
      'status': 'completed',
      'household_can_review': owes,
      'worker_verification_status': 'verified',
      'worker_rating_label': 'No ratings yet',
      'worker_rating_count': 0,
      'worker_skills': ['Cooking'],
    };
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/jobs/')) {
          return _json([
            {
              'id': 51,
              'household_username': 'maria',
              'title': 'Cook for a party',
              'job_type': 'Cooking',
              'location_label': 'Isabang, Tayabas City',
              'service_rate': '500.00',
              'rate_type': 'daily',
              'workers_needed': 3,
              'hired_count': 3,
              'status': 'completed',
              'can_review': true,
              'job_start_date': '2026-11-30',
              'job_end_date': '2026-12-01',
              'applications': [
                hire(1, 'hazel', 'Hazel Detera', true),
                hire(2, 'ivy', 'Ivy Mendoza', true),
                hire(3, 'jun', 'Jun Reyes', false),
              ],
              'images': [],
            },
          ]);
        }
        if (path.endsWith('/reviews/')) return _json([]);
        return _householdDashboardResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    // All three hires are on the card, not just the first, and the card
    // says how many of them are rated.
    expect(find.text('Completed · 1 of 3 rated'), findsOneWidget);
    expect(find.text('Hazel Detera'), findsOneWidget);
    expect(find.text('Ivy Mendoza'), findsOneWidget);
    expect(find.text('Jun Reyes'), findsOneWidget);
    expect(find.text('Rate'), findsNWidgets(2));
    expect(find.text('Rated'), findsOneWidget);

    // Tapping the second worker's row rates that worker, not the first.
    await tester.tap(find.text('Ivy Mendoza'));
    await tester.pumpAndSettle();
    expect(find.text('How was your experience?'), findsOneWidget);
    expect(find.textContaining('Ivy Mendoza'), findsWidgets);
    // No per-skill rating step follows any more.
    expect(find.textContaining('Add another skill to rate'), findsNothing);
  });

  testWidgets('household My Jobs cards and tabs work as on the web', (
    tester,
  ) async {
    var jobs = <Map<String, dynamic>>[
      {
        'id': 41,
        'household_username': 'maria',
        'title': 'Aircon cleaning',
        'job_type': 'Cleaning',
        'location_label': 'Isabang, Tayabas City',
        'service_rate': '500.00',
        'rate_type': 'daily',
        'status': 'completed',
        'can_review': true,
        'job_start_date': '2026-11-30',
        'job_end_date': '2026-12-01',
        'applications': [
          {
            'id': 7,
            'worker_id': 70,
            'worker_username': 'cora',
            'worker_name': 'Cora Santos',
            'status': 'completed',
            'household_can_review': true,
            'worker_verification_status': 'verified',
            'worker_rating_label': 'No ratings yet',
            'worker_rating_count': 0,
            'worker_skills': ['Cleaning'],
          },
        ],
        'images': [],
      },
      {
        'id': 42,
        'household_username': 'maria',
        'title': 'Move furniture',
        'job_type': 'Moving',
        'location_label': 'Isabang, Tayabas City',
        'service_rate': '500.00',
        'status': 'cancelled',
        'cancel_reason': 'Plans changed.',
        'job_start_date': '2026-12-06',
        'job_end_date': '2026-12-06',
        'applications': [],
        'images': [],
      },
    ];
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/jobs/')) return _json(jobs);
        if (path.endsWith('/reviews/')) return _json([]);
        return _householdDashboardResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();

    // The unrated job: worker row, Rate Worker and File a Complaint.
    expect(find.text('New · 0 reviews'), findsOneWidget);
    expect(find.text('Rate Worker'), findsOneWidget);
    // The cancelled job with no applicants has no complaint link.
    expect(find.text('No worker was hired'), findsOneWidget);
    expect(
      find.text(
        'Job was cancelled before a worker was hired. Your reason: '
        '“Plans changed.”',
      ),
      findsOneWidget,
    );
    expect(find.text('File a Complaint'), findsOneWidget);

    await tester.tap(find.text('File a Complaint'));
    await tester.pumpAndSettle();
    expect(find.text('File a Complaint'), findsWidgets);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rate Worker'));
    await tester.pumpAndSettle();
    expect(find.text('How was your experience?'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    // Each tab shows its own jobs.
    await tester.tap(find.text('Cancelled').first);
    await tester.pumpAndSettle();
    expect(find.text('Aircon cleaning'), findsNothing);
    expect(find.text('Move furniture'), findsOneWidget);

    // With nothing finished, the web's note links to the Dashboard.
    jobs = [];
    await tester.pumpWidget(
      MaterialApp(
        home: HouseholdHomeScreen(key: UniqueKey(), onLogout: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();
    expect(find.textContaining('No finished jobs yet.'), findsOneWidget);
    expect(find.text('All Jobs'), findsNothing);
    final link = tester.widget<RichText>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText().startsWith('No finished jobs yet.'),
      ),
    );
    TextSpan? dashboard;
    link.text.visitChildren((span) {
      if (span is TextSpan && span.text == 'Dashboard') {
        dashboard = span;
        return false;
      }
      return true;
    });
    (dashboard!.recognizer! as TapGestureRecognizer).onTap!();
    await tester.pumpAndSettle();
    expect(find.textContaining('Welcome'), findsOneWidget);
  });

  testWidgets('household Get Verified shows the three web states', (
    tester,
  ) async {
    var status = 'verified';
    var requests = <Map<String, dynamic>>[];
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/common/verification-requests/')) {
          return _json(requests);
        }
        if (path.endsWith('/accounts/me/')) {
          return _json({
            'user': {
              'username': 'juan',
              'email': '',
              'first_name': 'juan',
              'last_name': 'dela cruz',
            },
            'profile': {
              'phone': '',
              'location_label': 'Mainit',
              'verification_status': status,
              if (requests.isNotEmpty)
                'verification_request': {'status': requests.first['status']},
            },
          });
        }
        return _householdDashboardResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open(String menu) async {
      await tester.pumpWidget(
        MaterialApp(
          home: HouseholdHomeScreen(key: UniqueKey(), onLogout: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await _openDashboardPage(tester, menu);
      await tester.pumpAndSettle();
    }

    // Verified with no request on file: this showed the upload form.
    await open('Verified');
    expect(find.text("You're verified"), findsOneWidget);
    expect(find.text('Approved by the admin team.'), findsOneWidget);
    expect(find.text('Submit Documents'), findsNothing);

    // Waiting for an admin.
    status = 'pending';
    requests = [
      {
        'id': 4,
        'status': 'pending',
        'primary_id_name': 'National ID (PhilSys)',
        'secondary_doc_name': 'Barangay clearance',
        'submitted_at': '2026-12-02T22:27:00+08:00',
        'review_note': '',
      },
    ];
    await open('Under Review');
    expect(find.text('Verification Under Review'), findsOneWidget);
    expect(find.text('Your documents have been submitted'), findsOneWidget);
    expect(find.text('National ID (PhilSys)'), findsOneWidget);
    expect(
      find.textContaining('Submitted December 2, 2026 at 10:27 PM.'),
      findsOneWidget,
    );

    // Rejected: the form again, with the reason, and Cancel goes home.
    status = 'rejected';
    requests = [
      {...requests.first, 'status': 'rejected', 'review_note': 'Blurry.'},
    ];
    await open('Verify Again');
    expect(find.text('Submit Verification Documents'), findsOneWidget);
    expect(
      find.textContaining('Reason: “Blurry.”', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('---Select ID Type---'), findsOneWidget);
    // Both file boxes can be opened with a screen reader.
    final semantics = tester.ensureSemantics();
    for (final label in ['Primary ID Document', 'Supporting Document']) {
      final box = find.semantics.byLabel('$label, Choose File, No file chosen');
      expect(box, findsOne);
      expect(
        box.evaluate().single,
        isSemantics(isButton: true, hasTapAction: true),
      );
    }
    semantics.dispose();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Welcome'), findsOneWidget);
  });

  testWidgets('worker Find Jobs filters like the web and says what it knows', (
    tester,
  ) async {
    Map<String, dynamic> job(
      int id,
      String title,
      String type,
      String location, {
      bool canApply = true,
      String distanceLabel = '',
      Map<String, dynamic>? application,
    }) => {
      'id': id,
      'title': title,
      'household_username': 'maria',
      'household_name': 'Maria Santos',
      'household_verification_status': 'verified',
      'job_type': type,
      'required_skill': type,
      'schedule_type': 'Part-Time',
      'job_start_date': '2026-12-05',
      'job_end_date': '2026-12-06',
      'location_label': location,
      'service_rate': '500.00',
      'rate_type_label': 'Per Day',
      'status': 'open',
      'can_apply': canApply,
      'distance_label': distanceLabel,
      'route_points': [],
      'images': [],
      'current_worker_application': ?application,
    };
    final jobs = [
      job(51, 'Weekend cleaning', 'Cleaning', 'Isabang, Tayabas City'),
      job(
        52,
        'House job',
        'House Cleaning',
        'Calumpang, Barangay Calumpang, Tayabas City',
        distanceLabel: 'Within 1 km',
      ),
      job(
        53,
        'Fix the sink',
        'Plumbing',
        'Lita, Tayabas City',
        canApply: false,
        application: {
          'id': 9,
          'job_id': 53,
          'job_title': 'Fix the sink',
          'job_type': 'Plumbing',
          'status': 'pending',
        },
      ),
    ];
    final jobQueries = <Map<String, String>>[];
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/jobs/')) {
          jobQueries.add(request.url.queryParameters);
          return _json(jobs);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    // Every job is fetched once; the filters work on the phone, by the
    // exact type (the server's filter matched part of the name).
    expect(jobQueries.last.containsKey('job_type'), isFalse);
    expect(find.text('2'), findsWidgets);
    expect(find.text('jobs you can apply to'), findsOneWidget);
    expect(find.text('1 already applied'), findsOneWidget);
    // The place without "Tayabas City", and the distance even when the
    // road distance isn't known.
    expect(find.text('Isabang'), findsOneWidget);
    expect(find.text('Calumpang, Barangay Calumpang'), findsOneWidget);
    expect(find.text('· Road distance unavailable'), findsWidgets);
    expect(find.text('· Within 1 km'), findsOneWidget);
    expect(find.text('Applied'), findsOneWidget);
    // No Filter button: Clear, off until something is chosen.
    expect(find.text('Filter'), findsNothing);
    final clear = find.widgetWithText(OutlinedButton, 'Clear');
    expect(tester.widget<OutlinedButton>(clear).onPressed, isNull);

    // "Cleaning" is not in the skill list but a job uses it, so it can be
    // chosen, and it doesn't bring House Cleaning with it.
    await tester.tap(find.text('All Types'));
    await tester.pumpAndSettle();
    // It comes after the skill list, at the end of the menu, which builds
    // its items as it scrolls.
    final cleaningOption = find.text('Cleaning').last;
    await tester.scrollUntilVisible(
      find.descendant(
        of: find.byType(Scrollable).last,
        matching: find.text('Cleaning'),
      ),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(cleaningOption);
    await tester.pumpAndSettle();
    expect(find.text('Weekend cleaning'), findsOneWidget);
    expect(find.text('House job'), findsNothing);
    expect(find.text('Fix the sink'), findsNothing);

    // Clear brings every job back.
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text('House job'), findsOneWidget);
    expect(find.text('All Types'), findsOneWidget);

    // The barangay filter works as it is typed.
    await tester.enterText(
      find.descendant(
        of: find.ancestor(
          of: find.text('e.g. Lita'),
          matching: find.byType(TextField),
        ),
        matching: find.byType(EditableText),
      ),
      'lit',
    );
    await tester.pumpAndSettle();
    expect(find.text('Fix the sink'), findsOneWidget);
    expect(find.text('Weekend cleaning'), findsNothing);
    expect(find.text('0'), findsWidgets);
  });

  testWidgets('a Dashboard category outside the skill list opens Find Jobs '
      'filtered to it', (tester) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    // "Cleaning" isn't in the skill list; its View All used to hand Find
    // Jobs a type its filter menu didn't have.
    final card = find
        .ancestor(of: find.text('Cleaning'), matching: find.byType(Row))
        .first;
    await tester.tap(
      find.descendant(of: card, matching: find.text('View All')),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Filter by Job Type'), findsOneWidget);
    expect(find.text('House cleaning'), findsWidgets);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Clear'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('applying from Find Jobs asks first, with no note box', (
    tester,
  ) async {
    final applied = <String>[];
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/apply/')) {
          applied.add('${request.url.path} ${request.body}');
          return _json({'id': 1}, 201);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    final apply = find.widgetWithText(FilledButton, 'Apply Now').first;
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    // A plain question: the household is told at once, and no household
    // ever saw the note the old box asked for.
    expect(find.text('Apply to House cleaning?'), findsOneWidget);
    expect(find.text('The household will be notified.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(applied, isEmpty);

    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Apply Now'),
      ),
    );
    await tester.pumpAndSettle();
    expect(applied, hasLength(1));
    expect(applied.single, contains('/apply/'));
    expect(find.text('Application sent to the household.'), findsOneWidget);
  });

  testWidgets('worker My Applications lists like the web and filters at once', (
    tester,
  ) async {
    Map<String, dynamic> application(
      int id,
      String title,
      String status,
      String label, {
      bool invited = false,
      bool canWithdraw = false,
    }) => {
      'id': id,
      'job_id': id + 100,
      'job_title': title,
      'job_type': 'House Cleaning',
      'job_status': 'open',
      'job_schedule_type': 'Part-Time',
      'job_start_date': '2026-12-12',
      'job_end_date': '2026-12-13',
      'job_description': title,
      'household_username': 'maria',
      'household_name': 'Maria Santos',
      'location_label': 'Isabang, Tayabas City',
      'service_rate': '450.00',
      'rate_type_label': 'Per Day',
      'status': status,
      'status_label': label,
      'invited': invited,
      'can_withdraw': canWithdraw,
      'applied_at': '2026-12-03T02:37:00+08:00',
    };
    var applications = [
      application(
        1,
        'Clean the windows',
        'pending',
        'Pending',
        canWithdraw: true,
      ),
      application(
        2,
        'Mop the floors',
        'hire_requested',
        'Hire request received',
        invited: true,
      ),
      application(3, 'Fix the sink', 'rejected', 'Rejected'),
    ];
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/jobs/applications/')) {
          return _json(applications);
        }
        return _workerResponses(request);
      }),
    );
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'My Applications');
    await tester.pumpAndSettle();

    // No Filter button: it only reloaded the list.
    expect(find.text('Filter'), findsNothing);
    expect(find.text('Showing 3 of 3'), findsOneWidget);
    // The web's short phone card: icon lines instead of a label column,
    // the place without "Tayabas City", and an invitation marked as one.
    expect(find.text('HOUSEHOLD'), findsNothing);
    expect(find.byIcon(Icons.home_outlined), findsNWidgets(3));
    expect(find.text('Isabang'), findsNWidgets(3));
    expect(find.text('Invited December 3, 2026 at 2:37 AM'), findsOneWidget);
    expect(find.text('Applied December 3, 2026 at 2:37 AM'), findsNWidgets(2));
    // The description isn't repeated when it says the same as the title.
    expect(find.text('Clean the windows'), findsOneWidget);
    expect(find.text('Withdraw'), findsOneWidget);

    // Picking a status filters straight away.
    await tester.tap(find.text('All Status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rejected').last);
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 3'), findsOneWidget);
    expect(find.text('Fix the sink'), findsOneWidget);
    expect(find.text('Mop the floors'), findsNothing);

    // Withdraw asks first.
    await tester.tap(find.text('Rejected').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Status').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(
      find.text('Withdraw your application for Clean the windows?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep application'));
    await tester.pumpAndSettle();

    // None at all: the web's sentence.
    applications = [];
    await tester.pumpWidget(
      MaterialApp(
        home: WorkerHomeScreen(key: UniqueKey(), onLogout: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'My Applications');
    await tester.pumpAndSettle();
    expect(find.text('No applications yet.'), findsOneWidget);
    expect(find.text('Showing 0 of 0'), findsOneWidget);
  });

  testWidgets('household notifications page is laid out as on the web', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(MockClient(_householdResponses));

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    // The page's own tools, none in the top bar (the web has none there).
    expect(find.byTooltip('Filter notifications by date'), findsNothing);
    expect(find.byTooltip('Notification actions'), findsNothing);
    expect(find.text('Filter Date'), findsOneWidget);
    expect(find.text('mm/dd/yyyy'), findsOneWidget);
    expect(find.text('No notifications found'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    final dateBox = find.semantics.byLabel('Filter Date, no date chosen');
    expect(dateBox, findsOne);
    expect(
      dateBox.evaluate().single,
      isSemantics(isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(dateBox);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(
      find.text(
        'There are no applications or updates for this household account '
        'yet.',
      ),
      findsOneWidget,
    );
    // Nothing unread: no count and "Mark all as read" is off.
    final markAll = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Mark all as read'),
    );
    expect(markAll.onPressed, isNull);
  });

  testWidgets('household notifications open where the web sends them', (
    tester,
  ) async {
    final now = DateTime.now();
    final read = <String>[];
    final deleted = <String>[];
    var readAll = 0;
    var notifications = [
      {
        'id': 31,
        'title': 'New review',
        'message': 'Ana Reyes rated you 5 stars.',
        'notification_type': 'review',
        'is_read': false,
        'related_job_id': null,
        'action_type': '',
        'action_url': '',
        'created_at': now
            .subtract(const Duration(seconds: 2))
            .toUtc()
            .toIso8601String(),
      },
      {
        'id': 32,
        'title': 'New application',
        'message': 'Ana Reyes applied to Weekend house cleaning.',
        'notification_type': 'application',
        'is_read': false,
        'related_job_id': 8,
        'action_type': 'job_detail',
        'action_url': '',
        'created_at': now
            .subtract(const Duration(seconds: 5))
            .toUtc()
            .toIso8601String(),
      },
      {
        'id': 33,
        'title': 'Verification approved',
        'message': 'Your household account is now Verified.',
        'notification_type': 'verification',
        'is_read': true,
        'related_job_id': null,
        'action_type': '',
        'action_url': '',
        'created_at': '2026-06-09T10:01:00+08:00',
      },
    ];
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        final readMatch = RegExp(
          r'/notifications/(\d+)/read/$',
        ).firstMatch(path);
        if (readMatch != null) {
          read.add(readMatch.group(1)!);
          return _json({});
        }
        if (path.endsWith('/notifications/read-all/')) {
          readAll += 1;
          return _json({'updated': 2});
        }
        final deleteMatch = RegExp(r'/notifications/(\d+)/$').firstMatch(path);
        if (deleteMatch != null && request.method == 'DELETE') {
          deleted.add(deleteMatch.group(1)!);
          notifications = notifications
              .where((item) => '${item['id']}' != deleteMatch.group(1))
              .toList();
          return http.Response('', 204);
        }
        if (path.endsWith('/notifications/unread-count/')) {
          return _json({'unread': 2});
        }
        if (path.endsWith('/notifications/')) return _json(notifications);
        if (path.endsWith('/reviews/')) return _json([]);
        return _householdResponses(request);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    Future<void> openNotifications() async {
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
    }

    await openNotifications();

    // Unread count by the title, Today/Earlier groups, a "New" tag on the
    // unread ones, and the full date only under Earlier.
    expect(find.text('2'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('EARLIER'), findsOneWidget);
    expect(find.text('New'), findsNWidgets(2));
    expect(find.text('Jun 9, 2026 · 10:01 AM'), findsOneWidget);

    // The ⋮ menu: Mark as read only while unread, and Delete.
    await tester.tap(find.byTooltip('Actions for New review'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as read'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Mark as read'));
    await tester.pumpAndSettle();
    expect(read, ['31']);

    await tester.ensureVisible(
      find.byTooltip('Actions for Verification approved'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions for Verification approved'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as read'), findsNothing);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this notification?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(deleted, ['33']);
    expect(find.text('Verification approved'), findsNothing);

    // The date filter: today's date keeps today's, Clear brings back all.
    await tester.ensureVisible(find.text('mm/dd/yyyy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mm/dd/yyyy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('mm/dd/yyyy'), findsNothing);
    expect(find.text('New application'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('mm/dd/yyyy'), findsOneWidget);

    // One request marks them all read.
    await tester.ensureVisible(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    expect(readAll, 1);

    // A job's notification opens the Dashboard, where its card is.
    await tester.ensureVisible(find.text('New application'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New application'));
    await tester.pumpAndSettle();
    expect(read.last, '32');
    expect(find.textContaining('Welcome'), findsOneWidget);

    // A worker's review opens My Profile on Feedback & Reviews.
    await openNotifications();
    await tester.ensureVisible(find.text('New review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New review'));
    await tester.pumpAndSettle();
    expect(find.text('Feedback from Workers'), findsWidgets);
  });

  testWidgets('worker bottom navigation does not pop back to the launcher', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => FilledButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WorkerHomeScreen(onLogout: () {}),
                    ),
                  );
                },
                child: const Text('Open Worker'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Worker'));
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'Find Jobs');
    await tester.pumpAndSettle();

    expect(find.text('Open Worker'), findsNothing);
    expect(find.text('Filter by Job Type'), findsOneWidget);
  });

  testWidgets('household bottom navigation does not pop back to the launcher', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(MockClient(_householdResponses));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => FilledButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HouseholdHomeScreen(onLogout: () {}),
                    ),
                  );
                },
                child: const Text('Open Household'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Household'));
    await tester.pumpAndSettle();
    await _openDashboardPage(tester, 'My Jobs');
    await tester.pumpAndSettle();

    expect(find.text('Open Household'), findsNothing);
    expect(find.text('My Jobs'), findsOneWidget);
  });

  testWidgets('an expired session returns the user to the landing page', (
    tester,
  ) async {
    await SessionStorage.save(
      AuthSession(accessToken: _tokenExpiringTomorrow(), role: 'worker'),
    );
    GawaGoApi.setClient(MockClient(_workerResponses));

    await tester.pumpWidget(const GawaGoApp());
    await tester.pumpAndSettle();
    expect(find.text('OPEN JOBS'), findsOneWidget);

    await SessionStorage.expire();
    await tester.pumpAndSettle();

    expect(find.text('OPEN JOBS LIVE'), findsOneWidget);
    expect(
      find.text('Your session expired. Please log in again.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a completed job reads Completed, not Hired, on My Applications',
    (tester) async {
      // Regression test for the mobile/web status-label mismatch: mobile
      // used to hardcode job_status == 'completed' -> 'Hired' regardless of
      // the application's real status. The backend now sends status_label
      // (apps/jobs/statuses.py) and the widget must prefer it.
      await SessionStorage.save(
        const AuthSession(accessToken: 'worker-token', role: 'worker'),
      );
      GawaGoApi.setClient(MockClient(_completedApplicationResponses));

      await tester.pumpWidget(
        MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      await _openWorkerPage(tester, 'My Applications');
      await tester.pumpAndSettle();

      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Hired'), findsNothing);
    },
  );

  testWidgets(
    'worker My Jobs splits active work from finished history, matching web',
    (tester) async {
      // The dedicated My Jobs tab (In Progress / Completed) exists on mobile
      // too. The household marks a job done, so an active job tells the
      // worker that instead of offering a button.
      await SessionStorage.save(
        const AuthSession(accessToken: 'worker-token', role: 'worker'),
      );
      GawaGoApi.setClient(MockClient(_myJobsResponses));

      await tester.pumpWidget(
        MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();

      await _openWorkerPage(tester, 'My Jobs');
      await tester.pumpAndSettle();

      expect(find.text('CURRENT JOBS · 2'), findsOneWidget);
      expect(find.text('Live-in Helper'), findsOneWidget);
      expect(
        find.text(
          'The last day was Nov 9, 2026. Maria Household still needs to mark '
          "this job done. If they haven't, you can take other jobs again from "
          'Nov 13, 2026.',
        ),
        findsOneWidget,
      );
      expect(find.text('Active House Cleaning'), findsOneWidget);
      expect(
        find.text(
          'Maria Household will mark this job as done when the work is finished.',
        ),
        findsOneWidget,
      );
      expect(find.text('Mark job as complete'), findsNothing);
      // The finished section sits below the current jobs.
      await tester.scrollUntilVisible(
        find.text('Rating received: 4.5 / 5'),
        300,
        scrollable: find
            .ancestor(
              of: find.text('Active House Cleaning'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('COMPLETED · 1'), findsOneWidget);
      expect(find.text('Finished House Cleaning'), findsOneWidget);
      expect(find.text('Rating received: 4.5 / 5'), findsOneWidget);
    },
  );

  testWidgets(
    'worker My Jobs reads like the web and rates a household with stars only',
    (tester) async {
      await SessionStorage.save(
        const AuthSession(accessToken: 'worker-token', role: 'worker'),
      );
      final posts = <http.Request>[];
      GawaGoApi.setClient(
        MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path.endsWith('/reviews/')) {
            posts.add(request);
            return _json({'id': 40}, 201);
          }
          if (path.endsWith('/jobs/applications/')) {
            return _json([
              {
                'id': 2,
                'job_id': 9,
                'job_title': 'Finished House Cleaning',
                'job_type': 'Cleaning',
                'job_status': 'completed',
                'job_start_date': '2026-06-08',
                'job_end_date': '2026-06-08',
                'job_completed_at': '2026-06-09T18:30:00+08:00',
                'household_username': 'maria',
                'household_name': 'Maria Household',
                'location_label': 'Isabang, Tayabas City, Quezon',
                'service_rate': '650.00',
                'job_rate_type_label': 'Per Day',
                'status': 'completed',
                'status_stage': 'completed',
                'status_label': 'Completed',
                // Rated once the review went in.
                'can_review': posts.isEmpty,
                'note': '',
                'applied_at': '2026-05-01T10:00:00+08:00',
              },
            ]);
          }
          return _myJobsResponses(request);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
      );
      await tester.pumpAndSettle();
      await _openWorkerPage(tester, 'My Jobs');
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The work you were hired for, and everything you have finished.',
        ),
        findsOneWidget,
      );
      expect(find.text('CURRENT JOBS · 0'), findsOneWidget);
      expect(find.text('COMPLETED · 1'), findsOneWidget);
      // The day the household marked it done, from the server.
      expect(find.text('Completed Jun 9, 2026'), findsOneWidget);
      // The household as the web shows it: two letters, the place without
      // the city.
      expect(find.text('MA'), findsOneWidget);
      expect(find.text('Isabang'), findsOneWidget);
      expect(find.text('PHP 650.00 / day'), findsOneWidget);
      expect(find.text('Rating received: 4.5 / 5'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'View job'), findsOneWidget);

      final rate = find.widgetWithText(FilledButton, 'Rate household');
      await tester.ensureVisible(rate);
      await tester.pumpAndSettle();
      await tester.tap(rate);
      await tester.pumpAndSettle();

      expect(find.text('RATE HOUSEHOLD'), findsOneWidget);
      expect(
        find.text(
          'For Finished House Cleaning. The household sees your rating '
          'without your name.',
        ),
        findsOneWidget,
      );
      // The worker metrics don't describe a household.
      expect(find.text('Punctuality'), findsNothing);
      expect(find.text('Tap a star to rate'), findsOneWidget);
      final send = find.widgetWithText(FilledButton, 'Send rating');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      await tester.tap(find.byIcon(Icons.star_rounded).at(3));
      await tester.pump();
      expect(find.text('4/5'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(TextField),
        ),
        '  Kind and clear.  ',
      );
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(posts, hasLength(1));
      expect(jsonDecode(posts.single.body), {
        'target_username': 'maria',
        'job_id': 9,
        'job_title': 'Finished House Cleaning',
        'rating': 4.0,
        'feedback': 'Kind and clear.',
      });
      expect(
        find.text('Thanks. Your rating was sent to the household anonymously.'),
        findsOneWidget,
      );
      expect(find.text('You rated this household.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Rate household'), findsNothing);
    },
  );

  testWidgets('an empty My Jobs links to Find Jobs, as the web does', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/jobs/applications/')) {
          return _json([]);
        }
        return _myJobsResponses(request);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await _openWorkerPage(tester, 'My Jobs');
    await tester.pumpAndSettle();

    expect(find.text('CURRENT JOBS · 0'), findsOneWidget);
    expect(
      find.textContaining(
        'No active jobs right now. Find work to get started.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.text('COMPLETED · 0'), findsOneWidget);
    expect(find.text('Your finished jobs will appear here.'), findsOneWidget);

    await tester.tapOnText(find.textRange.ofSubstring('Find work'));
    await tester.pumpAndSettle();
    expect(find.text('Find Jobs for Me'), findsOneWidget);
  });
}

Future<void> _openWorkerPage(WidgetTester tester, String label) async {
  await _openDashboardPage(tester, label);
}

/// Household and worker drawers match the web sidebar: Change Password is a
/// My Profile tab, not a menu item. The menu scrolls to its end first, since
/// the list builds lazily and an unbuilt item would pass unnoticed.
Future<void> _expectNoChangePasswordInDrawer(
  WidgetTester tester,
  Finder drawer,
) async {
  await tester.drag(
    find.descendant(of: drawer, matching: find.byType(Scrollable)).first,
    const Offset(0, -2000),
  );
  await tester.pumpAndSettle();
  expect(
    find.descendant(of: drawer, matching: find.text('My Profile')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: drawer, matching: find.text('Change Password')),
    findsNothing,
  );
}

Future<http.Response> _householdProfileResponses(
  http.Request request,
  List<Map<String, dynamic>> patches,
) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/')) {
    if (request.method == 'PATCH') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      patches.add(body);
      return _json({'detail': 'Profile updated.', 'access': 'fresh-token'});
    }
    return _json({
      'user': {
        'username': 'juan',
        'email': 'juan@example.com',
        'first_name': 'Juan',
        'last_name': 'Cruz',
      },
      'profile': {
        'phone': '9248273643',
        'location_label': 'Isabang, Tayabas',
        'latitude': '13.9623',
        'longitude': '121.5633',
        'verification_status': 'verified',
      },
    });
  }
  return _householdDashboardResponses(request);
}

Future<void> _openDashboardPage(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Open navigation menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<http.Response> _workerResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/')) {
    return _json({
      'user': {
        'username': 'juan',
        'email': 'juan@example.com',
        'first_name': 'Juan',
        'last_name': 'Worker',
      },
      'profile': {
        'phone': '09123456789',
        'bio': 'Cleaner',
        'skills': ['Cleaning'],
        'hourly_rate': '100.00',
        'daily_rate': '800.00',
        'years_experience': 2,
        'location_label': 'Tayabas City',
        'verification_status': 'verified',
        'display_rating': 'No ratings yet',
      },
    });
  }
  if (path.endsWith('/jobs/applications/')) {
    return _json([
      {
        'id': 1,
        'job_id': 8,
        'job_title': 'House cleaning',
        'job_type': 'Cleaning',
        'status': 'accepted',
        'note': '',
        'applied_at': '2026-06-09T10:00:00+08:00',
      },
    ]);
  }
  if (path.endsWith('/jobs/')) {
    return _json([
      {
        'id': 8,
        'title': 'House cleaning',
        'household_username': 'maria',
        'household_name': 'Maria Household',
        'household_verification_status': 'verified',
        'job_type': 'Cleaning',
        'required_skill': 'Cleaning',
        'schedule': 'June 12, 2026 at 9:00 AM',
        'schedule_type': 'One-Time',
        'job_start_date': '2026-06-12',
        'job_end_date': '2026-06-12',
        'estimated_working_days': 1,
        'description': 'Clean the living room.',
        'location_label': 'Tayabas City',
        'service_rate': '500.00',
        'status': 'open',
        'route_distance_km': 2.4,
        'route_points': [],
        'can_apply': true,
        'can_accept_hire_request': false,
        'can_request_completion': false,
        'can_review': false,
      },
    ]);
  }
  if (path.endsWith('/notifications/unread-count/')) {
    return _json({'unread': 1});
  }
  if (path.endsWith('/notifications/')) {
    return _json([
      {
        'id': 2,
        'title': 'Application accepted',
        'message': 'Review the household request.',
        'notification_type': 'hiring',
        'is_read': false,
        'requires_action': true,
        'related_job_id': null,
        'related_application_id': 1,
        'actor_username': 'maria',
        'action_type': 'hire_request',
        'action_url': '/worker/jobs/8',
        'created_at': '2026-06-09T10:01:00+08:00',
      },
    ]);
  }
  if (path.endsWith('/jobs/8/')) {
    return _json({
      'id': 8,
      'title': 'House cleaning',
      'household_username': 'maria',
      'household_name': 'Maria Household',
      'job_type': 'Cleaning',
      'required_skill': 'Cleaning',
      'schedule': 'June 12, 2026 at 9:00 AM',
      'schedule_type': 'Full-Time',
      'job_start_date': '2026-06-12',
      'job_end_date': '2026-06-15',
      'estimated_working_days': 3,
      'hired_count': 0,
      'workers_needed': 2,
      'description': 'Clean the living room.',
      'location_label': 'Tayabas City',
      'service_rate': '500.00',
      'status': 'open',
      'route_points': [],
      'images': [],
      'can_apply': false,
      'can_accept_hire_request': true,
      'can_request_completion': false,
      'can_review': false,
      'current_worker_application': {
        'id': 1,
        'job_id': 8,
        'job_title': 'House cleaning',
        'job_type': 'Cleaning',
        'status': 'hire_requested',
      },
    });
  }
  if (path.endsWith('/notifications/2/read/')) {
    return _json({});
  }
  if (path.endsWith('/reviews/')) {
    final given = request.url.queryParameters['author_username'] == 'juan';
    return _json([
      {
        'id': given ? 6 : 5,
        'author_username': given ? 'juan' : 'maria',
        'author_name': given ? 'Juan Worker' : 'Maria Household',
        'target_username': given ? 'maria' : 'juan',
        'target_name': given ? 'Maria Household' : 'Juan Worker',
        'job': 8,
        'job_title': 'House cleaning',
        'rating': given ? '4.0' : '5.0',
        'feedback': given ? 'Helpful household.' : 'Excellent cleaning.',
        'created_at': '2026-06-10T09:30:00+08:00',
      },
    ]);
  }
  return _json({});
}

Future<http.Response> _householdResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/')) {
    return _json({
      'user': {
        'username': 'maria',
        'email': 'maria@example.com',
        'first_name': 'Maria',
        'last_name': 'Household',
      },
      'profile': {
        'phone': '09987654321',
        'location_label': 'Tayabas City',
        'verification_status': 'unverified',
      },
    });
  }
  if (path.endsWith('/jobs/') || path.endsWith('/notifications/')) {
    return _json([]);
  }
  return _json({});
}

Future<http.Response> _householdDashboardResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/notifications/')) {
    return _json([]);
  }
  if (path.endsWith('/reviews/')) {
    return _json([]);
  }
  if (path.endsWith('/accounts/me/')) {
    return _json({
      'user': {
        'username': 'juan',
        'email': '',
        'first_name': 'juan',
        'last_name': 'dela cruz',
      },
      'profile': {
        'phone': '',
        'location_label': 'Mainit',
        'verification_status': 'verified',
      },
    });
  }
  if (path.endsWith('/jobs/')) {
    return _json([
      {
        'id': 13,
        'household_username': 'juan',
        'title': 'Driver',
        'job_type': 'Other',
        'required_skill': 'Other',
        'schedule': '',
        'description': '',
        'location_label': 'Calumpang',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '200.00',
        'workers_needed': 1,
        'hired_count': 0,
        'status': 'cancelled',
        'can_review': false,
        'applications': [],
        'images': [],
      },
      {
        'id': 12,
        'household_username': 'juan',
        'title': 'laundry',
        'job_type': 'Laundry',
        'required_skill': 'Laundry',
        'schedule': 'June 12, 2026 at 10:00 AM',
        'description': '',
        'location_label': 'Route 605',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '0.00',
        'workers_needed': 1,
        'hired_count': 1,
        'status': 'completed',
        'can_review': false,
        'applications': [
          {
            'id': 31,
            'worker_username': 'israel',
            'worker_name': 'Israel Cruz',
            'status': 'completed',
          },
        ],
        'images': [],
      },
      {
        'id': 11,
        'household_username': 'juan',
        'title': 'cleaner',
        'job_type': 'House Cleaning',
        'required_skill': 'House Cleaning',
        'schedule': '',
        'description': '',
        'location_label': 'Tayabas Bypass Road',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '300.00',
        'workers_needed': 1,
        'hired_count': 0,
        'status': 'cancelled',
        'can_review': false,
        'applications': [],
        'images': [],
      },
    ]);
  }
  return _json({});
}

Future<http.Response> _openingsLeftResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/jobs/')) {
    return _json([
      {
        'id': 21,
        'household_username': 'juan',
        'title': 'Aircon repair',
        'job_type': 'Aircon Repair',
        'required_skill': 'Aircon Repair',
        'schedule': '',
        'description': '',
        'location_label': 'Calumpang',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '600.00',
        'workers_needed': 3,
        'hired_count': 1,
        'status': 'assigned',
        'can_review': false,
        'applications': [
          {
            'id': 41,
            'worker_username': 'louise',
            'worker_name': 'Louise Reyes',
            'status': 'hired',
          },
          {
            'id': 42,
            'worker_username': 'mery',
            'worker_name': 'Mery Santos',
            'status': 'pending',
          },
        ],
        'images': [],
      },
    ]);
  }
  return _householdDashboardResponses(request);
}

Future<http.Response> _scanFixResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/jobs/')) {
    return _json([
      {
        'id': 31,
        'household_username': 'juan',
        'title': 'Aircon repair',
        'job_type': 'Aircon Repair',
        'required_skill': 'Aircon Repair',
        'schedule': '',
        'description': '',
        'location_label': 'Calumpang',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '600.00',
        'workers_needed': 3,
        'hired_count': 2,
        'status': 'assigned',
        'can_review': false,
        'applications': [
          {
            'id': 51,
            'worker_username': 'louise',
            'worker_name': 'Louise Reyes',
            'status': 'hired',
          },
          {
            'id': 52,
            'worker_username': 'mery',
            'worker_name': 'Mery Santos',
            'status': 'hired',
          },
        ],
        'images': [],
      },
      {
        'id': 32,
        'household_username': 'juan',
        'title': 'Window washing',
        'job_type': 'House Cleaning',
        'required_skill': 'House Cleaning',
        'schedule': '',
        'description': '',
        'location_label': 'Calumpang',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '500.00',
        'workers_needed': 1,
        'hired_count': 0,
        'status': 'open',
        'job_start_date': '2026-10-20',
        'job_end_date': '2026-10-20',
        'expired_note':
            'This job was set for Tue, Oct 20, 2026. Workers no longer see it. '
            'Edit the dates to post it again, or cancel it.',
        'can_review': false,
        'applications': [],
        'images': [],
      },
      {
        'id': 33,
        'household_username': 'juan',
        'title': 'Gardening',
        'job_type': 'Gardening',
        'required_skill': 'Gardening',
        'schedule': '',
        'description': '',
        'location_label': 'Alitao',
        'latitude': 13.95,
        'longitude': 121.59,
        'service_rate': '300.00',
        'workers_needed': 1,
        'hired_count': 1,
        'status': 'assigned',
        'status_stage': 'awaiting_mark_done',
        'status_label': 'Waiting to be marked done',
        'job_start_date': '2026-11-08',
        'job_end_date': '2026-11-09',
        'can_mark_done': true,
        'can_review': false,
        'applications': [
          {
            'id': 53,
            'worker_username': 'pedro',
            'worker_name': 'Pedro Cruz',
            'worker_verification_status': 'verified',
            'worker_available': false,
            'status': 'hired',
          },
        ],
        'images': [],
      },
    ]);
  }
  return _householdDashboardResponses(request);
}

Future<http.Response> _completedApplicationResponses(
  http.Request request,
) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/')) {
    return _json({
      'user': {
        'username': 'juan',
        'email': 'juan@example.com',
        'first_name': 'Juan',
        'last_name': 'Worker',
      },
      'profile': {
        'phone': '09123456789',
        'bio': 'Cleaner',
        'skills': ['Cleaning'],
        'hourly_rate': '100.00',
        'daily_rate': '800.00',
        'years_experience': 2,
        'location_label': 'Tayabas City',
        'verification_status': 'verified',
        'display_rating': 'No ratings yet',
      },
    });
  }
  if (path.endsWith('/jobs/applications/')) {
    // Mirrors what apps/jobs/serializers.py actually returns for a hired
    // application whose job has been confirmed complete: status_stage/
    // status_label are the single source of truth the client must render.
    return _json([
      {
        'id': 1,
        'job_id': 8,
        'job_title': 'House cleaning',
        'job_type': 'Cleaning',
        'job_status': 'completed',
        'status': 'completed',
        'status_stage': 'completed',
        'status_label': 'Completed',
        'note': '',
        'applied_at': '2026-06-09T10:00:00+08:00',
      },
    ]);
  }
  if (path.endsWith('/jobs/') || path.endsWith('/notifications/')) {
    return _json([]);
  }
  return _json({});
}

Future<http.Response> _myJobsResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/')) {
    return _json({
      'user': {
        'username': 'juan',
        'email': 'juan@example.com',
        'first_name': 'Juan',
        'last_name': 'Worker',
      },
      'profile': {
        'phone': '09123456789',
        'bio': 'Cleaner',
        'skills': ['Cleaning'],
        'hourly_rate': '100.00',
        'daily_rate': '800.00',
        'years_experience': 2,
        'location_label': 'Tayabas City',
        'verification_status': 'verified',
        'display_rating': 'No ratings yet',
      },
    });
  }
  if (path.endsWith('/jobs/applications/')) {
    return _json([
      {
        'id': 1,
        'job_id': 8,
        'job_title': 'Active House Cleaning',
        'job_type': 'Cleaning',
        'job_status': 'assigned',
        'household_username': 'maria',
        'household_name': 'Maria Household',
        'location_label': 'Tayabas City',
        'service_rate': '700.00',
        'status': 'hired',
        'status_stage': 'in_progress',
        'status_label': 'In progress',
        'can_request_completion': true,
        'note': '',
        'applied_at': '2026-06-09T10:00:00+08:00',
      },
      {
        // Hired, past its last day: still the worker's until the household
        // marks it done.
        'id': 3,
        'job_id': 10,
        'job_title': 'Live-in Helper',
        'job_type': 'Cleaning',
        'job_status': 'assigned',
        'job_schedule_type': 'Full-Time',
        'job_start_date': '2026-10-20',
        'job_end_date': '2026-11-09',
        'household_username': 'maria',
        'household_name': 'Maria Household',
        'location_label': 'Tayabas City',
        'service_rate': '550.00',
        'status': 'hired',
        'status_stage': 'awaiting_mark_done',
        'status_label': 'Waiting to be marked done',
        'hold_free_from': '2026-11-13',
        'can_request_completion': false,
        'note': '',
        'applied_at': '2026-10-01T10:00:00+08:00',
      },
      {
        'id': 2,
        'job_id': 9,
        'job_title': 'Finished House Cleaning',
        'job_type': 'Cleaning',
        'job_status': 'completed',
        'household_username': 'maria',
        'household_name': 'Maria Household',
        'location_label': 'Tayabas City',
        'service_rate': '650.00',
        'status': 'completed',
        'status_stage': 'completed',
        'status_label': 'Completed',
        'can_request_completion': false,
        'note': '',
        'applied_at': '2026-05-01T10:00:00+08:00',
      },
    ]);
  }
  if (path.endsWith('/reviews/')) {
    return _json([
      {
        'id': 5,
        'author_username': 'maria',
        'author_name': 'Maria Household',
        'target_username': 'juan',
        'target_name': 'Juan Worker',
        'job': 9,
        'job_title': 'Finished House Cleaning',
        'rating': '4.5',
        'feedback': 'Great work.',
        'created_at': '2026-06-10T09:30:00+08:00',
      },
    ]);
  }
  if (path.endsWith('/jobs/') || path.endsWith('/notifications/')) {
    return _json([]);
  }
  return _json({});
}

http.Response _json(Object body, [int status = 200]) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );
}

String _tokenExpiringTomorrow() {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256'})));
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'exp':
            DateTime.now()
                .add(const Duration(days: 1))
                .millisecondsSinceEpoch ~/
            1000,
      }),
    ),
  );
  return '$header.$payload.signature';
}

// The household's matched-workers List View has the map's filters too: Match
// / Non-match narrow the list and the search radius sits above it, so the
// list can be widened without the map (user feedback 2026-12-14).
Future<http.Response> _matchFilterResponses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/matching/recommended-workers/')) {
    Map<String, dynamic> worker(int id, String name, bool matches) => {
      'worker_id': id,
      'worker_username': 'w$id',
      'worker_name': name,
      'worker_location_label': 'Anos',
      'skills': [matches ? 'House Cleaning' : 'Plumbing'],
      'matches_skill': matches,
      'exact_skill_match': matches,
      'verification_status': 'verified',
      'distance_label': 'Within 1 km',
      'distance_km': 0.5,
      'ai_score': matches ? 0.72 : 0.4,
      'worker_rate': '500.00',
      'worker_rate_label': 'PHP 500.00 / Per Day',
    };
    return _json({
      'results': [
        worker(1, 'Ana Match', true),
        worker(2, 'Ben Other', false),
        worker(3, 'Cora Other', false),
      ],
    });
  }
  if (path.endsWith('/jobs/')) {
    return _json([
      {
        'id': 51,
        'household_username': 'juan',
        'title': 'Weekly cleaning',
        'job_type': 'House Cleaning',
        'required_skill': 'House Cleaning',
        'schedule': '',
        'description': '',
        'location_label': 'Anos',
        'latitude': 14.02,
        'longitude': 121.59,
        'service_rate': '600.00',
        'workers_needed': 1,
        'hired_count': 0,
        'status': 'open',
        'geographic_boundary': '1km',
        'job_start_date': '2030-01-10',
        'job_end_date': '2030-01-10',
        'can_review': false,
        'applications': [],
        'images': [],
      },
    ]);
  }
  return _householdDashboardResponses(request);
}

void _matchFilterTests() {
  testWidgets('matched-workers List View filters Match / Non-match', (
    tester,
  ) async {
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
    GawaGoApi.setClient(MockClient(_matchFilterResponses));
    // Tall enough for all three cards, since the list builds lazily.
    tester.view.physicalSize = const Size(412, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HouseholdHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();

    final browse = find.byKey(
      const ValueKey('household-dashboard-browse-workers'),
    );
    await tester.scrollUntilVisible(
      browse,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(browse);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 600));
    }

    // The filters sit above the list, with the counts.
    expect(find.text('Match'), findsOneWidget);
    expect(find.text('Non-match'), findsOneWidget);
    expect(find.byTooltip('Search radius, 1 km'), findsOneWidget);
    expect(find.text('Ana Match'), findsOneWidget);
    expect(find.text('Ben Other'), findsOneWidget);

    // Non-match off: only the worker with the job's skill is listed.
    await tester.tap(find.text('Non-match'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ana Match'), findsOneWidget);
    expect(find.text('Ben Other'), findsNothing);
    expect(find.text('Cora Other'), findsNothing);

    // The last one on can't be switched off.
    await tester.tap(find.text('Match'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ana Match'), findsOneWidget);

    // Swap: Non-match on, Match off.
    await tester.tap(find.text('Non-match'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Match'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ana Match'), findsNothing);
    expect(find.text('Ben Other'), findsOneWidget);
  });
}
