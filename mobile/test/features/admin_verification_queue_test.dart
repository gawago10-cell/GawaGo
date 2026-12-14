import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/features/admin/presentation/admin_home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _request(
  int id, {
  required String name,
  required String username,
  required String role,
  required String status,
  String reviewNote = '',
  Map<String, dynamic>? banCheck,
}) => {
  'id': id,
  'status': status,
  'account_role': role,
  'worker_username': username,
  'worker_name': name,
  'primary_id_name': 'id-$username.png',
  'secondary_doc_name': '',
  'submitted_at': '2026-12-12T21:01:00+08:00',
  'review_note': reviewNote,
  'notes': '',
  'primary_id_file_type': 'image',
  'secondary_doc_file_type': 'image',
  'ban_check': ?banCheck,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.save(
      const AuthSession(accessToken: 'staff-token', role: 'admin'),
    );
  });

  tearDown(GawaGoApi.resetClient);

  // A staff admin lands on the queue; it reads like the website's table.
  testWidgets('the verification queue lists requests like the website', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/common/verification-requests/')) {
          return _json([
            _request(
              1,
              name: 'Joy Fernandez',
              username: 'joy.fernandez',
              role: 'worker',
              status: 'pending',
              banCheck: {'name_match': 'joy.old'},
            ),
            _request(
              2,
              name: 'Teresa Ramos',
              username: 'teresa.ramos',
              role: 'household',
              status: 'approved',
              reviewNote: 'Clear ID.',
            ),
            _request(
              3,
              name: 'Ben Torres',
              username: 'ben.torres',
              role: 'worker',
              status: 'rejected',
            ),
          ]);
        }
        return _json({});
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: AdminHomeScreen(isSuperAdmin: false, onLogout: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verification Queue'), findsWidgets);
    expect(find.text('3 total requests'), findsOneWidget);
    // The website's stacked labels, once per request.
    expect(find.text('ACCOUNT'), findsNWidgets(3));
    expect(find.text('SUBMITTED FILES'), findsNWidgets(3));
    expect(find.text('Joy Fernandez'), findsOneWidget);
    expect(find.text('@joy.fernandez'), findsOneWidget);
    expect(find.text('December 12, 2026 at 9:01 PM'), findsNWidgets(3));
    expect(find.text('id-joy.fernandez.png, Supporting Doc'), findsOneWidget);
    expect(find.text('Clear ID.'), findsOneWidget);
    expect(find.text('No notes yet'), findsNWidgets(2));
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Household'), findsOneWidget);
    expect(find.text('Worker'), findsNWidgets(2));
    // The compact ban flag: its bold line only.
    expect(
      find.textContaining('Same full name as banned account @joy.old.'),
      findsOneWidget,
    );
    expect(find.textContaining('Compare the ID photos'), findsNothing);

    // The website's grid: the role pill sits in the label column on the
    // line after the username, and the status badge is only as wide as its
    // word. (Whether the date fits one line depends on the real font, so
    // that is checked on a phone, not here.)
    final username = tester.getRect(find.text('@teresa.ramos'));
    final pill = tester.getRect(find.text('Household'));
    final label = tester.getRect(find.text('ACCOUNT').at(1));
    expect(pill.top, greaterThanOrEqualTo(username.bottom + 10));
    expect(pill.left, lessThan(username.left));
    expect(pill.left, greaterThan(label.left));
    final pending = find.ancestor(
      of: find.text('Pending'),
      matching: find.byType(Container),
    );
    // About 112 in the test font; stretched it would be about 230.
    expect(tester.getSize(pending.first).width, lessThan(150));

    // The role tabs narrow the list; there is no status filter.
    await tester.tap(find.byKey(const ValueKey('verification-role-household')));
    await tester.pumpAndSettle();
    expect(find.text('Teresa Ramos'), findsOneWidget);
    expect(find.text('Joy Fernandez'), findsNothing);
    expect(find.text('Pending 1'), findsNothing);
  });
}
