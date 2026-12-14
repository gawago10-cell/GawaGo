import 'package:flutter/material.dart';

import '../../../core/api/gawago_api.dart';
import '../../../core/errors/api_error.dart';
import '../../../core/storage/session_storage.dart';
import '../../../core/theme/gawago_colors.dart';
import '../../../shared/utils/display_formatters.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../../../shared/widgets/change_password_dialog.dart';
import '../../../shared/widgets/async_state.dart';
import '../../../shared/widgets/report_view.dart';
import '../../../shared/widgets/status_card.dart';
import '../../complaints/data/complaint_repository.dart';
import '../../complaints/presentation/admin_complaints_queue.dart';
import '../../reports/data/report_repository.dart';
import '../data/admin_models.dart';
import '../data/admin_repository.dart';
import 'admin_credentials_queue.dart';

enum _AdminPage { dashboard, verifications, credentials, complaints, reports }

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({
    super.key,
    required this.isSuperAdmin,
    required this.onLogout,
  });

  final bool isSuperAdmin;
  final VoidCallback onLogout;

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  final _repository = const AdminRepository();

  // Staff admins only verify IDs and credentials (the 2026-10-19 rule); the
  // web gives them no dashboard or reports, and the app did (mobile admin
  // audit, 2026-11-22). They start on the queue they work in.
  late _AdminPage _page = widget.isSuperAdmin
      ? _AdminPage.dashboard
      : _AdminPage.verifications;

  /// Complaints nobody has opened yet, shown beside Complaints in the menu.
  int _newComplaints = 0;

  @override
  void initState() {
    super.initState();
    _loadNewComplaints();
  }

  Future<void> _loadNewComplaints() async {
    if (!widget.isSuperAdmin) return;
    try {
      final metrics = await _repository.getDashboardMetrics();
      if (mounted) setState(() => _newComplaints = metrics.newComplaints);
    } catch (_) {
      // The badge is a convenience; the queue itself still works.
    }
  }

  void _openPage(_AdminPage page) {
    setState(() => _page = page);
    // Opening or leaving the queue changes what is new.
    _loadNewComplaints();
  }

  Future<void> _logout() async {
    await GawaGoApi.logout();
    await SessionStorage.clear();
    if (mounted) widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final mainDestinations = [
      if (widget.isSuperAdmin)
        GawaGoDrawerDestination(
          icon: Icons.dashboard_outlined,
          label: 'Dashboard',
          selected: _page == _AdminPage.dashboard,
          onTap: () => setState(() => _page = _AdminPage.dashboard),
        ),
      GawaGoDrawerDestination(
        icon: Icons.verified_user_outlined,
        label: 'Verification Queue',
        selected: _page == _AdminPage.verifications,
        onTap: () => setState(() => _page = _AdminPage.verifications),
      ),
      // Certificate review is open to every admin, like the ID queue.
      GawaGoDrawerDestination(
        icon: Icons.workspace_premium_outlined,
        label: 'Worker Credentials',
        selected: _page == _AdminPage.credentials,
        onTap: () => setState(() => _page = _AdminPage.credentials),
      ),
      // The complaint endpoints are superadmin-only, as on the web.
      if (widget.isSuperAdmin)
        GawaGoDrawerDestination(
          icon: Icons.flag_outlined,
          label: 'Complaints',
          selected: _page == _AdminPage.complaints,
          count: _newComplaints,
          onTap: () => _openPage(_AdminPage.complaints),
        ),
      if (widget.isSuperAdmin)
        GawaGoDrawerDestination(
          icon: Icons.assessment_outlined,
          label: 'Reports',
          selected: _page == _AdminPage.reports,
          onTap: () => setState(() => _page = _AdminPage.reports),
        ),
    ];

    return Theme(
      data: authenticatedTheme(),
      child: AuthenticatedScaffold(
        roleLabel: widget.isSuperAdmin ? 'Super Admin' : 'Administrator',
        mainDestinations: mainDestinations,
        accountDestinations: [
          GawaGoDrawerDestination(
            icon: Icons.lock_outline,
            label: 'Change Password',
            selected: false,
            onTap: () => showChangePasswordDialog(context),
          ),
        ],
        onLogout: _logout,
        title: 'GawaGo Admin',
        child: switch (_page) {
          _AdminPage.dashboard => _AdminDashboard(repository: _repository),
          _AdminPage.verifications => _VerificationQueue(
            repository: _repository,
          ),
          _AdminPage.credentials => AdminCredentialsQueue(
            repository: _repository,
          ),
          _AdminPage.complaints => const AdminComplaintsQueue(
            repository: ComplaintRepository(),
          ),
          _AdminPage.reports => const ReportView(
            repository: ReportRepository(),
          ),
        },
      ),
    );
  }
}

