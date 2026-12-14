import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';

import '../../core/theme/gawago_colors.dart';
import '../../features/complaints/data/complaint_models.dart';
import '../../features/complaints/data/complaint_repository.dart';
import '../utils/display_formatters.dart';
import 'auth_video_player.dart';
import 'authenticated_image.dart';
import 'authenticated_shell.dart';
import 'complaint_job_picker_dialog.dart';
import 'feather_icon.dart';
import 'report_issue_dialog.dart';

/// "My Complaints" -- issues the signed-in user has filed. Reports about the
/// user are never shown: a report stays confidential from the person it
/// names, and the API only returns reports the caller filed.
///
/// Laid out as the website's MyComplaintsView at phone width: the flag and
/// title over the page, status filters with counts, and a card per
/// complaint with its type, who it's about, status, evidence and resolution.
class MyComplaintsView extends StatefulWidget {
  const MyComplaintsView({
    super.key,
    this.repository = const ComplaintRepository(),
    this.currentUsername,
    this.isHousehold = false,
    this.onOpenJob,
  });

  final ComplaintRepository repository;
  final String? currentUsername;

  /// Which side is filing: a household reports a worker, a worker reports a
  /// household (the complaint types and wording differ).
  final bool isHousehold;

  /// Opens the complaint's job (workers); null hides the link.
  final ValueChanged<int>? onOpenJob;

  @override
  State<MyComplaintsView> createState() => _MyComplaintsViewState();
}

const _statusFilters = [
  'all',
  'submitted',
  'under_review',
  'resolved',
  'closed',
];

// The web's sizes and colours (main.css, .my-report*).
const _leafStrong = GawaGoColors.primaryStrong;
const _cardShadow = [
  BoxShadow(color: Color(0x141F2A19), blurRadius: 16.5, offset: Offset(0, 8)),
];

TextStyle _text(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  double letterSpacing = 0,
  String family = GawaGoColors.fontBody,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.5,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: letterSpacing,
);

BoxDecoration _card() => BoxDecoration(
  color: GawaGoColors.surface,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: GawaGoColors.line),
  boxShadow: _cardShadow,
);

class _MyComplaintsViewState extends State<MyComplaintsView> {
  late Future<List<ComplaintReport>> _future = widget.repository
      .getMyComplaints();
  String _filter = 'all';
  bool _filedNotice = false;

  /// "File a Complaint" from this page: pick the job, then fill the form.
  Future<void> _fileComplaint() async {
    setState(() => _filedNotice = false);
    final job = await showComplaintJobPicker(
      context: context,
      isHousehold: widget.isHousehold,
      repository: widget.repository,
    );
    if (job == null || !mounted) return;
    final filed = await showReportIssueDialog(
      context: context,
      jobId: job.id,
      jobTitle: job.title,
      isHousehold: widget.isHousehold,
      applicants: [
        for (final person in job.people)
          ReportApplicantOption(workerId: person.id, label: person.name),
      ],
      repository: widget.repository,
    );
    if (!filed || !mounted) return;
    setState(() {
      _filedNotice = true;
      _filter = 'all';
    });
    await _reload();
  }

  bool _canAddProof(ComplaintReport complaint) =>
      complaint.status == 'submitted' || complaint.status == 'under_review';

  /// Photos or one video added to a complaint still being reviewed.
  Future<void> _addProof(ComplaintReport complaint) async {
    const group = XTypeGroup(
      label: 'Photos or video',
      extensions: [
        'jpg',
        'jpeg',
        'png',
        'webp',
        'heic',
        'heif',
        'mp4',
        'mov',
        'm4v',
        'webm',
      ],
    );
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty || !mounted) return;
    bool isVideo(XFile file) {
      final name = file.name.toLowerCase();
      return name.endsWith('.mp4') ||
          name.endsWith('.mov') ||
          name.endsWith('.m4v') ||
          name.endsWith('.webm');
    }

