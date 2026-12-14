import 'package:flutter/material.dart';

import '../../core/api/gawago_api.dart';
import '../../core/theme/gawago_colors.dart';
import '../constants/gawago_options.dart';

/// The landing page's public totals (`GET analytics/public-summary/`): open
/// jobs, verified workers, completed jobs and accounts. Counts only, for
/// anyone, signed in or not; the website reads the same numbers.
Future<Map<String, dynamic>> fetchPublicSummary() =>
    GawaGoApi.get('/analytics/public-summary/', authenticated: false);

int? publicSummaryCount(Map<String, dynamic>? summary, String key) {
  final value = summary?[key];
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}');
}

/// What GawaGo offers, below the landing hero, as the website's
/// `LandingSections` shows it: a light section with the four totals, then
/// tabs for how it works, households, workers, the services, and trust and
/// safety (panel feedback, 2026-12-07). The wording is the website's.
class LandingAboutSections extends StatefulWidget {
  const LandingAboutSections({
    super.key,
    required this.onPostJob,
    required this.onFindWork,
    this.bottomInset = 0,
    this.summary,
  });

  final VoidCallback onPostJob;
  final VoidCallback onFindWork;

  /// The phone's bottom system inset, so the light section reaches the
  /// bottom edge with its last line clear of the navigation bar.
  final double bottomInset;

  /// For tests; otherwise the totals are fetched.
  final Future<Map<String, dynamic>>? summary;

  @override
  State<LandingAboutSections> createState() => _LandingAboutSectionsState();
}

class _LandingAboutSectionsState extends State<LandingAboutSections> {
  static const _tabs = [
    ('how', 'How it works'),
    ('households', 'For households'),
    ('workers', 'For workers'),
    ('services', 'Services'),
    ('trust', 'Trust & safety'),
  ];

  static const _steps = [
    (
      'Post or browse',
      'A household posts a job with its pay, dates and hours. A worker '
          'browses jobs near them.',
    ),
    (
      'Match',
      'Smart Matching ranks workers for each job and jobs for each worker by '
          'skill, distance, rating, rate and credentials.',
    ),
    (
      'Hire and work',
      'Apply or invite, agree on the terms, and the household hires. The '
          'worker confirms when the work is done.',
    ),
    (
      'Review',
      'The household marks the job done, then both sides leave a review. '
          'Ratings build a fair reputation.',
    ),
  ];

  static const _householdPoints = [
    'Post a job with the rate, dates, hours and the qualifications you need',
    'See matched workers on a map within the distance you choose',
    'Compare applicants and read a worker’s offer or counter offer',
    'Mark the job done and rate the worker',
    'Download your employer record as CSV or PDF',
  ];

  static const _workerPoints = [
    'Find jobs near you on a list or a map, filtered by your search radius',
    'Apply, or accept an invitation, and propose a different rate or start '
        'date',
    'Confirm the work is finished, with photos or a short video as proof',
    'Build a rating, a reputation tier and verified credentials',
    'Download your job history as CSV or PDF',
  ];

  static const _trustPoints = [
    (
      'Verified accounts',
      'Workers and households submit an ID for review before they can post, '
          'apply or hire.',
    ),
    (
      'Tayabas City only',
      'Every worker and job site is pinned inside the city. Signed-out '
          'visitors only see an approximate job location.',
    ),
    (
      'Fair reputation',
      'Only a finished job can be reviewed, and reviews rate quality, '
          'punctuality, communication and professionalism.',
    ),
    (
      'Confidential complaints',
      'A complaint needs a hire and a started job. Only administrators read '
          'it, and the person named is never notified.',
    ),
  ];

  // The website's light section colours.
  static const _ink = GawaGoColors.cardGreen;
  static const _cardLine = Color(0xFFE0E0D6);
  static const _bodyText = Color(0xFF4B5442);

