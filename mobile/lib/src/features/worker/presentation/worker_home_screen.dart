import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/api/gawago_api.dart';
import '../../../core/errors/api_error.dart';
import '../../../core/storage/session_storage.dart';
import '../../../core/theme/gawago_colors.dart';
import '../../../shared/constants/gawago_options.dart';
import '../../../shared/utils/display_formatters.dart';
import '../../../shared/utils/map_tile_guard.dart';
import '../../../shared/utils/signup_validation.dart';
import '../../../shared/widgets/async_state.dart';
import '../../../shared/widgets/authenticated_image.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../../../shared/widgets/change_password_dialog.dart';
import '../../../shared/widgets/rejected_submission_note.dart';
import '../../../shared/widgets/job_image_gallery.dart';
import '../../../shared/widgets/job_schedule_box.dart';
import '../../../shared/widgets/location_route_map.dart';
import '../../../shared/widgets/my_complaints_view.dart';
import '../../../shared/widgets/notification_badge.dart';
import '../../../shared/widgets/ai_match_breakdown.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/profile_section.dart';
import '../../../shared/widgets/portfolio_pieces.dart';
import '../../../shared/widgets/profile_tabs.dart';
import '../../../shared/widgets/reason_dialog.dart';
import '../../../shared/widgets/report_issue_dialog.dart';
import '../../../shared/widgets/review_history.dart';
import '../../../shared/widgets/status_card.dart';
import '../../chat/presentation/chat_dock.dart';
import '../data/worker_models.dart';
import '../data/worker_repository.dart';
import 'apply_blocked_note.dart';
import 'worker_jobs_map.dart';

part 'worker_profile_page.dart';

enum _WorkerPage {
  dashboard,
  jobs,
  applications,
  myJobs,
  myReports,
  profile,
  reviews,
  notifications,
  verification,
}

class WorkerHomeScreen extends StatefulWidget {
  const WorkerHomeScreen({
    super.key,
    required this.onLogout,
    WorkerRepository? repository,
  }) : repository = repository ?? const WorkerRepository();

  final VoidCallback onLogout;
  final WorkerRepository repository;

  @override
  State<WorkerHomeScreen> createState() => _WorkerHomeScreenState();
}

class _WorkerHomeScreenState extends State<WorkerHomeScreen>
    with WidgetsBindingObserver {
  // Read-only pages that are safe to rebuild when something new arrives;
  // forms and filtered searches are never reset under the user.
  static const _livePages = {
    _WorkerPage.dashboard,
    _WorkerPage.applications,
    _WorkerPage.myJobs,
    _WorkerPage.myReports,
    _WorkerPage.notifications,
  };
  static const _pollInterval = Duration(seconds: 20);
  // The web's worker menu, in its order: My Profile after Find Jobs.
  static const _primaryPages = [
    _WorkerPage.dashboard,
    _WorkerPage.jobs,
    _WorkerPage.profile,
    _WorkerPage.applications,
    _WorkerPage.myJobs,
    _WorkerPage.myReports,
  ];

  // Only Verified and Notifications under ACCOUNT, as on the web. Reviews &
  // Feedback has no menu entry there either; a review notification opens it.
  static const _accountPages = [
    _WorkerPage.verification,
    _WorkerPage.notifications,
  ];

  WorkerRepository get _repository => widget.repository;
  final _notificationKey = GlobalKey<_WorkerNotificationsState>();
  _WorkerPage _page = _WorkerPage.dashboard;
  final Set<_WorkerPage> _visitedPages = {_WorkerPage.dashboard};
  late Future<int> _unreadCount;
  String? _initialJobSkill;
  String? _verificationStatus;
  String? _verificationRequestStatus;
  Timer? _pollTimer;
  int? _lastUnread;
  final Map<_WorkerPage, int> _pageRefresh = {};

  @override
  void initState() {
    super.initState();
    _unreadCount = _loadUnreadCount();
    _unreadCount.then((count) => _lastUnread = count, onError: (_) => null);
    _loadVerificationStatus();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
    ChatDock.attach(this, 'worker');
  }

  @override
  void dispose() {
    ChatDock.detach(this);
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _poll();
      _startPolling();
    } else if (state == AppLifecycleState.paused) {
      _pollTimer?.cancel();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_pollInterval, (_) => _poll());
  }

  /// Keeps the app current with changes made elsewhere (e.g. on the website):
  /// the badge always updates, and the page on screen reloads when a new
  /// notification signals that its data changed.
  Future<void> _poll() async {
    final int count;
    try {
      count = await _loadUnreadCount();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final changed = _lastUnread != null && count > _lastUnread!;
    _lastUnread = count;
    setState(() {
      _unreadCount = Future.value(count);
      if (changed && _livePages.contains(_page)) {
        _pageRefresh[_page] = (_pageRefresh[_page] ?? 0) + 1;
      }
    });
  }

  Future<void> _loadVerificationStatus() async {
    try {
      final profile = await _repository.getProfile();
      if (!mounted) return;
      setState(() {
        _verificationStatus = profile.verificationStatus;
        _verificationRequestStatus = profile.verificationRequestStatus;
      });
    } catch (_) {
      // Keep the generic "Get Verified" label; the page itself shows status.
    }
  }

  String _navLabel(_WorkerPage page) => page == _WorkerPage.verification
      ? verificationNavLabel(_verificationStatus, _verificationRequestStatus)
      : _title(page);

  Future<int> _loadUnreadCount() => _repository.getUnreadNotificationCount();

  void _refreshUnreadCount() {
    setState(() {
      _unreadCount = _loadUnreadCount();
    });
  }

  void _select(_WorkerPage page) {
    setState(() {
      _page = page;
      _visitedPages.add(page);
    });
  }

  void _openJobsForSkill(String? skill) {
    setState(() {
      _initialJobSkill = skill;
      _page = _WorkerPage.jobs;
      _visitedPages.add(_WorkerPage.jobs);
      // Forces Jobs to remount so initialSkill above actually takes effect,
      // even if it was already visited with a different (or no) filter.
      _pageRefresh[_WorkerPage.jobs] =
          (_pageRefresh[_WorkerPage.jobs] ?? 0) + 1;
    });
  }

  Future<void> _logout() async {
    await GawaGoApi.logout();
    await SessionStorage.clear();
    widget.onLogout();
  }

  // Bumps only the affected page's own key instead of a global counter that
  // used to rekey every visited page in the IndexedStack -- including ones
  // with their own unsaved local state (Find Jobs filters, AI-match mode),
  // wiping them on any unrelated action anywhere in the app (F-11).
  // Defaults to whichever page is on screen, since this is always called as
  // a direct result of something the user just did there; callers acting
  // from outside the IndexedStack (a pushed detail route) pass the page
  // that actually needs to refresh.
  /// The pages that read the worker's skills (dashboard skill matches, Find
  /// Jobs match labels), refreshed after a portfolio skill change.
  void _refreshSkillPages() {
    setState(() {
      for (final page in [_WorkerPage.dashboard, _WorkerPage.jobs]) {
        _pageRefresh[page] = (_pageRefresh[page] ?? 0) + 1;
      }
    });
  }

  /// After applying from Find Jobs: everything that lists applications
  /// refreshes, but not Find Jobs itself (see _WorkerJobs.onApplied).
  void _refreshAfterJobAction() {
    setState(() {
      for (final page in [
        _WorkerPage.dashboard,
        _WorkerPage.applications,
        _WorkerPage.myJobs,
      ]) {
        _pageRefresh[page] = (_pageRefresh[page] ?? 0) + 1;
      }
      _unreadCount = _loadUnreadCount();
    });
  }

  /// After backing out or rating on My Jobs: the pages built from the same
  /// applications refresh, but not My Jobs itself, which reloads in place.
  /// Remounting it sent the list back to the top, past the card just
  /// changed.
  void _refreshAfterMyJobsAction() {
    setState(() {
      for (final page in [_WorkerPage.dashboard, _WorkerPage.applications]) {
        _pageRefresh[page] = (_pageRefresh[page] ?? 0) + 1;
      }
      _unreadCount = _loadUnreadCount();
    });
  }

  void _refreshAll({_WorkerPage? page}) {
    final target = page ?? _page;
    setState(() {
      _pageRefresh[target] = (_pageRefresh[target] ?? 0) + 1;
      _unreadCount = _loadUnreadCount();
    });
    _loadVerificationStatus();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: authenticatedTheme(),
      child: AuthenticatedScaffold(
        title: 'GawaGo',
        roleLabel: 'Account',
        mainDestinations: _primaryPages
            .map(
              (page) => GawaGoDrawerDestination(
                icon: _icon(page),
                label: _title(page),
                selected: page == _page,
                onTap: () => _select(page),
              ),
            )
            .toList(),
        // Change Password lives in My Profile's Password tab, as on the web;
        // only the admin drawer keeps it, since admins have no profile page.
        accountDestinations: [
          ..._accountPages.map(
            (page) => GawaGoDrawerDestination(
              icon: _icon(page),
              label: _navLabel(page),
              selected: page == _page,
              onTap: () => _select(page),
            ),
          ),
        ],
        onLogout: _logout,
        actions: _page == _WorkerPage.notifications
            ? [
                IconButton(
                  tooltip: 'Filter notifications by date',
                  onPressed: () => _notificationKey.currentState?.chooseDate(),
                  icon: const Icon(Icons.calendar_month_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Notification actions',
                  onSelected: (value) {
                    if (value == 'mark_all') {
                      _notificationKey.currentState?.markAllRead();
                    } else {
                      _notificationKey.currentState?.clearDateFilter();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'mark_all',
                      child: ListTile(
                        leading: Icon(Icons.done_all),
                        title: Text('Mark all as read'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    if (_notificationKey.currentState?.hasDateFilter ?? false)
                      const PopupMenuItem(
                        value: 'clear_filter',
                        child: ListTile(
                          leading: Icon(Icons.filter_alt_off_outlined),
                          title: Text('Clear date filter'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                  ],
                ),
              ]
            : [
                FutureBuilder<int>(
                  future: _unreadCount,
                  builder: (context, snapshot) => IconButton(
                    tooltip: 'Notifications',
                    onPressed: () => _select(_WorkerPage.notifications),
                    icon: NotificationBadge(
                      count: snapshot.data ?? 0,
                      child: const Icon(Icons.notifications_none),
                    ),
                  ),
                ),
              ],
        child: IndexedStack(
          index: _WorkerPage.values.indexOf(_page),
          children: [
            for (final page in _WorkerPage.values)
              _visitedPages.contains(page)
                  ? KeyedSubtree(
                      key: ValueKey('${page.name}-${_pageRefresh[page] ?? 0}'),
                      child: _buildPage(page),
                    )
                  : const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  Widget _buildPage(_WorkerPage page) {
    return switch (page) {
      _WorkerPage.dashboard => _WorkerDashboard(
        repository: _repository,
        onOpenJobs: _openJobsForSkill,
      ),
      _WorkerPage.jobs => _WorkerJobs(
        repository: _repository,
        onChanged: _refreshAll,
        onApplied: _refreshAfterJobAction,
        initialSkill: _initialJobSkill,
      ),
      _WorkerPage.applications => _WorkerApplications(
        repository: _repository,
        onOpenJob: (id) => _openJob(
          id,
          backLabel: 'Back to My Applications',
          refreshPage: _WorkerPage.applications,
        ),
      ),
      _WorkerPage.myJobs => _WorkerMyJobs(
        repository: _repository,
        onChanged: _refreshAfterMyJobsAction,
        onFindWork: () => _openJobsForSkill(null),
      ),
      _WorkerPage.myReports => _WorkerMyReports(
        repository: _repository,
        onOpenJob: (id) => _openJob(
          id,
          backLabel: 'Back to My Complaints',
          refreshPage: _WorkerPage.myReports,
        ),
        onGoToMyJobs: () => _select(_WorkerPage.myJobs),
        onGoToApplications: () => _select(_WorkerPage.applications),
      ),
      _WorkerPage.profile => _WorkerProfile(
        repository: _repository,
        onSaved: _refreshAll,
        onSkillsChanged: _refreshSkillPages,
      ),
      _WorkerPage.reviews => ReviewHistory(
        receivedLoader: _repository.getReceivedReviews,
        givenLoader: _repository.getGivenReviews,
        receivedTitle: 'Feedback & Ratings from Households',
        givenTitle: 'Feedback You Gave Households',
      ),
      _WorkerPage.notifications => _WorkerNotifications(
        key: _notificationKey,
        repository: _repository,
        // Back returns to the notifications, so it says so (it read "Back to
        // Find Jobs"; mobile worker audit, 2026-11-23).
        onOpenJob: (id) => _openJob(
          id,
          backLabel: 'Back to Notifications',
          refreshPage: _WorkerPage.notifications,
        ),
        onOpenReviews: () => _select(_WorkerPage.reviews),
        onOpenMyJobs: () => _select(_WorkerPage.myJobs),
        onOpenMyReports: () => _select(_WorkerPage.myReports),
        onToolbarChanged: () => setState(() {}),
        onNotificationsChanged: _refreshUnreadCount,
      ),
      _WorkerPage.verification => _WorkerVerification(
        repository: _repository,
        onSubmitted: _refreshAll,
      ),
    };
  }

  /// [backLabel] names the list Back returns to, and [refreshPage] is the
  /// page shown after a change there.
  Future<void> _openJob(
    int id, {
    String backLabel = 'Back to Find Jobs',
    _WorkerPage refreshPage = _WorkerPage.myJobs,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _WorkerJobDetail(
          repository: _repository,
          jobId: id,
          backLabel: backLabel,
          onChanged: () => _refreshAll(page: refreshPage),
        ),
      ),
    );
  }
}

class _WorkerDashboard extends StatefulWidget {
  const _WorkerDashboard({required this.repository, required this.onOpenJobs});

  final WorkerRepository repository;
  final ValueChanged<String?> onOpenJobs;

  @override
  State<_WorkerDashboard> createState() => _WorkerDashboardState();
}

class _WorkerDashboardState extends State<_WorkerDashboard> {
  // Loaded once and kept: built inside build(), the request ran again on
  // every rebuild of the home screen, which its 20 s notification poll
  // causes, even with nothing new (mobile worker audit, 2026-11-23). New
  // data arrives by the page being re-keyed, or by pull-to-refresh / Retry.
  late Future<List<Object>> _future = _load();

  Future<List<Object>> _load() => Future.wait<Object>([
    widget.repository.getProfile(),
    widget.repository.getJobs(),
  ]);

  // A block body, so setState is not handed the Future (debug builds
  // assert on that).
  void _reload() => setState(() {
    _future = _load();
  });

  @override
  Widget build(BuildContext context) {
    final onOpenJobs = widget.onOpenJobs;
    return FutureBuilder<List<Object>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final profile = snapshot.data![0] as WorkerProfile;
        final openJobs = snapshot.data![1] as List<WorkerJob>;
        final ratingValue = profile.displayRating;
        // The stage, not the status: "Pending" showed for a worker who had
        // sent nothing (AGENTS.md: screens show verification_stage).
        final stage = profile.verificationStage;
        final verificationText = profile.verificationLabel.isNotEmpty
            ? profile.verificationLabel
            : formatStatus(profile.verificationStatus);
        final verificationColorKey = switch (stage) {
          'pending_review' => 'pending',
          '' => profile.verificationStatus,
          _ => stage,
        };
        final applicable = openJobs.where((job) => job.canApply).toList();
        final rating = double.tryParse(ratingValue.trim());
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            // The web's 12 px page padding; the bottom leaves room for the
            // chat button.
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              // The web's plain welcome line (.worker-dashboard-welcome-strip).
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Welcome, ${profile.fullName}',
                  style: const TextStyle(
                    fontSize: 20,
                    height: 1.5,
                    fontWeight: FontWeight.w800,
                    color: GawaGoColors.ink,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _WorkerStatGrid(
                tiles: [
                  _WorkerStatTile(
                    label: 'Open Jobs',
                    highlighted: true,
                    child: _WorkerStatValue(
                      '${applicable.length}',
                      light: true,
                    ),
                  ),
                  _WorkerStatTile(
                    label: 'Skill Matches',
                    child: _WorkerStatValue(
                      '${_matchingJobCount(applicable, profile.skills)}',
                    ),
                  ),
                  _WorkerStatTile(
                    label: 'Your Rating',
                    child: rating == null
                        // The web writes "no ratings yet" in lower case.
                        ? _WorkerStatValue(
                            ratingValue.toLowerCase(),
                            lineHeight: 1.2,
                          )
                        : _WorkerStatValue(ratingValue, trailing: ' ★'),
                  ),
                  _WorkerStatTile(
                    label: 'Verification',
                    child: _WorkerVerificationBadge(
                      label: verificationText,
                      verified: verificationColorKey == 'verified',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _JobMarketOverview(
                profile: profile,
                jobs: openJobs,
                onOpenJobs: onOpenJobs,
              ),
            ],
          ),
        );
      },
    );
  }
}

int _matchingJobCount(List<WorkerJob> jobs, List<String> skills) {
  final normalizedSkills = skills.map(_normalizeSkill).toSet();
  return jobs
      .where((job) => _jobMatchesWorkerSkills(job, normalizedSkills))
      .length;
}

String _normalizeSkill(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

bool _jobMatchesWorkerSkills(WorkerJob job, Set<String> workerSkills) {
  return workerSkills.contains(_normalizeSkill(job.jobType)) ||
      workerSkills.contains(_normalizeSkill(job.requiredSkill));
}

const _workerStatShadow = [
  BoxShadow(color: GawaGoColors.line, blurRadius: 16.5, offset: Offset(0, 8)),
];

/// The four tiles two by two, as the web lays them out on a phone; each
/// row is as tall as its taller tile.
class _WorkerStatGrid extends StatelessWidget {
  const _WorkerStatGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < tiles.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[row]),
                const SizedBox(width: 10),
                Expanded(
                  child: row + 1 < tiles.length
                      ? tiles[row + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One web .metric-card: an upper-case label over its value.
class _WorkerStatTile extends StatelessWidget {
  const _WorkerStatTile({
    required this.label,
    required this.child,
    this.highlighted = false,
  });

  final String label;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: highlighted ? GawaGoColors.primary : GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlighted ? GawaGoColors.primary : GawaGoColors.line,
        ),
        boxShadow: _workerStatShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 13.28,
              height: 1.5,
              letterSpacing: 0.8,
              color: highlighted
                  ? GawaGoColors.onPrimary
                  : GawaGoColors.inkMuted,
            ),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}

class _WorkerStatValue extends StatelessWidget {
  const _WorkerStatValue(
    this.value, {
    this.light = false,
    this.lineHeight = 1.5,
    this.trailing,
  });

  final String value;

  /// On the green tile.
  final bool light;
  final double lineHeight;

  /// The star after a rating.
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final color = light ? GawaGoColors.onPrimary : GawaGoColors.ink;
    return Text.rich(
      TextSpan(
        text: value,
        children: [
          if (trailing != null)
            TextSpan(
              text: trailing,
              style: const TextStyle(color: Color(0xFFE0A82E)),
            ),
        ],
      ),
      style: TextStyle(
        fontFamily: GawaGoColors.fontHeading,
        fontSize: 24,
        height: lineHeight,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.24,
        color: color,
      ),
    );
  }
}

/// The web's verification badge: green once verified, gold otherwise.
class _WorkerVerificationBadge extends StatelessWidget {
  const _WorkerVerificationBadge({required this.label, required this.verified});

  final String label;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final (ink, fill, line) = verified
        ? (
            GawaGoColors.leafText,
            GawaGoColors.leafTint,
            const Color(0x739EBF5E),
          )
        : (
            const Color(0xFF7A5412),
            const Color(0x29D6AA48),
            const Color(0x73C49234),
          );
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 6.72),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.12,
            color: ink,
          ),
        ),
      ),
    );
  }
}

class _JobMarketOverview extends StatefulWidget {
  const _JobMarketOverview({
    required this.profile,
    required this.jobs,
    required this.onOpenJobs,
  });

  final WorkerProfile profile;
  final List<WorkerJob> jobs;
  final ValueChanged<String?> onOpenJobs;

  @override
  State<_JobMarketOverview> createState() => _JobMarketOverviewState();
}

class _JobMarketOverviewState extends State<_JobMarketOverview> {
  String _search = '';
  bool _expanded = false;

  // Jobs the worker can apply to, so the categories add up to the Open Jobs
  // tile (and match the web); counted the way Find Jobs filters them, so
  // View All shows exactly these.
  int _openCount(String skill) => widget.jobs
      .where((job) => job.canApply && _jobInCategory(job, skill))
      .length;

  @override
  Widget build(BuildContext context) {
    final query = _search.trim().toLowerCase();
    final visibleSkills = _workerJobCategories(widget.jobs)
        .where((skill) => query.isEmpty || skill.toLowerCase().contains(query))
        .toList();
    final workerSkills = widget.profile.skills.map(_normalizeSkill).toSet();
    final counts = {
      for (final skill in visibleSkills) skill: _openCount(skill),
    };
    bool matches(String skill) => workerSkills.contains(_normalizeSkill(skill));
    bool isPriority(String skill) => matches(skill) || counts[skill]! > 0;
    // Categories with open jobs or in the worker's skills come first, the
    // worker's own skills ahead of the rest, each group by open jobs; the
    // rest fold behind "Show more" so the dashboard isn't a long scroll of
    // empty categories. A search shows every result.
    final priority = visibleSkills.where(isPriority).toList()
      ..sort((a, b) {
        if (matches(a) != matches(b)) return matches(a) ? -1 : 1;
        return counts[b]!.compareTo(counts[a]!);
      });
    final rest = visibleSkills.where((skill) => !isPriority(skill)).toList();
    final canFold = query.isEmpty && priority.isNotEmpty && rest.isNotEmpty;
    final shownSkills = canFold && !_expanded
        ? priority
        : [...priority, ...rest];

    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14.4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: const Text(
                    'Job Market Overview',
                    style: TextStyle(
                      fontFamily: GawaGoColors.fontHeading,
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.16,
                      color: GawaGoColors.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _MarketSearchBox(
                  onChanged: (value) => setState(() => _search = value),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (visibleSkills.isEmpty)
                  const _MarketCard(
                    matches: false,
                    title: 'No categories found',
                    subtitle: 'Try searching another work category.',
                  )
                else
                  for (final (index, skill) in shownSkills.indexed) ...[
                    if (index > 0) const SizedBox(height: 8),
                    _MarketCard(
                      title: skill,
                      subtitle:
                          '${counts[skill]} open '
                          '${counts[skill] == 1 ? 'job' : 'jobs'}',
                      matches: matches(skill),
                      onViewAll: () => widget.onOpenJobs(skill),
                    ),
                  ],
              ],
            ),
          ),
          if (canFold)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: _MarketToggle(
                label: _expanded
                    ? 'Show fewer categories'
                    : 'Show ${rest.length} more '
                          '${rest.length == 1 ? 'category' : 'categories'}',
                onTap: () => setState(() => _expanded = !_expanded),
              ),
            ),
        ],
      ),
    );
  }
}

