import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/app/gawago_app.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The reset and confirm-email screens say a code also comes "by text" only
/// while the backend reports SMS as on (GET common/sms-status/).
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(GawaGoApi.resetClient);

  void backend({required bool smsOn}) {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/common/sms-status/')) {
          return http.Response(jsonEncode({'enabled': smsOn}), 200);
        }
        if (request.url.path.endsWith('/accounts/resend-signup-code/')) {
          return http.Response(jsonEncode({'detail': 'sent'}), 200);
        }
        return http.Response('{}', 404);
      }),
    );
  }

  Future<void> sendAnotherCode(WidgetTester tester) async {
    final button = find.text("Didn't get a code? Send another");
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('reset screen promises email only while SMS is off', (
    tester,
  ) async {
    backend(smsOn: false);
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
    await tester.pumpAndSettle();

    expect(
      find.text('We will send a reset code to the email on your account.'),
      findsOneWidget,
    );
    expect(find.textContaining('by text'), findsNothing);
  });

  testWidgets('reset screen promises a text too while SMS is on', (
    tester,
  ) async {
    backend(smsOn: true);
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'We will send a reset code to your email, and by text when your number is on file.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a new sign-up code mentions the text only while SMS is on', (
    tester,
  ) async {
    backend(smsOn: false);
    await tester.pumpWidget(
      const MaterialApp(home: ConfirmEmailScreen(email: 'new@example.com')),
    );
    await tester.pumpAndSettle();
    await sendAnotherCode(tester);
    expect(
      find.text(
        'A new code is on its way to new@example.com. Use the newest code.',
      ),
      findsOneWidget,
    );

    backend(smsOn: true);
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfirmEmailScreen(
          key: ValueKey('sms-on'),
          email: 'new@example.com',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await sendAnotherCode(tester);
    expect(
      find.text(
        'A new code is on its way to new@example.com, and by text if your number is on file. Use the newest code.',
      ),
      findsOneWidget,
    );
  });
}
