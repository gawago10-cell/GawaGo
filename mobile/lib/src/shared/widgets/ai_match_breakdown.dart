import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

/// The Smart Matching explainability bar (AGENTS.md I.C), matching the web's
/// `.worker-ai-match-breakdown`. Four categories share the score: skill fit
/// (60), distance (20), certificates (10) and employment history (10). The
/// bar is the match score itself, split into the points each earned; the chips
/// give "points earned / most it can earn" and the words say why. Shared by
/// the worker's "Find Jobs for Me" cards and the household's matched-worker
/// cards so both read the same.
class AiMatchBreakdown extends StatelessWidget {
  const AiMatchBreakdown({
    super.key,
    required this.skillContribution,
    required this.proximityContribution,
    this.certificateContribution = 0,
    this.historyContribution = 0,
    this.certificateMatch = 'none',
    this.historyJobs = 0,
    required this.skillSimilarity,
    required this.distanceKm,
    required this.exactSkillMatch,
  });

  /// The four weighted terms that sum to the match score, each in [0, 1].
  /// All zero hides the breakdown.
  final double skillContribution;
  final double proximityContribution;
  final double certificateContribution;
  final double historyContribution;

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

  @override
  Widget build(BuildContext context) {
    final total =
        skillContribution +
        proximityContribution +
        certificateContribution +
        historyContribution;
    if (total <= 0) {
      return const SizedBox.shrink();
    }
    // Rounded so the four always add up to the "N% match" shown with them.
    final matchPoints = (total * 100).round();
    final skillPoints = (skillContribution * 100).round().clamp(0, matchPoints);
    final certificatePoints = (certificateContribution * 100).round().clamp(
      0,
      matchPoints - skillPoints,
    );
    final historyPoints = (historyContribution * 100).round().clamp(
      0,
      matchPoints - skillPoints - certificatePoints,
    );
    final distancePoints =
        matchPoints - skillPoints - certificatePoints - historyPoints;
    final skillFit = (skillSimilarity * 100).round();
    final km = distanceKm;
    final distanceText = km == null
        ? ''
        : km < 0.1
        ? ', under 0.1 km away'
        : ', ${km.toStringAsFixed(1)} km away';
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
        most: 60,
        color: GawaGoColors.primary,
      ),
      (
        label: 'Distance',
        points: distancePoints,
        most: 20,
        color: proximityColor,
      ),
      (
        label: 'Certificates',
        points: certificatePoints,
        most: 10,
        color: certificateColor,
      ),
      (
        label: 'History',
        points: historyPoints,
        most: 10,
        color: historyColor,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label:
                '$matchPoints% match: $skillPoints points from skill fit, '
                '$distancePoints from distance, $certificatePoints from '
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
            '${exactSkillMatch ? ' (exact skill match)' : ''}$distanceText, '
            '$certificateText, $historyText',
            style: const TextStyle(color: GawaGoColors.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
