import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

/// The Smart Matching explainability bar (AGENTS.md I.C), matching the web's
/// `.worker-ai-match-breakdown`. Six categories share the score: skill fit
/// (40), distance (15), rating (15), rate fit (10), certificates (10) and
/// employment history (10). The
/// bar is the match score itself, split into the points each earned; the chips
/// give "points earned / most it can earn" and the words say why. Shared by
/// the worker's "Find Jobs for Me" cards and the household's matched-worker
/// cards so both read the same.
class AiMatchBreakdown extends StatefulWidget {
  const AiMatchBreakdown({
    super.key,
    required this.skillContribution,
    required this.proximityContribution,
    this.certificateContribution = 0,
    this.historyContribution = 0,
    this.certificateMatch = 'none',
    this.historyJobs = 0,
    this.ratingContribution = 0,
    this.rateContribution = 0,
    this.ratingValue = 0,
    this.ratingIsDefault = false,
    this.rateMatch = 'unknown',
    required this.skillSimilarity,
    required this.distanceKm,
    required this.exactSkillMatch,
    this.collapsible = false,
  });

  /// On a phone, show only the bar and a "Why this match?" link that opens
  /// the six parts and the reasons (the website's matched-worker cards).
  final bool collapsible;

  /// The six weighted terms that sum to the match score, each in [0, 1].
  /// All zero hides the breakdown.
  final double skillContribution;
  final double proximityContribution;
  final double certificateContribution;
  final double historyContribution;
  final double ratingContribution;
  final double rateContribution;

  /// The rating counted, out of 5, and whether it is the unrated default.
  final double ratingValue;
  final bool ratingIsDefault;

  /// 'within' (the worker's rate is at or under the job's pay), 'above' or
  /// 'unknown' (nothing to compare).
  final String rateMatch;

  /// 'relevant' (an approved certificate names the job's skill), 'other' (an
  /// approved certificate for something else) or 'none'.
  final String certificateMatch;

  /// Jobs completed in this job's skill.
  final int historyJobs;

  /// The skill fit itself, in [0, 1].
  final double skillSimilarity;
  final double? distanceKm;
  final bool exactSkillMatch;

  static const proximityColor = Color(0xFFF0C040);
  static const certificateColor = Color(0xFFD9A526);
  static const historyColor = Color(0xFFD08A76);
  static const ratingColor = Color(0xFF3F7FBF);
  static const rateColor = Color(0xFF8A63B8);

  @override
  State<AiMatchBreakdown> createState() => _AiMatchBreakdownState();
}

