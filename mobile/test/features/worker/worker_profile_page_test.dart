import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/features/worker/presentation/worker_home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The worker's My Profile, driven through the real screen against a fake
/// API: what the form sends, what it refuses to send, the pin rules, and
/// the Skills & Portfolio tab's saves.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> writes;
  late Completer<void>? portfolioGate;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.clear();
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
    writes = [];
    portfolioGate = null;
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.method != 'GET') writes.add(request);
        if (request.url.path.endsWith('/accounts/me/portfolio/')) {
          await portfolioGate?.future;
        }
        return _responses(request);
      }),
    );
  });

  tearDown(GawaGoApi.resetClient);

  Future<void> openProfile(WidgetTester tester) async {
    // A phone's width, tall enough that the list builds the whole form.
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: WorkerHomeScreen(onLogout: () {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Profile').last);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder fieldIn(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextField),
  );

  List<http.Request> patchesTo(String path) => [
    for (final request in writes)
      if (request.method == 'PATCH' && request.url.path.endsWith(path)) request,
  ];

  testWidgets('reads the saved location apart and sends it back whole', (
    tester,
  ) async {
    await openProfile(tester);

    // "Anos, Tayabas City coordinates ..." is the barangay plus the street.
    expect(find.text('Anos'), findsWidgets);
    expect(
      find.text('Tayabas City coordinates 13.98337, 121.56527'),
      findsOneWidget,
    );
    expect(find.text('100.00'), findsNWidgets(2));
    expect(find.text('Save Changes'), findsNothing);

    await tapVisible(tester, find.text('Edit Profile'));
    await tester.enterText(fieldIn('worker-profile-hourly'), '150');
    await tapVisible(tester, find.text('Save Changes'));

    final sent = patchesTo('/accounts/me/');
    expect(sent, hasLength(1));
    final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
    expect(body['first_name'], 'Ana');
    expect(body['last_name'], 'Reyes');
    expect(body['email'], 'ana@example.com');
    expect(body['phone'], '9994417735');
    expect(body['hourly_rate'], '150');
    expect(body['daily_rate'], '100.00');
    expect(
      body['location_label'],
      'Anos, Tayabas City coordinates 13.98337, 121.56527',
    );
    expect(body['latitude'], closeTo(13.98337, 1e-6));
    expect(body['longitude'], closeTo(121.56527, 1e-6));
    // The skills save on their own tab; the form never resends them.
    expect(body.containsKey('skills'), isFalse);
    expect(body.containsKey('years_experience'), isFalse);
    expect(body.containsKey('current_password'), isFalse);
    expect(find.text('Worker profile updated.'), findsOneWidget);
  });

  testWidgets('a missing first name is caught before anything is sent', (
    tester,
  ) async {
    await openProfile(tester);
    await tapVisible(tester, find.text('Edit Profile'));
    await tester.enterText(find.widgetWithText(TextField, 'Ana'), '');
    await tapVisible(tester, find.text('Save Changes'));

    expect(find.text('Enter your first name.'), findsOneWidget);
    expect(patchesTo('/accounts/me/'), isEmpty);

    // Cancel puts the saved name back and locks the form.
    await tapVisible(tester, find.text('Cancel'));
    expect(find.widgetWithText(TextField, 'Ana'), findsOneWidget);
    expect(find.text('Save Changes'), findsNothing);
  });

  testWidgets('a new barangay needs a new pin, placed on the map', (
    tester,
  ) async {
    await openProfile(tester);
    await tapVisible(tester, find.text('Edit Profile'));

    // Picking from the list (the browser run taps the real menu).
    final barangay = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('worker-profile-barangay')),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    barangay.onChanged!('Baguio');
    await tester.pumpAndSettle();
    expect(find.text('Pin required'), findsOneWidget);

    await tapVisible(tester, find.text('Save Changes'));
    expect(
      find.text(
        'Pin where you live on the map, or use your current location. '
        'Households see your distance from this point.',
      ),
      findsOneWidget,
    );
    expect(patchesTo('/accounts/me/'), isEmpty);

    // The map moved to Baguio; pin its centre by hand.
    await tapVisible(tester, find.text('Pin on Map Manually'));
    expect(find.text('Tap the Map to Pin'), findsOneWidget);
    final map = find.byType(FlutterMap);
    await tester.ensureVisible(map);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(tester.getCenter(map));
    // The map waits out a possible double tap before it reports a tap.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.pumpAndSettle();
    expect(find.text('Location pinned'), findsOneWidget);

    await tapVisible(tester, find.text('Save Changes'));
    final body =
        jsonDecode(patchesTo('/accounts/me/').single.body)
            as Map<String, dynamic>;
    // The auto-filled street follows the pin; a typed one would stay.
    expect(
      body['location_label'],
      'Baguio, Tayabas City coordinates 14.02132, 121.58004',
    );
    expect(body['latitude'], closeTo(14.02132, 1e-4));
    expect(body['longitude'], closeTo(121.58004, 1e-4));
  });

  testWidgets(
    'skills wait for the portfolio instead of saying "Level not set"',
    (tester) async {
      portfolioGate = Completer<void>();
      await openProfile(tester);
      await tester.tap(find.text('Skills & Portfolio'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Level not set'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      portfolioGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Expert'), findsOneWidget);
      expect(find.text('Level not set'), findsOneWidget);
    },
  );

  testWidgets('a skill level saves, and Remove saves the shorter list', (
    tester,
  ) async {
    await openProfile(tester);
    await tester.tap(find.text('Skills & Portfolio'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Edit Skills & Portfolio'));

    await tapVisible(
      tester,
      find.byKey(const ValueKey('worker-skill-level-Childcare')),
    );
    await tester.tap(find.text('Beginner').last);
    await tester.pumpAndSettle();
    final level = patchesTo('/accounts/me/portfolio/skills/2/');
    expect(level, hasLength(1));
    expect(jsonDecode(level.single.body), {'proficiency': 'beginner'});

    await tapVisible(tester, find.text('Remove').last);
    expect(find.text('Remove Childcare?'), findsOneWidget);
    // The server keeps the level and ratings for a re-added skill.
    expect(
      find.text(
        'Matching stops using it. Its level and ratings come back if you '
        'add it again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    final skills = patchesTo('/accounts/me/');
    expect(skills, hasLength(1));
    expect(jsonDecode(skills.single.body), {
      'skills': ['House Cleaning'],
    });
  });

  testWidgets('editing a certificate without a new file sends only details', (
    tester,
  ) async {
    await openProfile(tester);
    await tester.tap(find.text('Skills & Portfolio'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Edit Skills & Portfolio'));
    await tapVisible(tester, find.text('Edit').first);
    expect(find.text('Edit Certificate'), findsOneWidget);

    await tester.enterText(fieldIn('certificate-name'), 'Housekeeping NC III');
    await tapVisible(tester, find.text('Save Certificate'));

    final sent = patchesTo('/accounts/me/portfolio/certifications/1/');
    expect(sent, hasLength(1));
    expect(sent.single.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(sent.single.body), {
      'certificate_name': 'Housekeeping NC III',
      'certificate_type': 'tesda',
      'issuer': 'TESDA',
      'issue_date': '2025-03-10',
      'expiry_date': '2030-03-10',
    });
    expect(find.text('Certification saved'), findsOneWidget);
  });

  testWidgets('fields and buttons are named for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openProfile(tester);

    // Each box carries its label, not just its value.
    expect(find.bySemanticsLabel(RegExp(r'^First Name')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^Hourly Rate \(PHP\)')),
      findsOneWidget,
    );

    await tester.tap(find.text('Skills & Portfolio'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Edit Skills & Portfolio'));
    expect(
      tester.getSemantics(find.text('Remove').first),
      isSemantics(
        label: 'Remove House Cleaning',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Edit').first),
      isSemantics(
        label: 'Edit Housekeeping NC II',
        isButton: true,
        hasTapAction: true,
      ),
    );

    // A file box still opens the picker from a screen reader.
    await tapVisible(tester, find.text('Edit').first);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('certificate-file'))),
      isSemantics(
        label: 'Certificate Image, Choose File, No file chosen',
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });
}

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _me({List<String>? skills}) => {
  'role': 'worker',
  'user': {
    'id': 2,
    'username': 'dash_w_ana',
    'email': 'ana@example.com',
    'first_name': 'Ana',
    'last_name': 'Reyes',
  },
  'profile': {
    'user_id': 2,
    'phone': '9994417735',
    'bio': '',
    'years_experience': 0,
    'skills': skills ?? ['House Cleaning', 'Childcare'],
    'hourly_rate': '100.00',
    'daily_rate': '100.00',
    'location_label': 'Anos, Tayabas City coordinates 13.98337, 121.56527',
    'latitude': 13.98337,
    'longitude': 121.56527,
    'verification_status': 'verified',
    'verification_stage': 'verified',
    'display_rating': 'No ratings yet',
    'completed_jobs': 0,
  },
};

Future<http.Response> _responses(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/accounts/me/portfolio/')) {
    return _json({
      'skills': [
        {
          'id': 1,
          'skill_name': 'House Cleaning',
          'proficiency': 'expert',
          'average_rating': null,
          'rating_count': 0,
        },
        {
          'id': 2,
          'skill_name': 'Childcare',
          'proficiency': '',
          'average_rating': null,
          'rating_count': 0,
        },
      ],
      'certifications': [
        {
          'id': 1,
          'certificate_type': 'tesda',
          'certificate_type_label': 'TESDA Certificate',
          'certificate_name': 'Housekeeping NC II',
          'issuer': 'TESDA',
          'issue_date': '2025-03-10',
          'expiry_date': '2030-03-10',
          // A PDF, so the card shows its label instead of loading an image.
          'certificate_file_url': 'https://example.com/cert/1/file/',
          'certificate_file_type': 'pdf',
          'verification_status': 'pending',
        },
      ],
      'portfolio_items': [],
    });
  }
  if (path.contains('/accounts/me/portfolio/')) return _json({'id': 1});
  if (path.endsWith('/accounts/me/')) {
    if (request.method == 'PATCH') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return _json(_me(skills: (body['skills'] as List?)?.cast<String>()));
    }
    return _json(_me());
  }
  if (path.endsWith('/notifications/unread-count/')) return _json({'count': 0});
  if (path.endsWith('/jobs/') ||
      path.endsWith('/notifications/') ||
      path.endsWith('/reviews/') ||
      path.endsWith('/conversations/') ||
      path.endsWith('/jobs/applications/')) {
    return _json([]);
  }
  return _json({});
}
