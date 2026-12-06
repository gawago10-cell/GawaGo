import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/ai_match_breakdown.dart';
import 'package:gawago_mobile/src/shared/widgets/profile_section.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('an exact match reads as a full skill fit, not its 60% share', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AiMatchBreakdown(
          skillContribution: 0.6,
          proximityContribution: 0.2,
          certificateContribution: 0.1,
          historyContribution: 0.1,
          certificateMatch: 'relevant',
          historyJobs: 5,
          skillSimilarity: 1,
          distanceKm: 0,
          exactSkillMatch: true,
        ),
      ),
    );

    expect(
      find.text(
        'Why this match: 100% skill fit (exact skill match), '
        'under 0.1 km away, certificate for this skill, '
        '5 completed jobs in this skill',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        '100% match: 60 points from skill fit, 20 from distance, '
        '10 from certificates, 10 from employment history',
      ),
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
