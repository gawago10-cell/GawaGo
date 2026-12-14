import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/theme/gawago_colors.dart';
import '../../../shared/utils/display_formatters.dart';
import '../../../shared/utils/share_file.dart';
import '../../../shared/widgets/async_state.dart';
import '../../../shared/widgets/auth_video_player.dart';
import '../data/complaint_models.dart';
import '../data/complaint_repository.dart';

const _statusOptions = ['submitted', 'under_review', 'resolved', 'closed'];

/// Where a complaint may go next; the same map as the backend's
/// ALLOWED_COMPLAINT_TRANSITIONS. Every status used to be offered, and a
/// backwards move or Submitted -> Resolved failed only after Save (mobile
/// admin audit, 2026-11-22).
const _nextStatuses = {
  'submitted': ['under_review'],
  'under_review': ['resolved', 'closed'],
  'resolved': ['closed'],
  'closed': <String>[],
};

bool _canMove(String from, String to) =>
    (_nextStatuses[from] ?? const <String>[]).contains(to);

/// Admin's incident-report queue. Distinct from the household/worker
/// activity report: a work queue to review and resolve, not a summary --
/// gated to superadmins only, matching the backend's IsPlatformSuperAdmin
/// requirement on these endpoints.
class AdminComplaintsQueue extends StatefulWidget {
  const AdminComplaintsQueue({
    super.key,
    this.repository = const ComplaintRepository(),
  });

  final ComplaintRepository repository;

  @override
  State<AdminComplaintsQueue> createState() => _AdminComplaintsQueueState();
}

class _AdminComplaintsQueueState extends State<AdminComplaintsQueue> {
  String? _statusFilter;
  bool _downloading = false;
  late Future<List<ComplaintReport>> _future = _load();

  Future<List<ComplaintReport>> _load() =>
      widget.repository.getAdminComplaints(status: _statusFilter);

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _openReviewSheet(ComplaintReport complaint) async {
    final updated = await showModalBottomSheet<ComplaintReport>(
      context: context,
      isScrollControlled: true,
      // A tall complaint fills the screen; keep it below the status bar.
      useSafeArea: true,
      builder: (context) =>
          _ReviewSheet(complaint: complaint, repository: widget.repository),
    );
    if (updated != null) _reload();
  }