/// The web's plain 38 px search input (no icon).
class _MarketSearchBox extends StatelessWidget {
  const _MarketSearchBox({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      fontSize: 16,
      height: 1.5,
      leadingDistribution: TextLeadingDistribution.even,
      color: GawaGoColors.ink,
    );
    return Container(
      height: 38.4,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GawaGoColors.inputBorder),
      ),
      child: TextField(
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: text,
        // Every border, fill and padding off, or the app theme's input style
        // draws a second box inside this one.
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: 'Search work category...',
          hintStyle: text.copyWith(color: GawaGoColors.textFaint),
        ),
      ),
    );
  }
}

/// One work category (the web's .worker-market-card): name and open jobs,
/// a "Matches your skills" tag on the worker's own skills, and View All.
class _MarketCard extends StatelessWidget {
  const _MarketCard({
    required this.title,
    required this.subtitle,
    required this.matches,
    this.onViewAll,
  });

  final String title;
  final String subtitle;
  final bool matches;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: matches ? GawaGoColors.leafTint : GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: matches ? const Color(0x739EBF5E) : GawaGoColors.line,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    fontSize: 16,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.16,
                    color: GawaGoColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13.6,
                    height: 1.5,
                    color: GawaGoColors.inkMuted,
                  ),
                ),
                if (matches) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7.8,
                      vertical: 4.2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x1F9EBF5E),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0x739EBF5E)),
                    ),
                    child: const Text(
                      'Matches your skills',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: GawaGoColors.leafText,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onViewAll != null) ...[
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: onViewAll,
              style: OutlinedButton.styleFrom(
                foregroundColor: GawaGoColors.ink,
                side: const BorderSide(color: GawaGoColors.lineStrong),
                minimumSize: const Size(0, 31),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('View All'),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Show N more categories" in the web's dashed outline.
class _MarketToggle extends StatelessWidget {
  const _MarketToggle({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: CustomPaint(
        foregroundPainter: const _DashedOutlinePainter(),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.4,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 1 px dashed rounded outline, as the browser draws "border: dashed".
class _DashedOutlinePainter extends CustomPainter {
  const _DashedOutlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = GawaGoColors.lineStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = ui.Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
          const Radius.circular(11.5),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 3), paint);
        distance += 6;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutlinePainter oldDelegate) => false;
}

class _WorkerJobs extends StatefulWidget {
  const _WorkerJobs({
    required this.repository,
    required this.onChanged,
    this.onApplied,
    this.initialSkill,
  });

  final WorkerRepository repository;
  final VoidCallback onChanged;

  /// An application was sent from this page or a job opened from it: the
  /// other pages refresh, this one keeps its results and filters.
  final VoidCallback? onApplied;
  final String? initialSkill;

  @override
  State<_WorkerJobs> createState() => _WorkerJobsState();
}

class _WorkerJobsState extends State<_WorkerJobs> {
  late String? _skill = widget.initialSkill;
  final _barangay = TextEditingController();
  late Future<(List<WorkerJob>, WorkerProfile)> _future = _load();

  // AI mode swaps the browsable list for recommender-ranked jobs in place,
  // the way the web "Find Jobs for Me" hero does. Keeping it on this page
  // means the worker never loses the filters they already set.
  bool _aiMode = false;
  bool _mapView = false;
  bool _aiLoading = false;
  String? _aiError;
  List<RecommendedJob> _aiJobs = const [];

  /// Why the AI list is empty, worded by the backend.
  String _aiEmptyMessage = '';

  Future<(List<WorkerJob>, WorkerProfile)> _load() async {
    // Every listed job once; the type and barangay filters then work on it
    // as the worker types, as on the web. The server's job_type filter
    // matched part of a name, so "Cleaning" brought "House Cleaning" too.
    final results = await Future.wait([
      widget.repository.getJobs(),
      widget.repository.getProfile(),
    ]);
    return (results[0] as List<WorkerJob>, results[1] as WorkerProfile);
  }

  void _filter() {
    setState(() {
      _future = _load();
    });
  }

  bool get _filtered =>
      (_skill?.isNotEmpty ?? false) || _barangay.text.trim().isNotEmpty;

  void _clearFilters() {
    setState(() {
      _skill = null;
      _barangay.clear();
    });
  }

  /// The web's filteredWorkerVisibleJobs: the chosen type exactly, and a
  /// barangay containing what was typed.
  List<WorkerJob> _applyFilters(List<WorkerJob> jobs) {
    final skill = _skill;
    final place = _barangay.text.trim().toLowerCase();
    return jobs.where((job) {
      if (skill != null && skill.isNotEmpty && !_jobInCategory(job, skill)) {
        return false;
      }
      if (place.isNotEmpty &&
          !_jobLocationParts(
            job.locationLabel,
          ).barangay.toLowerCase().contains(place)) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _runAiMatching() async {
    setState(() {
      _aiMode = true;
      _aiLoading = true;
      _aiError = null;
    });
    // The scan shows at least as long as on the web, so it doesn't flash.
    final minimum = Future<void>.delayed(const Duration(milliseconds: 2400));
    try {
      final matches = await widget.repository.getRecommendedJobs();
      await minimum;
      if (!mounted) return;
      setState(() {
        _aiJobs = matches.jobs;
        _aiEmptyMessage = matches.emptyMessage;
        _aiLoading = false;
      });
    } catch (error) {
      await minimum;
      if (!mounted) return;
      setState(() {
        _aiJobs = const [];
        _aiEmptyMessage = '';
        _aiError = friendlyApiError(error);
        _aiLoading = false;
      });
    }
  }

  void _exitAiMatching() {
    setState(() {
      _aiMode = false;
      _aiJobs = const [];
      _aiEmptyMessage = '';
      _aiError = null;
    });
  }

  Future<void> _openJob(WorkerJob job) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _WorkerJobDetail(
          repository: widget.repository,
          jobId: job.id,
          onChanged: widget.onApplied ?? widget.onChanged,
        ),
      ),
    );
    await _refreshAfterApplying(job.id);
  }

  /// Apply straight from the card, so a worker who already knows the job
  /// does not have to open the detail screen just to reach the button.
  Future<void> _apply(WorkerJob job) async {
    if (!await _confirmApply(context, job)) return;
    try {
      await widget.repository.apply(job.id, '');
      // Refreshes the other pages only: remounting this one threw away the
      // AI results, map view and filters the worker was working through.
      widget.onApplied?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        // The web's words.
        const SnackBar(content: Text('Application sent to the household.')),
      );
      await _refreshAfterApplying(job.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    }
  }

  /// After applying, only that job's card changes. In AI mode the ranked
  /// list is kept (re-running the scan takes ~10s) and just that job is
  /// re-read; the browse list is cheap to reload.
  Future<void> _refreshAfterApplying(int jobId) async {
    if (!_aiMode) {
      _filter();
      return;
    }
    try {
      final updated = await widget.repository.getJob(jobId);
      if (!mounted) return;
      setState(() {
        _aiJobs = [
          for (final match in _aiJobs)
            match.job.id == jobId
                ? RecommendedJob(
                    job: updated,
                    aiScore: match.aiScore,
                    skillSimilarity: match.skillSimilarity,
                    distanceKm: match.distanceKm,
                    skillContribution: match.skillContribution,
                    proximityContribution: match.proximityContribution,
                    exactSkillMatch: match.exactSkillMatch,
                  )
                : match,
        ];
      });
    } catch (_) {
      // The card keeps its Apply button; the backend refuses a second
      // application with a clear message.
    }
  }

  void _refreshCurrentMode() {
    if (_aiMode) {
      _runAiMatching();
    } else {
      _filter();
    }
  }

  @override
  void dispose() {
    _barangay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<WorkerJob>, WorkerProfile)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            // Rebuilding alone re-rendered the same failed future, so Retry
            // did nothing; it has to start a fresh load.
            onRetry: _filter,
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final allJobs = snapshot.data!.$1;
        final profile = snapshot.data!.$2;
        final workerSkills = profile.skills.map(_normalizeSkill).toSet();
        final categories = _workerJobCategories(allJobs);
        // A type no job has any more (from an older Dashboard visit) still
        // reads in the list rather than leaving it without a choice.
        final skill = _skill;
        if (skill != null &&
            skill.isNotEmpty &&
            !categories.any((item) => item == skill)) {
          categories.add(skill);
        }
        final jobs = _applyFilters(allJobs);
        final sortedJobs = [...jobs]
          ..sort((first, second) {
            final firstMatches = _jobMatchesWorkerSkills(first, workerSkills);
            final secondMatches = _jobMatchesWorkerSkills(second, workerSkills);
            if (firstMatches == secondMatches) return 0;
            return firstMatches ? -1 : 1;
          });
        final viewToggle = _FindJobsViewToggle(
          mapView: _mapView,
          onChanged: (value) => setState(() => _mapView = value),
        );

        // The map owns drag gestures, so it can't sit inside the scrolling
        // list: Map View fills the screen below the toggle instead.
        if (_mapView && !_aiMode) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  "Every household with an open job is pinned, near or far. "
                  "Tap a pin to see who's hiring.",
                  style: _findJobsHintStyle,
                ),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: viewToggle),
                const SizedBox(height: 8),
                Expanded(
                  child: WorkerJobsMap(
                    jobs: sortedJobs,
                    matchesSkills: (job) =>
                        _jobMatchesWorkerSkills(job, workerSkills),
                    distanceLabel: _jobDistanceText,
                    onViewDetails: _openJob,
                    onApply: _apply,
                    workerLatitude: profile.latitude,
                    workerLongitude: profile.longitude,
                  ),
                ),
              ],
            ),
          );
        }

        final showAiResults = _aiMode && !_aiLoading;
        return RefreshIndicator(
          onRefresh: () async => _refreshCurrentMode(),
          child: ListView(
            // The web's 12 px page padding; the bottom leaves room for the
            // chat button.
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (showAiResults)
                _AiResultsBar(count: _aiJobs.length, onBack: _exitAiMatching)
              else
                _WorkerAiHero(
                  // Applied and held-from jobs stay listed, but only the ones
                  // the worker can still apply to count as open to them.
                  openJobCount: jobs.where((job) => job.canApply).length,
                  appliedCount: jobs
                      .where((job) => job.application?.status == 'pending')
                      .length,
                  loading: _aiLoading,
                  skills: profile.skills,
                  onFindForMe: _runAiMatching,
                ),
              const SizedBox(height: 16),
              if (!_aiMode) ...[
                _WorkerJobsFilterCard(
                  categories: categories,
                  skill: _skill,
                  barangay: _barangay,
                  canClear: _filtered,
                  onSkillChanged: (value) => setState(() => _skill = value),
                  onBarangayChanged: () => setState(() {}),
                  onClear: _clearFilters,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Green labels match your skills. Neutral labels are other '
                  'available jobs.',
                  style: _findJobsHintStyle,
                ),
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: viewToggle),
                const SizedBox(height: 8),
              ],
              if (showAiResults) ...[
                const Text(
                  'Ranked for you by skill match and distance. Higher score '
                  '= better fit.',
                  style: _findJobsHintStyle,
                ),
                const SizedBox(height: 8),
                if (_aiError != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3CD),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFFE69C)),
                    ),
                    child: Text(
                      _aiError!,
                      style: const TextStyle(
                        color: Color(0xFF664D03),
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  ),
                // A failed load shows only its warning: an empty card under
                // it blamed the households' radius for an error.
                if (_aiJobs.isEmpty && _aiError == null)
                  _FindJobsEmptyCard(
                    message: _aiEmptyMessage.isNotEmpty
                        ? _aiEmptyMessage
                        : 'No job that fits your skills is within the distance '
                              'its household set. Each household chooses how far '
                              'away its workers can be. Jobs farther off still '
                              'show when you go back to browsing, and you can '
                              'apply to them there.',
                  )
                else
                  for (final (index, match) in _aiJobs.indexed) ...[
                    if (index > 0) const SizedBox(height: 16),
                    _AvailableJobCard(
                      job: match.job,
                      matchesSkills: match.exactSkillMatch,
                      matchPercent: match.matchPercent,
                      breakdown: AiMatchBreakdown(
                        skillContribution: match.skillContribution,
                        proximityContribution: match.proximityContribution,
                        skillSimilarity: match.skillSimilarity,
                        distanceKm: match.distanceKm,
                        exactSkillMatch: match.exactSkillMatch,
                      ),
                      onViewDetails: () => _openJob(match.job),
                      onApply: () => _apply(match.job),
                    ),
                  ],
              ] else if (!_aiMode) ...[
                if (sortedJobs.isEmpty)
                  _FindJobsEmptyCard(
                    message: _filtered
                        ? 'No jobs match these filters. Try another job type '
                              'or barangay.'
                        : 'There are no household job posts available right '
                              'now.',
                  )
                else
                  for (final (index, job) in sortedJobs.indexed) ...[
                    if (index > 0) const SizedBox(height: 16),
                    _AvailableJobCard(
                      job: job,
                      matchesSkills: _jobMatchesWorkerSkills(job, workerSkills),
                      onViewDetails: () => _openJob(job),
                      onApply: () => _apply(job),
                    ),
                  ],
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Applying tells the household at once (a notification and an email), so
/// it asks first, as the website does: a stray tap sent an application the
/// worker then had to withdraw. There's no note box: no household ever saw
/// the note.
Future<bool> _confirmApply(BuildContext context, WorkerJob job) async {
  final title = job.title.trim().isNotEmpty
      ? job.title.trim()
      : (_jobServiceType(job).isNotEmpty ? _jobServiceType(job) : 'this job');
  return showAppConfirmDialog(
    context,
    title: 'Apply to $title?',
    message: 'The household will be notified.',
    confirmLabel: 'Apply Now',
    cancelLabel: 'Cancel',
  );
}

const _findJobsHintStyle = TextStyle(
  color: GawaGoColors.inkMuted,
  fontSize: 14,
  height: 1.5,
  fontWeight: FontWeight.w600,
);

/// The kind of work a job is, as the web names it (serviceType): the
/// required skill, or the job type when that's empty.
String _jobServiceType(WorkerJob job) => job.requiredSkill.trim().isNotEmpty
    ? job.requiredSkill.trim()
    : job.jobType.trim();

/// Whether [job] belongs under the [category] the worker picked.
bool _jobInCategory(WorkerJob job, String category) =>
    _normalizeSkill(_jobServiceType(job)) == _normalizeSkill(category);

/// The skill catalog, then any kind of work a job was posted under that
/// isn't in it, A to Z: the web's job types for the Dashboard and the Find
/// Jobs filter. Jobs of those other kinds used to have no category, so
/// their filter couldn't be chosen.
List<String> _workerJobCategories(List<WorkerJob> jobs) {
  final catalog = gawagoSkills
      .where((skill) => !isOtherSkillChoice(skill))
      .toList();
  final known = catalog.map(_normalizeSkill).toSet();
  final custom = <String>{};
  for (final job in jobs) {
    final type = _jobServiceType(job);
    if (type.isEmpty || isOtherSkillChoice(type)) continue;
    if (known.add(_normalizeSkill(type))) custom.add(type);
  }
  return [...catalog, ...(custom.toList()..sort())];
}

/// A saved place split like the web's parseLocationLabel: the Tayabas
/// barangay, and the rest without the city, province or country.
({String barangay, String street}) _jobLocationParts(String label) {
  final parts = label
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  String bare(String part) =>
      part.replaceFirst(RegExp(r'^barangay\s+', caseSensitive: false), '');
  final index = parts.indexWhere(
    (part) => gawagoBarangays.any(
      (barangay) => barangay.toLowerCase() == bare(part).toLowerCase(),
    ),
  );
  if (index < 0) {
    return (
      barangay: parts.isEmpty ? '' : parts.first,
      street: parts.skip(1).join(', '),
    );
  }
  final barangay = gawagoBarangays.firstWhere(
    (item) => item.toLowerCase() == bare(parts[index]).toLowerCase(),
  );
  final notStreet = RegExp(
    r'^(tayabas|tayabas city|quezon|qz|philippines)$',
    caseSensitive: false,
  );
  final street = [
    for (var i = 0; i < parts.length; i++)
      if (i != index && !notStreet.hasMatch(parts[i])) parts[i],
  ].join(', ');
  return (barangay: barangay, street: street);
}

/// "Isabang" or "Isabang, Purok 2", as the web's job card writes it.
String _jobCardLocation(String label) {
  final parts = _jobLocationParts(label);
  final text = [
    parts.barangay,
    parts.street,
  ].where((part) => part.isNotEmpty).join(', ');
  return text.isEmpty ? 'Location not set' : text;
}

/// The web's .worker-ai-hero: dark green with two faint circles, the
/// "Find Jobs for Me" button, and while the AI works, the worker's skills
/// drifting over a status line.
class _WorkerAiHero extends StatelessWidget {
  const _WorkerAiHero({
    required this.openJobCount,
    required this.appliedCount,
    required this.loading,
    required this.skills,
    required this.onFindForMe,
  });

  final int openJobCount;
  final int appliedCount;
  final bool loading;
  final List<String> skills;
  final VoidCallback onFindForMe;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1A2415), Color(0xFF29341F)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(right: -60, top: -80, child: _heroCircle(220, 0.05)),
            Positioned(left: 76, bottom: -60, child: _heroCircle(120, 0.04)),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 25.6,
                vertical: 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'FIND JOBS',
                    style: TextStyle(
                      fontSize: 12.48,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: GawaGoColors.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Semantics(
                    header: true,
                    child: Text(
                      'Let AI find your next job',
                      style: gawagoHeading(
                        fontSize: 24.8,
                        height: 1.2,
                        color: GawaGoColors.cream,
                      ).copyWith(letterSpacing: -0.248),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'We match open jobs near you to your skills, so you spend '
                    'less time scrolling and more time earning.',
                    style: TextStyle(
                      fontSize: 14.4,
                      height: 1.5,
                      color: GawaGoColors.mutedText,
                    ),
                  ),
                  const SizedBox(height: 20),
                  // The count sits under the words at phone width, its lines
                  // right-aligned to each other, as on the web.
                  IntrinsicWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$openJobCount',
                          style: const TextStyle(
                            fontFamily: GawaGoColors.fontHeading,
                            fontSize: 38.4,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            color: GawaGoColors.cream,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          openJobCount == 1
                              ? 'job you can apply to'
                              : 'jobs you can apply to',
                          style: const TextStyle(
                            fontSize: 12.16,
                            height: 1.5,
                            color: GawaGoColors.primary,
                          ),
                        ),
                        if (appliedCount > 0)
                          Text(
                            '$appliedCount already applied',
                            style: const TextStyle(
                              fontSize: 12.16,
                              height: 1.5,
                              color: GawaGoColors.mutedText,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (loading)
                    _WorkerAiScan(skills: skills)
                  else
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: onFindForMe,
                          style: FilledButton.styleFrom(
                            backgroundColor: GawaGoColors.primary,
                            foregroundColor: GawaGoColors.onPrimary,
                            minimumSize: const Size(0, 49.6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 21.6,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.standard,
                            elevation: 4,
                            shadowColor: const Color(0x40000000),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontFamily: GawaGoColors.fontBody,
                              fontSize: 14.72,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // The web's sparkle.
                              Icon(
                                Icons.auto_awesome,
                                size: 18,
                                color: Color(0xFFF2B53A),
                              ),
                              SizedBox(width: 8),
                              Text('Find Jobs for Me'),
                            ],
                          ),
                        ),
                        const Text(
                          'or browse manually below',
                          style: TextStyle(
                            fontSize: 13.6,
                            height: 1.5,
                            color: GawaGoColors.mutedText,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _heroCircle(double size, double alpha) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white.withValues(alpha: alpha),
    ),
  );
}

/// While the AI ranks jobs: the worker's skills drift about a 170 px stage
/// and the status line steps through the web's three phases.
class _WorkerAiScan extends StatefulWidget {
  const _WorkerAiScan({required this.skills});

  final List<String> skills;

  @override
  State<_WorkerAiScan> createState() => _WorkerAiScanState();
}

class _WorkerAiScanState extends State<_WorkerAiScan> {
  static const _phases = [
    'Scanning open jobs near you…',
    'Comparing your skills to job requirements…',
    'Ranking by relevance and distance…',
  ];
  final _random = math.Random();
  late final List<String> _labels = widget.skills
      .where((skill) => skill.trim().isNotEmpty)
      .take(6)
      .toList();
  late List<({double left, double top, double rotate})> _tags = [
    for (final _ in (_labels.isEmpty ? ['Matching your profile'] : _labels))
      (
        left: _random.nextDouble() * 70 + 5,
        top: _random.nextDouble() * 55 + 10,
        rotate: _random.nextDouble() * 24 - 12,
      ),
  ];
  int _phase = 0;
  Timer? _phaseTimer;
  Timer? _jitterTimer;

  @override
  void initState() {
    super.initState();
    _phaseTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (mounted) setState(() => _phase = (_phase + 1) % _phases.length);
    });
    _jitterTimer = Timer.periodic(const Duration(milliseconds: 420), (_) {
      if (!mounted) return;
      setState(() {
        _tags = [
          for (final tag in _tags)
            (
              left: (tag.left + _random.nextDouble() * 18 - 9).clamp(2, 88),
              top: (tag.top + _random.nextDouble() * 14 - 7).clamp(2, 78),
              rotate: _random.nextDouble() * 22 - 11,
            ),
        ];
      });
    });
  }

  @override
  void dispose() {
    _phaseTimer?.cancel();
    _jitterTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = _labels.isEmpty ? ['Matching your profile'] : _labels;
    return Semantics(
      liveRegion: true,
      label: _phases[_phase],
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 170,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeInOut,
                      left: constraints.maxWidth * _tags[i].left / 100 * 0.7,
                      top: 170 * _tags[i].top / 100,
                      child: AnimatedRotation(
                        duration: const Duration(milliseconds: 400),
                        turns: _tags[i].rotate / 360,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                            ),
                          ),
                          child: Text(
                            labels[i],
                            style: const TextStyle(
                              fontSize: 13.12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFEAFFF0),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _phases[_phase],
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.6,
              height: 1.5,
              color: GawaGoColors.mutedText,
            ),
          ),
        ],
      ),
    );
  }
}

