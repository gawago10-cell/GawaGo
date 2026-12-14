import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/main.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// One email can hold one Worker and one Household account. The sign-up form
/// says which roles the email already has, and the login asks which account
/// when both share the password.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(GawaGoApi.resetClient);

  testWidgets('login asks which account when both share the password', (
    tester,
  ) async {
    final logins = <Map<String, dynamic>>[];
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/accounts/login/')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          logins.add(body);
          if (body['role'] == null) {
            return http.Response(
              jsonEncode({
                'detail': 'Two accounts use this email. Which one?',
                'code': 'choose_account',
                'accounts': [
                  {
                    'role': 'worker',
                    'role_label': 'Worker',
                    'username': 'juan_w',
                  },
                  {
                    'role': 'household',
                    'role_label': 'Household',
                    'username': 'juan_h',
                  },
                ],
              }),
              400,
            );
          }
          return http.Response(
            jsonEncode({'detail': 'Wrong password.'}),
            400,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    await tester.pumpWidget(const GawaGoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'juan@gmail.com');
    await tester.enterText(fields.at(1), 'secret-pass');
    final submit = find.widgetWithText(TextButton, 'Login').last;
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login-choose-account')), findsOneWidget);
    expect(find.text('Log in as Worker (@juan_w)'), findsOneWidget);
    expect(find.text('Log in as Household (@juan_h)'), findsOneWidget);
    // A picker, not a failure banner.
    expect(find.byKey(const Key('login-error')), findsNothing);

    final household = find.byKey(const ValueKey('login-as-household'));
    await tester.ensureVisible(household);
    await tester.tap(household);
    await tester.pumpAndSettle();
    // The same login goes again, now naming the role.
    expect(logins, hasLength(2));
    expect(logins.last['role'], 'household');
    expect(logins.last['username'], 'juan@gmail.com');
  });

  testWidgets('Forgot your password? on login uses the email already typed', (
    tester,
  ) async {
    final lookups = <Map<String, dynamic>>[];
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/forgot-password/lookup/')) {
          lookups.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'heading': '2 accounts use ju***@gmail.com. Pick the one you want to reset.',
              'accounts': [
                {
                  'account_ref': 'ref-h',
                  'label': 'Household',
                  'role': 'household',
                  'display_name': 'Juan Home',
                  'username': 'juan_h',
                  'masked_email': 'ju***@gmail.com',
                  'masked_phone': '',
                  'options': [
                    {'channel': 'email', 'label': 'Email', 'masked': 'ju***@gmail.com'},
                  ],
                },
                {
                  'account_ref': 'ref-w',
                  'label': 'Worker',
                  'role': 'worker',
                  'display_name': 'Juan Work',
                  'username': 'juan_w',
                  'masked_email': 'ju***@gmail.com',
                  'masked_phone': '',
                  'options': [
                    {'channel': 'email', 'label': 'Email', 'masked': 'ju***@gmail.com'},
                  ],
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    await tester.pumpWidget(const GawaGoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'juan@gmail.com');
    final forgot = find.text('Forgot your password?');
    await tester.ensureVisible(forgot);
    await tester.tap(forgot);
    await tester.pumpAndSettle();

    expect(find.text('Which account?'), findsOneWidget);
    expect(lookups, [
      {'identifier': 'juan@gmail.com'},
    ]);
    expect(find.text('@juan_h'), findsOneWidget);
  });

  testWidgets('sign-up says which role the email has and blocks a repeat', (
    tester,
  ) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/accounts/check-email/')) {
          return http.Response(
            jsonEncode({
              'taken': ['worker'],
              'available': ['household'],
              'message':
                  'This email already has a Worker account. You can still create 1 Household account.',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    await tester.pumpWidget(const GawaGoApp());
    await tester.pumpAndSettle();
    // The worker form: its role is the one the email already has.
    await tester.ensureVisible(find.text('Find Work'));
    await tester.tap(find.text('Find Work'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('signup-Email')),
      'juan@gmail.com',
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final note = find.byKey(const Key('register-email-note'));
    await tester.ensureVisible(note);
    expect(note, findsOneWidget);
    expect(
      find.textContaining('This email already has a Worker account.'),
      findsOneWidget,
    );
    final submit = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Create Worker Account'),
    );
    expect(submit.onPressed, isNull);
  });

  testWidgets('sign-up still allows the other role on that email', (
    tester,
  ) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/accounts/check-email/')) {
          return http.Response(
            jsonEncode({
              'taken': ['worker'],
              'available': ['household'],
              'message':
                  'This email already has a Worker account. You can still create 1 Household account.',
            }),
            200,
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

    await tester.enterText(
      find.byKey(const ValueKey('signup-Email')),
      'juan@gmail.com',
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final submit = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Create Household Account'),
    );
    expect(submit.onPressed, isNotNull);
  });
}
