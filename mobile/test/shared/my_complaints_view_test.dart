import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/shared/widgets/my_complaints_view.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _complaint(
  int id, {
  required String type,
  required String status,
  String resolution = '',
  String updated = '2026-11-26T09:00:00+08:00',
}) => {
  'id': id,
  'complainant_username': 'maria',
  'respondent_username': 'cora',
  'respondent_name': 'Cora Santos',
  'job': 4,
  'job_title': 'Garden cleanup at Isabang',
  'complaint_type': type,
  'description': 'She came three hours late.',
  'status': status,
  'resolution': resolution,
  'created_at': '2026-11-26T09:00:00+08:00',
  'updated_at': updated,
  'evidence': [],
};

Future<void> _pump(WidgetTester tester, Widget view) async {
  tester.view.physicalSize = const Size(360, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.save(
      const AuthSession(accessToken: 'household-token', role: 'household'),
    );
  });

  tearDown(GawaGoApi.resetClient);

  testWidgets('with none filed: the web sentence and two buttons', (
    tester,
  ) async {
    GawaGoApi.setClient(MockClient((request) async => _json([])));
    var opened = '';
    await _pump(
      tester,
      MyComplaintsView(
        emptyMessage:
            'To file one, open the job on your Dashboard or in My Jobs and '
            'choose File a Complaint.',
        emptyActions: [
          ('Go to Dashboard', () => opened = 'dashboard'),
          ('Go to My Jobs', () => opened = 'jobs'),
        ],
      ),
    );

    expect(find.text('My Complaints'), findsOneWidget);
    expect(
      find.text(
        'Complaints you have filed. Our admin team reviews each one '
        'confidentially and updates its status here.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        "You haven't filed any complaints. To file one, open the job on your "
        'Dashboard or in My Jobs and choose File a Complaint.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Go to My Jobs'));
    expect(opened, 'jobs');
  });

  testWidgets('filters with counts; each card names who, status, the '
      'update and the resolution', (tester) async {
    GawaGoApi.setClient(
      MockClient(
        (request) async => _json([
          _complaint(1, type: 'no_show', status: 'submitted'),
          _complaint(
            2,
            type: 'quality_of_work',
            status: 'resolved',
            resolution: 'He came back to finish at no charge.',
            updated: '2026-11-30T10:00:00+08:00',
          ),
        ]),
      ),
    );
    int? openedJob;
    await _pump(tester, MyComplaintsView(onOpenJob: (id) => openedJob = id));

    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Submitted (1)'), findsOneWidget);
    expect(find.text('Resolved (1)'), findsOneWidget);
    expect(find.text('Under Review (0)'), findsNothing);
    expect(find.text('About Cora Santos'), findsNWidgets(2));
    expect(find.text('No Show'), findsOneWidget);
    expect(find.text('Quality of Work'), findsOneWidget);
    expect(find.text('RESOLUTION'), findsOneWidget);
    expect(find.text('He came back to finish at no charge.'), findsOneWidget);
    expect(
      find.textContaining('Filed Nov 26, 2026 · Updated Nov 30, 2026'),
      findsOneWidget,
    );

    await tester.tap(find.text('Resolved (1)'));
    await tester.pumpAndSettle();
    expect(find.text('No Show'), findsNothing);
    expect(find.text('Quality of Work'), findsOneWidget);

    await tester.tap(find.text('View job'));
    expect(openedJob, 4);
  });
}
