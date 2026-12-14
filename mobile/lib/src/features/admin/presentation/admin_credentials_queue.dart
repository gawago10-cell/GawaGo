import 'package:flutter/material.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/theme/gawago_colors.dart';
import '../../../shared/utils/display_formatters.dart';
import '../../../shared/widgets/async_state.dart';
import '../../../shared/widgets/reason_dialog.dart';
import '../../../shared/widgets/authenticated_image.dart';
import '../../../shared/widgets/grow_wrap.dart';
import '../data/admin_models.dart';
import '../data/admin_repository.dart';

/// Admin review of worker credentials (TESDA certificates, licences, ...),
/// the mobile twin of the web "Worker Credentials" queue. Approving one is
/// what gives it the verified badge on the worker's portfolio (AGENTS.md
/// II.C). Government IDs are reviewed in the Verification Queue instead.
class AdminCredentialsQueue extends StatefulWidget {
  const AdminCredentialsQueue({super.key, required this.repository});

  final AdminRepository repository;

  @override
  State<AdminCredentialsQueue> createState() => _AdminCredentialsQueueState();
}

class _AdminCredentialsQueueState extends State<AdminCredentialsQueue> {
  // The website's chips, in its order, each with its count; All by default.
  static const _filters = {
    'all': 'All',
    'pending': 'Pending',
    'approved': 'Approved',
    'rejected': 'Rejected',
  };

  String _filter = 'all';
  String _search = '';
  late Future<List<AdminCertificate>> _future = _load();
  int? _savingId;

  // Every certificate at once, as the website loads them: the counts and
  // the chips are worked out here.
  Future<List<AdminCertificate>> _load() =>
      widget.repository.getCertificates(status: 'all');

  static bool _approvedToday(AdminCertificate certificate) {
    if (certificate.status != 'approved') return false;
    final at = DateTime.tryParse(certificate.verifiedAt)?.toLocal();
    if (at == null) return false;
    final now = DateTime.now();
    return at.year == now.year && at.month == now.month && at.day == now.day;
  }

