import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gawago_mobile/src/core/theme/gawago_colors.dart';
import 'package:gawago_mobile/src/shared/models/counter_offer.dart';
import 'package:gawago_mobile/src/shared/widgets/counter_offer_note.dart';
import 'package:gawago_mobile/src/shared/constants/gawago_options.dart';
import 'package:gawago_mobile/src/shared/widgets/landing_about_sections.dart';
import 'package:gawago_mobile/src/shared/widgets/landing_content.dart';
import 'package:gawago_mobile/src/shared/widgets/repost_job_dialog.dart';

// The app screens that were rebuilt to match the website in the
// 2026-12-13 sweep.
void main() {
  group('landing About Us and How it works', () {
    Future<void> pumpPage(
      WidgetTester tester,
      LandingTab tab, {
      VoidCallback? onPostJob,
      VoidCallback? onFindWork,
      ValueChanged<LandingTab>? onNavigate,
    }) async {
      tester.view.physicalSize = const Size(412, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LandingAboutPage(
                tab: tab,
                onNavigate: onNavigate ?? (_) {},
                onHome: () {},
                onPostJob: onPostJob ?? () {},
                onFindWork: onFindWork ?? () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Who we are shows the mission, vision and the city map', (
      tester,
    ) async {
      await pumpPage(tester, LandingTab.who);
      expect(find.text('About GawaGo'), findsOneWidget);
      expect(find.text('Who we are'), findsOneWidget);
      expect(find.text(landingMission), findsOneWidget);
      expect(find.text(landingVision), findsOneWidget);
      expect(find.text('Tayabas City, Quezon'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Map of the Tayabas City boundary'),
        findsOneWidget,
      );
      expect(
        find.text('Map data © OpenStreetMap contributors'),
        findsOneWidget,
      );
    });

    testWidgets('How it works shows numbered steps, the side switch and the '
        'radius map', (tester) async {
      var posted = 0;
      var found = 0;
      final opened = <LandingTab>[];
      await pumpPage(
        tester,
        LandingTab.households,
        onPostJob: () => posted++,
        onFindWork: () => found++,
        onNavigate: opened.add,
      );
      expect(find.text('How it works'), findsOneWidget);
      expect(find.text('Hiring help, in four steps'), findsOneWidget);
      for (final (title, _) in householdAudience.rows) {
        expect(find.text(title), findsOneWidget);
      }
      for (final chip in landingRadiusChips) {
        expect(find.text(chip), findsOneWidget);
      }
      expect(find.text('Workers inside your distance'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Post a Job'));
      expect(posted, 1);
      await tester.tap(find.text("Looking for work? See the worker's steps"));
      await tester.tap(find.text('For workers'));
      expect(opened, [LandingTab.workers, LandingTab.workers]);
      expect(found, 0);
    });

    testWidgets('the worker side has its own steps and button', (tester) async {
      var found = 0;
      await pumpPage(tester, LandingTab.workers, onFindWork: () => found++);
      expect(find.text('Finding work, in four steps'), findsOneWidget);
      expect(find.text('Jobs inside your distance'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Find Work'));
      expect(found, 1);
    });

    testWidgets('Services describes every service and leaves out Other', (
      tester,
    ) async {
      await pumpPage(tester, LandingTab.services);
      for (final entry in landingServiceInfo.entries) {
        expect(find.text(entry.key), findsOneWidget);
        expect(find.text(entry.value), findsOneWidget);
      }
      expect(find.text('Other'), findsNothing);
      expect(find.text('Household help'.toUpperCase()), findsOneWidget);
    });

    testWidgets('Trust & safety lists the six rules', (tester) async {
      await pumpPage(tester, LandingTab.trust);
      for (final point in landingTrustPoints) {
        expect(find.text(point.title), findsOneWidget);
      }
    });

    testWidgets('every service in the content is a catalog skill', (
      tester,
    ) async {
      final listed = [for (final (_, items) in landingServiceGroups) ...items];
      expect(
        listed,
        gawagoSkills.where((skill) => skill != gawagoOtherSkill).toList(),
      );
      expect(landingServiceInfo.keys.toSet(), listed.toSet());
    });
  });

  group('landing menu, trust strip and footer', () {
    testWidgets('the menu opens each group and its items', (tester) async {
      final opened = <LandingTab>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LandingMenuPanel(onNavigate: opened.add),
            ),
          ),
        ),
      );
      expect(find.text('ABOUT'), findsOneWidget);
      expect(find.text('HOW IT WORKS'), findsOneWidget);
      expect(find.text('SERVICES'), findsOneWidget);
      expect(find.text('TRUST & SAFETY'), findsOneWidget);
      expect(find.text('FOR HOUSEHOLDS'), findsNothing);

      await tester.tap(find.text('HOW IT WORKS'));
      await tester.pumpAndSettle();
      expect(find.text('FOR WORKERS'), findsOneWidget);
      await tester.tap(find.text('FOR WORKERS'));
      expect(opened, [LandingTab.workers]);

      // About, Services and Trust & safety open their screen in one tap.
      await tester.tap(find.text('ABOUT'));
      await tester.tap(find.text('SERVICES'));
      await tester.tap(find.text('TRUST & SAFETY'));
      await tester.pumpAndSettle();
      expect(opened, [
        LandingTab.workers,
        LandingTab.who,
        LandingTab.services,
        LandingTab.trust,
      ]);
      expect(find.text('PLUMBING'), findsNothing);
      expect(find.text('MISSION & VISION'), findsNothing);
      expect(find.text('CONFIDENTIAL COMPLAINTS'), findsNothing);
    });

    testWidgets('the trust strip shows four cards and a way in', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LandingTrustStrip(onReadMore: () => opened++),
            ),
          ),
        ),
      );
      expect(find.text('Built so you can trust who you hire'), findsOneWidget);
      for (final point in landingTrustStripPoints) {
        expect(find.text(point.title), findsOneWidget);
      }
      expect(landingTrustStripPoints, hasLength(4));
      await tester.tap(find.text('Read more on the About Us page'));
      expect(opened, 1);
    });

    testWidgets('the footer carries the contact details and links', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <LandingTab>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LandingFooter(onNavigate: opened.add),
            ),
          ),
        ),
      );
      expect(find.text('gawago10@gmail.com'), findsOneWidget);
      expect(find.text('0999 441 7735'), findsOneWidget);
      expect(find.text('Tayabas City, Quezon'), findsOneWidget);
      await tester.tap(find.text('How it works'));
      await tester.tap(find.text('About Us'));
      expect(opened, [LandingTab.households, LandingTab.who]);
      expect(
        find.text('© ${DateTime.now().year} GawaGo. All rights reserved.'),
        findsOneWidget,
      );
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