  /// The website's Export CSV: the same file, for the same filter, handed
  /// to the share sheet so it can be saved or sent.
  Future<void> _export() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    final status = _statusFilter;
    try {
      final bytes = await widget.repository.downloadAdminComplaintsCsv(
        status: status,
      );
      final name = 'gawago-complaints${status == null ? '' : '-$status'}.csv';
      await shareDownloadedFile(
        bytes,
        name: name,
        mimeType: 'text/csv',
        subject: 'GawaGo complaints',
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ComplaintReport>>(
      future: _future,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final complaints = snapshot.data ?? const <ComplaintReport>[];
        final count = complaints.length;
        final ready = !loading && !snapshot.hasError && snapshot.hasData;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 28),
            children: [
              // The website's page head.
              const Text(
                'Complaints',
                style: TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  color: GawaGoColors.ink,
                  fontSize: 22.4,
                  height: 1.2,
                  letterSpacing: -0.224,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3.2),
              const Text(
                'Review and resolve user-submitted complaints',
                style: TextStyle(
                  color: GawaGoColors.inkMuted,
                  fontSize: 13.6,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _StatusFilter(
                    value: _statusFilter,
                    onChanged: (value) {
                      setState(() => _statusFilter = value);
                      _reload();
                    },
                  ),
                  _CountBadge(
                    label: '$count ${count == 1 ? 'complaint' : 'complaints'}',
                  ),
                  FilledButton(
                    onPressed: ready && count > 0 && !_downloading
                        ? _export
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: GawaGoColors.primary,
                      foregroundColor: GawaGoColors.onPrimary,
                      disabledBackgroundColor: GawaGoColors.primary.withValues(
                        alpha: 0.65,
                      ),
                      disabledForegroundColor: GawaGoColors.onPrimary
                          .withValues(alpha: 0.65),
                      minimumSize: const Size(0, 31),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: GawaGoColors.fontBody,
                        fontSize: 14,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(_downloading ? 'Preparing…' : 'Export CSV'),
                  ),
                ],
              ),
              const SizedBox(height: 17.6),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: GawaGoColors.leafDeep,
                    ),
                  ),
                )
              else if (snapshot.hasError)
                AppErrorState(error: snapshot.error, onRetry: _reload)
              else if (complaints.isEmpty)
                const _TableCard(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'No complaints match this filter.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: GawaGoColors.inkMuted,
                          fontSize: 14.4,
                        ),
                      ),
                    ),
                  ],
                )
              else
                _TableCard(
                  children: [
                    for (final complaint in complaints)
                      _QueueRow(
                        complaint: complaint,
                        onTap: () => _openReviewSheet(complaint),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

/// "CMP-004", the website's complaint ID.
String complaintCode(int id) => 'CMP-${id.toString().padLeft(3, '0')}';

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  return parts.take(2).map((part) => part[0]).join().toUpperCase();
}

/// The website's "Filter: All Statuses" pill.
class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      color: GawaGoColors.ink,
      fontSize: 13.6,
      fontWeight: FontWeight.w700,
    );
    return Container(
      padding: const EdgeInsets.only(left: 14.4, right: 10),
      height: 34,
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Filter:',
            style: TextStyle(
              color: GawaGoColors.ink,
              fontSize: 13.12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              // The menu can't hold a null; '' stands for every status.
              value: value ?? '',
              isDense: true,
              style: textStyle,
              borderRadius: BorderRadius.circular(12),
              dropdownColor: GawaGoColors.surface,
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: GawaGoColors.ink,
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('All Statuses')),
                for (final status in _statusOptions)
                  DropdownMenuItem(
                    value: status,
                    child: Text(complaintStatusLabels[status] ?? status),
                  ),
              ],
              onChanged: (picked) {
                final next = (picked == null || picked.isEmpty) ? null : picked;
                if (next != value) onChanged(next);
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The website's leaf "4 complaints" count.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.9, vertical: 4.9),
      decoration: BoxDecoration(
        color: const Color(0x1F9EBF5E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.leafLine, width: 1.5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GawaGoColors.leafDeep,
          fontSize: 13.12,
          height: 1.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// The website's rounded table card the stacked rows sit in.
class _TableCard extends StatelessWidget {
  const _TableCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// One complaint as the website stacks its table row on a phone: a small
/// uppercase label beside each value.
class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.complaint, required this.onTap});

  final ComplaintReport complaint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const valueStyle = TextStyle(
      color: GawaGoColors.ink,
      fontSize: 14.08,
      height: 1.5,
    );
    const mutedStyle = TextStyle(
      color: GawaGoColors.inkMuted,
      fontSize: 14.08,
      height: 1.5,
    );
    final job = complaint.jobName.isNotEmpty
        ? complaint.jobName
        : complaint.jobTitle.isNotEmpty
        ? complaint.jobTitle
        : '—';
    // The website shows the day the server wrote, not the phone's day.
    final filed = complaint.createdAt.length >= 10
        ? complaint.createdAt.substring(0, 10)
        : complaint.createdAt;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: GawaGoColors.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StackedField(
              label: 'Complaint ID',
              child: Text(
                complaintCode(complaint.id),
                style: const TextStyle(
                  color: GawaGoColors.leafDeep,
                  fontSize: 14.08,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _StackedField(
              label: 'Type',
              child: Text(complaint.typeLabel, style: valueStyle),
            ),
            _StackedField(
              label: 'Complainant',
              child: _PartyCell(
                username: complaint.complainantUsername,
                displayName: complaint.complainantDetail?.displayName ?? '',
              ),
            ),
            _StackedField(
              label: 'Respondent',
              child: _PartyCell(
                username: complaint.respondentUsername,
                displayName: complaint.respondentDetail?.displayName ?? '',
              ),
            ),
            _StackedField(
              label: 'Job',
              child: Text(job, style: mutedStyle),
            ),
            _StackedField(
              label: 'Filed',
              child: Text(formatJobDate(filed), style: mutedStyle),
            ),
            _StackedField(
              label: 'Status',
              child: ComplaintStatusPill(status: complaint.status),
            ),
          ],
        ),
      ),
    );
  }
}

class _StackedField extends StatelessWidget {
  const _StackedField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                label.toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF6B6F5C),
                  fontSize: 11,
                  height: 1.5,
                  letterSpacing: 0.66,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
        ],
      ),
    );
  }
}