  List<AdminCertificate> _visible(List<AdminCertificate> all) {
    final term = _search.trim().toLowerCase();
    return all.where((certificate) {
      if (_filter != 'all' && certificate.status != _filter) return false;
      if (term.isEmpty) return true;
      return certificate.workerName.toLowerCase().contains(term) ||
          certificate.workerUsername.toLowerCase().contains(term) ||
          certificate.name.toLowerCase().contains(term);
    }).toList();
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<String?> _askRejectReason({bool revoking = false}) => showReasonDialog(
    context,
    title: revoking
        ? 'Withdraw the approval of this certificate?'
        : 'Reject this certificate?',
    label: 'Reason (the worker will see this)',
    actionLabel: revoking ? 'Withdraw approval' : 'Reject',
  );

  Future<void> _decide(AdminCertificate certificate, String status) async {
    if (_savingId != null) return;
    var notes = '';
    if (status == 'rejected') {
      final reason = await _askRejectReason(
        revoking: certificate.status == 'approved',
      );
      // Cancel means "don't reject", not "reject with no reason".
      if (reason == null || !mounted) return;
      notes = reason;
    }
    setState(() => _savingId = certificate.id);
    try {
      await widget.repository.reviewCertificate(
        certificate.id,
        status: status,
        notes: notes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'Certificate approved.'
                : certificate.status == 'approved'
                ? 'Approval withdrawn.'
                : 'Certificate rejected.',
          ),
        ),
      );
      _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdminCertificate>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final all = snapshot.data!;
        final counts = {
          'all': all.length,
          for (final status in ['pending', 'approved', 'rejected'])
            status: all.where((item) => item.status == status).length,
        };
        final visible = _visible(all);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 28),
            children: [
              // The website's page head: Space Grotesk title, muted line.
              const Text(
                'Worker Credentials',
                style: TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  color: GawaGoColors.ink,
                  fontSize: 22.4,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3.2),
              const Text(
                'Review and verify TESDA certificates, licences and other '
                'credentials submitted by workers.',
                style: TextStyle(
                  color: GawaGoColors.inkMuted,
                  fontSize: 13.6,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 17.6),
              // The website's four counts, one under the other on a phone.
              _CredentialStat(
                label: 'Pending Review',
                symbol: '\u23F3',
                value: counts['pending']!,
                accent: const Color(0xFFC9A04A),
                valueColor: const Color(0xFF9A6B1C),
              ),
              const SizedBox(height: 16),
              _CredentialStat(
                label: 'Approved Today',
                symbol: '\u2713',
                value: all.where(_approvedToday).length,
                accent: GawaGoColors.primary,
                valueColor: GawaGoColors.leafDeep,
              ),
              const SizedBox(height: 16),
              _CredentialStat(
                label: 'Rejected',
                symbol: '\u2715',
                value: counts['rejected']!,
                accent: GawaGoColors.danger,
                valueColor: GawaGoColors.danger,
              ),
              const SizedBox(height: 16),
              _CredentialStat(
                label: 'Total Submitted',
                symbol: '\u{1F4C4}',
                value: all.length,
                accent: GawaGoColors.ink,
                valueColor: GawaGoColors.ink,
              ),
              const SizedBox(height: 20),
              // The website's one tab, "Certificates" with every
              // certificate counted, then its search box.
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: GawaGoColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: GawaGoColors.line),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8.8,
                    ),
                    decoration: BoxDecoration(
                      color: GawaGoColors.ink,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Certificates',
                          style: TextStyle(
                            color: GawaGoColors.cream,
                            fontSize: 13.92,
                            height: 1.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _CountBubble(count: all.length, onDark: true),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: TextField(
                    onChanged: (value) => setState(() => _search = value),
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(
                      color: GawaGoColors.ink,
                      fontSize: 13.6,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search worker or credential\u2026',
                      hintStyle: const TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 13.6,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: GawaGoColors.input,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10.8,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(
                          color: GawaGoColors.inputBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(
                          color: GawaGoColors.primaryStrong,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13.6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in _filters.entries)
                    _FilterChip(
                      key: ValueKey('credential-filter-${entry.key}'),
                      label: entry.value,
                      count: counts[entry.key]!,
                      selected: _filter == entry.key,
                      onTap: () => setState(() => _filter = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 17.6),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No certificates match this filter.\n'
                    'Government IDs are reviewed in the Verification Queue, '
                    'not here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: GawaGoColors.textMuted),
                  ),
                )
              else
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _CertificateCard(
                    certificate: visible[i],
                    saving: _savingId == visible[i].id,
                    onApprove: () => _decide(visible[i], 'approved'),
                    onReject: () => _decide(visible[i], 'rejected'),
                  ),
                ],
            ],
          ),
        );
      },
    );
  }
}

/// One of the website's count cards: a 4 px coloured top edge over a
/// rounded card. Flutter can't paint a rounded border whose sides differ in
/// colour, so the edge is a bar clipped by the card's corners instead.
class _CredentialStat extends StatelessWidget {
  const _CredentialStat({
    required this.label,
    required this.symbol,
    required this.value,
    required this.accent,
    required this.valueColor,
  });

  final String label;