/// AI results: "AI Recommended Jobs" with the count, and the way back.
class _AiResultsBar extends StatelessWidget {
  const _AiResultsBar({required this.count, required this.onBack});

  final int count;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          header: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'AI Recommended Jobs',
                style: gawagoHeading(fontSize: 20, height: 1.2),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: GawaGoColors.leafTint,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0x739EBF5E)),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: GawaGoColors.leafText,
                  ),
                ),
              ),
            ],
          ),
        ),
        OutlinedButton(
          onPressed: onBack,
          style: OutlinedButton.styleFrom(
            foregroundColor: GawaGoColors.ink,
            side: const BorderSide(color: GawaGoColors.lineStrong),
            minimumSize: const Size(0, 31),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: const TextStyle(
              fontFamily: GawaGoColors.fontBody,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: const Text('Back to Browsing'),
        ),
      ],
    );
  }
}

/// The web's .jobs-filter-panel: Filter by Job Type and Barangay apply as
/// they change, and Clear resets them (there is no Filter button).
class _WorkerJobsFilterCard extends StatelessWidget {
  const _WorkerJobsFilterCard({
    required this.categories,
    required this.skill,
    required this.barangay,
    required this.canClear,
    required this.onSkillChanged,
    required this.onBarangayChanged,
    required this.onClear,
  });

