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
    'role': label.toLowerCase(),
    'display_name': '$label Person',
    'username': '${label.toLowerCase()}1',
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
    String lookupHeading = '',
    Map<String, dynamic>? signupLookup,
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
          return http.Response(
            jsonEncode({
              'accounts': accounts,
              'heading': lookupHeading,
              if (accounts.isEmpty)
                'detail':
                    "If an account exists for that, we'll send a code. Check the spelling if nothing comes up.",
            }),
            200,
          );
        }
        if (path.endsWith('/signup-code-options/') && signupLookup != null) {
          return http.Response(jsonEncode(signupLookup), 200);
        }
        if (path.endsWith('/verify-reset-token/')) {
          return http.Response(
            jsonEncode({
              'detail': 'ok',
              'reset_token': 'tok-1',
              'username': 'household1',
              'role': 'household',
              'role_label': 'Household',
            }),
            200,
          );
        }
        if (path.endsWith('/reset-password/')) {
          return http.Response(
            jsonEncode({
              'detail': 'done',
              'username': 'household1',
              'role': 'household',
              'role_label': 'Household',
              'note': 'Your Worker account was not changed.',
            }),
            200,
          );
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
              'resend_in': 30,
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

    expect(find.text('Send the code to'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('fe***@gmail.com'), findsOneWidget);
    expect(find.text('Text message'), findsOneWidget);
    expect(find.text('0999****1'), findsOneWidget);
    expect(sends(requests), isEmpty);
  });

  testWidgets('coming from login with an email typed skips the first step', (
    tester,
  ) async {
    final requests = backend(
      accounts: [
        account('ref-h', 'Household', 'fe***@gmail.com', [email, sms]),
        account('ref-w', 'Worker', 'fe***@gmail.com', [email]),
      ],
      lookupHeading: '2 accounts use fe***@gmail.com. Pick the one you want to reset.',
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: ForgotPasswordScreen(initialIdentifier: 'felix@gmail.com'),
      ),
    );
    await tester.pumpAndSettle();

    // Straight to "Which account?": the person typed the email once.
    expect(find.text('Which account?'), findsOneWidget);
    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.text('Email, username or mobile number'), findsNothing);
    final lookups = [
      for (final request in requests)
        if (request.url.path.endsWith('/forgot-password/lookup/')) request,
    ];
    expect(lookups, hasLength(1));
    expect(jsonDecode(lookups.single.body), {'identifier': 'felix@gmail.com'});
    expect(sends(requests), isEmpty);
  });

  testWidgets('coming from login with one account goes to where to send it', (
    tester,
  ) async {
    backend(
      accounts: [account('ref-h', 'Household', 'fe***@gmail.com', [email, sms])],
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: ForgotPasswordScreen(initialIdentifier: 'felix'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Send the code to'), findsOneWidget);
    expect(find.text('Resetting the Household account. Only this account gets a code.'), findsOneWidget);
  });

  testWidgets('with nothing typed on login it still asks first', (tester) async {
    final requests = backend(accounts: const []);
    await tester.pumpWidget(
      const MaterialApp(home: ForgotPasswordScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Email, username or mobile number'), findsOneWidget);
    expect(requests, isEmpty);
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
    expect(
      find.text('We texted it to 0999****1. Expires in 5:00.'),
      findsOneWidget,
    );
    // The other way is offered, and both wait out the 30-second cooldown.
    expect(find.text("Didn't get a code? Resend in 0:30"), findsOneWidget);
    expect(find.text('Send to email instead'), findsOneWidget);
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
      lookupHeading: '2 accounts use 0999****1. Pick the one you want to reset.',
    );
    await lookUp(tester, '09991234561');

    expect(find.text('Which account?'), findsOneWidget);
    expect(find.text('2 accounts use 0999****1. Pick the one you want to reset.'), findsOneWidget);
    expect(find.text('Household Person'), findsOneWidget);
    expect(find.text('@worker1'), findsOneWidget);
    expect(find.text('Worker'), findsOneWidget);
    expect(sends(requests), isEmpty);

    // Picking only marks the card; Continue moves on.
    await tester.tap(find.byKey(const ValueKey('otp-account-ref-w')));
    await tester.pumpAndSettle();
    expect(find.text('Send the code to'), findsNothing);
    await tapText(tester, 'Continue');
    expect(find.text('Send the code to'), findsOneWidget);
    expect(find.text('Resetting the Worker account. Only this account gets a code.'), findsOneWidget);
    // The worker has no text card.
    expect(find.text('Text message'), findsNothing);
    expect(sends(requests), isEmpty);
  });

  testWidgets('an unknown account gets the same neutral answer', (
    tester,
  ) async {
    final requests = backend(accounts: const []);
    await lookUp(tester, 'nobody');
    expect(
      find.textContaining("If an account exists for that, we'll send a code"),
      findsOneWidget,
    );
    // Still on the first step, and nothing was sent.
    expect(find.text('Continue'), findsOneWidget);
    expect(sends(requests), isEmpty);
  });

  testWidgets('a right code earns a token that sets the password', (
    tester,
  ) async {
    final requests = backend(
      accounts: [account('ref-h', 'Household', 'fe***@gmail.com', [email, sms])],
    );
    await lookUp(tester, 'felix');
    await tapText(tester, 'Send Code');

    await tester.enterText(find.byType(TextField).first, '123456');
    await tester.pumpAndSettle();
    await tapText(tester, 'Verify Code');
    expect(find.text('Set a new password'), findsOneWidget);
    expect(
      find.textContaining('For your Household account (@household1)'),
      findsOneWidget,
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'newpass123');
    await tester.enterText(fields.at(1), 'newpass123');
    await tapText(tester, 'Change password');

    final reset = requests.lastWhere(
      (request) => request.url.path.endsWith('/reset-password/'),
    );
    // Only the token and the password go; never the code or the account.
    expect(jsonDecode(reset.body), {
      'reset_token': 'tok-1',
      'new_password': 'newpass123',
    });
    expect(find.text('Password changed'), findsOneWidget);
    expect(find.textContaining('Your Worker account was not changed.'), findsOneWidget);
    expect(find.text('Back to login'), findsOneWidget);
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

  testWidgets('two accounts waiting on one email ask which one first', (
    tester,
  ) async {
    final requests = backend(
      accounts: const [],
      signupLookup: {
        'verification_required': true,
        'accounts': [
          account('ref-h', 'Household', 'fe***@gmail.com', [email]),
          account('ref-w', 'Worker', 'fe***@gmail.com', [email]),
        ],
      },
    );
    await tester.pumpWidget(const MaterialApp(home: ConfirmEmailScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'felix@gmail.com');
    await tapText(tester, 'Continue');

    expect(find.text('Which account?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('otp-account-ref-w')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Continue');
    expect(find.text('Where should we send your code?'), findsOneWidget);
    await tapText(tester, 'Send Code');
    final body = jsonDecode(sends(requests).single.body) as Map<String, dynamic>;
    expect(body['account_ref'], 'ref-w');
  });

  testWidgets('with no reference it asks for the email or username first', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ConfirmEmailScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Email or username'), findsOneWidget);
  });
}