class _AiMatchBreakdownState extends State<AiMatchBreakdown> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final skillContribution = w.skillContribution;
    final proximityContribution = w.proximityContribution;
    final ratingContribution = w.ratingContribution;
    final rateContribution = w.rateContribution;
    final certificateContribution = w.certificateContribution;
    final historyContribution = w.historyContribution;
    final skillSimilarity = w.skillSimilarity;
    final distanceKm = w.distanceKm;
    final ratingValue = w.ratingValue;
    final ratingIsDefault = w.ratingIsDefault;
    final rateMatch = w.rateMatch;
    final certificateMatch = w.certificateMatch;
    final historyJobs = w.historyJobs;
    final exactSkillMatch = w.exactSkillMatch;
    const proximityColor = AiMatchBreakdown.proximityColor;
    const ratingColor = AiMatchBreakdown.ratingColor;
    const rateColor = AiMatchBreakdown.rateColor;
    const certificateColor = AiMatchBreakdown.certificateColor;
    const historyColor = AiMatchBreakdown.historyColor;
    final folded = w.collapsible && MediaQuery.sizeOf(context).width < 600;
    final total =
        skillContribution +
        proximityContribution +
        ratingContribution +
        rateContribution +
        certificateContribution +
        historyContribution;
    if (total <= 0) {
      return const SizedBox.shrink();
    }
    // Rounded so the six always add up to the "N% match" shown with them:
    // each part takes its own rounded points, distance takes what is left.
    final matchPoints = (total * 100).round();
    var remaining = matchPoints;
    int take(double part) {
      final points = (part * 100).round().clamp(0, remaining);
      remaining -= points;
      return points;
    }

    final skillPoints = take(skillContribution);
    final ratingPoints = take(ratingContribution);
    final ratePoints = take(rateContribution);
    final certificatePoints = take(certificateContribution);
    final historyPoints = take(historyContribution);
    final distancePoints = remaining;
    final skillFit = (skillSimilarity * 100).round();
    final km = distanceKm;
    final distanceText = km == null
        ? ''
        : km < 0.1
        ? ', under 0.1 km away'
        : ', ${km.toStringAsFixed(1)} km away';
    final ratingText = ratingValue <= 0
        ? ''
        : ratingIsDefault
        ? ', not rated yet (half credit)'
        : ', rated ${ratingValue.toStringAsFixed(1)} of 5';
    final rateText = switch (rateMatch) {
      'within' => "rate within the job's pay",
      'above' => "rate above the job's pay",
      _ => 'no rate to compare',
    };
    final certificateText = switch (certificateMatch) {
      'relevant' => 'certificate for this skill',
      'other' => 'verified certificate in another skill',
      _ => 'no verified certificate',
    };
    final historyText = historyJobs > 0
        ? '$historyJobs completed ${historyJobs == 1 ? 'job' : 'jobs'} in this skill'
        : 'no completed jobs in this skill yet';

    final parts = <({String label, int points, int most, Color color})>[
      (
        label: 'Skill fit',
        points: skillPoints,
        most: 40,
        color: GawaGoColors.primary,
      ),
      (
        label: 'Distance',
        points: distancePoints,
        most: 15,
        color: proximityColor,
      ),
      (label: 'Rating', points: ratingPoints, most: 15, color: ratingColor),
      (label: 'Rate fit', points: ratePoints, most: 10, color: rateColor),
      (
        label: 'Certificates',
        points: certificatePoints,
        most: 10,
        color: certificateColor,
      ),
      (label: 'History', points: historyPoints, most: 10, color: historyColor),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label:
                '$matchPoints% match: $skillPoints points from skill fit, '
                '$distancePoints from distance, $ratingPoints from rating, '
                '$ratePoints from rate fit, $certificatePoints from '
                'certificates, $historyPoints from employment history',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 6,
                color: GawaGoColors.surfaceMuted,
                child: Row(
                  children: [
                    for (final part in parts)
                      if (part.points > 0)
                        Expanded(
                          flex: part.points,
                          child: Container(color: part.color),
                        ),
                    if (matchPoints < 100)
                      Expanded(
                        flex: 100 - matchPoints,
                        child: const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (folded && !_open) ...[
            const SizedBox(height: 6),
            _whyToggle('Why this match?'),
          ] else ...[
            const SizedBox(height: 5),
            ExcludeSemantics(
              child: Wrap(
                spacing: 10,
                runSpacing: 2,
                children: [
                  for (final part in parts)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: part.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${part.label} ',
                          style: const TextStyle(
                            color: GawaGoColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          '${part.points}',
                          style: const TextStyle(
                            color: GawaGoColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '/${part.most}',
                          style: const TextStyle(
                            color: GawaGoColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Why this match: $skillFit% skill fit'
              '${exactSkillMatch ? ' (exact skill match)' : ''}$distanceText'
              '$ratingText, $rateText, $certificateText, $historyText',
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 11,
              ),
            ),
            if (folded) ...[
              const SizedBox(height: 4),
              _whyToggle('Hide details'),
            ],
          ],
        ],
      ),
    );
  }

  Widget _whyToggle(String label) {
    return Semantics(
      button: true,
      expanded: _open,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            style: const TextStyle(
              color: GawaGoColors.primaryStrong,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ),
    );
  }
}