  final List<String> categories;
  final String? skill;
  final TextEditingController barangay;
  final bool canClear;
  final ValueChanged<String?> onSkillChanged;
  final VoidCallback onBarangayChanged;
  final VoidCallback onClear;

  static const _labelStyle = TextStyle(
    fontFamily: GawaGoColors.fontHeading,
    fontSize: 16,
    height: 1.5,
    fontWeight: FontWeight.w700,
    color: GawaGoColors.ink,
  );

  static const _fieldText = TextStyle(
    fontFamily: GawaGoColors.fontBody,
    fontSize: 16,
    height: 1.5,
    leadingDistribution: TextLeadingDistribution.even,
    color: GawaGoColors.ink,
  );

  @override
  Widget build(BuildContext context) {
    final box = BoxDecoration(
      color: GawaGoColors.input,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: GawaGoColors.inputBorder),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Filter by Job Type', style: _labelStyle),
          const SizedBox(height: 4),
          Container(
            height: 38,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: box,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                // Keyed by the choice so Clear resets what it shows.
                key: ValueKey(skill),
                value: skill,
                isExpanded: true,
                isDense: true,
                menuMaxHeight: 360,
                borderRadius: BorderRadius.circular(10),
                dropdownColor: GawaGoColors.surface,
                icon: const Icon(
                  Icons.arrow_drop_down,
                  color: GawaGoColors.inkMuted,
                ),
                style: _fieldText,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Types'),
                  ),
                  for (final item in categories)
                    DropdownMenuItem<String?>(value: item, child: Text(item)),
                ],
                onChanged: onSkillChanged,
              ),
            ),
          ),
          const SizedBox(height: 9),
          const Text('Barangay', style: _labelStyle),
          const SizedBox(height: 4),
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            decoration: box,
            child: TextField(
              controller: barangay,
              onChanged: (_) => onBarangayChanged(),
              textInputAction: TextInputAction.search,
              style: _fieldText,
              // Every border, fill and padding off, or the app theme's input
              // style draws a second box inside this one.
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: 'e.g. Lita',
                hintStyle: _fieldText.copyWith(color: GawaGoColors.textFaint),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: canClear ? onClear : null,
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? GawaGoColors.ink.withValues(alpha: 0.55)
                    : GawaGoColors.ink,
              ),
              side: const WidgetStatePropertyAll(
                BorderSide(color: GawaGoColors.lineStrong),
              ),
              minimumSize: const WidgetStatePropertyAll(Size.fromHeight(38)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 12),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              textStyle: const WidgetStatePropertyAll(
                TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }
}

/// The web's small List View / Map View switch.
class _FindJobsViewToggle extends StatelessWidget {
  const _FindJobsViewToggle({required this.mapView, required this.onChanged});

  final bool mapView;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget button(String label, bool map) {
      final active = mapView == map;
      return Semantics(
        button: true,
        selected: active,
        child: Material(
          color: active ? GawaGoColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => onChanged(map),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.6,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: active
                      ? GawaGoColors.onPrimary
                      : GawaGoColors.inkMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button('List View', false),
          const SizedBox(width: 4),
          button('Map View', true),
        ],
      ),
    );
  }
}

/// An empty list: the web's centred muted note in a card.
class _FindJobsEmptyCard extends StatelessWidget {
  const _FindJobsEmptyCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 16,
          height: 1.5,
          color: GawaGoColors.inkMuted,
        ),
      ),
    );
  }
}

/// A job on the worker's Find Jobs list, part for part the web's
/// .worker-jobcard: a dark household panel (verified, the skill pill, the
/// monogram and name), then the title and rate, where, when and how far,
/// the chips, and View Details / Apply Now.
class _AvailableJobCard extends StatelessWidget {
  const _AvailableJobCard({
    required this.job,
    required this.matchesSkills,
    required this.onViewDetails,
    required this.onApply,
    this.matchPercent,
    this.breakdown,
  });

  final WorkerJob job;
  final bool matchesSkills;
  final VoidCallback onViewDetails;
  final VoidCallback onApply;

  /// Set only in AI mode, where the pill shows the score instead of a plain
  /// matches/does-not-match label.
  final int? matchPercent;

  /// The AI match explanation, under the date line as on the web.
  final Widget? breakdown;