  late final Future<Map<String, dynamic>> _summary =
      widget.summary ?? fetchPublicSummary();
  String _tab = 'how';

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF6F4EC),
      padding: EdgeInsets.fromLTRB(16, 48, 16, 48 + widget.bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Everything in one place',
              style: TextStyle(
                color: _ink,
                fontSize: 28,
                height: 1.2,
                letterSpacing: -0.56,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 20),
          FutureBuilder<Map<String, dynamic>>(
            future: _summary,
            builder: (context, snapshot) {
              final counts = [
                ('Open jobs', publicSummaryCount(snapshot.data, 'openJobs')),
                (
                  'Verified workers',
                  publicSummaryCount(snapshot.data, 'verifiedWorkers'),
                ),
                (
                  'Jobs completed',
                  publicSummaryCount(snapshot.data, 'completedJobs'),
                ),
                (
                  'Accounts',
                  publicSummaryCount(snapshot.data, 'totalAccounts'),
                ),
              ].where((item) => item.$2 != null).toList();
              if (counts.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 28),
                child: _CountGrid(counts: counts),
              );
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (id, label) in _tabs)
                _TabPill(
                  label: label,
                  selected: _tab == id,
                  onTap: () => setState(() => _tab = id),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _cardLine),
            ),
            child: _panel(),
          ),
        ],
      ),
    );
  }

  Widget _panel() {
    switch (_tab) {
      case 'households':
        return _PointsWithAction(
          points: _householdPoints,
          actionLabel: 'Post a Job',
          onAction: widget.onPostJob,
        );
      case 'workers':
        return _PointsWithAction(
          points: _workerPoints,
          actionLabel: 'Find Work',
          onAction: widget.onFindWork,
        );
      case 'services':
        final services = gawagoSkills.where((skill) => skill != 'Other');
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final service in services)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF3E2),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFCFD8B5)),
                ),
                child: Text(
                  service,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 14,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        );
      case 'trust':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (title, text)) in _trustPoints.indexed) ...[
              if (index > 0) const SizedBox(height: 20),
              _TitledText(title: title, text: text),
            ],
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (title, text)) in _steps.indexed) ...[
              if (index > 0) const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: GawaGoColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      label: 'Step ${index + 1}',
                      child: _TitledText(title: title, text: text),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
    }
  }
}

/// The website's two-by-two count tiles.
class _CountGrid extends StatelessWidget {
  const _CountGrid({required this.counts});

  final List<(String, int?)> counts;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < counts.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 12));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _CountTile(count: counts[i])),
              const SizedBox(width: 12),
              Expanded(
                child: i + 1 < counts.length
                    ? _CountTile(count: counts[i + 1])
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({required this.count});

  final (String, int?) count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _LandingAboutSectionsState._cardLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${count.$2}',
            style: const TextStyle(
              color: _LandingAboutSectionsState._ink,
              fontSize: 26,
              height: 1.1,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            count.$1,
            style: const TextStyle(
              color: Color(0xFF5A6350),
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const ink = _LandingAboutSectionsState._ink;
    final radius = BorderRadius.circular(999);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? ink : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: selected ? ink : const Color(0xFFCFD3C0)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : ink,
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitledText extends StatelessWidget {
  const _TitledText({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _LandingAboutSectionsState._ink,
            fontSize: 16,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          style: const TextStyle(
            color: _LandingAboutSectionsState._bodyText,
            fontSize: 14,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

/// A bulleted list, then the website's small leaf button.
class _PointsWithAction extends StatelessWidget {
  const _PointsWithAction({
    required this.points,
    required this.actionLabel,
    required this.onAction,
  });

  final List<String> points;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: _LandingAboutSectionsState._ink,
      fontSize: 16,
      height: 1.7,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final point in points)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(
                width: 20,
                child: ExcludeSemantics(child: Text('•', style: style)),
              ),
              Expanded(child: Text(point, style: style)),
            ],
          ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: onAction,
          style: FilledButton.styleFrom(
            backgroundColor: GawaGoColors.primary,
            foregroundColor: GawaGoColors.onPrimary,
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            textStyle: const TextStyle(
              fontFamily: GawaGoColors.fontBody,
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: Text(actionLabel),
        ),
      ],
    );
  }
}
