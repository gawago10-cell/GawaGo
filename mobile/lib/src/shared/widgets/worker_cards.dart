import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';

const _cardBorder = GawaGoColors.border;

/// Circular match meter: the share of a worker's content-based fit, drawn the
/// same way on the AI match cards and the applicant cards so one number means
/// one thing everywhere.
class WorkerMatchRing extends StatelessWidget {
  const WorkerMatchRing({
    super.key,
    required this.score,
    this.size = 46,
    this.onPhoto = false,
  });

  /// 0-1 content-based score.
  final double score;
  final double size;

  /// Over a photo the label sits on a dark backdrop, so it flips to white
  /// instead of the ring's own colour.
  final bool onPhoto;

  @override
  Widget build(BuildContext context) {
    final percent = (score.clamp(0, 1) * 100).round();
    final strong = percent >= 85;
    final color = strong ? GawaGoColors.primary : GawaGoColors.primaryLight;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              value: percent / 100,
              strokeWidth: 4,
              backgroundColor: onPhoto
                  ? Colors.white.withValues(alpha: 0.35)
                  : GawaGoColors.border,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          Text(
            '$percent%',
            style: TextStyle(
              color: onPhoto ? Colors.white : color,
              fontSize: size * 0.24,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

/// Five stars plus the numeric rating and review count, as the website's
/// `gg-star-row`: leaf stars for the rating, pale ones for the rest, and
/// "No ratings yet" beside five pale stars so a new worker doesn't read as a
/// zero-star one.
class WorkerStarRow extends StatelessWidget {
  const WorkerStarRow({
    super.key,
    required this.ratingLabel,
    required this.ratingCount,
    this.starSize = 13,
  });

  final String ratingLabel;
  final int ratingCount;
  final double starSize;

  static const _emptyStar = Color(0xFFD9D4C8);
  static const _textStyle = TextStyle(
    color: GawaGoColors.inkMuted,
    fontSize: 13.28,
    height: 1.5,
    letterSpacing: 0,
  );

  static double? parseRating(String label) {
    final match = RegExp(r'\d+(\.\d+)?').firstMatch(label);
    if (match == null) return null;
    final value = double.tryParse(match.group(0)!);
    return value != null && value > 0 ? value : null;
  }

  @override
  Widget build(BuildContext context) {
    final value = parseRating(ratingLabel);
    final rounded = value?.round() ?? 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2.4,
      children: [
        ...List.generate(
          5,
          (index) => Icon(
            Icons.star_rounded,
            size: starSize,
            color: index < rounded ? GawaGoColors.primary : _emptyStar,
          ),
        ),
        if (value == null)
          const Padding(
            padding: EdgeInsets.only(left: 3.2),
            child: Text('No ratings yet', style: _textStyle),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(left: 4.8),
            child: Text(
              value.toStringAsFixed(1),
              style: _textStyle.copyWith(
                color: GawaGoColors.ink,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (ratingCount > 0)
            Padding(
              padding: const EdgeInsets.only(left: 3.2),
              child: Text('($ratingCount)', style: _textStyle),
            ),
        ],
      ],
    );
  }
}

/// A worker's photo, falling back to their initials whenever there is no
/// photo on file or the image can't be fetched.
class WorkerPhoto extends StatelessWidget {
  const WorkerPhoto({
    super.key,
    required this.photoUrl,
    required this.name,
    required this.size,
    this.radius = 999,
    this.fontSize,
  });

  final String photoUrl;
  final String name;
  final double size;
  final double radius;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: GawaGoColors.primary,
      child: Text(
        _initials(name),
        style: TextStyle(
          color: GawaGoColors.onPrimary,
          fontSize: fontSize ?? size * 0.36,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: photoUrl.trim().isEmpty
            ? fallback
            : Image.network(
                photoUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

/// The first two letters of the name, as the website's worker photos show
/// them ("Ana Villareal" reads "AN").
String _initials(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return 'W';
  return trimmed
      .substring(0, trimmed.length < 2 ? trimmed.length : 2)
      .toUpperCase();
}

class _SkillChips extends StatelessWidget {
  const _SkillChips({
    required this.skills,
    this.visible = 2,
    this.otherSkill = false,
  });

  final List<String> skills;
  final int visible;

  /// The worker's skills don't fit the job; they're listed because they're
  /// inside its search radius, ranked after every worker whose skill does.
  final bool otherSkill;

  @override
  Widget build(BuildContext context) {
    final extra = skills.length - visible;
    return Wrap(
      spacing: 6.4,
      runSpacing: 6.4,
      children: [
        if (otherSkill) const _Chip(label: 'Different skill', solidOther: true),
        ...skills
            .take(visible)
            .map((skill) => _Chip(label: skill, other: otherSkill)),
        if (extra > 0) _Chip(label: '+$extra', muted: true),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    this.muted = false,
    this.other = false,
    this.solidOther = false,
  });

  final String label;
  final bool muted;

  /// Yellow, for a worker whose skills don't fit the job.
  final bool other;
  final bool solidOther;

  // The website's skill chips on both lists (`.gg-match-skills span`,
  // `.gg-applicant-tags span`): outlined, a faint leaf fill, 12.48 px.
  static const _leafFill = Color(0x1F9EBF5E);
  static const _mutedFill = Color(0x0F1F2A19);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 4.8),
      decoration: BoxDecoration(
        color: solidOther
            ? GawaGoColors.otherSkill
            : other
            ? GawaGoColors.otherSkillTint
            : muted
            ? _mutedFill
            : _leafFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: solidOther
              ? GawaGoColors.otherSkill
              : other
              ? GawaGoColors.otherSkillLine
              : muted
              ? GawaGoColors.lineStrong
              : GawaGoColors.leafLine,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: solidOther
              ? GawaGoColors.onOtherSkill
              : other
              ? GawaGoColors.otherSkillText
              : muted
              ? GawaGoColors.inkMuted
              : GawaGoColors.leafDeep,
          fontSize: 12.48,
          height: 1.5,
          letterSpacing: 0,
          fontWeight: solidOther ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
    );
  }
}

/// The photo-topped card the AI match list is built from.
class WorkerMatchCard extends StatelessWidget {
  const WorkerMatchCard({
    super.key,
    required this.name,
    required this.locationLabel,
    required this.photoUrl,
    required this.verified,
    required this.matchScore,
    required this.ratingLabel,
    required this.ratingCount,
    required this.distanceLabel,
    required this.completedJobs,
    required this.rateLabel,
    required this.skills,
    required this.bio,
    required this.onViewProfile,
    required this.onSendRequest,
    this.requestSent = false,
    this.requestBlockedLabel,
    this.breakdown,
    this.showScore = true,
    this.otherSkill = false,
  });

  final String name;
  final String locationLabel;
  final String photoUrl;
  final bool verified;
  final double matchScore;

  /// The AI skill-fit-versus-proximity explanation (AGENTS.md I.C).
  final Widget? breakdown;

  /// False on Smart Matching lists: that ranking computes no AI score, so a
  /// ring there would read as a real "0% match".
  final bool showScore;
  final String ratingLabel;
  final int ratingCount;
  final String distanceLabel;
  final int completedJobs;
  final String rateLabel;
  final List<String> skills;

  /// Shown as an "Other skill" chip when the worker's skills don't fit the job.
  final bool otherSkill;
  final String bio;
  final VoidCallback onViewProfile;
  final VoidCallback onSendRequest;
  final bool requestSent;

  /// Set when this worker can't be asked (not verified, withdrew, hired...):
  /// the button is off and shows this instead (fourth scan, 2026-11-01).
  final String? requestBlockedLabel;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Container(
      decoration: BoxDecoration(
        color: otherSkill ? GawaGoColors.otherSkillBg : GawaGoColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: otherSkill ? GawaGoColors.otherSkillLine : _cardBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // On a phone the photo is a short header row (photo or initials,
          // name, badges, ring) as on the website, so about two cards fit on a
          // screen. Beyond it: 4:3, capped so a wide window doesn't turn the
          // photo into the whole card.
          if (compact)
            _CompactMatchHeader(
              name: name,
              locationLabel: locationLabel,
              photoUrl: photoUrl,
              verified: verified,
              rateLabel: rateLabel,
              otherSkill: otherSkill,
              showScore: showScore,
              matchScore: matchScore,
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _PhotoBackdrop(
                      photoUrl: photoUrl,
                      name: name,
                      other: otherSkill,
                    ),
                    if (otherSkill)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: GawaGoColors.otherSkill.withValues(
                            alpha: 0.28,
                          ),
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x521A2415),
                            Color(0x001A2415),
                            Color(0xC71A2415),
                          ],
                          stops: [0, 0.38, 1],
                        ),
                      ),
                    ),
                    if (verified)
                      const Positioned(
                        top: 10,
                        left: 10,
                        child: _DarkPill(label: '✓ Verified'),
                      ),
                    if (showScore)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: WorkerMatchRing(
                          score: matchScore,
                          size: 46,
                          onPhoto: true,
                        ),
                      ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 10,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  locationLabel.isEmpty
                                      ? 'Location not set'
                                      : locationLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (rateLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            _DarkPill(label: rateLabel, radius: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    WorkerStarRow(
                      ratingLabel: ratingLabel,
                      ratingCount: ratingCount,
                    ),
                    Text(
                      '· $distanceLabel',
                      style: const TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '· $completedJobs ${completedJobs == 1 ? 'job' : 'jobs'}',
                      style: const TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                ?breakdown,
                if (skills.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _SkillChips(skills: skills, otherSkill: otherSkill),
                ],
                if (bio.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    bio.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: GawaGoColors.textMuted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _MatchActions(
                  onViewProfile: onViewProfile,
                  onSendRequest: onSendRequest,
                  requestSent: requestSent,
                  requestBlockedLabel: requestBlockedLabel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// View Profile + the request button on one row, as on the website.
class _MatchActions extends StatelessWidget {
  const _MatchActions({
    required this.onViewProfile,
    required this.onSendRequest,
    required this.requestSent,
    required this.requestBlockedLabel,
  });

  final VoidCallback onViewProfile;
  final VoidCallback onSendRequest;
  final bool requestSent;
  final String? requestBlockedLabel;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.sizeOf(context).width < 600;
    final profile = OutlinedButton(
      onPressed: onViewProfile,
      style: OutlinedButton.styleFrom(
        foregroundColor: GawaGoColors.ink,
        side: const BorderSide(color: _cardBorder),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: const Text(
        'View Profile',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13.6, fontWeight: FontWeight.w700),
      ),
    );
    final request = FilledButton(
      onPressed: requestSent || requestBlockedLabel != null
          ? null
          : onSendRequest,
      style: FilledButton.styleFrom(
        backgroundColor: GawaGoColors.primary,
        foregroundColor: GawaGoColors.onPrimary,
        // The website's greyed button: visible, not a ghost.
        disabledBackgroundColor: const Color(0xFFECE6D6),
        disabledForegroundColor: const Color(0xFF6B6F5C),
        padding: const EdgeInsets.symmetric(vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(
        requestBlockedLabel ??
            (requestSent ? 'Request sent' : 'Send a Request to Worker'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13.6, fontWeight: FontWeight.w700),
      ),
    );
    if (stacked) {
      // One row on a phone too (as on the website): View Profile takes its
      // own width and the request button the rest.
      return Row(
        children: [
          profile,
          const SizedBox(width: 10),
          Expanded(child: request),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: profile),
        const SizedBox(width: 10),
        Expanded(child: request),
      ],
    );
  }
}

/// A match card's top on a phone: a 52 px photo or initials circle, the
/// name and barangay, the Verified and rate badges, and the score ring, on the
/// card's dark (or yellow, for a different skill) band.
class _CompactMatchHeader extends StatelessWidget {
  const _CompactMatchHeader({
    required this.name,
    required this.locationLabel,
    required this.photoUrl,
    required this.verified,
    required this.rateLabel,
    required this.otherSkill,
    required this.showScore,
    required this.matchScore,
  });

  final String name;
  final String locationLabel;
  final String photoUrl;
  final bool verified;
  final String rateLabel;
  final bool otherSkill;
  final bool showScore;
  final double matchScore;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: otherSkill ? GawaGoColors.otherSkillDark : GawaGoColors.sidebar,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox(
              width: 52,
              height: 52,
              child: _PhotoBackdrop(
                photoUrl: photoUrl,
                name: name,
                other: otherSkill,
                initialsSize: 18,
                fallbackColor: const Color(0x1FFFFFFF),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  locationLabel.isEmpty ? 'Location not set' : locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                if (verified || rateLabel.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (verified) const _LightPill(label: '✓ Verified'),
                      if (rateLabel.isNotEmpty) _LightPill(label: rateLabel),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (showScore) ...[
            const SizedBox(width: 10),
            WorkerMatchRing(score: matchScore, size: 46, onPhoto: true),
          ],
        ],
      ),
    );
  }
}

class _LightPill extends StatelessWidget {
  const _LightPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PhotoBackdrop extends StatelessWidget {
  const _PhotoBackdrop({
    required this.photoUrl,
    required this.name,
    this.other = false,
    this.initialsSize = 38,
    this.fallbackColor,
  });

  final String photoUrl;
  final String name;
  final double initialsSize;

  /// Overrides the initials backdrop colour (the compact header's circle).
  final Color? fallbackColor;

  /// A worker whose skills don't fit the job gets a yellow initials backdrop.
  final bool other;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color:
          fallbackColor ??
          (other ? GawaGoColors.otherSkillDark : GawaGoColors.sidebar),
      alignment: Alignment.center,
      child: Text(
        _initials(name),
        style: TextStyle(
          fontFamily: GawaGoColors.fontHeading,
          color: Colors.white,
          fontSize: initialsSize,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    if (photoUrl.trim().isEmpty) return fallback;
    return Image.network(
      photoUrl,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _DarkPill extends StatelessWidget {
  const _DarkPill({required this.label, this.radius = 999});

  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xD91A2415),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// One applicant in the "Applicants" modal: the same worker facts as a match
/// card, plus the three responses a household can give.
class ApplicantCard extends StatelessWidget {
  const ApplicantCard({
    super.key,
    required this.name,
    required this.locationLabel,
    required this.photoUrl,
    required this.verified,
    required this.matchScore,
    required this.ratingLabel,
    required this.ratingCount,
    required this.rateLabel,
    required this.completedJobs,
    required this.skills,
    required this.bio,
    required this.appliedAgo,
    required this.isTopMatch,
    required this.statusLabel,
    required this.onDecline,
    required this.onViewProfile,
    required this.onAccept,
    this.invited = false,
    this.onWithdrawInvite,
    this.extra,
    this.stageLabel,
    this.agreedRateLabel = '',
    this.acceptBlockedLabel,
    this.hired = false,
  });

  /// Anything shown under the bio, e.g. the worker's counter offer.
  final Widget? extra;

  /// The application's stage ("Pending", "Hired", ...), shown as an outlined
  /// pill on every card as on the website. [statusLabel] wins when set.
  final String? stageLabel;

  /// "Agreed rate: PHP 650.00 per day" once a counter offer was accepted.
  final String agreedRateLabel;

  /// Reads "Invited ..." instead of "Applied ...".
  final bool invited;

  /// Takes back a hire request still waiting on the worker; shown beside
  /// View Profile on an invited card (the web's "Withdraw invite").
  final VoidCallback? onWithdrawInvite;

  final String name;
  final String locationLabel;
  final String photoUrl;
  final bool verified;
  final double? matchScore;
  final String ratingLabel;
  final int ratingCount;
  final String rateLabel;
  final int completedJobs;
  final List<String> skills;
  final String bio;
  final String appliedAgo;
  final bool isTopMatch;

  /// Shown in the stage pill instead of [stageLabel] ("Not available right
  /// now" for a suspended worker, say).
  final String? statusLabel;

  /// Set when the household can't accept this applicant: the third button is
  /// greyed out and reads this instead ("Hired", "Waiting for worker", "Not
  /// available"), as on the website.
  final String? acceptBlockedLabel;

  /// A hired worker has nothing left to decline, so the first button goes.
  final bool hired;
  final VoidCallback onDecline;
  final VoidCallback onViewProfile;
  final VoidCallback onAccept;

  // The website's `gg-applicant-*` sizes: 16 px padding, 12 px between the
  // card's blocks, a 64 px photo and a 58 px match ring.
  static const _gap = SizedBox(height: 12);
  static const _statStyle = TextStyle(
    color: GawaGoColors.inkMuted,
    fontSize: 13.28,
    height: 1.5,
    letterSpacing: 0,
  );

  @override
  Widget build(BuildContext context) {
    final pill = statusLabel ?? stageLabel;
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GawaGoColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14.4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    WorkerPhoto(
                      photoUrl: photoUrl,
                      name: name,
                      size: 64,
                      radius: 12,
                      fontSize: 16.8,
                    ),
                    const SizedBox(width: 13.6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: GawaGoColors.fontHeading,
                              color: GawaGoColors.ink,
                              fontSize: 16.8,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.168,
                            ),
                          ),
                          const SizedBox(height: 2.4),
                          Text(
                            locationLabel.isEmpty
                                ? 'Location not set'
                                : locationLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _statStyle,
                          ),
                        ],
                      ),
                    ),
                    if (matchScore != null) ...[
                      const SizedBox(width: 13.6),
                      Column(
                        children: [
                          WorkerMatchRing(score: matchScore!, size: 58),
                          const SizedBox(height: 2.4),
                          const Text(
                            'match',
                            style: TextStyle(
                              color: GawaGoColors.inkMuted,
                              fontSize: 10.88,
                              height: 1.5,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                _gap,
                Wrap(
                  spacing: 11.2,
                  runSpacing: 11.2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (verified)
                      Container(
                        width: 20.8,
                        height: 20.8,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: GawaGoColors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: GawaGoColors.onPrimary,
                        ),
                      ),
                    WorkerStarRow(
                      ratingLabel: ratingLabel,
                      ratingCount: ratingCount,
                    ),
                    if (rateLabel.isNotEmpty)
                      Text(
                        rateLabel,
                        style: _statStyle.copyWith(
                          color: GawaGoColors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    Text(
                      '$completedJobs ${completedJobs == 1 ? 'job' : 'jobs'}',
                      style: _statStyle,
                    ),
                  ],
                ),
                if (skills.isNotEmpty) ...[
                  _gap,
                  _SkillChips(skills: skills, visible: 3),
                ],
                if (bio.trim().isNotEmpty) ...[
                  _gap,
                  Text(
                    bio.trim(),
                    style: const TextStyle(
                      color: GawaGoColors.inkMuted,
                      fontSize: 13.92,
                      height: 1.5,
                      letterSpacing: 0,
                    ),
                  ),
                ],
                // The note brings 8 px of its own.
                if (extra != null) ...[const SizedBox(height: 4), extra!],
                if (agreedRateLabel.isNotEmpty) ...[
                  _gap,
                  Text(
                    agreedRateLabel,
                    style: const TextStyle(
                      color: GawaGoColors.inkMuted,
                      fontSize: 14,
                      height: 1.5,
                      letterSpacing: 0,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                _gap,
                // Spread like the website's footnote: "Applied ..." on the
                // left, the stage, then "Top match" at the far right.
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Flexible(
                      child: Text(
                        '${invited ? 'Invited' : 'Applied'}'
                        '${appliedAgo.isEmpty ? '' : ' $appliedAgo'}',
                        style: const TextStyle(
                          color: GawaGoColors.inkMuted,
                          fontSize: 12.48,
                          height: 1.5,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                    if (pill != null) _StagePill(label: pill),
                    // The list is in Smart Matching order; this marks the
                    // highest score, so it says so.
                    if (isTopMatch) const _SoftPill(label: 'Top match'),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: GawaGoColors.line),
          IntrinsicHeight(
            child: Row(
              children: [
                if (!hired) ...[
                  Expanded(
                    child: onWithdrawInvite != null
                        ? _CardAction(
                            label: 'Withdraw invite',
                            onPressed: onWithdrawInvite,
                          )
                        : _CardAction(label: 'Decline', onPressed: onDecline),
                  ),
                  const VerticalDivider(width: 1, color: GawaGoColors.line),
                ],
                Expanded(
                  child: _CardAction(
                    label: 'View Profile',
                    onPressed: onViewProfile,
                  ),
                ),
                const VerticalDivider(width: 1, color: GawaGoColors.primary),
                Expanded(
                  child: _CardAction(
                    label: acceptBlockedLabel ?? 'Accept',
                    onPressed: acceptBlockedLabel == null ? onAccept : null,
                    filled: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final String label;

  /// Null greys the button out (the website's 0.65 opacity).
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.65 : 1,
      child: Material(
        color: filled ? GawaGoColors.primary : GawaGoColors.surface,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13.6, horizontal: 8),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: filled ? GawaGoColors.onPrimary : GawaGoColors.inkMuted,
                fontSize: 13.6,
                height: 1.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The website's `gg-applicant-stage`: an outlined pill in muted ink.
class _StagePill extends StatelessWidget {
  const _StagePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 4.8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: const TextStyle(
          color: GawaGoColors.inkMuted,
          fontSize: 12.48,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// The website's `gg-applicant-top` ("Top match"): a leaf-tinted pill.
class _SoftPill extends StatelessWidget {
  const _SoftPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 4.8),
      decoration: BoxDecoration(
        color: GawaGoColors.leafTint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: const TextStyle(
          color: GawaGoColors.leafDeep,
          fontSize: 12.48,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    );
  }
}
