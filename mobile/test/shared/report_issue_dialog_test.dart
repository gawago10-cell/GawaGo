import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/features/complaints/data/complaint_models.dart';
import 'package:gawago_mobile/src/features/complaints/data/complaint_repository.dart';
import 'package:gawago_mobile/src/shared/widgets/report_issue_dialog.dart';

class _RecordingRepository extends ComplaintRepository {
  _RecordingRepository();

  final List<Map<String, Object?>> sent = [];

  @override
  Future<ComplaintReport> create({
    required int jobId,
    int? respondentId,
    required String complaintType,
    String otherType = '',
    required String description,
    List<String> evidencePaths = const [],
    String? videoPath,
  }) async {
    sent.add({
      'job': jobId,
      'respondent': respondentId,
      'type': complaintType,
      'other': otherType,
      'description': description,
    });
    return ComplaintReport.fromJson({
      'id': 1,
      'complaint_type': complaintType,
      'other_type': otherType,
      'description': description,
      'status': 'submitted',
    });
  }
}

Future<void> _open(
  WidgetTester tester, {
  required bool isHousehold,
  required ComplaintRepository repository,
}) async {
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showReportIssueDialog(
              context: context,
              jobId: 7,
              jobTitle: 'Cook for a party',
              isHousehold: isHousehold,
              applicants: const [
                ReportApplicantOption(workerId: 3, label: 'Hazel Detera'),
              ],
              repository: repository,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _pickType(WidgetTester tester, String label) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a household sees its own types and wording', (tester) async {
    await _open(tester, isHousehold: true, repository: _RecordingRepository());

    expect(find.textContaining('about the worker'), findsOneWidget);
    expect(
      find.text("Tell us what the worker did or didn't do..."),
      findsOneWidget,
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Damage or Theft'), findsOneWidget);
    expect(find.text('Quality of Work'), findsOneWidget);
    expect(find.text('Payment Issue'), findsNothing);
    expect(find.text('Job Not as Described'), findsNothing);
  });

  testWidgets('a worker sees a different list and wording', (tester) async {
    await _open(tester, isHousehold: false, repository: _RecordingRepository());

    expect(find.textContaining('about the household'), findsOneWidget);
    expect(
      find.text('Tell us what happened with the household...'),
      findsOneWidget,
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Payment Issue'), findsOneWidget);
    expect(find.text('Job Not as Described'), findsOneWidget);
    expect(find.text('Unsafe Working Conditions'), findsOneWidget);
    expect(find.text('Quality of Work'), findsNothing);
    expect(find.text('No Show'), findsNothing);
  });

  testWidgets('Other asks what kind and sends it with the report', (
    tester,
  ) async {
    final repository = _RecordingRepository();
    await _open(tester, isHousehold: false, repository: repository);

    expect(find.text('e.g. Noise at night'), findsNothing);
    await _pickType(tester, 'Other');
    expect(find.text('e.g. Noise at night'), findsOneWidget);

    // Other with no name for the kind is refused.
    await tester.enterText(
      find.widgetWithText(TextField, '').last,
      'They paid late.',
    );
    await tester.tap(find.text('Submit Complaint'));
    await tester.pumpAndSettle();
    expect(
      find.text('Tell us what kind of complaint this is.'),
      findsOneWidget,
    );
    expect(repository.sent, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, 'e.g. Noise at night'),
      'Late payment',
    );
    await tester.tap(find.text('Submit Complaint'));
    await tester.pumpAndSettle();

    expect(repository.sent, hasLength(1));
    expect(repository.sent.single['type'], 'other');
    expect(repository.sent.single['other'], 'Late payment');
    expect(repository.sent.single['respondent'], isNull);
  });

  testWidgets('a named type sends no other_type', (tester) async {
    final repository = _RecordingRepository();
    await _open(tester, isHousehold: false, repository: repository);

    await _pickType(tester, 'Payment Issue');
    expect(find.text('e.g. Noise at night'), findsNothing);
    await tester.enterText(
      find.byType(TextField).last,
      'They have not paid me yet.',
    );
    await tester.tap(find.text('Submit Complaint'));
    await tester.pumpAndSettle();

    expect(repository.sent.single['type'], 'payment_issue');
    expect(repository.sent.single['other'], '');
  });
}
