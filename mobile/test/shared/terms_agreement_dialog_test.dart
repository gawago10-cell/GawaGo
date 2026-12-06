import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/api/terms_models.dart';
import 'package:gawago_mobile/src/core/errors/api_error.dart';
import 'package:gawago_mobile/src/shared/widgets/terms_agreement_dialog.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _terms = TermsDocument(
  version: '2026-12-06',
  title: 'Terms & Agreements',
  agreementLabel: 'I have read and agree to the Terms and Agreements',
  sections: [
    TermsSection(
      heading: 'About GawaGo',
      paragraphs: ['GawaGo is a platform, not an employer.'],
    ),
    TermsSection(
      heading: 'Your account',
      bullets: ['GawaGo serves Tayabas City only.'],
    ),
  ],
);

ApiException _refusal(String code) => ApiException(
  'refused',
  statusCode: 400,
  type: ApiErrorType.validation,
  data: {'code': code},
);

void main() {
  late TermsOutcome? outcome;
  late int accepted;

  Future<void> open(
    WidgetTester tester, {
    Future<void> Function(TermsDocument)? accept,
    Future<TermsDocument> Function()? reload,
  }) async {
    outcome = null;
    accepted = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                outcome = await showTermsAgreementDialog(
                  context,
                  terms: _terms,
                  accept:
                      accept ??
                      (shown) async {
                        accepted++;
                      },
                  reload: reload ?? () async => _terms,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder acceptButton() =>
      find.widgetWithText(FilledButton, 'Accept & Create Account');

  testWidgets('shows the terms and keeps Accept off until the box is ticked', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Terms & Agreements'), findsOneWidget);
    expect(find.text('About GawaGo'), findsOneWidget);
    expect(find.text('GawaGo serves Tayabas City only.'), findsOneWidget);
    expect(tester.widget<FilledButton>(acceptButton()).onPressed, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(tester.widget<FilledButton>(acceptButton()).onPressed, isNotNull);
  });

  testWidgets('accepting runs the accept call and closes as accepted', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(acceptButton());
    await tester.pumpAndSettle();

    expect(accepted, 1);
    expect(outcome, TermsOutcome.accepted);
  });

  testWidgets('cancelling accepts nothing', (tester) async {
    await open(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(accepted, 0);
    expect(outcome, TermsOutcome.cancelled);
  });

  testWidgets('the close button also accepts nothing', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(outcome, TermsOutcome.cancelled);
  });

  testWidgets('updated terms are reloaded and must be ticked again', (
    tester,
  ) async {
    var reloads = 0;
    await open(
      tester,
      accept: (shown) async => throw _refusal('terms_changed'),
      reload: () async {
        reloads++;
        return _terms;
      },
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(acceptButton());
    await tester.pumpAndSettle();

    expect(reloads, 1);
    expect(
      find.text('The Terms & Agreements were updated. Please read them again.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(acceptButton()).onPressed, isNull);
    expect(outcome, isNull);
  });

  testWidgets('a timed-out page closes as expired', (tester) async {
    await open(
      tester,
      accept: (shown) async => throw _refusal('terms_expired'),
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(acceptButton());
    await tester.pumpAndSettle();

    expect(outcome, TermsOutcome.expired);
  });

  test('the backend reply is read into a document', () {
    final document = TermsDocument.fromJson({
      'version': 'v1',
      'sections': [
        {
          'heading': 'One',
          'paragraphs': ['a'],
          'bullets': ['b', 'c'],
        },
      ],
    });

    expect(document.version, 'v1');
    expect(document.title, 'Terms & Agreements');
    expect(
      document.agreementLabel,
      'I have read and agree to the Terms and Agreements',
    );
    expect(document.sections.single.bullets, ['b', 'c']);
  });

  test('a code reply from an older backend does not ask for terms', () {
    expect(SignupCodeResult.fromJson({'detail': 'ok'}).termsRequired, isFalse);
    final held = SignupCodeResult.fromJson({
      'terms_required': true,
      'terms_token': 'tok',
      'terms_version': 'v1',
    });
    expect(held.termsRequired, isTrue);
    expect(held.termsToken, 'tok');
  });

  group('the API calls', () {
    tearDown(GawaGoApi.resetClient);

    test(
      'the code check asks for the terms step and reads the token',
      () async {
        late Map<String, dynamic> sent;
        GawaGoApi.setClient(
          MockClient((request) async {
            expect(request.url.path, endsWith('/accounts/verify-signup/'));
            sent = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response(
              jsonEncode({
                'terms_required': true,
                'terms_token': 'tok-1',
                'terms_version': '2026-12-06',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );

        final result = await GawaGoApi.verifySignupCode(
          accountRef: 'ref',
          token: ' 123456 ',
        );

        expect(sent['terms_step'], isTrue);
        expect(sent['token'], '123456');
        expect(result.termsRequired, isTrue);
        expect(result.termsToken, 'tok-1');
      },
    );

    test('accepting posts the token and the version that was shown', () async {
      late Map<String, dynamic> sent;
      GawaGoApi.setClient(
        MockClient((request) async {
          expect(request.url.path, endsWith('/accounts/accept-terms/'));
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'detail': 'Account confirmed.'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      await GawaGoApi.acceptTerms(termsToken: 'tok-1', termsVersion: 'v1');

      expect(sent, {'terms_token': 'tok-1', 'terms_version': 'v1'});
    });

    test(
      'a terms reply with no sections is treated as a failed load',
      () async {
        GawaGoApi.setClient(
          MockClient(
            (request) async => http.Response(
              jsonEncode({'version': 'v1', 'sections': []}),
              200,
              headers: {'content-type': 'application/json'},
            ),
          ),
        );

        expect(GawaGoApi.fetchTerms(), throwsA(isA<ApiException>()));
      },
    );
  });
}
