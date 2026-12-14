import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gawago_mobile/src/core/theme/gawago_colors.dart';
import 'package:gawago_mobile/src/shared/models/counter_offer.dart';
import 'package:gawago_mobile/src/shared/widgets/counter_offer_note.dart';
import 'package:gawago_mobile/src/shared/widgets/landing_about_sections.dart';
import 'package:gawago_mobile/src/shared/widgets/repost_job_dialog.dart';

// The app screens that were rebuilt to match the website in the
// 2026-12-13 sweep.
void main() {
  group('landing "Everything in one place"', () {
    Future<void> pump(
      WidgetTester tester, {
      VoidCallback? onPostJob,
      VoidCallback? onFindWork,
      Map<String, dynamic> summary = const {
        'openJobs': 6,
        'verifiedWorkers': 7,
        'completedJobs': 8,
        'totalAccounts': 16,
      },
    }) async {
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LandingAboutSections(
                onPostJob: onPostJob ?? () {},
                onFindWork: onFindWork ?? () {},
                summary: Future.value(summary),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the four totals and the steps first', (tester) async {
      await pump(tester);
      expect(find.text('Everything in one place'), findsOneWidget);
      for (final (value, label) in [
        ('6', 'Open jobs'),
        ('7', 'Verified workers'),
        ('8', 'Jobs completed'),
        ('16', 'Accounts'),
      ]) {
        expect(find.text(value), findsOneWidget);
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Post or browse'), findsOneWidget);
      expect(
        find.text(
          'The household marks the job done, then both sides leave a '
          'review. Ratings build a fair reputation.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a missing total is left out, as the website does', (
      tester,
    ) async {
      await pump(tester, summary: const {'openJobs': 3});
      expect(find.text('Open jobs'), findsOneWidget);
      expect(find.text('Accounts'), findsNothing);
    });

    testWidgets('each tab shows the website wording and its button', (
      tester,
    ) async {
      var posted = 0;
      var found = 0;
      await pump(tester, onPostJob: () => posted++, onFindWork: () => found++);

      await tester.tap(find.text('For households'));
      await tester.pumpAndSettle();
      expect(
        find.text('Download your employer record as CSV or PDF'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Post a Job'));
      expect(posted, 1);

      await tester.tap(find.text('For workers'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Find jobs near you on a list or a map, filtered by your search '
          'radius',
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Find Work'));
      expect(found, 1);

      await tester.tap(find.text('Services'));
      await tester.pumpAndSettle();
      expect(find.text('House Cleaning'), findsOneWidget);
      expect(find.text('Other'), findsNothing);

      await tester.tap(find.text('Trust & safety'));
      await tester.pumpAndSettle();
      expect(find.text('Confidential complaints'), findsOneWidget);
    });
  });

  group('counter offer note', () {
    const offer = CounterOffer(
      id: 1,
      proposedRate: 650,
      proposedStartDate: '2026-12-20',
      message: 'Includes groceries',
      status: 'pending',
    );

    Color? noteColor(WidgetTester tester) {
      final box = tester.widget<Container>(
        find
            .ancestor(
              of: find.byType(RichText).first,
              matching: find.byType(Container),
            )
            .first,
      );
      return (box.decoration as BoxDecoration?)?.color;
    }

    testWidgets('the worker reads their own offer on the leaf tint', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CounterOfferNote(offer: offer, rateTypeLabel: 'per day'),
          ),
        ),
      );
      expect(find.textContaining('You proposed'), findsOneWidget);
      expect(noteColor(tester), GawaGoColors.leafTint);
      expect(find.text('Accept offer'), findsNothing);
    });

    testWidgets('the household reads it on cream with small buttons', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CounterOfferNote(
              offer: offer,
              rateTypeLabel: 'per day',
              workerName: 'Maria Santos',
              onAccept: () {},
              onDecline: () {},
            ),
          ),
        ),
      );
      expect(find.textContaining('Maria Santos proposed'), findsOneWidget);
      expect(noteColor(tester), const Color(0xFFF7F4EC));
      expect(
        tester
            .getSize(find.widgetWithText(FilledButton, 'Accept offer'))
            .height,
        31,
      );
      expect(find.widgetWithText(OutlinedButton, 'Decline'), findsOneWidget);
    });
  });

  group('post a cancelled job again', () {
    testWidgets('asks for a start date before posting', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showRepostJobDialog(
                  context,
                  jobTitle: 'Laundry pickup',
                  onRepost: ({required startDate, required endDate}) async {
                    calls++;
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Laundry pickup'), findsOneWidget);
      expect(find.text('Post job again'), findsOneWidget);
      await tester.tap(find.text('Post job again'));
      await tester.pumpAndSettle();
      expect(find.text('Choose the day the job starts.'), findsOneWidget);
      expect(calls, 0);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Post job again'), findsNothing);
      expect(calls, 0);
    });
  });
}