  @override
  Widget build(BuildContext context) {
    final title = job.title.isNotEmpty ? job.title : _jobServiceType(job);
    final householdName = job.householdName.isNotEmpty
        ? job.householdName
        : job.householdUsername;
    final serviceType = _jobServiceType(job);
    final unavailable =
        !job.canApply &&
        job.applyBlockedReason.isEmpty &&
        job.application == null;
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F1F2A19),
            blurRadius: 21.7,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _JobCardHouseholdPanel(
              householdName: householdName,
              verified:
                  job.householdVerificationStatus.trim().toLowerCase() ==
                  'verified',
              matchesSkills: matchesSkills,
              matchPercent: matchPercent,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18.4, 16, 18.4, 18.4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title.isEmpty ? 'Untitled job' : title,
                          style: gawagoHeading(
                            fontSize: 19.2,
                            height: 1.25,
                          ).copyWith(letterSpacing: -0.192),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _JobCardRate(
                        serviceRate: job.serviceRate,
                        rateTypeLabel: job.rateTypeLabel,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3.2),
                  Text(
                    _jobCardLocation(job.locationLabel),
                    style: const TextStyle(
                      color: GawaGoColors.inkMuted,
                      fontSize: 15.2,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 9.6),
                  _JobCardWhenRow(job: job),
                  ?breakdown,
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (serviceType.isNotEmpty)
                        _JobCardChip(
                          label: serviceType,
                          highlight: matchesSkills,
                        ),
                      if (job.scheduleType.isNotEmpty)
                        _JobCardChip(label: job.scheduleType),
                      // A job needing several workers says how many are
                      // still wanted.
                      if (job.workerSlots > 1)
                        _JobCardChip(
                          label:
                              '${(job.workerSlots - job.hiredCount).clamp(0, job.workerSlots)} '
                              'of ${job.workerSlots} spots open',
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onViewDetails,
                          style: _jobCardButtonStyle(filled: false),
                          child: const Text(
                            'View Details',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9.6),
                      Expanded(
                        child: FilledButton(
                          onPressed: job.canApply ? onApply : null,
                          style: _jobCardButtonStyle(filled: true),
                          child: Text(
                            applyButtonLabel(
                              canApply: job.canApply,
                              blocked: job.applyBlockedReason,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (job.applyBlockedReason.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ApplyBlockedNote(
                      lead: job.applyBlockedTitle,
                      reason: job.applyBlockedReason,
                    ),
                  ] else if (unavailable) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Applications are unavailable for this job right now.',
                      style: TextStyle(
                        color: GawaGoColors.inkMuted,
                        fontSize: 13.6,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card's 48 px buttons: an outline View Details and a green Apply
/// Now, faded when it can't be pressed.
ButtonStyle _jobCardButtonStyle({required bool filled}) {
  final ink = filled ? GawaGoColors.onPrimary : GawaGoColors.ink;
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => !filled
          ? Colors.transparent
          : states.contains(WidgetState.disabled)
          ? GawaGoColors.primary.withValues(alpha: 0.55)
          : GawaGoColors.primary,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? ink.withValues(alpha: 0.6)
          : ink,
    ),
    side: WidgetStatePropertyAll(
      BorderSide(
        color: filled ? GawaGoColors.primary : GawaGoColors.lineStrong,
      ),
    ),
    minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    elevation: const WidgetStatePropertyAll(0),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(
        fontFamily: GawaGoColors.fontBody,
        fontSize: 15.68,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// The dark panel at the top of a job card: who posted, whether they are
/// verified, and how the job relates to the worker's skills.
class _JobCardHouseholdPanel extends StatelessWidget {
  const _JobCardHouseholdPanel({
    required this.householdName,
    required this.verified,
    required this.matchesSkills,
    required this.matchPercent,
  });

  final String householdName;
  final bool verified;
  final bool matchesSkills;
  final int? matchPercent;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF1A2415),
      padding: const EdgeInsets.fromLTRB(16, 11.2, 16, 12.8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (verified) ...[
                const Text(
                  '✓ Verified',
                  style: TextStyle(
                    color: GawaGoColors.primary,
                    fontSize: 13.6,
                    height: 1.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              // On the right, as on the web; it shrinks instead of
              // overflowing the row at phone widths (F-07).
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: matchPercent != null
                      ? _JobCardMatchPill(
                          label: '$matchPercent% match',
                          filled: true,
                        )
                      : _JobCardMatchPill(
                          label: matchesSkills ? 'Matches Skills' : 'Other Job',
                          filled: matchesSkills,
                        ),
                ),
              ),
            ],
          ),
          Text(
            _householdInitials(householdName),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.cream,
              fontSize: 30.4,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.52,
              height: 1.1,
            ),
          ),
          Text(
            householdName.isEmpty ? 'Household' : householdName,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 14.4,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Filled when the job fits the worker's skills, outlined when it does not --
/// the two states the list hint line explains.
class _JobCardMatchPill extends StatelessWidget {
  const _JobCardMatchPill({required this.label, required this.filled});

  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14.4, vertical: 6.4),
      decoration: BoxDecoration(
        color: filled ? GawaGoColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: filled ? null : Border.all(color: const Color(0x59F5F1E6)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: filled ? GawaGoColors.onPrimary : GawaGoColors.mutedText,
          fontSize: 12.8,
          height: 1.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _JobCardRate extends StatelessWidget {
  const _JobCardRate({required this.serviceRate, required this.rateTypeLabel});

  final double serviceRate;
  final String rateTypeLabel;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          // "PHP 650.00 / day", as everywhere else: the card read
          // "₱650.00/per day" (mobile worker audit, 2026-11-23).
          TextSpan(
            text: 'PHP ${serviceRate.toStringAsFixed(2)}',
            style: const TextStyle(
              color: GawaGoColors.leafDeep,
              fontSize: 16.8,
              height: 1.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(
            text: ' / ${rateUnit(rateTypeLabel)}',
            style: const TextStyle(
              color: GawaGoColors.inkMuted,
              fontSize: 14.4,
              height: 1.5,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.right,
    );
  }
}

/// When the job is, then how far: the distance moves to its own line when
/// both don't fit, as on the web, and says so when the road distance isn't
/// known (it used to be left out).
class _JobCardWhenRow extends StatelessWidget {
  const _JobCardWhenRow({required this.job});

  final WorkerJob job;

  @override
  Widget build(BuildContext context) {
    final when = _jobCardWhenLabel(job);
    final distance = job.distanceLabel.isNotEmpty
        ? job.distanceLabel
        : job.distanceKm != null
        ? _distanceLabel(job.distanceKm)
        : 'Road distance unavailable';
    const text = TextStyle(
      color: GawaGoColors.ink,
      fontSize: 14.72,
      height: 1.5,
    );
    return Wrap(
      spacing: 6.4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 15,
              color: GawaGoColors.inkMuted,
            ),
            const SizedBox(width: 6.4),
            Flexible(child: Text(when, style: text)),
          ],
        ),
        Text(
          '· $distance',
          style: text.copyWith(
            color: GawaGoColors.leafDeep,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _JobCardChip extends StatelessWidget {
  const _JobCardChip({required this.label, this.highlight = false});

  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 5.6),
      decoration: BoxDecoration(
        color: highlight ? const Color(0x1F9EBF5E) : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlight ? const Color(0x739EBF5E) : GawaGoColors.lineStrong,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: highlight ? GawaGoColors.leafText : GawaGoColors.inkMuted,
          fontSize: 14.08,
          height: 1.5,
        ),
      ),
    );
  }
}

/// "Santos Residence" -> "SR". Falls back to the first two characters when
/// the name is a single word, so a username still reads as a monogram.
String _householdInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s_-]+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'H';
  if (parts.length == 1) {
    final single = parts.first;
    return (single.length == 1 ? single : single.substring(0, 2)).toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

/// When the job runs, for the card's one date line: the start date used to
/// show there and again in a period line below it.
String _jobCardWhenLabel(WorkerJob job) {
  if (job.jobStartDate.isEmpty && job.jobEndDate.isEmpty) {
    return _scheduleLabel(job.schedule);
  }
  final start = job.jobStartDate.isEmpty
      ? 'Start not set'
      : _jobDate(job.jobStartDate);
  final end = job.jobEndDate.isNotEmpty && job.jobEndDate != job.jobStartDate
      ? ' to ${_jobDate(job.jobEndDate)}'
      : '';
  final days = workingDaysText(
    job.jobStartDate,
    job.jobEndDate,
    job.estimatedWorkingDays,
  );
  return '$start$end${days.isEmpty ? '' : ' ($days)'}';
}

String _jobPeriodLabel(WorkerJob job) {
  // Raw ISO dates before (full audit, 2026-11-16).
  final period = formatJobPeriod(job.jobStartDate, job.jobEndDate);
  final days = workingDaysText(
    job.jobStartDate,
    job.jobEndDate,
    job.estimatedWorkingDays,
  );
  return '$period${days.isEmpty ? '' : ' ($days)'}';
}

class _WorkerJobDetail extends StatefulWidget {
  const _WorkerJobDetail({
    required this.repository,
    required this.jobId,
    required this.onChanged,
    this.backLabel = 'Back to Find Jobs',
  });

  final WorkerRepository repository;
  final int jobId;
  final VoidCallback onChanged;

  /// The list Back returns to (the page that opened this one).
  final String backLabel;

  @override
  State<_WorkerJobDetail> createState() => _WorkerJobDetailState();
}

class _WorkerJobDetailState extends State<_WorkerJobDetail> {
  late Future<(WorkerJob, WorkerProfile)> _future = _load();
  bool _busy = false;

  Future<(WorkerJob, WorkerProfile)> _load() async {
    final results = await Future.wait([
      widget.repository.getJob(widget.jobId),
      widget.repository.getProfile(),
    ]);
    return (results[0] as WorkerJob, results[1] as WorkerProfile);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  /// Runs [action] and says what happened in [done]: every action used to
  /// end with "Action completed." (mobile worker audit, 2026-11-23).
  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      widget.onChanged();
      if (!mounted) return;
      setState(() {
        _future = _load();
      });
      _message(done);
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  /// The shared Rate & Review dialog, as households use: with the four
  /// metrics rated the overall is their average, which is what the server
  /// stores. This page's own dialog showed the stars picked (5/5) while the
  /// review saved the metric average (3.0) (mobile worker audit, 2026-11-23).
  Future<void> _review(WorkerJob job) async {
    final sent = await _rateHousehold(
      context,
      widget.repository,
      householdName: job.householdName,
      householdUsername: job.householdUsername,
      jobId: job.id,
      jobTitle: job.title,
    );
    if (!sent || !mounted) return;
    widget.onChanged();
    _reload();
    _message(_householdRatedMessage);
  }

  @override
  Widget build(BuildContext context) {
    return AuthenticatedDetailScaffold(
      title: 'Job Details',
      child: FutureBuilder<(WorkerJob, WorkerProfile)>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppErrorState(error: snapshot.error, onRetry: _reload);
          }
          if (!snapshot.hasData) return const AppLoadingState();
          final (job, profile) = snapshot.data!;
          final workerPoint =
              profile.latitude == null || profile.longitude == null
              ? null
              : LatLng(profile.latitude!, profile.longitude!);
          final jobPoint = job.latitude == null || job.longitude == null
              ? null
              : LatLng(job.latitude!, job.longitude!);
          final actions = <Widget>[
            if (job.canApply)
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        if (!await _confirmApply(context, job)) return;
                        await _run(
                          () => widget.repository.apply(job.id, ''),
                          'Application sent to the household.',
                        );
                      },
                icon: const Icon(Icons.send_outlined),
                label: const Text('Apply Now'),
              ),
            if (job.canAcceptHireRequest)
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => widget.repository.decideHireRequest(
                          job.application!.id,
                          'accept',
                        ),
                        'Hire request accepted. You are hired for this job.',
                      ),
                icon: const Icon(Icons.check),
                label: const Text('Accept Request'),
              ),
            if (job.canAcceptHireRequest)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => widget.repository.decideHireRequest(
                          job.application!.id,
                          'reject',
                        ),
                        'Hire request rejected. The household has been told.',
                      ),
                icon: const Icon(Icons.close),
                label: const Text('Reject Request'),
              ),
            if (job.canReview)
              FilledButton.icon(
                onPressed: _busy ? null : () => _review(job),
                icon: const Icon(Icons.star_outline),
                label: const Text('Leave Feedback for Household'),
              ),
            if (job.application != null &&
                (job.application!.canWithdraw || job.application!.canBackOut))
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final done = await _stepAwayFromJob(
                          context,
                          widget.repository,
                          job.application!,
                        );
                        if (done && mounted) _reload();
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: GawaGoColors.danger,
                ),
                icon: const Icon(Icons.undo),
                label: Text(
                  job.application!.canBackOut
                      ? 'Back Out of Job'
                      : 'Withdraw Application',
                ),
              ),
            if (job.application != null)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final submitted = await showReportIssueDialog(
                          context: context,
                          jobId: job.id,
                          jobTitle: job.title,
                          isHousehold: false,
                        );
                        if (submitted && mounted) {
                          _message(
                            'Complaint submitted. Our admin team will review it.',
                          );
                        }
                      },
                icon: const Icon(Icons.flag_outlined),
                label: const Text('File a Complaint'),
              ),
          ];
          final applied = job.application != null;
          final notice = job.canAcceptHireRequest
              ? 'This household sent you a hire request. Review the job '
                    'details before accepting or rejecting.'
              : (!job.canApply && !applied && job.applyBlockedReason.isEmpty)
              ? 'Applications are unavailable for this job right now.'
              : null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
            children: [
              _WorkerHouseholdProfileCard(job: job),
              const SizedBox(height: 14),
              _WorkerJobDetailsCard(
                job: job,
                busy: _busy,
                actions: actions,
                // Back goes where the page was opened from; a hire request
                // opened from My Applications said "Back to Notifications"
                // (mobile worker audit, 2026-11-23).
                backLabel: widget.backLabel,
                notice: notice,
                onBack: () => Navigator.pop(context),
              ),
              const SizedBox(height: 14),
              _WorkerJobDistanceCard(
                job: job,
                workerPoint: workerPoint,
                jobPoint: jobPoint,
                workerLocationLabel: profile.locationLabel,
              ),
              const SizedBox(height: 14),
              _WorkerPhotosCard(images: job.images),
              if (applied) ...[
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBadge(
                    status: job.application!.status,
                    prefix: 'Application',
                    label: job.application!.statusLabel.isNotEmpty
                        ? job.application!.statusLabel
                        : applicationStatusLabel(job.application!.status),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// One label/value line in the job info table. The value is upper-cased and
/// right-aligned, matching the definition list the web job detail renders.
class _WorkerDetailRow extends StatelessWidget {
  const _WorkerDetailRow({
    required this.label,
    required this.value,
    this.last = false,
  });

  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.border)),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 14.5,
                letterSpacing: 0,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Text(
              (value.trim().isEmpty ? 'Not set' : value).toUpperCase(),
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: GawaGoColors.ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                height: 1.35,
                letterSpacing: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The household behind the posting. Contact details are deliberately absent
/// until the worker is hired -- the serializer withholds them, so the card
/// says so rather than rendering blanks.
class _WorkerHouseholdProfileCard extends StatelessWidget {
  const _WorkerHouseholdProfileCard({required this.job});

  final WorkerJob job;

  @override
  Widget build(BuildContext context) {
    final name = job.householdName.isNotEmpty
        ? job.householdName
        : job.householdUsername;
    final application = job.application;
    final phone = application?.householdPhone ?? '';
    final email = application?.householdEmail ?? '';
    final hasContact = phone.isNotEmpty || email.isNotEmpty;
    final contactLine = hasContact
        ? [
            if (phone.isNotEmpty) '+63${sanitizePhilippinesPhone(phone)}',
            if (email.isNotEmpty) email,
          ].join(' | ')
        : 'Contact details become available after you are hired.';

    return ProfileSection(
      title: 'Household Profile',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: GawaGoColors.border,
            child: Text(
              _initial(name),
              style: const TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                color: GawaGoColors.textMuted,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Household' : name,
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    color: GawaGoColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  job.locationLabel.isEmpty
                      ? 'Location not set'
                      : job.locationLabel,
                  style: const TextStyle(
                    color: GawaGoColors.textMuted,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  contactLine,
                  style: TextStyle(
                    color: hasContact
                        ? GawaGoColors.ink
                        : GawaGoColors.textFaint,
                    fontSize: 13.5,
                    height: 1.35,
                    fontStyle: hasContact ? FontStyle.normal : FontStyle.italic,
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

class _WorkerJobDetailsCard extends StatelessWidget {
  const _WorkerJobDetailsCard({
    required this.job,
    required this.busy,
    required this.actions,
    required this.onBack,
    required this.backLabel,
    required this.notice,
  });

  final WorkerJob job;
  final bool busy;
  final List<Widget> actions;
  final VoidCallback onBack;
  final String backLabel;

  /// The contextual banner the web shows under the actions: a hire-request
  /// prompt, or why applying is unavailable.
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final title = job.title.isNotEmpty ? job.title : job.jobType;
    return ProfileSection(
      title: title.isEmpty ? 'Job Details' : title,
      action: _WorkerStatusPill(text: statusText(job.statusLabel, job.status)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkerDetailRow(
            label: 'Service',
            value: job.jobType.isEmpty ? job.requiredSkill : job.jobType,
          ),
          _WorkerDetailRow(
            label: 'Schedule',
            value: job.scheduleType.isEmpty
                ? _scheduleLabel(job.schedule)
                : job.scheduleType,
          ),
          if (job.jobStartDate.isNotEmpty || job.jobEndDate.isNotEmpty)
            _WorkerDetailRow(label: 'Job Period', value: _jobPeriodLabel(job)),
          if (job.estimatedWorkingDays != null)
            _WorkerDetailRow(
              label: 'Working Days',
              value:
                  '${job.estimatedWorkingDays} '
                  '${job.estimatedWorkingDays == 1 ? 'day' : 'days'}',
            ),
          _WorkerDetailRow(
            label: 'Needed',
            value: '${job.hiredCount}/${job.workerSlots} hired',
          ),
          _WorkerDetailRow(
            label: 'Rate',
            value: formatJobRate(job.serviceRate, job.rateTypeLabel),
          ),
          _WorkerDetailRow(
            label: 'Location',
            value: job.locationLabel,
            last: true,
          ),
          const Divider(height: 1, color: GawaGoColors.border),
          const SizedBox(height: 14),
          const Text(
            'Description',
            style: TextStyle(
              color: GawaGoColors.textMuted,
              fontSize: 14,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            job.description.trim().isEmpty
                ? 'No description provided.'
                : job.description.trim(),
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 15.5,
              height: 1.45,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              onPressed: busy ? null : onBack,
              style: OutlinedButton.styleFrom(
                foregroundColor: GawaGoColors.ink,
                side: const BorderSide(color: GawaGoColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
              child: Text(backLabel),
            ),
          ),
          ...actions.map(
            (action) => Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(height: 50, child: action),
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFDF4E3),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFEBD9B4)),
              ),
              child: Text(
                notice!,
                style: const TextStyle(
                  color: Color(0xFF7A5B12),
                  fontSize: 13.5,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (job.applyBlockedReason.isNotEmpty) ...[
            const SizedBox(height: 16),
            ApplyBlockedNote(
              lead: job.applyBlockedTitle,
              reason: job.applyBlockedReason,
            ),
          ],
        ],
      ),
    );
  }
}

/// The job's real status in the section header, rather than a hardcoded
/// "Open" that stayed put after a job was filled or cancelled.
class _WorkerStatusPill extends StatelessWidget {
  const _WorkerStatusPill({required this.text});

  /// Already-presentable text. Callers that hold a raw backend status run it
  /// through formatStatus first; a distance label must not go through it,
  /// since that would title-case "0.48 km away" into "0.48 Km Away".
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: GawaGoColors.ink,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// Worker's registered location to the job site, with the distance in the
/// section header the way the web puts it in the card head.
class _WorkerJobDistanceCard extends StatelessWidget {
  const _WorkerJobDistanceCard({
    required this.job,
    required this.workerPoint,
    required this.jobPoint,
    required this.workerLocationLabel,
  });

  final WorkerJob job;
  final LatLng? workerPoint;
  final LatLng? jobPoint;
  final String workerLocationLabel;

  @override
  Widget build(BuildContext context) {
    return ProfileSection(
      title: 'Distance & Locations',
      action: _WorkerStatusPill(
        text: job.distanceLabel.isNotEmpty
            ? job.distanceLabel
            : (job.distanceKm == null
                  ? 'Distance unavailable'
                  : '${job.distanceKm!.toStringAsFixed(2)} km away'),
      ),
      child: LocationRouteMap(
        embedded: true,
        start: workerPoint,
        end: jobPoint,
        startLabel: 'Worker',
        endLabel: 'Job',
        startLocationLabel: workerLocationLabel,
        endLocationLabel: job.locationLabel,
        routePoints: job.routePoints
            .map((point) => LatLng(point.latitude, point.longitude))
            .toList(),
        roadDistanceKm: job.distanceKm,
      ),
    );
  }
}

class _WorkerPhotosCard extends StatelessWidget {
  const _WorkerPhotosCard({required this.images});

  final List<JobImage> images;

  @override
  Widget build(BuildContext context) {
    return ProfileSection(
      title: 'Photos of Work Area',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (images.isEmpty)
            const SectionEmptyText('No photos uploaded yet.')
          else ...[
            const Text(
              'These photos help workers see the area before applying.',
              style: TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            JobImageGallery(images: images),
          ],
        ],
      ),
    );
  }
}

class _WorkerMyReports extends StatefulWidget {
  const _WorkerMyReports({
    required this.repository,
    required this.onOpenJob,
    required this.onGoToMyJobs,
    required this.onGoToApplications,
  });

  final WorkerRepository repository;
  final ValueChanged<int> onOpenJob;
  final VoidCallback onGoToMyJobs;
  final VoidCallback onGoToApplications;

  @override
  State<_WorkerMyReports> createState() => _WorkerMyReportsState();
}

class _WorkerMyReportsState extends State<_WorkerMyReports> {
  late final Future<WorkerProfile> _future = widget.repository.getProfile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<WorkerProfile>(
      future: _future,
      builder: (context, snapshot) {
        return MyComplaintsView(
          currentUsername: snapshot.data?.username,
          emptyMessage:
              'To file one, open the job from My Jobs or My Applications '
              'and choose File a Complaint.',
          emptyActions: [
            ('Go to My Jobs', widget.onGoToMyJobs),
            ('Go to My Applications', widget.onGoToApplications),
          ],
          onOpenJob: widget.onOpenJob,
        );
      },
    );
  }
}

class _WorkerApplications extends StatefulWidget {
  const _WorkerApplications({
    required this.repository,
    required this.onOpenJob,
  });

  final WorkerRepository repository;

  /// Opens the job's details; the list had no way there.
  final ValueChanged<int> onOpenJob;

  @override
  State<_WorkerApplications> createState() => _WorkerApplicationsState();
}

class _WorkerApplicationsState extends State<_WorkerApplications> {
  String? _statusFilter;
  late Future<List<WorkerApplication>> _future = widget.repository
      .getApplications();

  void _reload() {
    setState(() {
      _future = widget.repository.getApplications();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<WorkerApplication>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final applications = snapshot.data!;
        // The statuses the list actually has, in the backend's words, as on
        // the web: a fixed list missed Rejected, Withdrawn, Hired and more
        // (mobile worker audit, 2026-11-23).
        final statusOptions = <String>{
          for (final item in applications)
            _workerApplicationDisplayStatus(item),
          ?_statusFilter,
        }.toList();
        final visible = _statusFilter == null
            ? applications
            : applications
                  .where(
                    (item) =>
                        _workerApplicationDisplayStatus(item) == _statusFilter,
                  )
                  .toList();
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            // The web's 12 px page padding; the bottom leaves room for the
            // chat button.
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              Semantics(
                header: true,
                child: Text(
                  'My Applications',
                  style: gawagoHeading(
                    fontSize: 24.8,
                    height: 1.15,
                  ).copyWith(letterSpacing: -0.248),
                ),
              ),
              const SizedBox(height: 34),
              // The web's .applications-filter: the status list applies as
              // it changes (a Filter button here only reloaded the list), and
              // says how many are showing.
              _ApplicationsPanel(
                padding: const EdgeInsets.all(15.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      label: 'Filter by status',
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.only(left: 12, right: 6),
                        decoration: BoxDecoration(
                          color: GawaGoColors.input,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: GawaGoColors.inputBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            value: _statusFilter,
                            isExpanded: true,
                            isDense: true,
                            menuMaxHeight: 360,
                            borderRadius: BorderRadius.circular(10),
                            dropdownColor: GawaGoColors.surface,
                            icon: const Icon(
                              Icons.arrow_drop_down,
                              color: GawaGoColors.inkMuted,
                            ),
                            style: _applicationsFieldText,
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Status'),
                              ),
                              for (final status in statusOptions)
                                DropdownMenuItem<String?>(
                                  value: status,
                                  child: Text(status),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _statusFilter = value),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Showing ${visible.length} of ${applications.length}',
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: GawaGoColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _ApplicationsPanel(
                child: visible.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 24,
                        ),
                        child: Text(
                          applications.isEmpty
                              ? 'No applications yet.'
                              : 'No applications with this status.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.5,
                            color: GawaGoColors.inkMuted,
                          ),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, item) in visible.indexed)
                            _WorkerApplicationRow(
                              application: item,
                              last: index == visible.length - 1,
                              onOpenJob: () => widget.onOpenJob(item.jobId),
                              onStepAway: item.canWithdraw || item.canBackOut
                                  ? () async {
                                      final done = await _stepAwayFromJob(
                                        context,
                                        widget.repository,
                                        item,
                                      );
                                      if (done && mounted) _reload();
                                    }
                                  : null,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

const _applicationsFieldText = TextStyle(
  fontFamily: GawaGoColors.fontBody,
  fontSize: 16,
  height: 1.5,
  leadingDistribution: TextLeadingDistribution.even,
  color: GawaGoColors.ink,
);

/// A web card: the theme's cream panel with its soft shadow.
class _ApplicationsPanel extends StatelessWidget {
  const _ApplicationsPanel({required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: child,
    );
  }
}

/// One application, as the web stacks its table row on a phone: the job
/// with View job, then label and value rows down to when it was sent.
class _WorkerApplicationRow extends StatelessWidget {
  const _WorkerApplicationRow({
    required this.application,
    required this.last,
    required this.onOpenJob,
    this.onStepAway,
  });

  final WorkerApplication application;
  final bool last;
  final VoidCallback onOpenJob;

  /// Withdraw (pending) or back out (hired, before the start); null if neither.
  final VoidCallback? onStepAway;

  static bool _same(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final title = application.jobTitle.trim().isNotEmpty
        ? application.jobTitle.trim()
        : application.jobType.trim();
    final service = application.jobType.trim();
    // Left out when it only repeats the title. The web hides the
    // description on a phone, so it isn't shown here either.
    final showService = service.isNotEmpty && !_same(service, title);
    final household = application.householdName.isNotEmpty
        ? application.householdName
        : 'Household';
    const small = TextStyle(
      fontSize: 14,
      height: 1.5,
      color: GawaGoColors.inkMuted,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: GawaGoColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.isEmpty ? 'Job' : title,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: GawaGoColors.ink,
                  ),
                ),
                if (showService) Text(service, style: small),
                _ApplicationLink(label: 'View job', onTap: onOpenJob),
              ],
            ),
          ),
          _ApplicationRow(
            label: 'Household',
            child: Text(household, style: _applicationValueStyle),
          ),
          _ApplicationRow(
            label: 'Schedule',
            child: JobScheduleLines(
              startDate: application.jobStartDate,
              endDate: application.jobEndDate,
              workingDays: application.jobEstimatedWorkingDays,
              finished:
                  application.statusStage == 'completed' ||
                  application.jobStatus.toLowerCase() == 'completed',
              // "Planned", not "Started", for a job that never took place.
              cancelled: application.jobStatus.toLowerCase() == 'cancelled',
              scheduleLabel: _workerApplicationScheduleType(application),
            ),
          ),
          _ApplicationRow(
            label: 'Location',
            child: Text(
              _jobCardLocation(application.locationLabel),
              style: _applicationValueStyle,
            ),
          ),
          _ApplicationRow(
            label: 'Rate',
            child: Text(
              // Same wording as the Find Jobs cards and the web.
              formatJobRate(application.serviceRate, application.rateTypeLabel),
              style: _applicationValueStyle,
            ),
          ),
          _ApplicationRow(
            label: 'Status',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _workerApplicationDisplayStatus(application),
                  style: _applicationValueStyle,
                ),
                if (onStepAway != null)
                  _ApplicationLink(
                    label: application.canBackOut ? 'Back out' : 'Withdraw',
                    onTap: onStepAway!,
                    underline: false,
                  ),
              ],
            ),
          ),
          _ApplicationRow(
            label: application.invited ? 'Invited' : 'Applied',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (application.invited)
                  const Text(
                    'Invited',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: GawaGoColors.leafText,
                    ),
                  ),
                Text(
                  _applicationSentAt(application.appliedAt),
                  style: _applicationValueStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _applicationValueStyle = TextStyle(
  fontSize: 16,
  height: 1.5,
  color: GawaGoColors.ink,
);

/// "December 3, 2026 at 2:37 AM", as the web writes when it was sent.
String _applicationSentAt(String value) {
  final date = DateTime.tryParse(value.trim())?.toLocal();
  if (date == null) return value.trim().isEmpty ? 'Not available' : value;
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year} at '
      '${formatClockTime(date)}';
}

/// A label in the web's 112 px column, its value beside it.
class _ApplicationRow extends StatelessWidget {
  const _ApplicationRow({required this.label, required this.child});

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
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.66,
                  color: Color(0xFF6B6F5C),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// The web's small green link buttons ("View job", "Withdraw").
class _ApplicationLink extends StatelessWidget {
  const _ApplicationLink({
    required this.label,
    required this.onTap,
    this.underline = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool underline;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: GawaGoColors.leafDeep,
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        alignment: Alignment.centerLeft,
        textStyle: TextStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          decoration: underline ? TextDecoration.underline : null,
          decorationColor: GawaGoColors.leafDeep,
        ),
      ),
      child: Text(label),
    );
  }
}

/// Prefers the backend's status_label (apps/jobs/statuses.py), which is
/// computed from both the application and job status together -- the same
/// vocabulary the web client renders. Older cached records without that
/// field fall back to the local mapping.
String _workerApplicationDisplayStatus(WorkerApplication item) {
  if (item.statusLabel.isNotEmpty) return item.statusLabel;
  final jobStatus = item.jobStatus.trim().toLowerCase();
  if (jobStatus == 'completion_requested') {
    return 'Waiting for Household Confirmation';
  }
  return applicationStatusLabel(item.status.isEmpty ? 'pending' : item.status);
}

String _workerApplicationStage(WorkerApplication item) {
  if (item.statusStage.isNotEmpty) return item.statusStage;
  final jobStatus = item.jobStatus.trim().toLowerCase();
  if (jobStatus == 'completion_requested') return 'awaiting_confirmation';
  return item.status.trim().toLowerCase();
}

/// The work a worker is hired for, then their finished jobs: the web's My
/// Jobs page at phone width (AppViews.jsx, view "worker-my-jobs"), sizes
/// measured from the running website.
class _WorkerMyJobs extends StatefulWidget {
  const _WorkerMyJobs({
    required this.repository,
    required this.onChanged,
    required this.onFindWork,
  });

  final WorkerRepository repository;
  final VoidCallback onChanged;

  /// Find Jobs with every kind of work, from the empty "Current jobs" card.
  final VoidCallback onFindWork;

  @override
  State<_WorkerMyJobs> createState() => _WorkerMyJobsState();
}

class _WorkerMyJobsState extends State<_WorkerMyJobs> {
  late Future<(List<WorkerApplication>, List<GawaGoReview>)> _future = _load();

  Future<(List<WorkerApplication>, List<GawaGoReview>)> _load() async {
    final results = await Future.wait([
      widget.repository.getApplications(),
      widget.repository.getReceivedReviews(),
    ]);
    return (
      results[0] as List<WorkerApplication>,
      results[1] as List<GawaGoReview>,
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  /// The job's page, whose Back returns here. It holds the household's
  /// contact, the map and "Leave Feedback for Household".
  void _openDetail(int jobId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _WorkerJobDetail(
          repository: widget.repository,
          jobId: jobId,
          backLabel: 'Back to My Jobs',
          onChanged: _reload,
        ),
      ),
    );
  }

  Future<void> _backOut(WorkerApplication job) async {
    final done = await _stepAwayFromJob(context, widget.repository, job);
    if (done && mounted) {
      _reload();
      widget.onChanged();
    }
  }

  /// "Job marked done" leads here, so the rating is on the card, as on the
  /// web (mobile worker audit, 2026-11-23).
  Future<void> _rate(WorkerApplication job) async {
    final sent = await _rateHousehold(
      context,
      widget.repository,
      householdName: job.householdName,
      householdUsername: job.householdUsername,
      jobId: job.jobId,
      jobTitle: job.jobTitle.isNotEmpty ? job.jobTitle : job.jobType,
    );
    if (!sent || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(_householdRatedMessage)));
    _reload();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<WorkerApplication>, List<GawaGoReview>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final (applications, reviews) = snapshot.data!;

        // The application stays Hired while the job runs, including once
        // completion has been requested, so job stage is what separates
        // active work from finished history.
        // awaiting_mark_done is a hired job past its last day: still the
        // worker's until the household marks it done.
        // hired is a job not started yet (it read "In progress").
        final inProgress = applications.where((item) {
          final stage = _workerApplicationStage(item);
          return stage == 'hired' ||
              stage == 'in_progress' ||
              stage == 'awaiting_confirmation' ||
              stage == 'awaiting_mark_done';
        }).toList();
        final completed = applications
            .where((item) => _workerApplicationStage(item) == 'completed')
            .toList();

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            // The web's 12 px page padding; the bottom leaves room for the
            // chat button.
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              Semantics(
                header: true,
                child: Text(
                  'My Jobs',
                  style: gawagoHeading(
                    fontSize: 24.8,
                    height: 1.2,
                  ).copyWith(letterSpacing: -0.248),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The work you were hired for, and everything you have '
                'finished.',
                style: _myJobsText(16, color: GawaGoColors.inkMuted),
              ),
              // The header's 16 px padding and the label's 32 px margin.
              const SizedBox(height: 48),
              // "Current", not "In progress": a job past its last day is
              // still here, waiting to be marked done.
              _MyJobsSectionLabel('Current jobs · ${inProgress.length}'),
              const SizedBox(height: 20),
              if (inProgress.isEmpty)
                _MyJobsEmptyCard(
                  message: 'No active jobs right now. ',
                  linkLabel: 'Find work',
                  afterLink: ' to get started.',
                  onLink: widget.onFindWork,
                )
              else
                for (var i = 0; i < inProgress.length; i++) ...[
                  if (i > 0) const SizedBox(height: 24),
                  _WorkerMyJobCard(
                    job: inProgress[i],
                    onOpen: () => _openDetail(inProgress[i].jobId),
                    onBackOut: inProgress[i].canBackOut
                        ? () => _backOut(inProgress[i])
                        : null,
                  ),
                ],
              const SizedBox(height: 32),
              _MyJobsSectionLabel('Completed · ${completed.length}'),
              const SizedBox(height: 20),
              if (completed.isEmpty)
                const _MyJobsEmptyCard(
                  message: 'Your finished jobs will appear here.',
                )
              else
                for (var i = 0; i < completed.length; i++) ...[
                  if (i > 0) const SizedBox(height: 24),
                  _WorkerMyJobCard(
                    job: completed[i],
                    finished: true,
                    review: reviews
                        .where((r) => r.jobId == completed[i].jobId)
                        .firstOrNull,
                    // The job's page holds the household's contact and
                    // "File a Complaint".
                    onOpen: () => _openDetail(completed[i].jobId),
                    onRate: completed[i].canReview
                        ? () => _rate(completed[i])
                        : null,
                  ),
                ],
            ],
          ),
        );
      },
    );
  }
}

/// What the web says once a rating went through.
const _householdRatedMessage =
    'Thanks. Your rating was sent to the household anonymously.';

/// Body text with the web's 1.5 line height, the leading split evenly above
/// and below the way CSS does it.
TextStyle _myJobsText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  double letterSpacing = 0,
}) => TextStyle(
  fontFamily: GawaGoColors.fontBody,
  fontSize: size,
  fontWeight: weight,
  color: color,
  letterSpacing: letterSpacing,
  height: 1.5,
  leadingDistribution: TextLeadingDistribution.even,
);

/// The web's --gg-card-shadow, 0 10px 26px rgba(31, 42, 25, 0.12). A CSS
/// blur of 26px is a Flutter blurRadius of about 21.6.
const _myJobCardShadow = [
  BoxShadow(color: Color(0x1F1F2A19), blurRadius: 21.6, offset: Offset(0, 10)),
];

/// "CURRENT JOBS · 4" in leaf green, with a hairline to the right.
class _MyJobsSectionLabel extends StatelessWidget {
  const _MyJobsSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Text(
            text.toUpperCase(),
            style: _myJobsText(
              12.48,
              weight: FontWeight.w800,
              color: GawaGoColors.leafText,
              letterSpacing: 1.248,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Divider(height: 1, thickness: 1, color: Color(0x1F1F2A19)),
          ),
        ],
      ),
    );
  }
}

/// The web's empty card: one centred line, with an inline link when there
/// is somewhere to go ("Find work").
class _MyJobsEmptyCard extends StatefulWidget {
  const _MyJobsEmptyCard({
    required this.message,
    this.linkLabel,
    this.afterLink = '',
    this.onLink,
  });

