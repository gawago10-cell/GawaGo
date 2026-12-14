import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gawago_mobile/src/shared/models/completion_proof.dart';
import 'package:gawago_mobile/src/shared/models/counter_offer.dart';
import 'package:gawago_mobile/src/shared/widgets/counter_offer_note.dart';
import 'package:gawago_mobile/src/shared/widgets/job_history_download_bar.dart';

void main() {
  test('completion proofs read from the API list and skip junk', () {
    final proofs = CompletionProof.listFrom([
      {'id': 4, 'kind': 'photo', 'url': 'http://x/api/jobs/completion-proofs/4/'},
      {'id': 5, 'kind': 'video', 'url': 'http://x/api/jobs/completion-proofs/5/'},
      'not a map',
    ]);
    expect(proofs.length, 2);
    expect(proofs.last.isVideo, isTrue);
    expect(CompletionProof.listFrom(null), isEmpty);
  });

  test('a counter offer reads its rate, date and status', () {
    final offer = CounterOffer.fromJson({
      'id': 9,
      'proposed_rate': '650.00',
      'proposed_start_date': '2026-12-20',
      'message': 'Includes groceries',
      'status': 'pending',
    })!;
    expect(offer.proposedRate, 650.0);
    expect(offer.isPending, isTrue);
    expect(CounterOffer.fromJson(null), isNull);
  });

  testWidgets('the household can accept or decline an open offer', (
    tester,
  ) async {
    var answer = '';
    const offer = CounterOffer(
      id: 1,
      proposedRate: 650,
      proposedStartDate: '',
      message: '',
      status: 'pending',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CounterOfferNote(
            offer: offer,
            rateTypeLabel: 'Per Day',
            workerName: 'Ben',
            onAccept: () => answer = 'accept',
            onDecline: () => answer = 'decline',
          ),
        ),
      ),
    );
    expect(find.textContaining('PHP 650.00 per day'), findsOneWidget);
    await tester.tap(find.text('Accept offer'));
    expect(answer, 'accept');
    await tester.tap(find.text('Decline'));
    expect(answer, 'decline');
  });

  testWidgets('an answered offer has no buttons', (tester) async {
    const offer = CounterOffer(
      id: 1,
      proposedRate: 650,
      proposedStartDate: '',
      message: '',
      status: 'declined',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CounterOfferNote(
            offer: offer,
            rateTypeLabel: 'Per Day',
            onAccept: () {},
            onDecline: () {},
          ),
        ),
      ),
    );
    expect(find.text('Accept offer'), findsNothing);
    expect(find.textContaining('Declined'), findsOneWidget);
  });

  testWidgets('the download bar words itself for a worker and a household', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: JobHistoryDownloadBar(isHousehold: false)),
      ),
    );
    expect(find.text('Download my job history'), findsOneWidget);
    expect(find.text('CSV'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: JobHistoryDownloadBar(isHousehold: true)),
      ),
    );
    expect(find.text('Download my employer record'), findsOneWidget);
  });
}