    final videos = files.where(isVideo).toList();
    final photos = files.where((file) => !isVideo(file)).toList();
    final messenger = ScaffoldMessenger.of(context);
    if (videos.length > 1) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Add one video at most.')),
      );
      return;
    }
    try {
      await widget.repository.addEvidence(
        complaint.id,
        photoPaths: [for (final photo in photos) photo.path],
        videoPath: videos.isEmpty ? null : videos.first.path,
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Proof added to your complaint.')),
      );
      await _reload();
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    }
  }

  Future<void> _reload() async {
    final next = widget.repository.getMyComplaints();
    setState(() {
      _future = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ComplaintReport>>(
      future: _future,
      builder: (context, snapshot) {
        final children = <Widget>[
          const _Header(),
          _FileComplaintButton(onPressed: _fileComplaint),
          if (_filedNotice) const _FiledNotice(),
        ];
        if (snapshot.hasError) {
          children.add(_loadError());
        } else if (!snapshot.hasData) {
          children.add(_loading());
        } else {
          children.addAll(_content(snapshot.data!));
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: children,
          ),
        );
      },
    );
  }

  Widget _loading() => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.all(25),
    decoration: _card(),
    alignment: Alignment.center,
    child: const SizedBox(
      width: 28,
      height: 28,
      child: CircularProgressIndicator(
        strokeWidth: 3,
        color: GawaGoColors.leafDeep,
        semanticsLabel: 'Loading complaints',
      ),
    ),
  );

  /// The web's warning box, with a way to try again.
  Widget _loadError() => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF8E1),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: const Color(0x387A5200)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Unable to load your complaints right now.',
            style: _text(16, color: const Color(0xFF7A5200)),
          ),
        ),
        TextButton(
          onPressed: _reload,
          style: TextButton.styleFrom(foregroundColor: const Color(0xFF7A5200)),
          child: const Text('Try again'),
        ),
      ],
    ),
  );

  List<Widget> _content(List<ComplaintReport> complaints) {
    if (complaints.isEmpty) return [_empty()];
    final counts = <String, int>{};
    for (final complaint in complaints) {
      counts[complaint.status] = (counts[complaint.status] ?? 0) + 1;
    }
    // Only statuses the list has, each with its count.
    final filters = _statusFilters
        .where((v) => v == 'all' || (counts[v] ?? 0) > 0 || v == _filter)
        .toList();
    final visible = _filter == 'all'
        ? complaints
        : complaints.where((c) => c.status == _filter).toList();
    return [
      Padding(
        padding: const EdgeInsets.only(top: 19.2, bottom: 17.6),
        child: Wrap(
          spacing: 9.6,
          runSpacing: 9.6,
          children: [
            for (final value in filters)
              _FilterPill(
                label: value == 'all'
                    ? 'All (${complaints.length})'
                    : '${complaintStatusLabels[value] ?? value} '
                          '(${counts[value] ?? 0})',
                active: _filter == value,
                onTap: () => setState(() => _filter = value),
              ),
          ],
        ),
      ),
      if (visible.isEmpty)
        Container(
          padding: const EdgeInsets.all(25),
          decoration: _card(),
          child: Text(
            'No complaints match this filter.',
            textAlign: TextAlign.center,
            style: _text(16, color: GawaGoColors.inkMuted),
          ),
        )
      else
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          _ComplaintCard(
            complaint: visible[i],
            onOpenJob: widget.onOpenJob,
            onAddProof: _canAddProof(visible[i])
                ? () => _addProof(visible[i])
                : null,
          ),
        ],
    ];
  }

  Widget _empty() {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(25),
      decoration: _card(),
      child: Text(
        "You haven't filed any complaints. Choose File a Complaint to report "
        'a problem with a job.',
        textAlign: TextAlign.center,
        style: _text(16),
      ),
    );
  }
}

/// File a Complaint, under the heading: the complaint list used to be
/// read-only, and filing meant finding the job in My Jobs first.
class _FileComplaintButton extends StatelessWidget {
  const _FileComplaintButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // The website's full-width btn-success at phone width: text only,
    // 38 px tall, then the heading's 16 px bottom padding.
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        width: double.infinity,
        height: 38,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: GawaGoColors.primary,
            foregroundColor: GawaGoColors.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            minimumSize: const Size(0, 38),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: _text(16, weight: FontWeight.w700),
          ),
          child: const Text('File a Complaint'),
        ),
      ),
    );
  }
}