class _AdminDashboard extends StatefulWidget {
  const _AdminDashboard({required this.repository});

  final AdminRepository repository;

  @override
  State<_AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<_AdminDashboard> {
  late Future<AdminDashboardMetrics> _future = widget.repository
      .getDashboardMetrics();

  void _reload() {
    setState(() {
      _future = widget.repository.getDashboardMetrics();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AdminDashboardMetrics>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final metrics = snapshot.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 28),
            children: [
              // The website's overview (SuperAdminDashboardView.jsx): a
              // heading card, then accounts, employment activity and trust,
              // each a panel of labelled counts.
              const _OverviewHero(),
              const SizedBox(height: 16),
              _OverviewPanel(
                title: 'Account Overview',
                note: 'Registered users by role',
                columns: 3,
                tiles: [
                  _OverviewTile('Total Users', '${metrics.totalUsers}'),
                  _OverviewTile('Workers', '${metrics.totalWorkers}'),
                  _OverviewTile('Households', '${metrics.households}'),
                ],
              ),
              const SizedBox(height: 16),
              _OverviewPanel(
                title: 'Employment Activity',
                note: 'Posting, application, and service status',
                tiles: [
                  _OverviewTile(
                    'Total Postings',
                    '${metrics.totalJobPostings}',
                  ),
                  _OverviewTile('Active Jobs', '${metrics.openJobs}'),
                  _OverviewTile(
                    'Active Applications',
                    '${metrics.activeApplications}',
                  ),
                  _OverviewTile('Ongoing Matches', '${metrics.ongoingMatches}'),
                  _OverviewTile(
                    'Completed Services',
                    '${metrics.completedJobs}',
                  ),
                  _OverviewTile(
                    'Cancelled Requests',
                    '${metrics.cancelledJobs}',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _OverviewPanel(
                title: 'Trust and Verification',
                note: 'Worker verification and reputation',
                tiles: [
                  _OverviewTile('Verified Users', '${metrics.verifiedUsers}'),
                  _OverviewTile(
                    'Pending',
                    '${metrics.pendingVerifications}',
                    tone: metrics.pendingVerifications > 0
                        ? _TileTone.warning
                        : _TileTone.neutral,
                  ),
                  _OverviewTile(
                    'Rejected',
                    '${metrics.rejectedVerifications}',
                    tone: metrics.rejectedVerifications > 0
                        ? _TileTone.danger
                        : _TileTone.neutral,
                  ),
                  _OverviewTile(
                    'Average Rating',
                    metrics.averageWorkerRatingLabel,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _HiringPerformanceCard(metrics: metrics),
              const SizedBox(height: 16),
              // The website's four charts, in its order and with its titles,
              // shown as tables on a phone.
              _AnalyticsList(
                title: 'Application Trends (Last 6 Months)',
                description:
                    'How many job applications workers sent each month over '
                    'the last six months.',
                emptyMessage: 'No applications yet.',
                items: metrics.applicationTrend,
                icon: Icons.timeline,
                maxItems: 6,
              ),
              const SizedBox(height: 16),
              _MonthlyHiringCard(rows: metrics.monthlyHiring),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Service Type Distribution',
                description:
                    'How many jobs households posted for each type of service.',
                emptyMessage: 'No job postings yet.',
                items: metrics.serviceDistribution,
                icon: Icons.category_outlined,
                // All of them, as the website's chart does.
                maxItems: metrics.serviceDistribution.length,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Monthly Job Postings',
                description:
                    'How many jobs households posted each month over the '
                    'last six months.',
                emptyMessage: 'No job postings yet.',
                items: metrics.monthlyJobPostings,
                icon: Icons.calendar_month_outlined,
                maxItems: 6,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Barangay Job Demand',
                description:
                    'The barangays where households posted the most jobs.',
                emptyMessage: 'No job demand data is available yet.',
                items: metrics.barangayDemand,
                icon: Icons.location_on_outlined,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Worker Availability by Barangay',
                description: 'The barangays where the most workers are based.',
                emptyMessage: 'No worker availability data is available yet.',
                items: metrics.workerAvailability,
                icon: Icons.groups_outlined,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Average Service Rates',
                description:
                    'The average rate households offer for each service, '
                    'kept apart by day, hour or fixed rate.',
                emptyMessage: 'No service-rate data is available yet.',
                items: metrics.averageRates,
                icon: Icons.payments_outlined,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Service Rate Trends',
                description:
                    'The average day rate households offered on new per-day '
                    'job posts each month over the last six months. Hourly '
                    'and fixed rates are in Average Service Rates.',
                emptyMessage: 'No rate data is available yet.',
                items: metrics.pricingTrends,
                icon: Icons.show_chart,
                maxItems: 6,
              ),
              const SizedBox(height: 16),
              _AnalyticsList(
                title: 'Worker Rating Distribution',
                description: 'How many workers have each star rating.',
                emptyMessage: 'No worker ratings are available yet.',
                items: metrics.ratingDistribution,
                icon: Icons.star_outline,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The website's percentages print as JavaScript numbers do: "60", "69.2".
String _plainPercent(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

/// "EMPLOYMENT ACTIVITY / Operational snapshot": the dashboard's heading card.
class _OverviewHero extends StatelessWidget {
  const _OverviewHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18.4, vertical: 16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'EMPLOYMENT ACTIVITY',
            style: TextStyle(
              color: GawaGoColors.leafDeep,
              fontSize: 11.52,
              height: 1.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.92,
            ),
          ),
          SizedBox(height: 5),
          Text(
            'Operational snapshot',
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 21.6,
              height: 1.2,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.216,
            ),
          ),
          SizedBox(height: 16),
          Text(
            'Live counts across accounts, employment activity, verification '
            'status, and worker reputation.',
            style: TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 14.72,
              height: 1.55,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

enum _TileTone { neutral, warning, danger }

/// One labelled count in an overview panel (`.analytics-overview-metric`).
class _OverviewTile {
  const _OverviewTile(this.label, this.value, {this.tone = _TileTone.neutral});

  final String label;
  final String value;
  final _TileTone tone;
}

/// A titled panel of counts, two or three to a row, as the website lays the
/// overview out at phone width.
class _OverviewPanel extends StatelessWidget {
  const _OverviewPanel({
    required this.title,
    required this.note,
    required this.tiles,
    this.columns = 2,
  });

  final String title;
  final String note;
  final List<_OverviewTile> tiles;
  final int columns;

  Widget _tile(_OverviewTile tile) {
    final (Color background, Color border, Color value) = switch (tile.tone) {
      _TileTone.warning => (
        const Color(0x1FD6AA48),
        const Color(0x66C49234),
        const Color(0xFF7A5412),
      ),
      _TileTone.danger => (
        const Color(0x12B5573E),
        const Color(0x4DB5573E),
        const Color(0xFFB5573E),
      ),
      _TileTone.neutral => (
        const Color(0x80F1E7CC),
        GawaGoColors.line,
        GawaGoColors.ink,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(11.2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            tile.label.toUpperCase(),
            style: const TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 11.52,
              height: 1.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.576,
            ),
          ),
          const SizedBox(height: 6.4),
          Text(
            tile.value,
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: value,
              fontSize: 23.2,
              height: 1.1,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = <List<_OverviewTile>>[
      for (var i = 0; i < tiles.length; i += columns)
        tiles.sublist(i, (i + columns).clamp(0, tiles.length)),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 16,
              height: 1.2,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            style: const TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 13.12,
              height: 1.45,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 16),
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: 8),
            // A row's tiles share one height, as the website's grid does.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) const SizedBox(width: 8),
                    Expanded(
                      child: c < rows[r].length
                          ? _tile(rows[r][c])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Hiring Performance": the website's three cards, each with the line
/// under its number ("Applications → Hires", "60% of total workers").
class _HiringPerformanceCard extends StatelessWidget {
  const _HiringPerformanceCard({required this.metrics});

  final AdminDashboardMetrics metrics;

  Widget _card(String title, String value, String note) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 16,
              height: 1.2,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 24.9,
              height: 1.2,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.25,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            note,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 14,
              height: 1.5,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      _card(
        'Hiring Success Rate',
        '${_plainPercent(metrics.hiringSuccessRate)}%',
        'Applications → Hires',
      ),
      _card(
        'Job Match Rate',
        '${_plainPercent(metrics.jobMatchRate)}%',
        'Jobs Successfully Matched',
      ),
      _card(
        'Hired Workers',
        '${metrics.hiredWorkers}',
        '${_plainPercent(metrics.hirePercentage)}% of total workers',
      ),
    ];
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12.8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: const Text(
              'Hiring Performance',
              style: TextStyle(
                color: GawaGoColors.ink,
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.32,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 16),
                      Expanded(child: cards[1]),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: cards[2]),
                    const SizedBox(width: 16),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Jobs posted against workers hired, month by month -- the web's "Jobs
/// Posted vs. Workers Hired (Monthly)" chart, as rows.
class _MonthlyHiringCard extends StatelessWidget {
  const _MonthlyHiringCard({required this.rows});

  final List<AdminMonthlyHiring> rows;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(
      color: GawaGoColors.textMuted,
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
    );
    const cell = TextStyle(
      color: GawaGoColors.ink,
      fontWeight: FontWeight.w800,
    );
    Widget numbers(String a, String b, String c, String d, TextStyle style) =>
        Row(
          children: [
            for (final value in [a, b, c, d])
              SizedBox(
                width: 52,
                child: Text(value, textAlign: TextAlign.end, style: style),
              ),
          ],
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.bar_chart, color: GawaGoColors.primary),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Jobs Posted vs. Workers Hired (Monthly)',
                    style: TextStyle(
                      color: GawaGoColors.ink,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'For each of the last six months: jobs posted, workers hired, '
              'jobs completed and jobs cancelled. Hires and cancellations '
              'count in the month they happened.',
              style: TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              const Text(
                'No hiring data is available yet.',
                style: TextStyle(color: GawaGoColors.textMuted),
              )
            else ...[
              Row(
                children: [
                  const Expanded(child: Text('', style: head)),
                  numbers('Posted', 'Hired', 'Done', 'Cancel', head),
                ],
              ),
              const SizedBox(height: 6),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          row.month,
                          style: const TextStyle(color: GawaGoColors.text),
                        ),
                      ),
                      numbers(
                        '${row.posted}',
                        '${row.hired}',
                        '${row.completed}',
                        '${row.cancelled}',
                        cell,
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AnalyticsList extends StatelessWidget {
  const _AnalyticsList({
    required this.title,
    required this.description,
    required this.emptyMessage,
    required this.items,
    required this.icon,
    this.maxItems = 5,
  });

  final String title;

  /// One line saying what the list shows (panel review 2026-10-31).
  final String description;
  final String emptyMessage;
  final List<AdminAnalyticsItem> items;
  final IconData icon;
  final int maxItems;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: GawaGoColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: GawaGoColors.ink,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              description,
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Text(
                emptyMessage,
                style: const TextStyle(color: GawaGoColors.textMuted),
              )
            else
              ...items
                  .take(maxItems)
                  .map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: GawaGoColors.text),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            item.noData
                                ? 'No posts yet'
                                : item.valueLabel.isNotEmpty
                                ? item.valueLabel
                                : item.unit == 'PHP'
                                ? 'PHP ${item.value.toStringAsFixed(2)}'
                                : item.value.toStringAsFixed(
                                    item.value % 1 == 0 ? 0 : 1,
                                  ),
                            style: const TextStyle(
                              color: GawaGoColors.ink,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _VerificationQueue extends StatefulWidget {
  const _VerificationQueue({required this.repository});

  final AdminRepository repository;

  @override
  State<_VerificationQueue> createState() => _VerificationQueueState();
}

class _VerificationQueueState extends State<_VerificationQueue> {
  late Future<List<AdminVerificationRequest>> _future = widget.repository
      .getVerificationRequests();
  // Every request, as the website lists them, narrowed only by the role
  // tabs; the website has no status filter, so the app dropped its own
  // (2026-12-13 sweep). Each row's status pill still says where it stands.
  String _roleFilter = 'all';

  static const _roleTabs = {
    'all': 'All',
    'household': 'Households',
    'worker': 'Workers',
  };

  void _reload() {
    setState(() {
      _future = widget.repository.getVerificationRequests();
    });
  }

  List<AdminVerificationRequest> _byRole(
    List<AdminVerificationRequest> items,
    String role,
  ) {
    if (role == 'all') return items;
    return items
        .where((item) => item.accountRole.trim().toLowerCase() == role)
        .toList();
  }

  List<AdminVerificationRequest> _visible(
    List<AdminVerificationRequest> items,
  ) => _byRole(items, _roleFilter);

  Future<void> _review(AdminVerificationRequest request) async {
    final result = await showModalBottomSheet<_VerificationDecision>(
      context: context,
      isScrollControlled: true,
      // A tall request fills the screen; keep it below the status bar.
      useSafeArea: true,
      backgroundColor: GawaGoColors.surface,
      builder: (_) => _VerificationReviewSheet(
        request: request,
        repository: widget.repository,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.repository.reviewVerification(
        request.id,
        action: result.action,
        reviewNote: result.note,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.action == 'approve'
                  ? 'Verification approved.'
                  : 'Verification rejected.',
            ),
          ),
        );
      }
      _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AdminVerificationRequest>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final all = snapshot.data!;
        final visible = _visible(all);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 28),
            children: [
              // The website's card: its head, the role tabs, then each
              // request stacked as label and value.
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: GawaGoColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: GawaGoColors.line),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x141F2A19),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12.8,
                        ),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: GawaGoColors.line),
                          ),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          runSpacing: 4,
                          children: [
                            Semantics(
                              header: true,
                              child: const Text(
                                'Verification Queue',
                                style: TextStyle(
                                  color: GawaGoColors.ink,
                                  fontSize: 16,
                                  height: 1.5,
                                  letterSpacing: 0.32,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${all.length} total requests',
                              style: const TextStyle(
                                color: GawaGoColors.ink,
                                fontSize: 14,
                                height: 1.5,
                                letterSpacing: 0.32,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 17.6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _RoleTabs(
                            counts: {
                              for (final role in _roleTabs.keys)
                                role: _byRole(all, role).length,
                            },
                            labels: _roleTabs,
                            selected: _roleFilter,
                            onSelected: (role) =>
                                setState(() => _roleFilter = role),
                          ),
                        ),
                      ),
                      if (visible.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 24,
                          ),
                          child: Text(
                            all.isEmpty
                                ? 'No verification requests yet.'
                                : 'No ${_roleFilter == 'household' ? 'household' : 'worker'} verification requests.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: GawaGoColors.inkMuted,
                            ),
                          ),
                        )
                      else
                        for (final request in visible)
                          _VerificationRow(
                            request: request,
                            onTap: () => _review(request),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The website's segmented role tabs (All, Households, Workers), each with
/// its count.
class _RoleTabs extends StatelessWidget {
  const _RoleTabs({
    required this.counts,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final Map<String, int> counts;
  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GawaGoColors.line),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final entry in labels.entries)
            _RoleTab(
              key: ValueKey('verification-role-${entry.key}'),
              label: entry.value,
              count: counts[entry.key] ?? 0,
              selected: selected == entry.key,
              onTap: () => onSelected(entry.key),
            ),
        ],
      ),
    );
  }
}

class _RoleTab extends StatelessWidget {
  const _RoleTab({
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
    final radius = BorderRadius.circular(11);
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: selected ? GawaGoColors.ink : Colors.transparent,
        borderRadius: radius,
        elevation: selected ? 1 : 0,
        shadowColor: const Color(0x0F000000),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? GawaGoColors.cream
                        : GawaGoColors.inkMuted,
                    fontSize: 13.92,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 7.2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 0.8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0x33F5F1E6)
                        : GawaGoColors.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: selected
                          ? GawaGoColors.cream
                          : GawaGoColors.inkMuted,
                      fontSize: 11.52,
                      height: 1.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One request as the website stacks its table row on a phone: ACCOUNT,
/// SUBMITTED, SUBMITTED FILES, REVIEW NOTE and STATUS. Tapping it opens the
/// review, as clicking the row does on the website.
class _VerificationRow extends StatelessWidget {
  const _VerificationRow({required this.request, required this.onTap});

  final AdminVerificationRequest request;
  final VoidCallback onTap;

  // letterSpacing 0: the theme's body style would add Material's 0.25,
  // which pushes "… at 9:01 PM" onto a second line the website never has.
  static const _valueStyle = TextStyle(
    color: GawaGoColors.ink,
    fontSize: 16,
    height: 1.5,
    letterSpacing: 0,
  );

  @override
  Widget build(BuildContext context) {
    final household = request.accountRole.trim().toLowerCase() == 'household';
    final submitted = DateTime.tryParse(request.submittedAt);
    final files = [
      request.primaryDocument.isNotEmpty
          ? request.primaryDocument
          : 'Primary ID',
      request.secondaryDocument.isNotEmpty
          ? request.secondaryDocument
          : 'Supporting Doc',
    ].join(', ');
    final note = request.reviewNote.isNotEmpty
        ? request.reviewNote
        : request.notes.isNotEmpty
        ? request.notes
        : 'No notes yet';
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
            // The website's account cell is a three-line grid: the name
            // beside the label, the username under the name, then the
            // role pill in the label column with any ban flag beside it.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GridLine(
                    left: const _StackedLabel('Account'),
                    right: Text(
                      request.name.isEmpty ? request.username : request.name,
                      style: const TextStyle(
                        color: GawaGoColors.ink,
                        fontSize: 16,
                        height: 1.5,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _GridLine(
                    right: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 24),
                      child: Text(
                        '@${request.username}',
                        style: const TextStyle(
                          color: GawaGoColors.inkMuted,
                          fontSize: 14,
                          height: 1.5,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _GridLine(
                    left: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _RolePill(household: household),
                    ),
                    right:
                        request.bannedIdMatch.isNotEmpty ||
                            request.bannedNameMatch.isNotEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: _BanFlag(request: request, compact: true),
                          )
                        : null,
                  ),
                ],
              ),
            ),
            _StackedRow(
              label: 'Submitted',
              child: Text(
                submitted == null ? 'Recently' : formatLongDateTime(submitted),
                style: _valueStyle,
              ),
            ),
            _StackedRow(
              label: 'Submitted Files',
              child: Text(files, style: _valueStyle),
            ),
            _StackedRow(
              label: 'Review Note',
              child: Text(note, style: _valueStyle),
            ),
            _StackedRow(
              label: 'Status',
              // Sized to its word, as the website's badge is.
              child: Align(
                alignment: Alignment.centerLeft,
                child: _VerificationStatusPill(status: request.status),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One cell of the website's stacked table: the column name in a 112-wide
/// label column, 10 apart from the value.
class _StackedRow extends StatelessWidget {
  const _StackedRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: _GridLine(left: _StackedLabel(label), right: child),
    );
  }
}

/// One line of a stacked cell's grid (label column, value column).
class _GridLine extends StatelessWidget {
  const _GridLine({this.left, this.right});

  final Widget? left;
  final Widget? right;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          // Align loosens the width so a pill keeps its own size.
          child: left == null
              ? null
              : Align(alignment: Alignment.topLeft, child: left),
        ),
        const SizedBox(width: 10),
        Expanded(child: right ?? const SizedBox.shrink()),
      ],
    );
  }
}

class _StackedLabel extends StatelessWidget {
  const _StackedLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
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
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill({required this.household});

  final bool household;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0.8),
      decoration: BoxDecoration(
        color: household ? const Color(0xFFF3E6C8) : const Color(0x249EBF5E),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        household ? 'Household' : 'Worker',
        style: TextStyle(
          color: household ? const Color(0xFF7A5A17) : GawaGoColors.leafText,
          fontSize: 11.2,
          height: 1.5,
          letterSpacing: 0.224,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// The website's Pending / Approved / Rejected badge.
class _VerificationStatusPill extends StatelessWidget {
  const _VerificationStatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final key = status.trim().toLowerCase();
    final (background, ink, border) = switch (key) {
      'approved' => (
        const Color(0x249EBF5E),
        GawaGoColors.leafText,
        GawaGoColors.leafLine,
      ),
      'rejected' => (
        const Color(0x1AB5573E),
        GawaGoColors.danger,
        const Color(0x66B5573E),
      ),
      _ => (
        const Color(0x29D6AA48),
        const Color(0xFF7A5412),
        const Color(0x73C49234),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 6.72),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        formatStatus(key.isEmpty ? 'pending' : key),
        style: TextStyle(
          color: ink,
          fontSize: 12,
          height: 1,
          letterSpacing: 0.12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _VerificationDecision {
  const _VerificationDecision({required this.action, required this.note});

  final String action;
  final String note;
}

class _VerificationReviewSheet extends StatefulWidget {
  const _VerificationReviewSheet({
    required this.request,
    required this.repository,
  });

  final AdminVerificationRequest request;
  final AdminRepository repository;

  @override
  State<_VerificationReviewSheet> createState() =>
      _VerificationReviewSheetState();
}

class _VerificationReviewSheetState extends State<_VerificationReviewSheet> {
  final _note = TextEditingController();

  /// Said under the note box: a SnackBar landed behind this sheet, so a
  /// reject with no note looked like it did nothing (mobile admin audit,
  /// 2026-11-22).
  String? _noteError;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Uploaded IDs live behind an authenticated route, so they are pulled as
  /// bytes and shown from memory -- Image.network cannot send the token.
  Future<void> _viewDocument(String path, String label) async {
    showDialog<void>(
      context: context,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final bytes = await widget.repository.getVerificationDocumentBytes(path);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          child: InteractiveViewer(
            child: Image.memory(
              bytes,
              errorBuilder: (context, error, stackTrace) => const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  "This file can't be previewed as an image. It was "
                  'downloaded successfully -- review it on web instead.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    }
  }

  void _finish(String action) {
    if (action == 'reject' && _note.text.trim().isEmpty) {
      setState(
        () => _noteError =
            'Add a reason before rejecting; the applicant will see it.',
      );
      return;
    }
    Navigator.of(
      context,
    ).pop(_VerificationDecision(action: action, note: _note.text));
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                request.name.isEmpty ? request.username : request.name,
                style: const TextStyle(
                  color: GawaGoColors.ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '@${request.username}',
                style: const TextStyle(color: GawaGoColors.textMuted),
              ),
              const SizedBox(height: 14),
              StatusBadge(status: request.status),
              const SizedBox(height: 16),
              if (request.bannedIdMatch.isNotEmpty ||
                  request.bannedNameMatch.isNotEmpty) ...[
                _BanFlag(request: request),
                const SizedBox(height: 14),
              ],
              _Fact(label: 'Role', value: formatStatus(request.accountRole)),
              _Fact(label: 'Email', value: request.email),
              _Fact(label: 'Phone', value: request.phone),
              _Fact(label: 'Location', value: request.location),
              // Households list no skills; "Not provided" read as missing
              // information (mobile admin audit, 2026-11-22).
              if (request.accountRole.trim().toLowerCase() != 'household')
                _Fact(
                  label: 'Skills',
                  value: request.skills.isEmpty
                      ? 'Not provided'
                      : request.skills.join(', '),
                ),
              const Divider(height: 26),
              _Fact(
                label: 'ID number',
                value: request.primaryIdNumber.isEmpty
                    ? 'Not given'
                    : request.primaryIdNumber,
              ),
              _DocumentFact(
                label: 'Primary document',
                filename: request.primaryDocument,
                onView: request.primaryDocument.isEmpty
                    ? null
                    : () => _viewDocument(
                        request.primaryDocumentPath,
                        'Primary document',
                      ),
              ),
              _DocumentFact(
                label: 'Secondary document',
                filename: request.secondaryDocument,
                onView: request.secondaryDocument.isEmpty
                    ? null
                    : () => _viewDocument(
                        request.secondaryDocumentPath,
                        'Secondary document',
                      ),
              ),
              _Fact(
                label: 'Applicant notes',
                value: request.notes.isEmpty ? 'None' : request.notes,
              ),
              if (request.reviewNote.isNotEmpty)
                _Fact(label: 'Existing admin note', value: request.reviewNote),
              if (request.status.trim().toLowerCase() == 'pending' &&
                  request.hasDocumentAppCantOpen) ...[
                // The app shows images only, so approving here would be
                // approving a PDF nobody opened (mobile admin audit,
                // 2026-11-22).
                const SizedBox(height: 14),
                const _WebOnlyNote(
                  key: Key('verification-pdf-note'),
                  text:
                      'One of these documents is a PDF, which the app can\'t '
                      'open. Review and decide this request on the GawaGo '
                      'website.',
                ),
              ] else if (request.status.trim().toLowerCase() == 'pending') ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _note,
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (_) {
                    if (_noteError != null) setState(() => _noteError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Review note',
                    hintText: 'Required when rejecting; the applicant sees it',
                    errorText: _noteError,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _finish('reject'),
                        icon: const Icon(Icons.close),
                        label: const Text('Reject'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _finish('approve'),
                        icon: const Icon(Icons.check),
                        label: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A document row: the filename plus a View action that opens the file.
class _DocumentFact extends StatelessWidget {
  const _DocumentFact({
    required this.label,
    required this.filename,
    required this.onView,
  });

  final String label;
  final String filename;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Fact(label: label, value: filename),
          ),
          if (onView != null)
            TextButton.icon(
              onPressed: onView,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('View'),
            ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: GawaGoColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value.isEmpty ? 'Not provided' : value,
            style: const TextStyle(color: GawaGoColors.text),
          ),
        ],
      ),
    );
  }
}

/// A notice that a decision has to be made on the website.
class _WebOnlyNote extends StatelessWidget {
  const _WebOnlyNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E0),
        border: Border.all(color: const Color(0xFFF0D58A)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          height: 1.4,
          color: Color(0xFF5C4300),
        ),
      ),
    );
  }
}

/// Tells the admin that a verification request touches a permanently
/// blocked account (AGENTS.md II.D), the same wording as the web's
/// VerificationBanFlag.
class _BanFlag extends StatelessWidget {
  const _BanFlag({required this.request, this.compact = false});

  final AdminVerificationRequest request;

  /// The list's short form: the bold line only, as the website's compact
  /// flag.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final idMatch = request.bannedIdMatch.isNotEmpty;
    return Container(
      key: const Key('verification-ban-flag'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: idMatch ? const Color(0xFFFDECEA) : const Color(0xFFFFF7E0),
        border: Border.all(
          color: idMatch ? const Color(0xFFF0C4BE) : const Color(0xFFF0D58A),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: idMatch
                  ? 'ID number matches banned account @${request.bannedIdMatch}. '
                  : 'Same full name as banned account @${request.bannedNameMatch}. ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (!compact)
              TextSpan(
                text: idMatch
                    ? 'The request was rejected automatically and the '
                          "applicant was only told the ID couldn't be verified."
                    : 'Compare the ID photos before you approve.',
              ),
          ],
        ),
        style: TextStyle(
          fontSize: 13,
          height: 1.4,
          color: idMatch ? const Color(0xFF8C1D18) : const Color(0xFF5C4300),
        ),
      ),
    );
  }
}