  final String message;
  final String? linkLabel;
  final String afterLink;
  final VoidCallback? onLink;

  @override
  State<_MyJobsEmptyCard> createState() => _MyJobsEmptyCardState();
}

class _MyJobsEmptyCardState extends State<_MyJobsEmptyCard> {
  // A tappable span is announced as a link and activated by screen readers;
  // a widget inside the text was not.
  late final _link = TapGestureRecognizer()
    ..onTap = () => widget.onLink?.call();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _workerStatShadow,
      ),
      child: Text.rich(
        TextSpan(
          style: _myJobsText(16),
          children: [
            TextSpan(text: widget.message),
            if (widget.linkLabel != null)
              TextSpan(
                text: widget.linkLabel,
                recognizer: _link,
                mouseCursor: SystemMouseCursors.click,
                style: const TextStyle(
                  color: GawaGoColors.leafDeep,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: GawaGoColors.leafDeep,
                ),
              ),
            TextSpan(text: widget.afterLink),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// One job, as the web's .household-process-card stacks it on a phone: the
/// job and its status, the household, the rate (and a finished job's
/// rating), the dates, View job, then what is left to do.
class _WorkerMyJobCard extends StatelessWidget {
  const _WorkerMyJobCard({
    required this.job,
    required this.onOpen,
    this.finished = false,
    this.review,
    this.onBackOut,
    this.onRate,
  });

  final WorkerApplication job;
  final VoidCallback onOpen;

  /// A completed job rather than a current one.
  final bool finished;

  /// The household's rating of a finished job, if any.
  final GawaGoReview? review;

  /// Set until the job's first day: the worker can still give it up.
  final VoidCallback? onBackOut;

  /// Rates the household of a finished job; null once rated.
  final VoidCallback? onRate;

  String get _household => job.householdName.isNotEmpty
      ? job.householdName
      : job.householdUsername.isNotEmpty
      ? job.householdUsername
      : 'Household';

  String get _status {
    if (!finished) return _workerApplicationDisplayStatus(job);
    // The date alone keeps it on one line beside the dot. The web takes the
    // date part of the server's timestamp, so the phone's own time zone
    // can't move it a day.
    final completedAt = job.jobCompletedAt.trim();
    return completedAt.length >= 10
        ? 'Completed ${formatJobDate(completedAt.substring(0, 10))}'
        : 'Completed';
  }

  /// The household marks a job done (AGENTS.md I.A). Past the last day the
  /// card says so, and for a full-time job when the worker is free of it
  /// anyway.
  String get _note {
    final household = job.householdName.isNotEmpty
        ? job.householdName
        : job.householdUsername.isNotEmpty
        ? job.householdUsername
        : 'The household';
    if (job.statusStage != 'awaiting_mark_done') {
      return '$household will mark this job as done when the work is '
          'finished.';
    }
    final lastDay = formatJobDate(
      job.jobEndDate.isNotEmpty ? job.jobEndDate : job.jobStartDate,
    );
    final free = job.holdFreeFrom.isNotEmpty
        ? " If they haven't, you can take other jobs again from "
              '${formatJobDate(job.holdFreeFrom)}.'
        : '';
    return 'The last day was $lastDay. $household still needs to mark this '
        'job done.$free';
  }

  String get _rating {
    final value = review?.rating;
    if (value == null) return 'No rating yet';
    return review!.isAutomatic
        ? 'Automatic rating: ${formatRating(value)} / 5 (the household '
              "didn't rate in time)"
        : 'Rating received: ${formatRating(value)} / 5';
  }

  @override
  Widget build(BuildContext context) {
    final hasDates = job.jobStartDate.isNotEmpty || job.jobEndDate.isNotEmpty;
    final metaStyle = _myJobsText(13.12, color: GawaGoColors.inkMuted);
    final parts = <Widget>[
      _MyJobCardTop(
        title: job.jobTitle.isNotEmpty ? job.jobTitle : job.jobType,
        status: _status,
        finished: finished,
      ),
      _MyJobHouseholdRow(
        name: _household,
        place: _jobCardLocation(job.locationLabel),
      ),
      Text(formatJobRate(job.serviceRate, job.rateTypeLabel), style: metaStyle),
      if (finished) Text(_rating, style: metaStyle),
      if (hasDates)
        // The box's own 0.6rem bottom margin, on top of the gap.
        Padding(
          padding: const EdgeInsets.only(bottom: 9.6),
          child: JobScheduleBox(
            startDate: job.jobStartDate,
            endDate: job.jobEndDate,
            workingDays: job.jobEstimatedWorkingDays,
            finished: finished,
          ),
        ),
      OutlinedButton(
        onPressed: onOpen,
        style: OutlinedButton.styleFrom(
          foregroundColor: GawaGoColors.ink,
          side: const BorderSide(color: GawaGoColors.lineStrong),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 31),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: _myJobsText(14, weight: FontWeight.w700),
        ),
        child: const Text('View job'),
      ),
      if (finished && onRate != null)
        FilledButton(
          onPressed: onRate,
          style: FilledButton.styleFrom(
            backgroundColor: GawaGoColors.primary,
            foregroundColor: GawaGoColors.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minimumSize: const Size(0, 34.4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: _myJobsText(13.6, weight: FontWeight.w700),
          ),
          child: const Text('Rate household'),
        )
      else
        Text(
          finished ? 'You rated this household.' : _note,
          textAlign: TextAlign.center,
          style: _myJobsText(13.12, color: const Color(0xFF4E5A3E)),
        ),
      if (!finished && onBackOut != null)
        TextButton(
          onPressed: onBackOut,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFA54F39),
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            textStyle: _myJobsText(12.48, weight: FontWeight.w700),
          ),
          child: const Text('Back out of this job'),
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: _myJobCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const SizedBox(height: 9.6),
            parts[i],
          ],
        ],
      ),
    );
  }
}

