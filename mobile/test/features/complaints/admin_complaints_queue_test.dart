import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/features/complaints/presentation/admin_complaints_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _complaint({
  List<Map<String, dynamic>> warnings = const [],
  int warningCount = 0,
  bool blocked = false,
  String? blockedUntil,
}) => {
  'id': 1,
  'complainant_username': 'sabb',
  'respondent_username': 'margal',
  'respondent_name': 'Marga Felonia',
  'job': 4,
  'job_title': 'House Cleaning at Calumpang',
  'job_name': 'House Cleaning',
  'complaint_type': 'behavior',
  'complaint_type_label': 'Inappropriate Behavior',
  'description': 'Attitude',
  'status': 'under_review',
  'resolution': '',
  'created_at': '2026-12-04T09:00:00+08:00',
  'updated_at': '2026-12-04T09:00:00+08:00',
  'evidence': [],
  'warnings': warnings,
  'respondent_warning_count': warningCount,
  'respondent_is_blocked': blocked,
  'respondent_blocked_until': blockedUntil,
  'complainant_detail': {'display_name': 'S R', 'role': 'worker'},
  'respondent_detail': {'display_name': 'Marga Felonia', 'role': 'household'},
};

Future<void> _openSheet(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: AdminComplaintsQueue())),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining('Inappropriate Behavior').first);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.save(
      const AuthSession(accessToken: 'admin-token', role: 'admin'),
    );
  });

  tearDown(GawaGoApi.resetClient);

  testWidgets('offers 5 minutes and 7 days, with the Warning above Account '
      'action', (tester) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/complaints/admin/')) {
          return _json([_complaint()]);
        }
        return _json({});
      }),
    );
    await _openSheet(tester);

    expect(find.text('Suspend margal 5 Minutes'), findsOneWidget);
    expect(find.text('Suspend 7 Days'), findsOneWidget);
    expect(find.text('Block Permanently'), findsOneWidget);
    expect(find.textContaining('3 Days'), findsNothing);
    expect(find.text('Save Staff Notes'), findsNothing);

    final warningTop = tester
        .getTopLeft(find.text('Warning — a notice before any suspension'))
        .dy;
    final actionTop = tester.getTopLeft(find.text('Account action')).dy;
    expect(warningTop, lessThan(actionTop));
  });

  testWidgets('a 5-minute suspension asks for a reason and sends minutes', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/block/')) {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(
            _complaint(
              blocked: true,
              blockedUntil: '2026-12-04T09:05:00+08:00',
            ),
          );
        }
        if (path.endsWith('/complaints/admin/')) return _json([_complaint()]);
        return _json({});
      }),
    );
    await _openSheet(tester);

    await tester.tap(find.text('Suspend margal 5 Minutes'));
    await tester.pumpAndSettle();
    expect(find.text('Suspend margal for 5 minutes?'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Cooling off.');
    await tester.pump();
    await tester.tap(find.text('Suspend 5 minutes'));
    await tester.pumpAndSettle();

    expect(sent?['duration_minutes'], 5);
    expect(sent?['duration_days'], isNull);
    expect(sent?['reason'], 'Cooling off.');
    // The label carries the time, not just the day.
    expect(find.textContaining('Suspended until Dec 4, 2026'), findsOneWidget);
    expect(find.textContaining(':'), findsWidgets);
  });

  testWidgets('sending a warning needs wording, then lists it', (tester) async {
    Map<String, dynamic>? sent;
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/warn/')) {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(
            _complaint(
              warningCount: 1,
              warnings: [
                {
                  'id': 9,
                  'message': 'Please be respectful.',
                  'issued_by_name': 'Admin',
                  'created_at': '2026-12-04T09:10:00+08:00',
                },
              ],
            ),
          );
        }
        if (path.endsWith('/complaints/admin/')) return _json([_complaint()]);
        return _json({});
      }),
    );
    await _openSheet(tester);

    await tester.tap(find.text('Send Warning'));
    await tester.pumpAndSettle();
    expect(
      find.text('Write the warning the person will read.'),
      findsOneWidget,
    );
    expect(sent, isNull);

    await tester.enterText(
      find.byKey(const Key('complaint-warning')),
      '  Please be   respectful. ',
    );
    await tester.tap(find.text('Send Warning'));
    await tester.pumpAndSettle();

    expect(sent?['message'], 'Please be respectful.');
    expect(find.text('Warning sent.'), findsOneWidget);
    expect(find.text('1 warning sent to this account'), findsOneWidget);
    expect(find.text('Please be respectful.'), findsOneWidget);
  });
}
