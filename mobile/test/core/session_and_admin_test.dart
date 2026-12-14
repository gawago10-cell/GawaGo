import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/core/theme/gawago_colors.dart';
import 'package:gawago_mobile/src/features/admin/data/admin_models.dart';
import 'package:gawago_mobile/src/features/admin/data/admin_repository.dart';
import 'package:gawago_mobile/src/features/admin/presentation/admin_credentials_queue.dart';
import 'package:gawago_mobile/src/features/worker/data/worker_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _jwt({required Duration expiresIn}) {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256'})));
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'exp': DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000,
      }),
    ),
  );
  return '$header.$payload.signature';
}

class _FakeAdminRepository extends AdminRepository {
  _FakeAdminRepository(this.certificates);

  final List<AdminCertificate> certificates;
  final List<(int, String, String)> reviews = [];

  @override
  Future<List<AdminCertificate>> getCertificates({
    String status = 'all',
  }) async => certificates;

  @override
  Future<AdminCertificate> reviewCertificate(
    int certificateId, {
    required String status,
    String notes = '',
  }) async {
    reviews.add((certificateId, status, notes));
    return certificates.first;
  }
}

AdminCertificate _certificate({
  bool withFile = true,
  String fileType = 'image',
}) => AdminCertificate.fromJson({
  'id': 7,
  'worker_username': 'nina',
  'worker_name': 'Nina Worker',
  'worker_location_label': 'Wakas',
  'certificate_type_label': 'TESDA Certificate',
  'certificate_name': 'NC II Housekeeping',
  'issuer': 'TESDA',
  'certificate_file_url': withFile
      ? 'http://host/api/accounts/portfolio/certifications/7/file/'
      : '',
  'certificate_file_type': withFile ? fileType : '',
  'verification_status': 'pending',
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.clear();
  });

  tearDown(GawaGoApi.resetClient);

  group('session', () {
    test(
      'logging out with an expired token sends nothing and shows no expiry',
      () async {
        await SessionStorage.save(
          AuthSession(
            accessToken: _jwt(expiresIn: const Duration(hours: -1)),
            role: 'worker',
          ),
        );
        var requests = 0;
        GawaGoApi.setClient(
          MockClient((_) async {
            requests += 1;
            return http.Response('{"detail":"Token expired."}', 401);
          }),
        );
        final before = SessionStorage.sessionExpired.value;

        await GawaGoApi.logout();

        expect(requests, 0);
        expect(SessionStorage.sessionExpired.value, before);
      },
    );

    test(
      'a logout whose token turns out to be revoked is not a session expiry',
      () async {
        await SessionStorage.save(
          AuthSession(
            accessToken: _jwt(expiresIn: const Duration(hours: 1)),
            role: 'worker',
          ),
        );
        GawaGoApi.setClient(
          MockClient(
            (_) async => http.Response('{"detail":"Token revoked."}', 401),
          ),
        );
        final before = SessionStorage.sessionExpired.value;

        await GawaGoApi.logout();

        expect(SessionStorage.sessionExpired.value, before);
      },
    );

    test(
      'several requests failing with 401 at once end the session once',
      () async {
        await SessionStorage.save(
          AuthSession(
            accessToken: _jwt(expiresIn: const Duration(hours: 1)),
            role: 'worker',
          ),
        );
        GawaGoApi.setClient(
          MockClient(
            (_) async => http.Response('{"detail":"Token expired."}', 401),
          ),
        );
        final before = SessionStorage.sessionExpired.value;

        await Future.wait([
          GawaGoApi.get('/accounts/me/').catchError((_) => <String, dynamic>{}),
          GawaGoApi.get('/jobs/1/').catchError((_) => <String, dynamic>{}),
          GawaGoApi.get('/reviews/1/').catchError((_) => <String, dynamic>{}),
        ]);

        expect(SessionStorage.sessionExpired.value, before + 1);
      },
    );
  });

  group('api helpers', () {
    test('apiPath keeps file requests on the configured API', () {
      expect(
        GawaGoApi.apiPath(
          'http://elsewhere.example/api/accounts/portfolio/certifications/3/file/',
        ),
        '/accounts/portfolio/certifications/3/file/',
      );
      expect(GawaGoApi.apiPath('/notifications/'), '/notifications/');
    });

    test('the unread badge reads the count endpoint only', () async {
      await SessionStorage.save(
        AuthSession(
          accessToken: _jwt(expiresIn: const Duration(hours: 1)),
          role: 'worker',
        ),
      );
      final paths = <String>[];
      GawaGoApi.setClient(
        MockClient((request) async {
          paths.add(request.url.path);
          return http.Response('{"unread": 4}', 200);
        }),
      );

      final count = await const WorkerRepository().getUnreadNotificationCount();

      expect(count, 4);
      expect(paths, hasLength(1));
      expect(paths.single, endsWith('/notifications/unread-count/'));
    });
  });

  group('admin dashboard parsing', () {
    test('every row shape gets a real label', () {
      final metrics = AdminDashboardMetrics.fromJson({
        'open_jobs': 9,
        'analytics': {
          'summary': {
            'activeJobs': 3,
            'totalJobPostings': 12,
            'verifiedUsers': 5,
          },
          'rateTransparency': {
            'averageRatesByCategory': [
              {'skill': 'Laundry', 'count': 2, 'averageRate': 450},
            ],
            'pricingTrends': [
              {'month': 'Oct', 'averageRate': 500, 'postings': 3},
            ],
          },
          'ratingDistribution': [
            {'stars': '5 stars', 'count': 2},
            {'stars': '4 stars', 'count': 0},
          ],
          'monthlyJobRequests': [
            {'month': 'Oct', 'requests': 4},
          ],
          'serviceAnalytics': [
            {'service': 'Cleaning', 'requests': 3},
            {'service': 'Welding', 'requests': 0},
          ],
          'enhancedAnalytics': {
            'hiringSuccessRate': 42.5,
            'jobMatchRate': 60,
            'workerHiringStats': {'hiredWorkers': 4},
            'applicationTrends': [
              {'month': 'Oct', 'applications': 7},
            ],
          },
        },
      });

      expect(
        metrics.openJobs,
        3,
        reason: 'open jobs, as on web, not open slots',
      );
      expect(metrics.totalJobPostings, 12);
      expect(metrics.verifiedUsers, 5);
      expect(metrics.averageRates.single.label, 'Laundry');
      expect(metrics.averageRates.single.unit, 'PHP');
      expect(metrics.ratingDistribution.map((item) => item.label), ['5 stars']);
      expect(metrics.monthlyJobPostings.single.label, 'Oct');
      expect(metrics.monthlyJobPostings.single.value, 4);
      // Every service, zeros included, as the website's chart shows them.
      expect(metrics.serviceDistribution.map((item) => item.label), [
        'Cleaning',
        'Welding',
      ]);
      // With no job posted anywhere the list is empty ("No job postings
      // yet"), not a column of zeros.
      expect(
        AdminDashboardMetrics.fromJson({
          'analytics': {
            'serviceAnalytics': [
              {'service': 'Cleaning', 'requests': 0},
            ],
          },
        }).serviceDistribution,
        isEmpty,
      );
      expect(metrics.hiringSuccessRate, 42.5);
      expect(metrics.jobMatchRate, 60);
      expect(metrics.hiredWorkers, 4);
      expect(metrics.applicationTrend.single.value, 7);
      expect(metrics.pricingTrends.single.unit, 'PHP');
    });
  });

  group('admin credentials queue', () {
    Future<_FakeAdminRepository> pump(
      WidgetTester tester, {
      bool withFile = true,
      String fileType = 'image',
    }) async {
      final repository = _FakeAdminRepository([
        _certificate(withFile: withFile, fileType: fileType),
      ]);
      // The website's four count cards come first, as on a phone, so give
      // the list room to show the certificate under them.
      await tester.binding.setSurfaceSize(const Size(800, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AdminCredentialsQueue(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('counts, chips and search follow the website', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeAdminRepository([
        _certificate(),
        AdminCertificate.fromJson({
          'id': 8,
          'worker_username': 'ana',
          'worker_name': 'Ana Cruz',
          'certificate_name': 'Electrical NC II',
          'certificate_file_url': 'https://api.test/file.png',
          'certificate_file_type': 'image',
          'verification_status': 'approved',
          'verified_at': DateTime.now().toIso8601String(),
        }),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AdminCredentialsQueue(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Review and verify TESDA certificates, licences and other '
          'credentials submitted by workers.',
        ),
        findsOneWidget,
      );
      for (final label in ['Approved Today', 'Total Submitted']) {
        expect(find.text(label), findsOneWidget);
      }
      // A count card, and the pending certificate's own badge.
      expect(find.text('Pending Review'), findsNWidgets(2));
      // "Rejected" is both a count card and a chip.
      expect(find.text('Rejected'), findsNWidgets(2));
      // The one "Certificates" tab counts every certificate.
      expect(find.text('Certificates'), findsOneWidget);
      // Every chip carries its count, and All is picked to begin with.
      Finder chip(String status) =>
          find.byKey(ValueKey('credential-filter-$status'));
      for (final (status, count) in [
        ('all', '2'),
        ('pending', '1'),
        ('approved', '1'),
        ('rejected', '0'),
      ]) {
        expect(
          find.descendant(of: chip(status), matching: find.text(count)),
          findsOneWidget,
        );
      }
      Color? chipColor(String status) => tester
          .widget<Material>(
            find.descendant(of: chip(status), matching: find.byType(Material)),
          )
          .color;
      expect(chipColor('all'), GawaGoColors.ink);
      expect(chipColor('pending'), Colors.transparent);
      expect(find.text('NC II Housekeeping'), findsOneWidget);
      expect(find.text('Electrical NC II'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'electrical');
      await tester.pumpAndSettle();
      expect(find.text('NC II Housekeeping'), findsNothing);
      expect(find.text('Electrical NC II'), findsOneWidget);

      // A chip narrows the list to its status.
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(chip('pending'));
      await tester.pumpAndSettle();
      expect(find.text('NC II Housekeeping'), findsOneWidget);
      expect(find.text('Electrical NC II'), findsNothing);
      expect(chipColor('pending'), GawaGoColors.ink);
    });

    testWidgets('a card reads like the website\'s', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeAdminRepository([
        AdminCertificate.fromJson({
          'id': 9,
          'worker_username': 'rico',
          'worker_name': 'Rico Salazar',
          'worker_location_label': 'San Roque Zone II',
          'worker_member_since': '2026-12-01T08:00:00+08:00',
          'certificate_type_label': 'TESDA Certificate',
          'certificate_name': 'Carpentry NC II',
          'certificate_file_url': 'http://host/api/file/9/',
          'certificate_file_type': 'image',
          'verification_status': 'approved',
          'created_at': '2026-12-13T09:00:00+08:00',
          'expiry_date': '2029-12-13',
        }),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AdminCredentialsQueue(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RS'), findsOneWidget);
      expect(find.text('Rico Salazar'), findsOneWidget);
      expect(
        find.text('San Roque Zone II · Member since Dec 2026'),
        findsOneWidget,
      );
      expect(find.text('TESDA Certificate'), findsOneWidget);
      expect(find.text('Submitted: Dec 13, 2026'), findsOneWidget);
      expect(find.text('Expires: Dec 13, 2029'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'View Document'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Withdraw approval'),
        findsOneWidget,
      );
      // An approved card offers no second Approve.
      expect(find.widgetWithText(FilledButton, 'Approve'), findsNothing);
      // Like the website's, the two buttons share the whole row, the wider
      // word keeping the wider button.
      final view = tester.getRect(
        find.widgetWithText(OutlinedButton, 'View Document'),
      );
      final withdraw = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Withdraw approval'),
      );
      expect(withdraw.left - view.right, moreOrLessEquals(9.6));
      expect(withdraw.width, greaterThan(view.width));
      // 800 wide, less the list's 12 and the card's 18.6 on each side.
      expect(view.left, moreOrLessEquals(12 + 18.6));
      expect(withdraw.right, moreOrLessEquals(800 - 12 - 18.6));
    });

    testWidgets('lists a certificate and approves it', (tester) async {
      final repository = await pump(tester);

      expect(find.text('NC II Housekeeping'), findsOneWidget);

      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();

      expect(repository.reviews, [(7, 'approved', '')]);
    });

    // The app can't open a PDF, so it doesn't decide one (mobile admin
    // audit, 2026-11-22).
    testWidgets('a PDF certificate is decided on the website', (tester) async {
      final repository = await pump(tester, fileType: 'pdf');

      expect(find.textContaining('PDF document'), findsOneWidget);
      expect(find.byKey(const Key('certificate-pdf-note')), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Reject'), findsNothing);
      expect(repository.reviews, isEmpty);
    });

    testWidgets('cancelling the reject reason does not reject', (tester) async {
      final repository = await pump(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      expect(repository.reviews, isEmpty);
    });

    testWidgets('Reject asks for a reason before rejecting', (tester) async {
      final repository = await pump(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
      await tester.pumpAndSettle();
      // Blank or spaces only, it says what is missing (as the website's
      // dialog does) and rejects nothing.
      final reject = find.widgetWithText(FilledButton, 'Reject');
      // The reason box is the dialog's; the page has a search box too.
      await tester.enterText(find.byType(TextField).last, '   ');
      await tester.tap(reject);
      await tester.pumpAndSettle();
      expect(find.text('Give a reason first.'), findsOneWidget);
      expect(repository.reviews, isEmpty);
      await tester.enterText(find.byType(TextField).last, 'Blurry scan');
      await tester.pump();
      expect(find.text('Give a reason first.'), findsNothing);
    });

    testWidgets('a certificate with no document cannot be approved', (
      tester,
    ) async {
      await pump(tester, withFile: false);

      expect(find.textContaining('No document attached'), findsOneWidget);
      final approve = find.widgetWithText(FilledButton, 'Approve');
      expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    });

    testWidgets('rejecting sends the reason', (tester) async {
      final repository = await pump(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Reject'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Blurry scan');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
      await tester.pumpAndSettle();

      expect(repository.reviews, [(7, 'rejected', 'Blurry scan')]);
    });
  });
}