/// The page icon, the job's title and its status after a dot: light green
/// while the job is current, solid green once it is finished.
class _MyJobCardTop extends StatelessWidget {
  const _MyJobCardTop({
    required this.title,
    required this.status,
    required this.finished,
  });

  final String title;
  final String status;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 33.6,
          height: 33.6,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: finished ? GawaGoColors.primary : const Color(0x479EBF5E),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.insert_drive_file_outlined,
            size: 18,
            color: finished ? GawaGoColors.onPrimary : GawaGoColors.leafDeep,
          ),
        ),
        const SizedBox(width: 11.2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: gawagoHeading(
                  fontSize: 16,
                  height: 1.2,
                ).copyWith(letterSpacing: -0.16),
              ),
              const SizedBox(height: 4.8),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: finished
                          ? GawaGoColors.primary
                          : GawaGoColors.leafDeep,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6.4),
                  Flexible(
                    child: Text(
                      status,
                      style: _myJobsText(
                        12.48,
                        weight: FontWeight.w600,
                        color: GawaGoColors.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The household between two hairlines: two letters in a green circle, the
/// name, and the place without the city.
class _MyJobHouseholdRow extends StatelessWidget {
  const _MyJobHouseholdRow({required this.name, required this.place});

  final String name;
  final String place;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final letters = trimmed.isEmpty
        ? 'H'
        : trimmed.characters.take(2).toString().toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: GawaGoColors.line),
          bottom: BorderSide(color: GawaGoColors.line),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34.4,
            height: 34.4,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: GawaGoColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              letters,
              style: _myJobsText(
                11.2,
                weight: FontWeight.w800,
                color: GawaGoColors.onPrimary,
                letterSpacing: 0.224,
              ),
            ),
          ),
          const SizedBox(width: 8.8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: _myJobsText(13.6, weight: FontWeight.w700)),
                Text(
                  place,
                  style: _myJobsText(
                    11.84,
                    weight: FontWeight.w500,
                    color: GawaGoColors.inkMuted,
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

/// Rates the household of a finished job in the web's own dialog, from a My
/// Jobs card and from the job's page. Stars and an optional note, nothing
/// else: the four worker metrics (quality of work, punctuality...) the
/// shared worker-rating dialog asked for don't describe a household, and
/// with any of them set they replaced the stars as the household's score.
/// True once sent.
Future<bool> _rateHousehold(
  BuildContext context,
  WorkerRepository repository, {
  required String householdName,
  required String householdUsername,
  required int jobId,
  required String jobTitle,
}) async {
  final name = householdName.isNotEmpty
      ? householdName
      : householdUsername.isNotEmpty
      ? householdUsername
      : 'Household';
  final sent = await showAppDialog<bool>(
    context: context,
    builder: (_) => _RateHouseholdDialog(
      householdName: name,
      jobTitle: jobTitle,
      onSend: (rating, feedback) => repository.rateHousehold(
        householdUsername: householdUsername,
        jobId: jobId,
        jobTitle: jobTitle,
        rating: rating,
        feedback: feedback,
      ),
    ),
  );
  return sent ?? false;
}

class _RateHouseholdDialog extends StatefulWidget {
  const _RateHouseholdDialog({
    required this.householdName,
    required this.jobTitle,
    required this.onSend,
  });

  final String householdName;
  final String jobTitle;
  final Future<void> Function(double rating, String feedback) onSend;

  @override
  State<_RateHouseholdDialog> createState() => _RateHouseholdDialogState();
}

class _RateHouseholdDialogState extends State<_RateHouseholdDialog> {
  final _feedback = TextEditingController();
  // No stars until the worker picks: a preset score let one tap send it.
  int _rating = 0;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_rating == 0 || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(_rating.toDouble(), _feedback.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      // The server says why a rating was refused (already rated, the job
      // isn't done...), which the worker can act on.
      if (mounted) setState(() => _error = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labelStyle = appDialogText(16, weight: FontWeight.w600);
    return AppDialogPanel(
      kicker: 'Rate household',
      title: widget.householdName,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'For ${widget.jobTitle}. The household sees your rating without '
            'your name.',
            style: appDialogText(14, color: GawaGoColors.inkMuted),
          ),
          const SizedBox(height: 32),
          Text('Rating', style: labelStyle),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3.2),
            child: Row(
              children: [
                for (var value = 1; value <= 5; value++) ...[
                  if (value > 1) const SizedBox(width: 5.6),
                  Semantics(
                    button: true,
                    selected: _rating == value,
                    label: '$value star${value > 1 ? 's' : ''}',
                    child: InkResponse(
                      onTap: _sending
                          ? null
                          : () => setState(() => _rating = value),
                      radius: 20,
                      child: SizedBox(
                        width: 31.4,
                        height: 36,
                        child: Icon(
                          Icons.star_rounded,
                          size: 32,
                          // The web's star buttons: gold once picked.
                          color: _rating >= value
                              ? const Color(0xFFF5B301)
                              : const Color(0xFFC8D2EA),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 12.8),
                Expanded(
                  child: Text(
                    _rating == 0 ? 'Tap a star to rate' : '$_rating/5',
                    style: appDialogText(
                      16,
                      weight: FontWeight.w800,
                      color: GawaGoColors.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text('Feedback (optional)', style: labelStyle),
          const SizedBox(height: 24),
          AppDialogTextArea(
            controller: _feedback,
            maxLength: 1000,
            hintText: 'How was working for this household?',
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: appDialogText(14, color: appDialogErrorInk),
              ),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogCancelButton(
          label: 'Cancel',
          onPressed: _sending ? null : () => Navigator.of(context).pop(false),
        ),
        AppDialogActionButton(
          label: 'Send rating',
          onPressed: _rating == 0 || _sending ? null : _send,
        ),
      ],
    );
  }
}

/// The worker steps away from a job (fourth scan, 2026-11-01), in the web's
/// words: a pending application is taken back after a confirm; a hire is
/// given up before the job starts, with a reason the household reads. True
/// once it went through.
Future<bool> _stepAwayFromJob(
  BuildContext context,
  WorkerRepository repository,
  WorkerApplication application,
) async {
  final title = application.jobTitle.isNotEmpty
      ? application.jobTitle
      : application.jobType.isNotEmpty
      ? application.jobType
      : 'this job';
  final household = application.householdName.isNotEmpty
      ? application.householdName
      : application.householdUsername.isNotEmpty
      ? application.householdUsername
      : 'The household';
  final backingOut = application.canBackOut;
  var reason = '';
  if (backingOut) {
    final answer = await showReasonDialog(
      context,
      title: 'Back out of $title?',
      message:
          "$household is told you can't take this job, with your reason, so "
          'they can hire someone else.',
      label: "Why can't you take this job?",
      hintText: "e.g. I'm sick and can't work that week.",
      actionLabel: 'Back out',
      cancelLabel: 'Keep job',
      requiredMessage: "Tell the household why you can't take this job.",
    );
    if (answer == null) return false;
    reason = answer;
  } else {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Withdraw your application for $title?',
      message:
          '$household is told. You can apply again while the job is still '
          'taking applicants.',
      confirmLabel: 'Withdraw',
      cancelLabel: 'Keep application',
      danger: true,
    );
    if (!confirmed) return false;
  }
  if (!context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await repository.withdraw(application.id, reason: reason);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          backingOut
              ? 'You backed out of $title. $household has been told.'
              : 'Your application for $title was withdrawn.',
        ),
      ),
    );
    return true;
  } catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    return false;
  }
}

/// The schedule wording beside the working days ("One-Time"), or the old
/// free-text schedule when the job has no type; never a raw date.
String _workerApplicationScheduleType(WorkerApplication item) {
  final type = item.jobScheduleType.trim();
  if (type.isNotEmpty) return type;
  final schedule = item.jobSchedule.trim();
  if (schedule.isEmpty || DateTime.tryParse(schedule) != null) return '';
  return schedule;
}

class _WorkerNotifications extends StatefulWidget {
  const _WorkerNotifications({
    super.key,
    required this.repository,
    required this.onOpenJob,
    required this.onOpenReviews,
    required this.onOpenMyJobs,
    required this.onOpenMyReports,
    required this.onToolbarChanged,
    required this.onNotificationsChanged,
  });

  final WorkerRepository repository;
  final ValueChanged<int> onOpenJob;

  /// Where a review notice leads: the reviews page, not the job.
  final VoidCallback onOpenReviews;

  /// "Job marked done": the household is rated from My Jobs.
  final VoidCallback onOpenMyJobs;

  /// A complaint update: My Complaints shows its status and resolution.
  final VoidCallback onOpenMyReports;
  final VoidCallback onToolbarChanged;
  final VoidCallback onNotificationsChanged;

  @override
  State<_WorkerNotifications> createState() => _WorkerNotificationsState();
}

class _WorkerNotificationsState extends State<_WorkerNotifications> {
  late Future<List<WorkerNotification>> _future = widget.repository
      .getNotifications();
  DateTime? _selectedDate;
  bool _markingAllRead = false;

  bool get hasDateFilter => _selectedDate != null;

  Future<void> chooseDate() => _chooseDate();

  void clearDateFilter() {
    if (_selectedDate == null) return;
    setState(() => _selectedDate = null);
    widget.onToolbarChanged();
  }

  Future<void> markAllRead() async {
    if (_markingAllRead) return;
    await _markAllRead(await _future);
  }

  void _reload() {
    setState(() {
      _future = widget.repository.getNotifications();
    });
    widget.onNotificationsChanged();
  }

  Future<void> _viewDetails(WorkerNotification item) async {
    if (!item.isRead) {
      // A network failure here must not block opening the notification --
      // it used to throw and silently stop the whole handler, so the
      // hire-request dialog (below) never opened (F-17).
      try {
        await widget.repository.markNotificationRead(item.id);
      } catch (_) {
        // Still show the notification; it just stays marked unread.
      }
    }
    if (!mounted) return;
    if (item.requiresAction &&
        item.actionType == 'hire_request' &&
        item.applicationId != null) {
      await _showHireRequestDecision(item);
      _reload();
      return;
    }
    if (item.type == 'review') {
      widget.onOpenReviews();
      _reload();
      return;
    }
    if (item.type == 'completion' && item.actionType == 'review') {
      widget.onOpenMyJobs();
      _reload();
      return;
    }
    // A complaint update opened a bare dialog without the resolution
    // (mobile worker audit, 2026-11-23).
    if (item.actionType == 'complaint') {
      widget.onOpenMyReports();
      _reload();
      return;
    }
    final jobId = item.targetJobId;
    if (jobId != null) {
      widget.onOpenJob(jobId);
    } else {
      await _showDetails(item);
    }
    _reload();
  }

  Future<void> _showHireRequestDecision(WorkerNotification item) async {
    WorkerJob? job;
    final jobId = item.targetJobId;
    if (jobId != null) {
      try {
        job = await widget.repository.getJob(jobId);
      } catch (_) {
        job = null;
      }
    }
    if (!mounted) return;
    final decision = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                decoration: const BoxDecoration(
                  color: GawaGoColors.cardGreen,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'HIRE REQUEST',
                      style: TextStyle(
                        color: GawaGoColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Light on the dark green header: the title was ink on
                    // cardGreen and all but invisible (mobile worker audit,
                    // 2026-11-23).
                    Text(
                      job?.title ?? item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: GawaGoColors.fontHeading,
                        color: GawaGoColors.cream,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        height: 1.05,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.message.isEmpty
                          ? 'A household wants to hire you for this job.'
                          : item.message,
                      style: const TextStyle(
                        color: GawaGoColors.mutedText,
                        height: 1.3,
                        letterSpacing: 0,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: job == null
                      ? const Text(
                          'Job details are not available yet. You can still respond from this request.',
                          style: TextStyle(color: GawaGoColors.textMuted),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Two even columns when there is room, one when
                            // not: fixed 260 px boxes left a ragged column
                            // on a phone. The dates were missing, so a
                            // worker accepted without knowing when (mobile
                            // worker audit, 2026-11-23).
                            LayoutBuilder(
                              builder: (context, constraints) {
                                // Shown only once the job loaded.
                                final shown = job!;
                                final width = constraints.maxWidth >= 480
                                    ? (constraints.maxWidth - 10) / 2
                                    : constraints.maxWidth;
                                // Each fact keeps its own 8 px bottom
                                // margin, like the ones below.
                                return Wrap(
                                  spacing: 10,
                                  children: [
                                    for (final fact in [
                                      (
                                        'Household',
                                        shown.householdName.isEmpty
                                            ? shown.householdUsername
                                            : shown.householdName,
                                      ),
                                      (
                                        'When',
                                        formatJobPeriod(
                                          shown.jobStartDate,
                                          shown.jobEndDate,
                                        ),
                                      ),
                                      (
                                        'Rate',
                                        formatJobRate(
                                          shown.serviceRate,
                                          shown.rateTypeLabel,
                                        ),
                                      ),
                                      (
                                        'Schedule',
                                        _scheduleLabel(
                                          shown.scheduleType.isNotEmpty
                                              ? shown.scheduleType
                                              : shown.schedule,
                                        ),
                                      ),
                                      ('Distance', _jobDistanceText(shown)),
                                    ])
                                      SizedBox(
                                        width: width,
                                        child: _HireRequestFact(
                                          label: fact.$1,
                                          value: fact.$2,
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            _HireRequestFact(
                              label: 'Job background',
                              value: job.description.isEmpty
                                  ? 'No description provided.'
                                  : job.description,
                              multiline: true,
                            ),
                            _HireRequestFact(
                              label: 'Location',
                              value: job.locationLabel.isEmpty
                                  ? 'Not set'
                                  : job.locationLabel,
                              multiline: true,
                            ),
                            if (job.images.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              const Text(
                                'Reference images',
                                style: TextStyle(
                                  color: GawaGoColors.ink,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0,
                                ),
                              ),
                              const SizedBox(height: 8),
                              JobImageGallery(images: job.images),
                            ],
                            const SizedBox(height: 16),
                            const Text(
                              'Household reviews',
                              style: TextStyle(
                                fontFamily: GawaGoColors.fontHeading,
                                color: GawaGoColors.ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                              ),
                            ),
                            const SizedBox(height: 8),
                            FutureBuilder<List<GawaGoReview>>(
                              future: widget.repository.getHouseholdReviews(
                                job.householdUsername,
                              ),
                              builder: (context, reviews) {
                                final items =
                                    reviews.data ?? const <GawaGoReview>[];
                                if (reviews.connectionState ==
                                        ConnectionState.waiting &&
                                    !reviews.hasData) {
                                  return const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 10),
                                    child: LinearProgressIndicator(),
                                  );
                                }
                                if (items.isEmpty) {
                                  return const _HireRequestReviewBox(
                                    text:
                                        'No worker feedback for this household yet.',
                                  );
                                }
                                return Column(
                                  children: items.take(3).map((review) {
                                    final rating = review.rating == null
                                        ? 'Feedback'
                                        : '${review.rating!.toStringAsFixed(1)} / 5';
                                    return _HireRequestReviewBox(
                                      text:
                                          '$rating - ${review.feedback.isEmpty ? 'No written feedback.' : review.feedback}',
                                    );
                                  }).toList(),
                                );
                              },
                            ),
                          ],
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (jobId != null)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, 'details'),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open full job details'),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context, 'reject'),
                            child: const Text('Reject'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.pop(context, 'accept'),
                            child: const Text('Accept'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (decision == null || item.applicationId == null) return;
    if (decision == 'details') {
      if (jobId != null) widget.onOpenJob(jobId);
      return;
    }
    try {
      await widget.repository.decideHireRequest(item.applicationId!, decision);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              decision == 'accept'
                  ? 'Hire request accepted.'
                  : 'Hire request rejected.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    }
  }

  Future<void> _showDetails(WorkerNotification item) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.message),
            const SizedBox(height: 12),
            // No sender handle or internal application number: an admin's
            // username showed on certificate decisions (mobile worker audit,
            // 2026-11-23).
            Text(item.displayDate),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(WorkerNotification item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete notification?'),
        content: const Text('This notification will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.repository.deleteNotification(item.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Couldn't delete that notification. Please try again.",
            ),
          ),
        );
      }
      return;
    }
    _reload();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (selected != null && mounted) {
      setState(() => _selectedDate = selected);
      widget.onToolbarChanged();
    }
  }

  Future<void> _markAllRead(List<WorkerNotification> notifications) async {
    final unread = notifications.where((item) => !item.isRead).toList();
    if (unread.isEmpty) return;
    setState(() => _markingAllRead = true);
    try {
      await widget.repository.markAllNotificationsRead();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All notifications marked as read.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _markingAllRead = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<WorkerNotification>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final notifications = snapshot.data!;
        final visible = _selectedDate == null
            ? notifications
            : notifications.where((item) {
                final date = item.createdDate;
                return date != null &&
                    date.year == _selectedDate!.year &&
                    date.month == _selectedDate!.month &&
                    date.day == _selectedDate!.day;
              }).toList();
        final selectedDateLabel = _selectedDate == null
            ? null
            : 'Filtered: ${_selectedDate!.month}/${_selectedDate!.day}/${_selectedDate!.year}';
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            NotificationControlsCard(
              selectedDateLabel: selectedDateLabel,
              markingAllRead: _markingAllRead,
              onChooseDate: _chooseDate,
              onClearDate: clearDateFilter,
              onMarkAllRead: markAllRead,
            ),
            if (notifications.isEmpty)
              const AppEmptyState(message: 'No notifications.')
            else if (visible.isEmpty)
              const AppEmptyState(
                message: 'No notifications found for the selected date.',
              ),
            // Under "Today", "Yesterday" and "Earlier", like the website.
            for (final (index, item) in visible.indexed) ...[
              if (index == 0 ||
                  notificationDayGroup(item.createdDate) !=
                      notificationDayGroup(visible[index - 1].createdDate))
                NotificationDayHeading(
                  label: notificationDayGroup(item.createdDate),
                ),
              StatusCard(
                // The card opens it; only the menu did before.
                onTap: () => _viewDetails(item),
                icon: item.requiresAction
                    ? Icons.notification_important_outlined
                    : Icons.notifications_none,
                title: item.title,
                status: item.requiresAction ? 'Action Required' : null,
                subtitle:
                    '${item.message}\n${notificationListTime(item.createdDate, fallback: item.displayDate)}',
                emphasized: !item.isRead,
                trailing: NotificationActionMenu(
                  showMarkRead: !item.isRead,
                  onSelected: (action) async {
                    if (action == 'details') {
                      await _viewDetails(item);
                    } else if (action == 'read') {
                      try {
                        await widget.repository.markNotificationRead(item.id);
                      } catch (_) {
                        return;
                      }
                      _reload();
                    } else {
                      await _delete(item);
                    }
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _WorkerVerification extends StatefulWidget {
  const _WorkerVerification({
    required this.repository,
    required this.onSubmitted,
  });

  final WorkerRepository repository;
  final VoidCallback onSubmitted;

  @override
  State<_WorkerVerification> createState() => _WorkerVerificationState();
}

class _WorkerVerificationState extends State<_WorkerVerification> {
  late Future<List<VerificationRequest>> _future = widget.repository
      .getVerificationRequests();
  String? _primary;
  String? _secondary;
  String? _idType;
  final _idOtherName = TextEditingController();
  final _idNumber = TextEditingController();
  final _notes = TextEditingController();
  bool _submitting = false;

  Future<String?> _pick() async {
    const group = XTypeGroup(
      label: 'Verification documents',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'pdf'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    return file?.path;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_primary == null || _secondary == null) {
      _message('Choose both required verification documents.');
      return;
    }
    if (_idType == null) {
      _message('Choose which government ID you are uploading.');
      return;
    }
    if (_idType == 'other' && _idOtherName.text.trim().isEmpty) {
      _message('Name the government ID you are uploading.');
      return;
    }
    // Same bounds as the backend: 4 to 30 letters and digits once dashes
    // and spaces are dropped.
    final idNumberLength = _idNumber.text
        .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
        .length;
    if (idNumberLength < 4 || idNumberLength > 30) {
      _message('Enter the ID number exactly as it is printed on your ID.');
      return;
    }
    setState(() => _submitting = true);
    try {
      final rejectedNote = await widget.repository.submitVerification(
        primaryPath: _primary!,
        secondaryPath: _secondary!,
        primaryIdType: _idType!,
        primaryIdNumber: _idNumber.text.trim(),
        primaryIdOtherName: _idOtherName.text.trim(),
        notes: _notes.text.trim(),
      );
      widget.onSubmitted();
      setState(() {
        _future = widget.repository.getVerificationRequests();
      });
      if (mounted) {
        _message(rejectedNote ?? 'Verification submitted for admin review.');
      }
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<VerificationRequest>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            onRetry: () {
              setState(() {
                _future = widget.repository.getVerificationRequests();
              });
            },
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final latest = snapshot.data!.isEmpty ? null : snapshot.data!.first;
        final locked = latest != null && latest.status != 'rejected';
        final normalizedStatus = latest?.status.trim().toLowerCase() ?? '';
        final verified =
            normalizedStatus == 'verified' || normalizedStatus == 'approved';
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            if (latest != null)
              _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: StatusBadge(
                        status: latest.status,
                        prefix: 'Status',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Submitted: ${formatLocalDateTime(latest.submittedAt)}',
                    ),
                    Text('Primary ID: ${latest.primaryName}'),
                    Text('Supporting document: ${latest.secondaryName}'),
                    if (latest.reviewNote.isNotEmpty)
                      Text('Admin note: ${latest.reviewNote}'),
                  ],
                ),
              ),
            if (locked)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: StatusCard(
                  icon: verified
                      ? Icons.verified_outlined
                      : Icons.pending_actions_outlined,
                  title: verified
                      ? "You're verified"
                      : 'Verification is under review',
                  subtitle: verified
                      ? "${latest.approvedOnSentence}Your documents were approved. There's nothing else you need to do."
                      : 'Your submission is locked while the admin reviews your documents.',
                  status: latest.status,
                ),
              )
            else ...[
              if (latest != null) ...[
                RejectedSubmissionNote(reason: latest.reviewNote),
                const SizedBox(height: 12),
              ],
              const _WorkerVerificationIntro(),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _idType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Which government ID are you uploading?',
                ),
                items: [
                  for (final option in gawagoGovernmentIdTypes)
                    DropdownMenuItem(
                      value: option.value,
                      child: Text(option.label),
                    ),
                ],
                onChanged: (value) => setState(() => _idType = value),
              ),
              if (_idType == 'other') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _idOtherName,
                  maxLength: 255,
                  decoration: const InputDecoration(
                    labelText: 'Name the ID',
                    hintText: 'e.g. PRC Professional ID',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const Key('verification-id-number'),
                controller: _idNumber,
                maxLength: 64,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'ID number',
                  hintText: 'e.g. N01-23-456789',
                  helperText:
                      'Type it exactly as printed on the ID. Only admins see it.',
                ),
              ),
              const SizedBox(height: 12),
              _WorkerVerificationPicker(
                title: 'Primary ID document',
                subtitle: 'A clear photo or scan of the ID you chose above.',
                path: _primary,
                icon: Icons.badge_outlined,
                onPick: () async {
                  final path = await _pick();
                  if (path != null) setState(() => _primary = path);
                },
              ),
              const SizedBox(height: 12),
              _WorkerVerificationPicker(
                title: 'Supporting document',
                subtitle: 'Proof of work, address, or another supporting file.',
                path: _secondary,
                icon: Icons.description_outlined,
                onPick: () async {
                  final path = await _pick();
                  if (path != null) setState(() => _secondary = path);
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _submit,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(
                    _submitting ? 'Submitting...' : 'Submit Documents',
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _WorkerVerificationIntro extends StatelessWidget {
  const _WorkerVerificationIntro();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.primary.withValues(alpha: 0.45)),
      ),
      child: const Text(
        'Submit clear documents to receive a verification badge and higher priority in smart matching.',
        style: TextStyle(color: GawaGoColors.ink, height: 1.4),
      ),
    );
  }
}

class _WorkerVerificationPicker extends StatelessWidget {
  const _WorkerVerificationPicker({
    required this.title,
    required this.subtitle,
    required this.path,
    required this.icon,
    required this.onPick,
  });

  final String title;
  final String subtitle;
  final String? path;
  final IconData icon;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final filename = path == null
        ? 'No file selected'
        : path!.split(RegExp(r'[/\\]')).last;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: GawaGoColors.leafDeep),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: GawaGoColors.textMuted)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.attach_file),
            label: const Text('Choose file'),
          ),
          const SizedBox(height: 6),
          Text(filename, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _HireRequestFact extends StatelessWidget {
  const _HireRequestFact({
    required this.label,
    required this.value,
    this.multiline = false,
  });

  final String label;
  final String value;
  final bool multiline;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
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
          const SizedBox(height: 4),
          Text(
            value.isEmpty ? 'Not available' : value,
            maxLines: multiline ? null : 2,
            overflow: multiline ? null : TextOverflow.ellipsis,
            style: const TextStyle(
              color: GawaGoColors.text,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _HireRequestReviewBox extends StatelessWidget {
  const _HireRequestReviewBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: GawaGoColors.textMuted,
          height: 1.3,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

String _scheduleLabel(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value.trim().isEmpty ? 'Schedule not set' : value;
  final local = parsed.toLocal();
  return '${_month(local.month)} ${local.day}, ${local.year} at ${_clockLabel(local)}';
}

String _jobDate(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value.trim().isEmpty ? 'Not Set' : value;
  final local = parsed.toLocal();
  return '${_month(local.month)} ${local.day}, ${local.year}';
}

String _distanceLabel(double? value) => value == null
    ? 'Distance unavailable'
    : '${value.toStringAsFixed(1)} km away';

/// The backend's distance wording ("Within 1 km", "2.0 km away") when it
/// sent one, so a job reads the same on its card, its page and the hire
/// request (mobile worker audit, 2026-11-23).
String _jobDistanceText(WorkerJob job) => job.distanceLabel.isNotEmpty
    ? job.distanceLabel
    : _distanceLabel(job.distanceKm);

String _clockLabel(DateTime value) {
  final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
  final minute = value.minute.toString().padLeft(2, '0');
  final period = value.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

String _month(int value) => const [
  '',
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
][value.clamp(1, 12)];

String _initial(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return 'H';
  return trimmed.characters.first.toUpperCase();
}

String _title(_WorkerPage page) => switch (page) {
  _WorkerPage.dashboard => 'Dashboard',
  _WorkerPage.jobs => 'Find Jobs',
  _WorkerPage.applications => 'My Applications',
  _WorkerPage.myJobs => 'My Jobs',
  _WorkerPage.myReports => 'My Complaints',
  _WorkerPage.profile => 'My Profile',
  _WorkerPage.reviews => 'Reviews & Feedback',
  _WorkerPage.notifications => 'Notifications',
  _WorkerPage.verification => 'Get Verified',
};

IconData _icon(_WorkerPage page) => switch (page) {
  _WorkerPage.dashboard => Icons.dashboard_outlined,
  _WorkerPage.jobs => Icons.search,
  _WorkerPage.applications => Icons.description_outlined,
  // The web draws My Jobs with the same page icon as My Applications.
  _WorkerPage.myJobs => Icons.description_outlined,
  _WorkerPage.myReports => Icons.flag_outlined,
  _WorkerPage.profile => Icons.person_outline,
  _WorkerPage.reviews => Icons.star_outline,
  _WorkerPage.notifications => Icons.notifications_none,
  _WorkerPage.verification => Icons.check_circle_outline,
};

String _dateValue(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

double _coordinateForApi(double value) =>
    double.parse(value.toStringAsFixed(7));

class _EmploymentHistoryTile extends StatelessWidget {
  const _EmploymentHistoryTile({required this.job});

  final WorkerJob job;

  @override
  Widget build(BuildContext context) {
    return EmploymentHistoryCard(
      title: job.title.isEmpty ? job.jobType : job.title,
      householdName: job.householdName,
      locationLabel: job.locationLabel,
      completedAt: job.completedAt,
      skillRatings: job.skillRatings,
      householdRating: job.householdRating,
    );
  }
}