  /// The website's mark beside the label (an hourglass, a tick, a cross, a
  /// page), hidden from screen readers as it is there.
  final String symbol;
  final int value;
  final Color accent;
  final Color valueColor;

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
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: accent, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(18.6, 16, 18.6, 17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: GawaGoColors.inkMuted,
                      fontSize: 13.6,
                      height: 1.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ExcludeSemantics(
                  child: Text(
                    symbol,
                    style: const TextStyle(
                      color: GawaGoColors.inkMuted,
                      fontSize: 15.2,
                      height: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9.6),
            Text(
              '$value',
              style: TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                color: valueColor,
                fontSize: 30.4,
                height: 1.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The small rounded count beside a tab or chip label.
class _CountBubble extends StatelessWidget {
  const _CountBubble({required this.count, required this.onDark});

  final int count;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0.8),
      decoration: BoxDecoration(
        color: onDark ? const Color(0x33F5F1E6) : GawaGoColors.line,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          color: onDark ? GawaGoColors.cream : GawaGoColors.inkMuted,
          fontSize: 11.52,
          height: 1.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// The website's status chips: dark when picked, outlined otherwise, each
/// with its count.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(999);
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: selected ? GawaGoColors.ink : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? GawaGoColors.ink : GawaGoColors.lineStrong,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14.4,
              vertical: 6.4,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? GawaGoColors.cream
                        : GawaGoColors.inkMuted,
                    fontSize: 13.12,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                _CountBubble(count: count, onDark: selected),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CertificateCard extends StatelessWidget {
  const _CertificateCard({
    required this.certificate,
    required this.saving,
    required this.onApprove,
    required this.onReject,
  });

  final AdminCertificate certificate;
  final bool saving;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    return parts.take(2).map((part) => part[0]).join().toUpperCase();
  }

  // The website's card buttons: 38 tall, 13.12 bold, radius 10.
  static ButtonStyle _buttonStyle({
    required Color foreground,
    Color? background,
    required Color border,
  }) => OutlinedButton.styleFrom(
    foregroundColor: foreground,
    backgroundColor: background,
    disabledForegroundColor: foreground.withValues(alpha: 0.5),
    side: BorderSide(color: border),
    minimumSize: const Size(0, 38),
    padding: const EdgeInsets.symmetric(horizontal: 14.4, vertical: 8),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    textStyle: const TextStyle(
      fontFamily: GawaGoColors.fontBody,
      fontSize: 13.12,
      height: 1.5,
      fontWeight: FontWeight.w700,
    ),
  );

  static final _ghost = _buttonStyle(
    foreground: GawaGoColors.inkMuted,
    border: GawaGoColors.lineStrong,
  );

  static final _danger = _buttonStyle(
    foreground: GawaGoColors.danger,
    background: const Color(0x14B5573E),
    border: const Color(0x59B5573E),
  );

  Future<void> _viewDocument(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: InteractiveViewer(
                child: AuthenticatedImage(
                  url: certificate.fileUrl,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasFile = certificate.fileUrl.isNotEmpty;
    final isImage = hasFile && certificate.fileType == 'image';
    final name = certificate.workerName.isNotEmpty
        ? certificate.workerName
        : certificate.workerUsername.isNotEmpty
        ? certificate.workerUsername
        : 'Unknown user';
    final memberSince = formatMonthYear(certificate.workerMemberSince);
    final subLine = [
      if (certificate.workerLocation.isNotEmpty) certificate.workerLocation,
      if (memberSince.isNotEmpty) 'Member since $memberSince',
    ].join(' · ');
    // The website's lines: when it was sent, and when it runs out.
    final details = [
      'Submitted: ${certificate.submittedAt.isEmpty ? '—' : formatJobDate(certificate.submittedAt)}',
      if (certificate.expiryDate.isNotEmpty)
        'Expires: ${formatJobDate(certificate.expiryDate)}',
    ];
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
      child: Container(
        // The website's 4 px top edge, in the line colour.
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: GawaGoColors.line, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(18.6, 17.6, 18.6, 18.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Color(0x2E9EBF5E),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      _initials(name),
                      style: const TextStyle(
                        color: GawaGoColors.leafDeep,
                        fontSize: 13.6,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 11.2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          color: GawaGoColors.ink,
                          fontSize: 15.2,
                          height: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subLine.isNotEmpty
                            ? subLine
                            : '@${certificate.workerUsername}',
                        style: const TextStyle(
                          color: GawaGoColors.inkMuted,
                          fontSize: 12.48,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 11.2),
                _CertificateStatusBadge(certificate: certificate),
              ],
            ),
            const SizedBox(height: 14.4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The website's 72 px preview: the picture, or the kind of
                // file it is.
                Container(
                  width: 72,
                  height: 72,
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: GawaGoColors.workspace,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: GawaGoColors.line),
                  ),
                  child: isImage
                      ? AuthenticatedImage(
                          url: certificate.fileUrl,
                          height: 72,
                          fit: BoxFit.contain,
                        )
                      : Text(
                          certificate.fileType == 'pdf' ? 'PDF' : 'FILE',
                          style: const TextStyle(
                            color: GawaGoColors.leafDeep,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                const SizedBox(width: 14.4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            certificate.name.isEmpty
                                ? 'Untitled certificate'
                                : certificate.name,
                            style: const TextStyle(
                              color: GawaGoColors.ink,
                              fontSize: 14.72,
                              height: 1.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (certificate.typeLabel.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9.6,
                                vertical: 2.4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x2E9EBF5E),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                certificate.typeLabel,
                                style: const TextStyle(
                                  color: GawaGoColors.leafDeep,
                                  fontSize: 11.2,
                                  height: 1.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4.8),
                      for (final line in details)
                        Text(
                          line,
                          style: const TextStyle(
                            color: GawaGoColors.inkMuted,
                            fontSize: 12.48,
                            height: 1.5,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14.4),
            ..._actions(context, hasFile: hasFile, isImage: isImage),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context, {
    required bool hasFile,
    required bool isImage,
  }) {
    // The website's first button: View Document, or a greyed "No document
    // attached". The app opens a picture itself; it can't open a PDF.
    final Widget view = hasFile
        ? OutlinedButton(
            style: _ghost,
            onPressed: isImage ? () => _viewDocument(context) : null,
            child: const Text('View Document'),
          )
        : OutlinedButton(
            style: _ghost,
            onPressed: null,
            child: const Text('No document attached'),
          );
    // Same rule as the web queue and the API: only a pending certificate is
    // decided, an approval can be withdrawn, and a rejected one returns as
    // Pending once the worker uploads a new copy (full audit, 2026-11-16).
    if (certificate.status == 'pending' && hasFile && !isImage) {
      // The app can't open a PDF, and approving one unseen gave it a
      // verified badge nobody checked (mobile admin audit, 2026-11-22). The
      // decision is made on the website.
      return [
        Container(
          key: const Key('certificate-pdf-note'),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7E0),
            border: Border.all(color: const Color(0xFFF0D58A)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            certificate.fileType == 'pdf'
                ? "This is a PDF document, which the app can't open. Review "
                      'and decide this certificate on the GawaGo website.'
                : "The app can't open this file. Review and decide this "
                      'certificate on the GawaGo website.',
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: Color(0xFF5C4300),
            ),
          ),
        ),
      ];
    }
    // The website's buttons share out each row's spare width.
    if (certificate.status == 'pending') {
      return [
        GrowWrap(
          spacing: 9.6,
          runSpacing: 9.6,
          children: [
            view,
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: GawaGoColors.primary,
                foregroundColor: GawaGoColors.onPrimary,
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14.4,
                  vertical: 8,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 13.12,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: saving || !hasFile ? null : onApprove,
              child: Text(saving ? 'Saving…' : 'Approve'),
            ),
            OutlinedButton(
              style: _danger,
              onPressed: saving ? null : onReject,
              child: const Text('Reject'),
            ),
          ],
        ),
      ];
    }
    if (certificate.status == 'approved') {
      return [
        GrowWrap(
          spacing: 9.6,
          runSpacing: 9.6,
          children: [
            if (isImage || !hasFile) view,
            OutlinedButton(
              style: _danger,
              onPressed: saving ? null : onReject,
              child: Text(saving ? 'Saving…' : 'Withdraw approval'),
            ),
          ],
        ),
      ];
    }
    return [
      GrowWrap(
        spacing: 9.6,
        runSpacing: 9.6,
        children: [
          if (isImage || !hasFile) view,
          const Text(
            'Waiting for the worker to upload a new copy',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 12.8,
              height: 1.5,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    ];
  }
}

/// "Pending Review" (amber), "Approved" (leaf, outlined) or "Rejected"
/// (red), as the website's badge.
class _CertificateStatusBadge extends StatelessWidget {
  const _CertificateStatusBadge({required this.certificate});

  final AdminCertificate certificate;

  @override
  Widget build(BuildContext context) {
    final (background, ink, border) = switch (certificate.status) {
      'approved' => (
        const Color(0x1F9EBF5E),
        GawaGoColors.leafDeep,
        GawaGoColors.leafLine,
      ),
      'rejected' => (
        const Color(0x1AB5573E),
        GawaGoColors.danger,
        const Color(0x59B5573E),
      ),
      _ => (const Color(0x29D6AA48), const Color(0xFF7A5412), null),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11.2, vertical: 4.8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Text(
        certificate.statusLabel,
        style: TextStyle(
          color: ink,
          fontSize: 11.52,
          height: 1.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
