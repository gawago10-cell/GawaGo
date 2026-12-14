import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/main.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A finished sign-up opens the login. The phone's back button then goes to
/// the landing page, not to a blank copy of the form just sent.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(GawaGoApi.resetClient);

  testWidgets('a finished sign-up opens the login with the landing behind it', (
    tester,
  ) async {
    Map<String, dynamic>? registered;
    GawaGoApi.setClient(
      MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/accounts/check-email/')) {
          return http.Response(
            jsonEncode({
              'taken': <String>[],
              'available': ['worker', 'household'],
              'message': '',
            }),
            200,
          );
        }
        if (path.endsWith('/accounts/register/')) {
          registered = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'verification_required': false}),
            201,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    await tester.pumpWidget(const GawaGoApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Post a Job'));
    await tester.tap(find.text('Post a Job'));
    await tester.pumpAndSettle();
    expect(find.text('Register as Household'), findsOneWidget);

    const answers = {
      'First Name': 'Qa',
      'Last Name': 'Tester',
      'Username': 'qa.tester',
      'Email': 'qa.tester@example.com',
      'Phone Number': '9171234567',
      'Street / House No.': '12 Rizal St.',
      'Password': 'QaPass123!',
      'Confirm Password': 'QaPass123!',
    };
    for (final entry in answers.entries) {
      final field = find.byKey(ValueKey('signup-${entry.key}'));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final barangay = find.byKey(const ValueKey('signup-Barangay'));
    await tester.ensureVisible(barangay);
    await tester.tap(barangay);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alitao').last);
    await tester.pumpAndSettle();

    // The household's pin: a tap on the map, which then says so.
    final map = find.byType(FlutterMap);
    await tester.ensureVisible(map);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(map));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Location pinned'), findsOneWidget);
    expect(find.textContaining('Pinned at '), findsOneWidget);

    final submit = find.widgetWithText(TextButton, 'Create Household Account');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(registered, isNotNull);
    expect(registered!['latitude'], isNotNull);
    expect(find.text('Login to GawaGo'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Login to GawaGo'), findsNothing);
    expect(find.text('Register as Household'), findsNothing);
    expect(find.text('Find Work'), findsOneWidget);
  });
}
