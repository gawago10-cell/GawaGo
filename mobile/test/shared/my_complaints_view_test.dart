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

  testWidgets('with none filed: the web sentence and a File a Complaint '
      'button', (tester) async {
    GawaGoApi.setClient(MockClient((request) async => _json([])));
    await _pump(tester, const MyComplaintsView());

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
        "You haven't filed any complaints. Choose File a Complaint to report "
        'a problem with a job.',
      ),
      findsOneWidget,
    );
    expect(find.text('File a Complaint'), findsOneWidget);
    expect(find.text('Go to My Jobs'), findsNothing);
  });

  testWidgets('File a Complaint: pick the job, then the form for that side, '
      'and the new complaint lands in the list', (tester) async {
    final posted = <Map<String, dynamic>>[];
    var filed = false;
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/complaints/fileable-jobs/')) {
          return _json([
            {
              'job': 4,
              'title': 'Cook for a party',
              'location_label': 'Calumpang',
              'status_label': 'Completed',
              'people': [
                {'id': 3, 'username': 'hazel', 'name': 'Hazel Detera'},
                {'id': 5, 'username': 'ivy', 'name': 'Ivy Mendoza'},
              ],
            },
            {
              'job': 8,
              'title': 'Fix the sink',
              'location_label': 'Isabang',
              'status_label': 'Open',
              'people': [
                {'id': 6, 'username': 'jun', 'name': 'Jun Reyes'},
              ],
            },
          ]);
        }
        if (path.endsWith('/complaints/create/')) {
          posted.add(jsonDecode(request.body) as Map<String, dynamic>);
          filed = true;
          return _json(_complaint(9, type: 'no_show', status: 'submitted'));
        }
        return _json(
          filed ? [_complaint(9, type: 'no_show', status: 'submitted')] : [],
        );
      }),
    );
    await _pump(tester, const MyComplaintsView(isHousehold: true));

    await tester.tap(find.text('File a Complaint'));
    await tester.pumpAndSettle();
    // The picker lists the jobs; Continue needs one chosen.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      find.text('Choose the job this complaint is about.'),
      findsOneWidget,
    );

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    expect(find.text('Fix the sink · Isabang · Open'), findsOneWidget);
    await tester.tap(
      find.text('Cook for a party · Calumpang · Completed').last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // The form is about that job, with that job's applicants and the
    // household's own types.
    expect(find.textContaining('Cook for a party'), findsWidgets);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    expect(find.text('Hazel Detera'), findsOneWidget);
    expect(find.text('Ivy Mendoza'), findsOneWidget);
    expect(find.text('Jun Reyes'), findsNothing);
    await tester.tap(find.text('Ivy Mendoza').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No Show').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'She never came.');
    await tester.tap(find.text('Submit Complaint'));
    await tester.pumpAndSettle();

    expect(posted.single['job'], 4);
    expect(posted.single['respondent'], 5);
    expect(posted.single['complaint_type'], 'no_show');
    expect(
      find.textContaining('Complaint submitted. Our admin team will review it'),
      findsOneWidget,
    );
    expect(find.text('No Show'), findsOneWidget);
  });

  testWidgets('with nothing to file about the picker says why', (tester) async {
    GawaGoApi.setClient(MockClient((request) async => _json([])));
    await _pump(tester, const MyComplaintsView());

    await tester.tap(find.text('File a Complaint'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("You haven't applied to any job yet"),
      findsOneWidget,
    );
    expect(find.text('Continue'), findsNothing);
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
