import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/app/gawago_app.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/api/otp_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The reset and confirm-account screens let the person pick where a one-time
/// code goes (email or text message), using only the masked values the
/// backend returns, and send nothing until they have picked.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(GawaGoApi.resetClient);

  const email = {
    'channel': 'email',
    'label': 'Email',
    'masked': 'fe***@gmail.com',
  };
  const sms = {
    'channel': 'sms',
    'label': 'Text message',
    'masked': '0999****1',
  };
  Map<String, dynamic> account(
    String ref,
    String label,
    String maskedEmail,
    List<Map<String, String>> options,
  ) => {
    'account_ref': ref,
    'label': label,
    'title': '$label - $maskedEmail',
    'masked_email': maskedEmail,
    'masked_phone': '0999****1',
    'options': options,
  };

  /// Records every call the screens make and answers like the backend.
  List<http.Request> backend({
    required List<Map<String, dynamic>> accounts,
    Map<String, dynamic>? sendError,
    int sendErrorStatus = 400,
  }) {
    final requests = <http.Request>[];
    GawaGoApi.setClient(
      MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        if (path.endsWith('/forgot-password/lookup/')) {
          return http.Response(jsonEncode({'accounts': accounts}), 200);
        }
        if (path.endsWith('/forgot-password/') ||
            path.endsWith('/send-signup-code/')) {
          if (sendError != null) {
            return http.Response(jsonEncode(sendError), sendErrorStatus);
          }
          final channel = body['channel'];
          return http.Response(
            jsonEncode({
              'detail': 'sent',
              'channel': channel,
              'sent_to': channel == 'sms' ? '0999****1' : 'fe***@gmail.com',
              'resend_in': 60,
              'expires_in': 300,
              'options': [email, sms],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    return requests;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> lookUp(WidgetTester tester, String typed) async {
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), typed);
    await tapText(tester, 'Continue');
  }

  List<http.Request> sends(List<http.Request> requests) => [
    for (final request in requests)
      if (request.url.path.endsWith('/forgot-password/') ||
          request.url.path.endsWith('/send-signup-code/'))
        request,
  ];

  testWidgets('one account goes to the channel cards and sends nothing yet', (
    tester,
  ) async {
    final requests = backend(
      accounts: [account('ref-h', 'Household', 'fe***@gmail.com', [email, sms])],
    );
    await lookUp(tester, 'felix');

    expect(find.text('Where should we send your code?'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('fe***@gmail.com'), findsOneWidget);
    expect(find.text('Text message'), findsOneWidget);
    expect(find.text('0999****1'), findsOneWidget);
    expect(sends(requests), isEmpty);
  });

  testWidgets('sends only through the channel picked and says where', (
    tester,
  ) async {
    final requests = backend(
      accounts: [account('ref-h', 'Household', 'fe***@gmail.com', [email, sms])],
    );
    await lookUp(tester, 'felix');

    await tester.tap(find.byKey(const ValueKey('otp-channel-sms')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Send Code');

    final sent = sends(requests);
    expect(sent, hasLength(1));
    final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
    expect(body, {'account_ref': 'ref-h', 'channel': 'sms'});
    expect(find.text('We texted it to 0999****1. It expires in 5 minutes.'), findsOneWidget);
    // The other way is offered, and both buttons wait out the cooldown.
    expect(find.text('Send to email instead'), findsOneWidget);
    final resend = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Resend code in 60s'),
    );
    expect(resend.onPressed, isNull);
    final switchButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Send to email instead'),
    );
    expect(switchButton.onPressed, isNull);
  });

  testWidgets('a shared number asks which account before anything is sent', (
    tester,
  ) async {
    final requests = backend(
      accounts: [
        account('ref-h', 'Household', 'fe***@gmail.com', [email, sms]),
        account('ref-w', 'Worker', 'wa***@gmail.com', [email]),
      ],
    );
    await lookUp(tester, '09991234561');

    expect(find.text('Choose your account'), findsOneWidget);
    expect(find.text('Household'), findsOneWidget);
    expect(find.text('wa***@gmail.com'), findsOneWidget);
    expect(sends(requests), isEmpty);

    await tester.tap(find.byKey(const ValueKey('otp-account-ref-w')));
    await tester.pumpAndSettle();
    expect(find.text('Where should we send your code?'), findsOneWidget);
    // The worker has no text card.
    expect(find.text('Text message'), findsNothing);
    expect(sends(requests), isEmpty);
  });

  testWidgets('an unknown account says so', (tester) async {
    GawaGoApi.setClient(
      MockClient(
        (request) async => http.Response(
          jsonEncode({
            'detail':
                'No GawaGo account uses that email, username or mobile number.',
            'code': 'no_account',
          }),
          404,
        ),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nobody');
    await tapText(tester, 'Continue');
    expect(find.textContaining('No GawaGo account uses that'), findsOneWidget);
  });

  testWidgets('the backend\'s wait between codes is shown, not hidden', (
    tester,
  ) async {
    backend(
      accounts: [account('ref-h', 'Household', 'fe***@gmail.com', [email])],
      sendError: {
        'detail': 'Please wait 42 seconds before asking for another code.',
        'code': 'cooldown',
        'retry_after': 42,
      },
    );
    await lookUp(tester, 'felix');
    await tapText(tester, 'Send Code');
    expect(
      find.text('Please wait 42 seconds before asking for another code.'),
      findsOneWidget,
    );
  });

  testWidgets('confirming a new account offers the same choice', (
    tester,
  ) async {
    final requests = backend(accounts: const []);
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfirmEmailScreen(
          accountRef: 'ref-new',
          options: [
            OtpOption(
              channel: 'email',
              label: 'Email',
              masked: 'ne***@example.com',
            ),
            OtpOption(
              channel: 'sms',
              label: 'Text message',
              masked: '0917****7',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Where should we send your code?'), findsOneWidget);
    expect(find.text('ne***@example.com'), findsOneWidget);
    expect(find.text('0917****7'), findsOneWidget);
    expect(sends(requests), isEmpty);

    await tapText(tester, 'Send Code');
    final body = jsonDecode(sends(requests).single.body) as Map<String, dynamic>;
    // The first card is preselected; only that channel is used.
    expect(body, {'account_ref': 'ref-new', 'channel': 'email'});
    expect(find.text('Confirm Account'), findsOneWidget);
  });

  testWidgets('an account with no phone gets only the email card', (
    tester,
  ) async {
    backend(accounts: const []);
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfirmEmailScreen(
          accountRef: 'ref-new',
          options: [
            OtpOption(
              channel: 'email',
              label: 'Email',
              masked: 'ne***@example.com',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('otp-channel-email')), findsOneWidget);
    expect(find.byKey(const ValueKey('otp-channel-sms')), findsNothing);
  });

  testWidgets('with no reference it asks for the email or username first', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ConfirmEmailScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Email or username'), findsOneWidget);
  });
}