/// A round initials badge and the username, as the website's table shows a
/// party.
class _PartyCell extends StatelessWidget {
  const _PartyCell({required this.username, required this.displayName});

  final String username;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final label = displayName.isNotEmpty
        ? displayName
        : username.isNotEmpty
        ? username
        : '—';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 30.4,
            height: 30.4,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0x2E9EBF5E),
              shape: BoxShape.circle,
            ),
            child: Text(
              _initials(label),
              style: const TextStyle(
                color: GawaGoColors.leafDeep,
                fontSize: 11.52,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8.8),
        Flexible(
          child: Text(
            username.isNotEmpty ? username : label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 14.08,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

/// The website's status pill: a dot and the word, amber for Submitted,
/// light leaf for Under Review, solid leaf for Resolved, neutral for Closed.
class ComplaintStatusPill extends StatelessWidget {
  const ComplaintStatusPill({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, ink) = switch (status) {
      'submitted' => (const Color(0x29D6AA48), const Color(0xFF7A5412)),
      'under_review' => (const Color(0x299EBF5E), GawaGoColors.leafDeep),
      'resolved' => (GawaGoColors.primary, GawaGoColors.onPrimary),
      _ => (GawaGoColors.line, GawaGoColors.inkMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4.8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5.6),
          Text(
            complaintStatusLabels[status] ?? status,
            style: TextStyle(
              color: ink,
              fontSize: 12.16,
              height: 1.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PartyDetailCard extends StatelessWidget {
  const _PartyDetailCard({required this.kicker, required this.detail});

  final String kicker;
  final ComplaintPartyDetail detail;

  @override
  Widget build(BuildContext context) {
    final rating = detail.averageRating;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F4EC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD8D0C3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$kicker · ${detail.displayName}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12,
              color: GawaGoColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            rating != null
                // It counts ratings received; "(1 jobs)" was wrong both ways
                // (mobile admin audit, 2026-11-22).
                ? '★ ${rating.toStringAsFixed(1)} (${detail.ratingCount} '
                      '${detail.ratingCount == 1 ? 'rating' : 'ratings'})'
                : 'No rating yet',
            style: const TextStyle(fontSize: 11, color: GawaGoColors.textMuted),
          ),
          Text(
            [
              if (detail.locationLabel.isNotEmpty) detail.locationLabel,
              if (detail.memberSince.isNotEmpty)
                'Member since ${formatJobDate(detail.memberSince)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: GawaGoColors.textMuted),
          ),
          Text(
            [
              if (detail.phone.isNotEmpty) detail.phone,
              if (detail.email.isNotEmpty) detail.email,
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: GawaGoColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({required this.complaint, required this.repository});

  final ComplaintReport complaint;
  final ComplaintRepository repository;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late String _status = widget.complaint.status;
  late final _resolution = TextEditingController(
    text: widget.complaint.resolution,
  );

  /// Superadmin-only notes, apart from the resolution the filer reads; the
  /// app had only the one box (mobile admin audit, 2026-11-22).
  late final _staffNotes = TextEditingController(
    text: widget.complaint.adminNotes,
  );
  // Blocking updates the report in place, so the sheet renders from this
  // rather than the immutable widget.complaint it was opened with.
  late ComplaintReport _current = widget.complaint;
  bool _saving = false;
  String? _error;
  String? _resolutionError;

  /// The warning being written (sent apart from Save, which is for the
  /// decision on the complaint).
  final _warning = TextEditingController();
  String? _warningError;
  bool _warningSent = false;

  @override
  void dispose() {
    _resolution.dispose();
    _staffNotes.dispose();
    _warning.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_current.respondentUsername.isEmpty) return;
    await _applyBlock(blocked: false);
  }

  Future<void> _sendWarning() async {
    final message = _warning.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (message.isEmpty) {
      setState(() => _warningError = 'Write the warning the person will read.');
      return;
    }
    setState(() {
      _saving = true;
      _warningError = null;
      _warningSent = false;
    });
    try {
      final updated = await widget.repository.warnRespondent(
        _current.id,
        message: message,
      );
      if (mounted) {
        setState(() {
          _current = updated;
          _warning.clear();
          _warningSent = true;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _warningError = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// [durationDays] of 3 or 7 is a timed suspension that lifts itself;
  /// null is a permanent block.
  Future<void> _suspend(int? durationDays) async {
    final complaint = _current;
    if (complaint.respondentUsername.isEmpty) return;

    // Worded like the web dialog: a permanent block says so, and the button
    // names the action. The reason is required here rather than refused by
    // the server after the dialog closed (mobile admin audit, 2026-11-22).
    final permanent = durationDays == null;
    final length = '$durationDays days';
    final username = complaint.respondentUsername;
    final actionLabel = permanent ? 'Block permanently' : 'Suspend $length';
    String reason = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final controller = TextEditingController();
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(
              permanent
                  ? 'Block $username permanently?'
                  : 'Suspend $username for $length?',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    permanent
                        ? 'They will be signed out immediately and cannot log '
                              'back in until you restore them. They will be '
                              'told the reason below.'
                        : 'They will be signed out immediately and cannot log '
                              'back in for $length. They will be '
                              'told the reason below.',
                  ),
                  if (permanent) ...[
                    const SizedBox(height: 12),
                    _BanCredentialsBox(detail: complaint.respondentDetail),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Reason (shown to the user)',
                      helperText: 'Required',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: GawaGoColors.danger,
                ),
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () {
                        reason = controller.text.trim();
                        Navigator.of(dialogContext).pop(true);
                      },
                child: Text(actionLabel),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true) return;

    await _applyBlock(
      blocked: true,
      reason: reason,
      durationDays: durationDays,
    );
  }

  Future<void> _applyBlock({
    required bool blocked,
    String reason = '',
    int? durationDays,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await widget.repository.setRespondentBlocked(
        _current.id,
        blocked: blocked,
        reason: reason,
        durationDays: durationDays,
      );
      if (mounted) setState(() => _current = updated);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save({bool markResolved = false}) async {
    final nextStatus = markResolved ? 'resolved' : _status;
    // Said under the box, before the request, like the web queue (full
    // audit, 2026-11-16): resolving or closing answers the filer.
    if ((nextStatus == 'resolved' || nextStatus == 'closed') &&
        _resolution.text.trim().isEmpty) {
      setState(
        () => _resolutionError =
            'Write the resolution the complainant will see first.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _resolutionError = null;
    });
    try {
      final updated = await widget.repository.updateAdmin(
        widget.complaint.id,
        status: markResolved ? 'resolved' : _status,
        resolution: _resolution.text.trim(),
        adminNotes: _staffNotes.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(updated);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // The website's head: the CMP code, "Type — Job", the status.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        complaintCode(widget.complaint.id),
                        style: const TextStyle(
                          color: GawaGoColors.leafDeep,
                          fontSize: 11.52,
                          letterSpacing: 0.92,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4.8),
                      Text(
                        '${widget.complaint.typeLabel} \u2014 '
                        '${widget.complaint.jobName.isNotEmpty
                            ? widget.complaint.jobName
                            : widget.complaint.jobTitle.isNotEmpty
                            ? widget.complaint.jobTitle
                            : 'Complaint'}',
                        style: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          fontSize: 19.2,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: GawaGoColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ComplaintStatusPill(status: _current.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.complaint.complainantDetail?.displayName ?? widget.complaint.complainantUsername} filed a complaint about '
              '${widget.complaint.respondentDetail?.displayName ?? (widget.complaint.respondentUsername.isEmpty ? "an unspecified user" : widget.complaint.respondentUsername)}'
              '${widget.complaint.adminJobLabel.isEmpty ? "" : " on ${widget.complaint.adminJobLabel}"}',
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            if (widget.complaint.complainantDetail != null) ...[
              _PartyDetailCard(
                kicker: 'Complainant',
                detail: widget.complaint.complainantDetail!,
              ),
              const SizedBox(height: 8),
            ],
            if (widget.complaint.respondentDetail != null) ...[
              _PartyDetailCard(
                kicker: 'Respondent',
                detail: widget.complaint.respondentDetail!,
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'DESCRIPTION',
              style: TextStyle(
                color: GawaGoColors.leafDeep,
                fontSize: 11.52,
                letterSpacing: 0.69,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(widget.complaint.description),
            const SizedBox(height: 16),
            // The website's "Photo & Video Evidence": the photos, then each
            // video playing in place (it used to say to open the website).
            const Text(
              'Photo & Video Evidence',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            if (_current.evidenceUrls.isEmpty &&
                _current.evidenceVideoUrls.isEmpty)
              const Text(
                'No photos or videos were attached to this complaint.',
                style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12),
              ),
            if (_current.evidenceUrls.isNotEmpty)
              SizedBox(
                height: 96,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _current.evidenceUrls.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: 8),
                  itemBuilder: (context, index) => ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _EvidenceThumb(
                      loader: () => widget.repository.getEvidenceBytes(
                        _current.evidenceUrls[index],
                      ),
                    ),
                  ),
                ),
              ),
            for (final url in _current.evidenceVideoUrls) ...[
              const SizedBox(height: 8),
              AuthVideoPlayer(url: url),
            ],
            const SizedBox(height: 16),
            _WarningSection(
              controller: _warning,
              respondentName:
                  widget.complaint.respondentDetail?.displayName ??
                  widget.complaint.respondentUsername,
              enabled: !_saving && _current.respondentUsername.isNotEmpty,
              error: _warningError,
              sent: _warningSent,
              warnings: _current.warnings,
              count: _current.respondentWarningCount,
              onChanged: () {
                if (_warningError != null || _warningSent) {
                  setState(() {
                    _warningError = null;
                    _warningSent = false;
                  });
                }
              },
              onSend: _sendWarning,
            ),
            const SizedBox(height: 16),
            const Text(
              'Account action',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: _current.respondentIsBlocked
                  ? [
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _restore,
                        icon: const Icon(Icons.lock_open, size: 18),
                        label: Text('Restore ${_current.respondentUsername}'),
                      ),
                      Chip(
                        label: Text(_current.suspensionLabel),
                        backgroundColor: const Color(0xFFFFE0E0),
                      ),
                    ]
                  : [
                      OutlinedButton.icon(
                        onPressed:
                            _saving || _current.respondentUsername.isEmpty
                            ? null
                            : () => _suspend(3),
                        icon: const Icon(Icons.schedule, size: 18),
                        label: Text(
                          'Suspend ${_current.respondentUsername} 3 Days',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _saving || _current.respondentUsername.isEmpty
                            ? null
                            : () => _suspend(7),
                        icon: const Icon(Icons.schedule, size: 18),
                        label: const Text('Suspend 7 Days'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _saving || _current.respondentUsername.isEmpty
                            ? null
                            : () => _suspend(null),
                        icon: const Icon(Icons.block, size: 18),
                        label: const Text('Block Permanently'),
                      ),
                    ],
            ),
            const SizedBox(height: 16),
            const Text('Status', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final status in _statusOptions)
                  if (status == widget.complaint.status ||
                      _canMove(widget.complaint.status, status))
                    ChoiceChip(
                      label: Text(complaintStatusLabels[status] ?? status),
                      selected: _status == status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
              ],
            ),
            if (widget.complaint.status == 'submitted') ...[
              const SizedBox(height: 6),
              const Text(
                'Mark the complaint Under Review before resolving or closing it.',
                style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _resolution,
              maxLines: 4,
              onChanged: (_) {
                if (_resolutionError != null) {
                  setState(() => _resolutionError = null);
                }
              },
              // The filer reads this; the label didn't say so (mobile admin
              // audit, 2026-11-22).
              decoration: InputDecoration(
                labelText: 'Resolution — the complainant will see this',
                hintText: 'What was decided, in words the complainant can read',
                errorText: _resolutionError,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('complaint-staff-notes'),
              controller: _staffNotes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Staff notes — only superadmins see these',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => _save(),
                    child: const Text('Save'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed:
                        _saving ||
                            !_canMove(widget.complaint.status, 'resolved')
                        ? null
                        : () => _save(markResolved: true),
                    child: const Text('Mark Resolved'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Warning" above Account action: a notice to the person a complaint names,
/// a step short of a suspension. Mirrors the web's Warning section.
class _WarningSection extends StatelessWidget {
  const _WarningSection({
    required this.controller,
    required this.respondentName,
    required this.enabled,
    required this.error,
    required this.sent,
    required this.warnings,
    required this.count,
    required this.onChanged,
    required this.onSend,
  });

  final TextEditingController controller;
  final String respondentName;
  final bool enabled;
  final String? error;
  final bool sent;
  final List<ComplaintWarning> warnings;
  final int count;
  final VoidCallback onChanged;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Warning — a notice before any suspension',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          '${respondentName.isEmpty ? "The person" : respondentName} is sent '
          'this as a notice and an email. It never says a complaint was filed '
          'or who filed it, so leave that out.',
          style: const TextStyle(color: GawaGoColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('complaint-warning'),
          controller: controller,
          enabled: enabled,
          maxLines: 3,
          maxLength: 500,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            hintText:
                'e.g. Please keep a respectful tone with the people you work with.',
            errorText: error,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: enabled ? onSend : null,
              icon: const Icon(Icons.warning_amber_rounded, size: 18),
              label: const Text('Send Warning'),
            ),
            if (sent)
              const Text(
                'Warning sent.',
                style: TextStyle(color: GawaGoColors.leafDeep, fontSize: 12),
              ),
            if (count > 0)
              Chip(
                label: Text(
                  '$count ${count == 1 ? "warning" : "warnings"} sent to this account',
                ),
                backgroundColor: const Color(0xFFFFF1CC),
              ),
          ],
        ),
        for (final warning in warnings) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: const BoxDecoration(
              color: Color(0x14D9A521),
              border: Border(
                left: BorderSide(color: Color(0xFFD9A521), width: 3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(warning.message),
                Text(
                  [
                    if (warning.issuedByName.isNotEmpty) warning.issuedByName,
                    formatLocalDateTime(warning.createdAt, fallback: ''),
                  ].where((part) => part.isNotEmpty).join(' · '),
                  style: const TextStyle(
                    color: GawaGoColors.textMuted,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One evidence photo, fetched with the bearer token (the route is
/// permission-checked, so Image.network can't load it) and shown from memory.
class _EvidenceThumb extends StatefulWidget {
  const _EvidenceThumb({required this.loader});

  final Future<Uint8List> Function() loader;

  @override
  State<_EvidenceThumb> createState() => _EvidenceThumbState();
}

class _EvidenceThumbState extends State<_EvidenceThumb> {
  late final Future<Uint8List> _bytes = widget.loader();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return GestureDetector(
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => Dialog(
                child: InteractiveViewer(child: Image.memory(snapshot.data!)),
              ),
            ),
            child: Image.memory(
              snapshot.data!,
              width: 96,
              height: 96,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  const _ThumbPlaceholder(icon: Icons.broken_image_outlined),
            ),
          );
        }
        return _ThumbPlaceholder(
          icon: snapshot.hasError ? Icons.broken_image_outlined : null,
        );
      },
    );
  }
}

class _ThumbPlaceholder extends StatelessWidget {
  const _ThumbPlaceholder({this.icon});

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      color: Colors.black12,
      alignment: Alignment.center,
      child: icon == null
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon),
    );
  }
}

/// What a permanent block also bars from a new account (AGENTS.md II.D):
/// the respondent's email, phone and government ID number.
class _BanCredentialsBox extends StatelessWidget {
  const _BanCredentialsBox({required this.detail});

  final ComplaintPartyDetail? detail;

  @override
  Widget build(BuildContext context) {
    final idNumber = detail?.idNumber ?? '';
    final idType = detail?.idTypeLabel ?? '';
    final rows = <(String, String)>[
      ('Email', (detail?.email ?? '').isEmpty ? 'None on file' : detail!.email),
      ('Phone', (detail?.phone ?? '').isEmpty ? 'None on file' : detail!.phone),
      (
        'ID number',
        idNumber.isEmpty
            ? 'None sent yet'
            : (idType.isEmpty ? idNumber : '$idType · $idNumber'),
      ),
    ];
    return Container(
      key: const Key('ban-credentials-box'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFDECEA),
        border: Border.all(color: const Color(0xFFF0C4BE)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "These can't be used for a new GawaGo account:",
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFF8C1D18),
            ),
          ),
          const SizedBox(height: 6),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: const TextStyle(color: Color(0xFF5A5F52)),
                    ),
                    TextSpan(text: value),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          const SizedBox(height: 4),
          const Text(
            "A new account with the same full name isn't blocked, but it is "
            'flagged in the Verification Queue.',
            style: TextStyle(fontSize: 12, color: Color(0xFF5A5F52)),
          ),
        ],
      ),
    );
  }
}
