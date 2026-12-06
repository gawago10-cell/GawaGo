import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/ai_match_breakdown.dart';
import 'package:gawago_mobile/src/shared/widgets/profile_section.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('an exact match reads as a full skill fit, not its 40% share', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AiMatchBreakdown(
          skillContribution: 0.4,
          proximityContribution: 0.15,
          ratingContribution: 0.15,
          rateContribution: 0.1,
          certificateContribution: 0.1,
          historyContribution: 0.1,
          certificateMatch: 'relevant',
          historyJobs: 5,
          ratingValue: 5,
          rateMatch: 'within',
          skillSimilarity: 1,
          distanceKm: 0,
          exactSkillMatch: true,
        ),
      ),
    );

    expect(
      find.text(
        'Why this match: 100% skill fit (exact skill match), '
        'under 0.1 km away, rated 5.0 of 5, '
        "rate within the job's pay, certificate for this skill, "
        '5 completed jobs in this skill',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        '100% match: 40 points from skill fit, 15 from distance, '
        '15 from rating, 10 from rate fit, 10 from certificates, '
        '10 from employment history',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an unrated worker with no listed rate reads as neutral', (
    tester,
  ) async {
    // 0.4 + 0.15 + 0.105 (3.5 of 5) + 0.05 (half the rate category) = 70.5%.
    await tester.pumpWidget(
      _host(
        const AiMatchBreakdown(
          skillContribution: 0.4,
          proximityContribution: 0.15,
          ratingContribution: 0.105,
          rateContribution: 0.05,
          ratingValue: 3.5,
          ratingIsDefault: true,
          skillSimilarity: 1,
          distanceKm: 0,
          exactSkillMatch: true,
        ),
      ),
    );

    expect(
      find.textContaining(
        'not rated yet (counted as 3.5), no rate to compare',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a rate above the pay says so', (tester) async {
    await tester.pumpWidget(
      _host(
        const AiMatchBreakdown(
          skillContribution: 0.4,
          proximityContribution: 0.1,
          ratingContribution: 0.12,
          rateContribution: 0.05,
          ratingValue: 4,
          rateMatch: 'above',
          skillSimilarity: 1,
          distanceKm: 1,
          exactSkillMatch: true,
        ),
      ),
    );

    expect(
      find.textContaining("rated 4.0 of 5, rate above the job's pay"),
      findsOneWidget,
    );
  });

  testWidgets('renders nothing when there is no score to explain', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AiMatchBreakdown(
          skillContribution: 0,
          proximityContribution: 0,
          skillSimilarity: 0,
          distanceKm: null,
          exactSkillMatch: false,
        ),
      ),
    );

    expect(find.textContaining('Why this match'), findsNothing);
  });

  testWidgets('employment history chips show each skill rating', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const JobSkillRatingChips(
          ratings: [MapEntry('House Cleaning', 4.5), MapEntry('Laundry', 4.0)],
        ),
      ),
    );

    expect(find.text('House Cleaning ★ 4.5'), findsOneWidget);
    expect(find.text('Laundry ★ 4.0'), findsOneWidget);
  });

  testWidgets('no chips when the job has no skill ratings', (tester) async {
    await tester.pumpWidget(_host(const JobSkillRatingChips(ratings: [])));

    expect(find.textContaining('★'), findsNothing);
  });
}