class _FiledNotice extends StatelessWidget {
  const _FiledNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFE6F4D9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFB9DB9B)),
      ),
      child: Text(
        'Complaint submitted. Our admin team will review it, and you can '
        'follow its status below.',
        style: _text(14, color: GawaGoColors.leafDeep),
      ),
    );
  }
}

/// The flag, "My Complaints" and what the page is for, over the page.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    // At phone width the website wraps its heading row: the flag on a line
    // of its own, the title and text under it, then File a Complaint.
    return Padding(
      padding: const EdgeInsets.only(bottom: 13.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0x2E9EBF5E),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const FeatherIcon(
              FeatherIcons.flag,
              size: 19,
              color: GawaGoColors.leafDeep,
            ),
          ),
          const SizedBox(height: 13.6),
          Text(
            'My Complaints',
            style: gawagoHeading(
              fontSize: 24.8,
              height: 1.2,
            ).copyWith(letterSpacing: -0.248),
          ),
          const SizedBox(height: 4),
          Text(
            'Complaints you have filed. Our admin team reviews each one '
            'confidentially and updates its status here.',
            style: _text(14, color: GawaGoColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: active ? GawaGoColors.ink : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: active ? GawaGoColors.ink : GawaGoColors.lineStrong,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.2,
              vertical: 7.72,
            ),
            child: Text(
              label,
              style: _text(
                13.12,
                weight: FontWeight.w700,
                color: active ? GawaGoColors.cream : GawaGoColors.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ComplaintCard extends StatelessWidget {
  const _ComplaintCard({
    required this.complaint,
    this.onOpenJob,
    this.onAddProof,
  });

  final ComplaintReport complaint;
  final ValueChanged<int>? onOpenJob;

  /// Adds photos or a video; null once the complaint is decided.
  final VoidCallback? onAddProof;

  /// "2026-11-12T09:15:00+08:00" is already in Philippine time, so the date
  /// part is the local day.
  static String _day(String value) =>
      formatJobDate(value.length >= 10 ? value.substring(0, 10) : value);

  /// The web's icon for each complaint type.
  static List<String> _icon(String type) => switch (type) {
    'payment_issue' => FeatherIcons.creditCard,
    'quality_of_work' => FeatherIcons.star,
    'no_show' => FeatherIcons.clock,
    'safety_concern' => FeatherIcons.alertTriangle,
    'behavior' => FeatherIcons.messageCircle,
    _ => FeatherIcons.flag,
  };

  @override
  Widget build(BuildContext context) {
    final about = complaint.respondentName.isNotEmpty
        ? complaint.respondentName
        : complaint.respondentUsername;
    final updated =
        complaint.status != 'submitted' &&
            complaint.updatedAt.isNotEmpty &&
            _day(complaint.updatedAt) != _day(complaint.createdAt)
        ? ' · Updated ${_day(complaint.updatedAt)}'
        : '';
    final metaStyle = _text(13.28, color: GawaGoColors.inkMuted);
    final hasEvidence =
        complaint.evidenceUrls.isNotEmpty ||
        complaint.evidenceVideoUrls.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: GawaGoColors.leafTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FeatherIcon(
                  _icon(complaint.complaintType),
                  size: 19,
                  color: _leafStrong,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      complaint.typeLabel,
                      style: _text(15.68, weight: FontWeight.w700),
                    ),
                    if (about.isNotEmpty) ...[
                      const SizedBox(height: 4.8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8.8,
                          vertical: 2.24,
                        ),
                        decoration: BoxDecoration(
                          color: GawaGoColors.leafTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'About $about',
                          style: _text(
                            11.52,
                            weight: FontWeight.w700,
                            color: _leafStrong,
                            letterSpacing: 0.115,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _StatusPill(status: complaint.status),
            ],
          ),
          const SizedBox(height: 11.2),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text:
                      '${complaint.jobTitle.isEmpty ? "Job complaint" : complaint.jobTitle}'
                      ' · Filed ${_day(complaint.createdAt)}$updated',
                ),
                if (onOpenJob != null && complaint.jobId != null) ...[
                  const TextSpan(text: ' · '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    // The web's btn-link: 14 px bold, underlined, and its 1 px
                    // border makes that line a little taller.
                    // Its own button node, or it merges into the line.
                    child: Semantics(
                      container: true,
                      button: true,
                      onTap: () => onOpenJob!(complaint.jobId!),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onOpenJob!(complaint.jobId!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Text(
                            'View job',
                            style:
                                _text(
                                  14,
                                  weight: FontWeight.w700,
                                  color: GawaGoColors.leafDeep,
                                ).copyWith(
                                  decoration: TextDecoration.underline,
                                  decorationColor: GawaGoColors.leafDeep,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            style: metaStyle,
          ),
          if (complaint.description.isNotEmpty) ...[
            const SizedBox(height: 9.6),
            Text(complaint.description, style: _text(14.08)),
          ],
          // Evidence and "Add photo or video" share one strip at the bottom
          // of the card (the website's .my-report-proof), instead of a label,
          // a lone tile and a button stacked under each other.
          if (hasEvidence || onAddProof != null)
            Container(
              margin: const EdgeInsets.only(top: 14.4),
              padding: const EdgeInsets.only(top: 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: GawaGoColors.line)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 9.6,
                runSpacing: 9.6,
                children: [
                  if (hasEvidence)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const FeatherIcon(
                              FeatherIcons.camera,
                              size: 14,
                              color: GawaGoColors.inkMuted,
                            ),
                            const SizedBox(width: 5.6),
                            Text(
                              'Evidence (${complaint.evidenceUrls.length + complaint.evidenceVideoUrls.length})',
                              style: _text(
                                12.16,
                                weight: FontWeight.w700,
                                color: GawaGoColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                        for (final url in complaint.evidenceUrls)
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: GawaGoColors.line),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: AuthenticatedImage(
                              url: url,
                              height: 52,
                              unavailableLabel: 'Photo no longer available',
                              // A camera while it loads, not an empty box.
                              loading: const FeatherIcon(
                                FeatherIcons.camera,
                                size: 20,
                                color: GawaGoColors.inkMuted,
                              ),
                            ),
                          ),
                        // The website's <video controls>: 320 px wide at
                        // most, playing with the viewer's sign-in.
                        for (final url in complaint.evidenceVideoUrls)
                          AuthVideoPlayer(url: url),
                      ],
                    ),
                  if (onAddProof != null)
                    // The website's pill: "+ Add photo or video".
                    OutlinedButton(
                      onPressed: onAddProof,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _leafStrong,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: GawaGoColors.line),
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14.4,
                          vertical: 5.6,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: const StadiumBorder(),
                        textStyle: _text(13.1, weight: FontWeight.w700),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Text(
                              '+',
                              style: _text(
                                17.6,
                                weight: FontWeight.w700,
                                color: _leafStrong,
                              ).copyWith(height: 1),
                            ),
                          ),
                          const SizedBox(width: 5.6),
                          const Text('Add photo or video'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (complaint.resolution.isNotEmpty) ...[
            const SizedBox(height: 14.4),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 15.2,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: GawaGoColors.leafTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1.6),
                    child: FeatherIcon(
                      FeatherIcons.checkCircle,
                      size: 18,
                      color: _leafStrong,
                    ),
                  ),
                  const SizedBox(width: 9.6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'RESOLUTION',
                          style: _text(
                            12.16,
                            weight: FontWeight.w800,
                            color: _leafStrong,
                            letterSpacing: 0.49,
                          ),
                        ),
                        const SizedBox(height: 2.4),
                        Text(complaint.resolution, style: _text(13.6)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Submitted, Under Review, Resolved or Closed, with the web's colours.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground, Color dot) = switch (status) {
      'under_review' => (
        const Color(0xFFFFF8E1),
        const Color(0xFF7A5200),
        const Color(0xFFD19B00),
      ),
      'resolved' => (GawaGoColors.leafTint, _leafStrong, GawaGoColors.primary),
      'closed' => (
        const Color(0xFFF0EFE9),
        const Color(0xFF7C7C72),
        const Color(0xFFA8A89C),
      ),
      _ => (
        const Color(0xFFEEF1EE),
        GawaGoColors.inkMuted,
        GawaGoColors.textFaint,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5.12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5.6),
          Text(
            complaintStatusLabels[status] ?? status,
            style: _text(12.16, weight: FontWeight.w700, color: foreground),
          ),
        ],
      ),
    );
  }
}
