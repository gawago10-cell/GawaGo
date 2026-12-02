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
import '../../../shared/utils/signup_validation.dart';
import '../../../shared/utils/map_tile_guard.dart';
import '../../../shared/widgets/async_state.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../../../shared/widgets/change_password_dialog.dart';
import '../../../shared/widgets/rejected_submission_note.dart';
import '../../../shared/widgets/job_schedule_box.dart';
import '../../../shared/widgets/list_map_view_toggle.dart';
import '../../../shared/widgets/location_route_map.dart';
import '../../../shared/widgets/notification_badge.dart';
import '../../../shared/widgets/my_complaints_view.dart';
import '../../../shared/widgets/persistent_action_bar.dart';
import '../../../shared/widgets/ai_match_breakdown.dart';
import '../../../shared/widgets/profile_section.dart';
import '../../../shared/widgets/portfolio_pieces.dart';
import '../../../shared/widgets/profile_tabs.dart';
import '../../../shared/widgets/rate_review_dialog.dart';
import '../../../shared/widgets/rate_skills_dialog.dart';
import '../../../shared/widgets/report_issue_dialog.dart';
import '../../../shared/widgets/review_history.dart';
import '../../../shared/widgets/reason_dialog.dart';
import '../../../shared/widgets/status_card.dart';
import '../../../shared/widgets/worker_cards.dart';
import '../../chat/presentation/chat_dock.dart';
import '../../worker/data/worker_models.dart';
import '../data/household_models.dart';
import '../data/household_repository.dart';
import 'household_workers_map.dart';

enum _Page {
  dashboard,
  postJob,
  jobs,
  myReports,
  profile,
  reviews,
  verification,
  notifications,
}

class HouseholdHomeScreen extends StatefulWidget {
  const HouseholdHomeScreen({
    super.key,
    required this.onLogout,
    HouseholdRepository? repository,
  }) : repository = repository ?? const HouseholdRepository();

  final VoidCallback onLogout;
  final HouseholdRepository repository;

  @override
  State<HouseholdHomeScreen> createState() => _HouseholdHomeScreenState();
}

class _HouseholdHomeScreenState extends State<HouseholdHomeScreen>
    with WidgetsBindingObserver {
  // Read-only pages that are safe to rebuild when something new arrives;
  // forms (Post a Job, Profile, Verification) are never reset under the user.
  static const _livePages = {
    _Page.dashboard,
    _Page.jobs,
    _Page.myReports,
    _Page.notifications,
  };
  static const _pollInterval = Duration(seconds: 20);
  // Chat is the floating button over every page (ChatDock), as on the web,
  // not a Messages page.
  static const _primaryPages = [
    _Page.dashboard,
    _Page.postJob,
    _Page.jobs,
    _Page.myReports,
  ];

  // Notifications sits under ACCOUNT, after Verified, as on the web.
  static const _accountPages = [
    _Page.profile,
    _Page.verification,
    _Page.notifications,
  ];

  HouseholdRepository get _repository => widget.repository;
  final _notificationKey = GlobalKey<_NotificationsState>();
  _Page _page = _Page.dashboard;
  final Set<_Page> _visitedPages = {_Page.dashboard};
  late Future<int> _unreadCount;
  String? _verificationStatus;
  String? _verificationRequestStatus;
  Timer? _pollTimer;
  int? _lastUnread;
  final Map<_Page, int> _pageRefresh = {};

  @override
  void initState() {
    super.initState();
    _unreadCount = _loadUnreadCount();
    _unreadCount.then((count) => _lastUnread = count, onError: (_) => null);
    _loadVerificationStatus();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
    ChatDock.attach(this, 'household');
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

  String _navLabel(_Page page) => page == _Page.verification
      ? verificationNavLabel(_verificationStatus, _verificationRequestStatus)
      : _title(page);

  Future<int> _loadUnreadCount() => _repository.getUnreadNotificationCount();

  void _refreshUnreadCount() {
    setState(() {
      _unreadCount = _loadUnreadCount();
    });
  }

  Future<void> _logout() async {
    await GawaGoApi.logout();
    await SessionStorage.clear();
    widget.onLogout();
  }

  void _select(_Page page) {
    // As on the web (openHouseholdPostJob): a household that isn't verified
    // is told so and taken to Get Verified instead of the form.
    final status = _verificationStatus?.trim().toLowerCase();
    if (page == _Page.postJob && status != null && status != 'verified') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your household account must be verified before you can post a '
            'job.',
          ),
        ),
      );
      page = _Page.verification;
    }
    setState(() {
      _page = page;
      _visitedPages.add(page);
    });
  }

  // Bumps only the affected page's own key instead of a global counter that
  // used to rekey every visited page in the IndexedStack -- including ones
  // with their own unsaved local state (a Post Job draft, Find Jobs
  // filters), wiping them on any unrelated action anywhere in the app
  // (F-11). Defaults to whichever page is on screen, since _changed is
  // always called as a direct result of something the user just did there;
  // callers acting from outside the IndexedStack (a pushed detail route)
  // pass the page that actually needs to refresh.
  void _changed({_Page? page}) {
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
        actions: _page == _Page.notifications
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
                    onPressed: () => _select(_Page.notifications),
                    icon: NotificationBadge(
                      count: snapshot.data ?? 0,
                      child: const Icon(Icons.notifications_none),
                    ),
                  ),
                ),
              ],
        child: IndexedStack(
          index: _Page.values.indexOf(_page),
          children: [
            for (final page in _Page.values)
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

  Widget _buildPage(_Page page) {
    return switch (page) {
      _Page.dashboard => _Dashboard(
        repository: _repository,
        onNavigate: _select,
      ),
      _Page.postJob => _PostJob(
        repository: _repository,
        visible: _page == _Page.postJob,
        onCancel: () => _select(_Page.dashboard),
        onOpenJobs: () => _select(_Page.jobs),
        onOpenVerification: () => _select(_Page.verification),
        onCreated: _openJobMatches,
        onNetworkUncertainty: () => _select(_Page.jobs),
      ),
      _Page.jobs => _MyJobs(
        repository: _repository,
        onChanged: _changed,
        onPostNew: () => _select(_Page.postJob),
      ),
      _Page.myReports => _HouseholdMyReports(
        repository: _repository,
        onGoToDashboard: () => _select(_Page.dashboard),
        onGoToMyJobs: () => _select(_Page.jobs),
      ),
      _Page.profile => _Profile(repository: _repository, onSaved: _changed),
      _Page.reviews => ReviewHistory(
        receivedLoader: _repository.getReceivedReviews,
        givenLoader: _repository.getGivenReviews,
        receivedTitle: 'Feedback from Workers',
        givenTitle: 'Reviews You Gave Workers',
      ),
      _Page.verification => _Verification(
        repository: _repository,
        onSubmitted: _changed,
      ),
      _Page.notifications => _Notifications(
        key: _notificationKey,
        repository: _repository,
        onOpenJob: _openJob,
        onOpenMyReports: () => _select(_Page.myReports),
        onToolbarChanged: () => setState(() {}),
        onNotificationsChanged: _refreshUnreadCount,
      ),
    };
  }

  Future<void> _openJob(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _JobDetail(
          repository: _repository,
          jobId: id,
          onChanged: () => _changed(page: _Page.jobs),
        ),
      ),
    );
  }

  /// Straight from posting into AI-matched workers for the new job. Landing
  /// on My Jobs first buried the recommendations three taps deep, which is
  /// exactly when they are most useful.
  Future<void> _openJobMatches(HouseholdJob job) async {
    _changed(page: _Page.jobs);
    setState(() {
      _page = _Page.jobs;
      _visitedPages.add(_Page.jobs);
    });
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _JobMatches(
          repository: _repository,
          job: job,
          onChanged: _changed,
          onOpenJob: _openJob,
        ),
      ),
    );
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({required this.repository, required this.onNavigate});

  final HouseholdRepository repository;
  final ValueChanged<_Page> onNavigate;

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  late Future<(HouseholdProfile, List<HouseholdJob>)> _future = _load();

  Future<(HouseholdProfile, List<HouseholdJob>)> _load() async {
    final values = await Future.wait([
      widget.repository.getProfile(),
      widget.repository.getMyJobs(),
    ]);
    return (values[0] as HouseholdProfile, values[1] as List<HouseholdJob>);
  }

  void _reload() {
    // A block body, not `() => _future = _load()` -- an arrow body would
    // make the closure itself return the Future being assigned, which
    // Flutter's setState() explicitly rejects at runtime ("setState()
    // callback argument returned a Future").
    setState(() {
      _future = _load();
    });
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
  }

  Future<void> _openJobDetail(int jobId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _JobDetail(
          repository: widget.repository,
          jobId: jobId,
          onChanged: _reload,
        ),
      ),
    );
    _reload();
  }

  Future<void> _browseWorkers(HouseholdJob job) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _JobMatches(
          repository: widget.repository,
          job: job,
          onChanged: _reload,
          onOpenJob: _openJobDetail,
        ),
      ),
    );
    _reload();
  }

  final Set<int> _jobsInFlight = {};

  Future<void> _markDone(HouseholdJob job) async {
    // Claimed before the dialog: a second tap lands before the first
    // dialog covers the button and would open (and send) a second one.
    if (!_jobsInFlight.add(job.id)) return;
    try {
      final confirmed = await _confirmDialog(
        context,
        title: 'Mark this job as done?',
        message:
            "The worker will be notified and you can both leave a review. "
            "This can't be undone.",
      );
      if (!confirmed) return;
      try {
        await widget.repository.updateJobStatus(job.id, 'completed');
        _reload();
      } catch (error) {
        _showError(error);
      }
    } finally {
      _jobsInFlight.remove(job.id);
    }
  }

  Future<void> _cancelJob(HouseholdJob job) async {
    // Claimed before the dialog: a second tap lands before the first
    // dialog covers the button and would open (and send) a second one.
    if (!_jobsInFlight.add(job.id)) return;
    try {
      var reason = '';
      if (job.cancelNeedsReason || job.hiredCount > 0) {
        final answer = await showReasonDialog(
          context,
          title: 'Cancel this job?',
          message:
              "The hired worker will see your reason. This can't be undone.",
          label: 'Why are you cancelling?',
          actionLabel: 'Cancel Job',
        );
        if (answer == null || !mounted) return;
        reason = answer;
      } else {
        final confirmed = await _confirmDialog(
          context,
          title: 'Cancel this job?',
          message: "This can't be undone.",
          destructive: true,
        );
        if (!confirmed) return;
      }
      try {
        await widget.repository.updateJobStatus(
          job.id,
          'cancelled',
          reason: reason,
        );
        _reload();
      } catch (error) {
        _showError(error);
      }
    } finally {
      _jobsInFlight.remove(job.id);
    }
  }

  Future<void> _rateWorker(HouseholdJob job) async {
    final worker = _workerToReview(job);
    if (worker == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No worker is assigned to this job yet.')),
      );
      return;
    }
    final submitted = await showRateReviewDialog(
      context: context,
      workerName: worker.workerName,
      workerInitial: _initial(worker.workerName),
      workerVerified:
          worker.workerVerificationStatus.toLowerCase() == 'verified',
      onSubmit:
          ({
            required rating,
            required feedback,
            qualityOfWork,
            punctuality,
            communication,
            professionalism,
          }) => widget.repository.reviewWorker(
            job,
            worker,
            rating: rating,
            feedback: feedback,
            qualityOfWork: qualityOfWork,
            punctuality: punctuality,
            communication: communication,
            professionalism: professionalism,
          ),
    );
    if (submitted) {
      if (mounted) {
        await _offerSkillRatings(context, widget.repository, job, worker);
      }
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Review submitted.')));
      }
    }
  }

  Future<void> _viewApplicants(HouseholdJob job) {
    return showApplicantsDialog(
      context: context,
      job: job,
      repository: widget.repository,
      onChanged: _reload,
      onOpenApplicant: (application) => _openApplicantDetail(job, application),
    );
  }

  /// "View Profile" on an applicant card opens that worker's profile, not the
  /// job it was reached from -- the job is already on screen behind it.
  Future<void> _openApplicantDetail(
    HouseholdJob job,
    HouseholdApplication application,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ApplicantDetail(
          job: job,
          application: application,
          repository: widget.repository,
          onChanged: _reload,
        ),
      ),
    );
    _reload();
  }

  /// "Report" on a completed job opens the complaint form directly. The job
  /// detail screen has its own copy of this, but a household should not have
  /// to go looking for it.
  Future<void> _reportJob(HouseholdJob job) async {
    final submitted = await showReportIssueDialog(
      context: context,
      jobId: job.id,
      jobTitle: job.title,
      isHousehold: true,
      applicants: job.applications
          .map(
            (application) => ReportApplicantOption(
              workerId: application.workerId,
              label: application.workerName.isEmpty
                  ? application.workerUsername
                  : application.workerName,
            ),
          )
          .toList(),
    );
    if (!submitted || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Complaint submitted. Our admin team will review it.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(HouseholdProfile, List<HouseholdJob>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final profile = snapshot.data!.$1;
        final jobs = snapshot.data!.$2;
        // Mirrors web's inProcessHouseholdJobs/pendingHouseholdReviewJobs
        // split (AppViews.jsx): a job lives in exactly one of "in process"
        // or history, moving over the moment it's Completed or Cancelled.
        final inProcessJobs = jobs.where(_isInProgressDashboardJob).toList();
        final pendingReviewJobs = jobs
            .where(
              (job) =>
                  _normalizedJobStatus(job.status) == 'completed' &&
                  job.canReview,
            )
            .toList();
        // Sizes, colours and gaps follow the web Dashboard at phone width
        // (.household-process-topline, -section-label, -grid in main.css).
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              _HouseholdWelcomeBanner(profile: profile),
              const SizedBox(height: 4),
              ConstrainedBox(
                // The web caps this line at 46 characters (46ch).
                constraints: const BoxConstraints(maxWidth: 400),
                child: const Text(
                  'Jobs that are still in motion — waiting on applicants, '
                  'in progress, or waiting on you.',
                  style: TextStyle(
                    fontFamily: GawaGoColors.fontBody,
                    color: GawaGoColors.inkMuted,
                    fontSize: 14,
                    height: 1.5,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: () => widget.onNavigate(_Page.postJob),
                  style: FilledButton.styleFrom(
                    backgroundColor: GawaGoColors.primary,
                    foregroundColor: GawaGoColors.onPrimary,
                    // The web's 0.65rem x 1.3rem padding plus its 1px border.
                    // Standard density everywhere: a desktop browser build
                    // would otherwise shrink it to 32 px.
                    padding: const EdgeInsets.symmetric(
                      horizontal: 21.8,
                      vertical: 11.4,
                    ),
                    visualDensity: VisualDensity.standard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: GawaGoColors.fontBody,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                  child: const Text('+ Post a New Job'),
                ),
              ),
              const SizedBox(height: 32),
              _DashboardSectionLabel('In Process · ${inProcessJobs.length}'),
              const SizedBox(height: 20),
              if (inProcessJobs.isEmpty)
                _HouseholdEmptyJobsCard(
                  onTap: () => widget.onNavigate(_Page.postJob),
                )
              else
                ..._spaced([
                  for (final job in inProcessJobs)
                    _InProcessJobCard(
                      job: job,
                      onBrowseWorkers: () => _browseWorkers(job),
                      onViewApplicants: () => _viewApplicants(job),
                      onMarkDone: () => _markDone(job),
                      onCancel: () => _cancelJob(job),
                      onOpenDetails: () => _openJobDetail(job.id),
                      onViewWorker: (application) =>
                          _openApplicantDetail(job, application),
                      onReport: () => _reportJob(job),
                    ),
                ]),
              if (pendingReviewJobs.isNotEmpty) ...[
                const SizedBox(height: 32),
                _DashboardSectionLabel(
                  'Completed · ${pendingReviewJobs.length}',
                ),
                const SizedBox(height: 20),
                ..._spaced([
                  for (final job in pendingReviewJobs)
                    _PendingReviewJobCard(
                      job: job,
                      onRate: () => _rateWorker(job),
                      onReport: () => _reportJob(job),
                    ),
                ]),
              ],
            ],
          ),
        );
      },
    );
  }
}

Future<bool> _confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: GawaGoColors.danger)
              : null,
          child: const Text('Confirm'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _HouseholdWelcomeBanner extends StatelessWidget {
  const _HouseholdWelcomeBanner({required this.profile});

  final HouseholdProfile profile;

  @override
  Widget build(BuildContext context) {
    return Text(
      'Welcome, ${profile.fullName}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      // The web's 1.55rem heading with -0.01em tracking.
      style: gawagoHeading(
        fontSize: 24.8,
        height: 1.2,
      ).copyWith(letterSpacing: -0.248),
    );
  }
}

/// "IN PROCESS · 2" with a rule running to the edge, like the web's
/// .household-process-section-label and its ::after line.
class _DashboardSectionLabel extends StatelessWidget {
  const _DashboardSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontFamily: GawaGoColors.fontBody,
            color: GawaGoColors.leafText,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.25,
            height: 1.5,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: SizedBox(
            height: 1,
            child: ColoredBox(color: Color(0x1F1F2A19)),
          ),
        ),
      ],
    );
  }
}

/// Cards stacked with the web grid's 1.5rem gap, and none after the last.
List<Widget> _spaced(List<Widget> cards) => [
  for (var i = 0; i < cards.length; i++) ...[
    if (i > 0) const SizedBox(height: 24),
    cards[i],
  ],
];

enum _ProcessTone { assigned, applicants, open, expired, review }

// The Dashboard cards copy the web's .household-process-card at phone width
// (main.css, the max-width: 767px block): sizes, colours and the order of
// the parts, measured from the running website.

/// The 0.6rem gap between a card's rows, and between items side by side.
const double _processGap = 9.6;

/// The web's --gg-card-shadow, 0 10px 26px rgba(31, 42, 25, 0.12). A CSS
/// blur of 26px is a Flutter blurRadius of about 21.6.
const _processCardShadow = [
  BoxShadow(color: Color(0x1F1F2A19), blurRadius: 21.6, offset: Offset(0, 10)),
];

const _cancelInk = Color(0xFFA54F39);
const _complaintInk = Color(0xFFB0463F);
const _processNoteInk = Color(0xFF4E5A3E);
const _unavailableInk = Color(0xFF9A3412);

BoxDecoration _processCardDecoration() => BoxDecoration(
  color: GawaGoColors.surface,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: GawaGoColors.line),
  boxShadow: _processCardShadow,
);

/// Body text with the web's 1.5 line height, the leading split evenly above
/// and below the way CSS does it.
TextStyle _processText(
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

/// Two letters for an avatar, like the web's name.slice(0, 2).
String _avatarLetters(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty
      ? 'W'
      : trimmed.characters.take(2).toString().toUpperCase();
}

String _applicationWorkerName(HouseholdApplication application) =>
    application.workerName.trim().isNotEmpty
    ? application.workerName.trim()
    : application.workerUsername.trim().isNotEmpty
    ? application.workerUsername.trim()
    : 'Worker';

/// One item of a [_ProcessFlow]: how wide it starts before a row's spare
/// width is shared out -- a share of the card (CSS flex-basis 100% or 40%),
/// or the width of its own text (flex-basis auto).
class _FlowItem {
  const _FlowItem.full(this.child)
    : fraction = 1,
      text = null,
      style = null,
      extra = 0;

  const _FlowItem.half(this.child)
    : fraction = 0.4,
      text = null,
      style = null,
      extra = 0;

  const _FlowItem.text(this.child, this.text, this.style, {this.extra = 0})
    : fraction = null;

  final Widget child;
  final double? fraction;
  final String? text;
  final TextStyle? style;

  /// Icons and gaps beside [text].
  final double extra;
}

/// The web card's `flex-flow: row wrap` with every item `flex-grow: 1`:
/// items join a row while their starting widths fit, the row's spare width
/// is shared equally, and an item that doesn't fit starts the next row. So
/// two outline buttons sit side by side, an odd one fills its row, and
/// Cancel Job shares a row with File a Complaint when both fit.
class _ProcessFlow extends StatelessWidget {
  const _ProcessFlow({required this.items});

  final List<_FlowItem> items;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double startWidth(_FlowItem item) {
          if (item.fraction != null) return width * item.fraction!;
          final painter = TextPainter(
            text: TextSpan(text: item.text, style: item.style),
            textDirection: direction,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final measured = painter.width + item.extra;
          painter.dispose();
          return math.min(measured, width);
        }

        final rows = <List<(_FlowItem, double)>>[];
        var used = 0.0;
        for (final item in items) {
          final start = startWidth(item);
          if (rows.isEmpty || used + _processGap + start > width) {
            rows.add([(item, start)]);
            used = start;
          } else {
            rows.last.add((item, start));
            used += _processGap + start;
          }
        }

        final children = <Widget>[];
        for (final row in rows) {
          if (children.isNotEmpty) {
            children.add(const SizedBox(height: _processGap));
          }
          if (row.length == 1) {
            children.add(row.single.$1.child);
            continue;
          }
          final taken =
              row.fold<double>(0, (sum, entry) => sum + entry.$2) +
              _processGap * (row.length - 1);
          final share = (width - taken) / row.length;
          children.add(
            // Every item as tall as the row's tallest (CSS align-items:
            // stretch): a one-line button beside a two-line one matches it.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < row.length; i++) ...[
                    if (i > 0) const SizedBox(width: _processGap),
                    // The last one takes what is left, so rounding can never
                    // push the row past the card's edge.
                    if (i == row.length - 1)
                      Expanded(child: row[i].$1.child)
                    else
                      SizedBox(
                        width: row[i].$2 + share,
                        child: row[i].$1.child,
                      ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      },
    );
  }
}

/// The status icon, title and coloured status line at the top of a card.
class _ProcessCardTop extends StatelessWidget {
  const _ProcessCardTop({
    required this.title,
    required this.status,
    required this.tone,
    required this.icon,
  });

  final String title;
  final String status;
  final _ProcessTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground, Color dot) = switch (tone) {
      _ProcessTone.open || _ProcessTone.applicants => (
        const Color(0x2E9EBF5E),
        GawaGoColors.leafDeep,
        GawaGoColors.primary,
      ),
      _ProcessTone.assigned => (
        const Color(0x479EBF5E),
        GawaGoColors.leafDeep,
        GawaGoColors.leafDeep,
      ),
      _ProcessTone.expired => (
        const Color(0xFFF7E7CC),
        const Color(0xFF8A5A1C),
        const Color(0xFFC0772B),
      ),
      _ProcessTone.review => (
        GawaGoColors.primary,
        GawaGoColors.onPrimary,
        GawaGoColors.primary,
      ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 33.6,
          height: 33.6,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: foreground),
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
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6.4),
                  Flexible(
                    child: Text(
                      status,
                      style: _processText(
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

/// The worker row between two rules: an avatar (two letters, up to three
/// overlapping for several hires, or a dashed "?" for nobody), a name and a
/// small line under it.
class _ProcessWorkerRow extends StatelessWidget {
  const _ProcessWorkerRow({
    required this.avatarNames,
    required this.title,
    this.subtitle,
    this.unavailable = false,
  });

  /// Empty for the dashed "?" avatar.
  final List<String> avatarNames;
  final String title;
  final String? subtitle;

  /// The subtitle says the hired worker can't be reached right now.
  final bool unavailable;

  static const double _size = 34.4;

  Widget _avatar(String name, {bool ring = false}) => Container(
    width: _size,
    height: _size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: GawaGoColors.primary,
      shape: BoxShape.circle,
      // The web's 2px ring between overlapping avatars.
      boxShadow: ring
          ? const [BoxShadow(color: GawaGoColors.surface, spreadRadius: 2)]
          : null,
    ),
    child: Text(
      _avatarLetters(name),
      style: _processText(
        11.2,
        weight: FontWeight.w800,
        color: GawaGoColors.onPrimary,
        letterSpacing: 0.224,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final empty = avatarNames.isEmpty;
    final shown = avatarNames.take(3).toList();
    final Widget avatars = empty
        ? SizedBox(
            width: _size,
            height: _size,
            child: CustomPaint(
              painter: const _DashedCirclePainter(
                color: Color(0xFFB6BFA6),
                strokeWidth: 1.5,
              ),
              child: Center(
                child: Text(
                  '?',
                  style: _processText(
                    11.2,
                    weight: FontWeight.w800,
                    color: GawaGoColors.inkMuted,
                    letterSpacing: 0.224,
                  ),
                ),
              ),
            ),
          )
        : shown.length == 1
        ? _avatar(shown.single)
        : SizedBox(
            width: _size + (shown.length - 1) * (_size - 10),
            height: _size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < shown.length; i++)
                  Positioned(
                    left: i * (_size - 10),
                    child: _avatar(shown[i], ring: i > 0),
                  ),
              ],
            ),
          );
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
          avatars,
          const SizedBox(width: 8.8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: _processText(
                    13.6,
                    weight: empty ? FontWeight.w600 : FontWeight.w700,
                    color: empty ? GawaGoColors.inkMuted : GawaGoColors.ink,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: _processText(
                      11.84,
                      weight: unavailable ? FontWeight.w600 : FontWeight.w500,
                      color: unavailable
                          ? _unavailableInk
                          : GawaGoColors.inkMuted,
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

/// The web's dashed circle border (1.5px dashed) around an empty avatar.
class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    const dash = 3.0;
    const gap = 3.0;
    final count = (2 * math.pi * radius / (dash + gap)).floor();
    final step = 2 * math.pi / count;
    final sweep = step * dash / (dash + gap);
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, -math.pi / 2 + i * step, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

/// "PHP 500.00 / day · Isabang".
Widget _processMeta(HouseholdJob job) => Text(
  '${_rateLabel(job)} · '
  '${job.locationLabel.trim().isEmpty ? 'Location not set' : _barangay(job)}',
  style: _processText(13.12, color: GawaGoColors.inkMuted),
);

/// The web's .household-process-outline-cta: a leaf-green outline button.
Widget _processOutlineButton({
  Key? key,
  required String label,
  IconData? icon,
  required VoidCallback onPressed,
}) {
  final text = Text(label, textAlign: TextAlign.center);
  return OutlinedButton(
    key: key,
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      foregroundColor: GawaGoColors.leafDeep,
      backgroundColor: Colors.transparent,
      side: const BorderSide(color: GawaGoColors.primary, width: 1.5),
      // The web's 0.62rem x 0.5rem padding plus the 1.5px border.
      padding: const EdgeInsets.symmetric(horizontal: 9.5, vertical: 11.42),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: _processText(13.6, weight: FontWeight.w700),
    ),
    child: icon == null
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: GawaGoColors.leafDeep),
              const SizedBox(width: 7.2),
              Flexible(child: text),
            ],
          ),
  );
}

/// A line of guidance under a card's buttons: centred plain text on a phone.
Widget _processNote(String text) => Text(
  text,
  textAlign: TextAlign.center,
  style: _processText(13.12, color: _processNoteInk),
);

final _cancelStyle = _processText(12.48, weight: FontWeight.w700);
final _complaintStyle = _processText(12.8, weight: FontWeight.w700);

_FlowItem _cancelJobItem(VoidCallback onCancel) => _FlowItem.text(
  TextButton(
    onPressed: onCancel,
    style: TextButton.styleFrom(
      foregroundColor: _cancelInk,
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      textStyle: _cancelStyle,
    ),
    child: const Text('Cancel Job'),
  ),
  'Cancel Job',
  _cancelStyle,
);

/// "File a Complaint", flag first, starting at the left of its space.
_FlowItem _fileComplaintItem(VoidCallback onReport) => _FlowItem.text(
  TextButton(
    onPressed: onReport,
    style: TextButton.styleFrom(
      foregroundColor: _complaintInk,
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      alignment: Alignment.centerLeft,
      textStyle: _complaintStyle,
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.flag_outlined, size: 12, color: _complaintInk),
        SizedBox(width: 5.6),
        Text('File a Complaint'),
      ],
    ),
  ),
  'File a Complaint',
  _complaintStyle,
  extra: 12 + 5.6,
);

/// One "IN PROCESS" card on the household Dashboard, part for part the
/// web's (AppViews.jsx, inProcessHouseholdJobs): status, worker, rate, dates,
/// then the outline buttons in pairs, the note, and Cancel Job / File a
/// Complaint.
class _InProcessJobCard extends StatelessWidget {
  const _InProcessJobCard({
    required this.job,
    required this.onBrowseWorkers,
    required this.onViewApplicants,
    required this.onMarkDone,
    required this.onCancel,
    required this.onOpenDetails,
    required this.onViewWorker,
    required this.onReport,
  });

  final HouseholdJob job;
  final VoidCallback onBrowseWorkers;
  final VoidCallback onViewApplicants;
  final VoidCallback onMarkDone;
  final VoidCallback onCancel;

  /// Job Details, where Edit Job is. It was only reachable through Browse
  /// Workers > View Job Details; the web card has Edit Job on it (full
  /// audit, 2026-11-16).
  final VoidCallback onOpenDetails;

  /// The hired worker's profile, route and contact. The card showed their
  /// name with no way to open them; the web card has "View Worker & Route"
  /// (mobile household audit, 2026-11-23).
  final ValueChanged<HouseholdApplication> onViewWorker;

  /// The complaint form, offered once anyone has applied or been asked.
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final pendingCount = job.applications
        .where((application) => application.status == 'pending')
        .length;
    // A sent hire request is still an open thread on this job: without its
    // own state the card would claim nobody applied the moment the household
    // asked someone.
    final requestedCount = job.applications
        .where((application) => application.status == 'hire_requested')
        .length;
    final hired = job.applications
        .where(
          (application) =>
              application.status == 'hired' ||
              application.status == 'completed',
        )
        .toList();
    // The web's getAssignedWorkerForJob: the first hired or completed
    // application. A worker only asked (hire requested) isn't shown here.
    final worker = hired.firstOrNull;
    final isAssigned = worker != null;
    // A job needing several workers keeps taking applicants after its first
    // hire, so they stay visible until every opening is filled.
    final hasApplicants = pendingCount > 0;
    final awaitingReply = !hasApplicants && requestedCount > 0;
    final expired = !isAssigned && job.expiredNote.isNotEmpty;
    final hiredNames = hired.map(_applicationWorkerName).toList();

    final tone = expired
        ? _ProcessTone.expired
        : isAssigned
        ? _ProcessTone.assigned
        : hasApplicants
        ? _ProcessTone.applicants
        : awaitingReply
        ? _ProcessTone.assigned
        : _ProcessTone.open;
    final icon = isAssigned || awaitingReply
        ? Icons.access_time
        : hasApplicants
        ? Icons.people_outline
        : Icons.search;

    final statusLabel = expired
        ? 'Start date passed — nobody was hired'
        : isAssigned
        ? [
            // The backend's words: "Waiting to be marked done" once the
            // last day has passed (household dashboard audit, 2026-11-13).
            job.statusLabel.isNotEmpty ? job.statusLabel : 'In progress',
            if (job.workerSlots > 1)
              '${job.hiredCount} of ${job.workerSlots} hired',
            if (hasApplicants)
              '$pendingCount applicant${pendingCount == 1 ? '' : 's'} waiting',
            if (awaitingReply)
              '$requestedCount request${requestedCount == 1 ? '' : 's'} sent',
          ].join(' · ')
        : hasApplicants
        ? '$pendingCount applicant${pendingCount == 1 ? '' : 's'} waiting'
        : awaitingReply
        ? '$requestedCount request${requestedCount == 1 ? '' : 's'} sent — '
              'waiting for a reply'
        : 'Just posted — no applicants yet';

    final Widget workerRow;
    if (hiredNames.length > 1) {
      workerRow = _ProcessWorkerRow(
        avatarNames: hiredNames,
        title: hiredNames.join(', '),
        subtitle: '${hiredNames.length} of ${job.workerSlots} hired',
      );
    } else if (worker != null) {
      // A suspended worker's hire still stands; it read "Verified" as if
      // nothing had changed.
      final verified =
          worker.workerVerificationStatus.toLowerCase() == 'verified';
      workerRow = _ProcessWorkerRow(
        avatarNames: [_applicationWorkerName(worker)],
        title: _applicationWorkerName(worker),
        subtitle: !worker.workerAvailable
            ? 'Not available right now'
            : verified
            ? 'Verified'
            : 'Not Yet Verified',
        unavailable: !worker.workerAvailable,
      );
    } else {
      workerRow = const _ProcessWorkerRow(
        avatarNames: [],
        title: 'No worker hired yet',
      );
    }

    final hasDates =
        (job.jobStartDate ?? '').isNotEmpty ||
        (job.jobEndDate ?? '').isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _processCardDecoration(),
      child: _ProcessFlow(
        items: [
          _FlowItem.full(
            _ProcessCardTop(
              title: job.title,
              status: statusLabel,
              tone: tone,
              icon: icon,
            ),
          ),
          _FlowItem.full(workerRow),
          _FlowItem.full(_processMeta(job)),
          if (hasDates)
            _FlowItem.full(
              Padding(
                // The web box's 0.6rem bottom margin.
                padding: const EdgeInsets.only(bottom: _processGap),
                child: JobScheduleBox(
                  startDate: job.jobStartDate,
                  endDate: job.jobEndDate,
                  workingDays: job.estimatedWorkingDays,
                  finished: expired,
                ),
              ),
            ),
          // The household marks a job done (AGENTS.md I.A); the backend says
          // when that's allowed and, if not yet, why.
          if (isAssigned)
            _FlowItem.full(
              FilledButton(
                onPressed: job.canMarkDone ? onMarkDone : null,
                style: FilledButton.styleFrom(
                  backgroundColor: GawaGoColors.primary,
                  foregroundColor: GawaGoColors.onPrimary,
                  // Bootstrap fades a disabled button to 65%.
                  disabledBackgroundColor: GawaGoColors.primary.withValues(
                    alpha: 0.65,
                  ),
                  disabledForegroundColor: GawaGoColors.onPrimary.withValues(
                    alpha: 0.65,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 7,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: _processText(13.6, weight: FontWeight.w700),
                ),
                child: const Text('Mark as done'),
              ),
            ),
          // Outline buttons, two to a row. A suspended worker can't be
          // opened (the web shows the button only for a listed worker).
          if (isAssigned && worker.workerAvailable)
            _FlowItem.half(
              _processOutlineButton(
                key: const ValueKey('household-dashboard-view-worker'),
                label: 'View Worker & Route',
                onPressed: () => onViewWorker(worker),
              ),
            ),
          if (hasApplicants || awaitingReply)
            _FlowItem.half(
              _processOutlineButton(
                label: isAssigned
                    ? 'View Applicants (${hasApplicants ? pendingCount : requestedCount})'
                    : 'View Applicants',
                icon: Icons.people_outline,
                onPressed: onViewApplicants,
              ),
            ),
          // Browse Workers stays while the job is open: once anyone applied
          // or was invited it gave way to View Applicants, so there was no
          // looking for other workers (mobile household audit, 2026-11-23).
          if (!isAssigned && !expired)
            _FlowItem.half(
              _processOutlineButton(
                key: const ValueKey('household-dashboard-browse-workers'),
                label: 'Browse Workers',
                icon: Icons.search,
                onPressed: onBrowseWorkers,
              ),
            ),
          if (job.status == 'open')
            _FlowItem.half(
              _processOutlineButton(
                key: const ValueKey('household-dashboard-edit-job'),
                label: 'Edit Job',
                onPressed: onOpenDetails,
              ),
            ),
          // Notes come after the buttons.
          if (expired)
            _FlowItem.full(
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFECD2A2)),
                ),
                child: Text(
                  job.expiredNote,
                  textAlign: TextAlign.center,
                  style: _processText(13.12, color: const Color(0xFF7A5216)),
                ),
              ),
            ),
          if (isAssigned && job.markDoneNote.isNotEmpty)
            _FlowItem.full(_processNote(job.markDoneNote)),
          if (!isAssigned && !expired && pendingCount == 0)
            _FlowItem.full(
              _processNote(
                awaitingReply
                    ? 'We’ll let you know as soon as they accept or '
                          'decline.'
                    : 'We’ll notify you as soon as a worker applies.',
              ),
            ),
          if (job.canCancel) _cancelJobItem(onCancel),
          if (job.applications.isNotEmpty) _fileComplaintItem(onReport),
        ],
      ),
    );
  }
}

/// A completed job still waiting for the household's rating, under
/// "COMPLETED" on the Dashboard, part for part the web's: Rate & Review with
/// a Report button beside it. It doesn't leave My Jobs though: that page is
/// the complete record, rated or not.
class _PendingReviewJobCard extends StatelessWidget {
  const _PendingReviewJobCard({
    required this.job,
    required this.onRate,
    required this.onReport,
  });

  final HouseholdJob job;
  final VoidCallback onRate;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    // The web's getWorkerToReviewForJob: the worker still to be rated, else
    // the first hired or completed one.
    final worker =
        job.applications
            .where((application) => application.householdCanReview)
            .firstOrNull ??
        job.applications
            .where(
              (application) =>
                  application.status == 'hired' ||
                  application.status == 'completed',
            )
            .firstOrNull;
    final verified =
        (worker?.workerVerificationStatus ?? '').toLowerCase() == 'verified';
    final buttonText = _processText(13.6, weight: FontWeight.w700);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _processCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ProcessCardTop(
            title: job.title,
            status: 'Completed · Rate your worker',
            tone: _ProcessTone.review,
            icon: Icons.check,
          ),
          const SizedBox(height: _processGap),
          worker == null
              ? const _ProcessWorkerRow(
                  avatarNames: [],
                  title: 'Worker record unavailable',
                )
              : _ProcessWorkerRow(
                  avatarNames: [_applicationWorkerName(worker)],
                  title: _applicationWorkerName(worker),
                  subtitle: verified ? 'Verified' : 'Not Yet Verified',
                ),
          const SizedBox(height: _processGap),
          _processMeta(job),
          const SizedBox(height: _processGap),
          Row(
            children: [
              Expanded(
                child: Opacity(
                  // The web fades a disabled Rate & Review to 55%.
                  opacity: worker == null ? 0.55 : 1,
                  child: FilledButton(
                    onPressed: worker == null ? null : onRate,
                    style: FilledButton.styleFrom(
                      backgroundColor: GawaGoColors.primary,
                      foregroundColor: GawaGoColors.onPrimary,
                      disabledBackgroundColor: GawaGoColors.primary,
                      disabledForegroundColor: GawaGoColors.onPrimary,
                      // As tall as Report beside it, which has a border.
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14.4,
                        vertical: 10.92,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.standard,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      textStyle: buttonText,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: GawaGoColors.onPrimary,
                        ),
                        SizedBox(width: 7.2),
                        Flexible(child: Text('Rate & Review')),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _processGap),
              OutlinedButton(
                onPressed: onReport,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _cancelInk,
                  backgroundColor: const Color(0x14B5573E),
                  side: const BorderSide(color: Color(0x40B5573E)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.2,
                    vertical: 10.92,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: buttonText,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.flag_outlined, size: 14, color: _cancelInk),
                    SizedBox(width: 6.4),
                    Text('Report'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _JobStatusPill extends StatelessWidget {
  const _JobStatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'completed' => GawaGoColors.leafDeep,
      'cancelled' => GawaGoColors.textMuted,
      'assigned' || 'completion_requested' => GawaGoColors.leafDeep,
      _ => GawaGoColors.leafDeep,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        formatStatus(status),
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// The web's empty "In Process" card: one centred line with an inline
/// "Post a new job" link. It had its own Post a Job button, a second one
/// under the page's "+ Post a New Job".
class _HouseholdEmptyJobsCard extends StatefulWidget {
  const _HouseholdEmptyJobsCard({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_HouseholdEmptyJobsCard> createState() =>
      _HouseholdEmptyJobsCardState();
}

class _HouseholdEmptyJobsCardState extends State<_HouseholdEmptyJobsCard> {
  // A tappable span is announced as a link and activated by screen readers;
  // a widget inside the text was not.
  late final _link = TapGestureRecognizer()..onTap = () => widget.onTap();

  static const _text = TextStyle(
    fontFamily: GawaGoColors.fontBody,
    color: GawaGoColors.ink,
    fontSize: 16,
    height: 1.5,
    leadingDistribution: TextLeadingDistribution.even,
  );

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
        // The web's 0 8px 20px rgba(31, 42, 25, 0.08); a CSS blur of 20px is
        // a Flutter blurRadius of about 16.5.
        boxShadow: const [
          BoxShadow(
            color: Color(0x141F2A19),
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Text.rich(
        TextSpan(
          style: _text,
          children: [
            const TextSpan(text: 'No jobs in process right now. '),
            TextSpan(
              // Non-breaking spaces keep the link on one line, like the
              // web's inline button.
              text: 'Post a new job',
              recognizer: _link,
              mouseCursor: SystemMouseCursors.click,
              style: const TextStyle(
                color: GawaGoColors.leafDeep,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                decorationColor: GawaGoColors.leafDeep,
              ),
            ),
            const TextSpan(text: ' to get started.'),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

String _barangay(HouseholdJob job) {
  final label = job.locationLabel.trim();
  if (label.isEmpty) return 'Not specified';
  return label.split(',').first.trim();
}

String _profileBarangay(HouseholdProfile profile) =>
    _barangayFromText(profile.locationLabel) ?? 'Not set';

String? _barangayFromText(String value) {
  final parts = value
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);
  for (final part in parts) {
    final match = gawagoBarangays
        .where((barangay) => barangay.toLowerCase() == part.toLowerCase())
        .firstOrNull;
    if (match != null) return match;
  }
  return null;
}

String _streetFromLocation(String value) {
  final barangay = _barangayFromText(value);
  return value
      .split(',')
      .map((part) => part.trim())
      .where(
        (part) =>
            part.isNotEmpty &&
            part.toLowerCase() != barangay?.toLowerCase() &&
            part.toLowerCase() != 'tayabas city' &&
            part.toLowerCase() != 'quezon',
      )
      .join(', ');
}

String _rateLabel(HouseholdJob job) =>
    formatJobRate(job.serviceRate, job.rateTypeLabel);

String _normalizedJobStatus(String status) => status
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[_-]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ');

// Matches web's inProcessHouseholdJobs (AppViews.jsx): a job lives in
// exactly one of "in process" or history, moving over the moment it's
// Completed or Cancelled -- open jobs belong here too, not just assigned
// ones, since they still need the household's attention.
bool _isInProgressDashboardJob(HouseholdJob job) {
  final status = _normalizedJobStatus(job.status);
  return status != 'completed' && status != 'cancelled';
}

/// The worker a Rate/Review action is for: on a job with several hired
/// workers, the first one this household hasn't reviewed yet -- always taking
/// the first hired worker left the others unreviewable.
HouseholdApplication? _workerToReview(HouseholdJob job) {
  for (final application in job.applications) {
    if (application.householdCanReview) return application;
  }
  return _selectedWorker(job);
}

HouseholdApplication? _selectedWorker(HouseholdJob job) {
  for (final status in ['hired', 'completed', 'hire_requested']) {
    for (final application in job.applications) {
      if (application.status == status) return application;
    }
  }
  return null;
}

String _initial(String value) {
  final normalized = value.trim();
  return normalized.isEmpty ? 'W' : normalized.characters.first.toUpperCase();
}

String _scheduleLabel(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) return 'Not specified';
  final parsed = DateTime.tryParse(normalized);
  return parsed == null ? normalized : formatLocalDateTime(normalized);
}

String _jobScheduleDisplay(HouseholdJob job) {
  final raw = _jobScheduleRaw(job);
  final match = RegExp(
    r'(\d{4}-\d{2}-\d{2}).*?(\d{2}:\d{2})(?::\d{2})?',
  ).firstMatch(raw);
  if (match == null) return _scheduleLabel(raw);
  final dateTime = DateTime.tryParse('${match.group(1)} ${match.group(2)}:00');
  if (dateTime == null) return raw;
  return formatLocalDateTime(dateTime.toIso8601String());
}

String _jobScheduleRaw(HouseholdJob job) =>
    job.schedule.trim().isEmpty ? 'the selected schedule' : job.schedule.trim();

class _PostJob extends StatefulWidget {
  const _PostJob({
    required this.repository,
    required this.onCreated,
    required this.onCancel,
    this.onOpenJobs,
    this.onOpenVerification,
    this.onNetworkUncertainty,
    this.visible = true,
  });

  final HouseholdRepository repository;

  /// Whether the page is the one on screen. It stays alive in the
  /// IndexedStack, so its posting check is re-run each time it comes back:
  /// fetched once, it still said "Mark it as done" after the job was marked
  /// done and rated (mobile household audit, 2026-11-23).
  final bool visible;
  final ValueChanged<HouseholdJob> onCreated;
  final VoidCallback onCancel;

  /// Opens My Jobs, where a finished job's worker is rated.
  final VoidCallback? onOpenJobs;

  /// Opens Get Verified, for a household that isn't verified yet.
  final VoidCallback? onOpenVerification;

  /// Called when the connection dropped before the server confirmed, so the
  /// job may or may not exist and the household should go and look.
  final VoidCallback? onNetworkUncertainty;

  @override
  State<_PostJob> createState() => _PostJobState();
}

/// A saved location's barangay and street, read the way the web reads it
/// (locationUtils.parseLocationLabel): the city, province and country are
/// not a street.
({String? barangay, String street}) _savedJobLocation(String label) {
  final parts = label
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  for (var i = 0; i < parts.length; i++) {
    final barangay = _knownBarangay(parts[i]);
    if (barangay != null) {
      return (
        barangay: barangay,
        street: [
          for (var j = 0; j < parts.length; j++)
            if (j != i && !_isGenericAddressPart(parts[j])) parts[j],
        ].join(', '),
      );
    }
  }
  return (
    barangay: null,
    street: parts.where((part) => !_isGenericAddressPart(part)).join(', '),
  );
}

String? _knownBarangay(String value) {
  final name = value
      .trim()
      .replaceFirst(RegExp(r'^barangay\s+', caseSensitive: false), '')
      .toLowerCase();
  return gawagoBarangays
      .where((barangay) => barangay.toLowerCase() == name)
      .firstOrNull;
}

bool _isGenericAddressPart(String part) => RegExp(
  r'^(barangay\s+)?(tayabas|tayabas city|quezon|qz|philippines|poblacion)$',
  caseSensitive: false,
).hasMatch(part.trim());

/// The street the form fills in itself for a barangay, as on the web.
String _barangayStreetFiller(String barangay) =>
    'Barangay $barangay, Tayabas City';

/// Text the form wrote into the street field itself, which a new barangay
/// or pin may replace; anything else was typed and is kept (the web's
/// isAutoFilledStreetAddress).
bool _isAutoFilledStreet(String text) {
  final value = text.trim();
  return value.isEmpty ||
      _isGenericAddressPart(value) ||
      RegExp(
        r'^barangay\s+.+,\s*tayabas city$',
        caseSensitive: false,
      ).hasMatch(value) ||
      RegExp(
        r'^tayabas city coordinates\s',
        caseSensitive: false,
      ).hasMatch(value);
}

/// The barangay whose centre is nearest [point], or null without centres.
String? _nearestBarangay(LatLng point) {
  const distance = Distance();
  String? nearest;
  var best = double.infinity;
  for (final barangay in gawagoBarangays) {
    final center = barangayCenter(barangay);
    if (center == null) continue;
    final meters = distance.as(LengthUnit.Meter, point, center);
    if (meters < best) {
      best = meters;
      nearest = barangay;
    }
  }
  return nearest;
}

class _PostJobState extends State<_PostJob> {
  late Future<HouseholdProfile> _profileFuture = widget.repository.getProfile();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();
  final _rate = TextEditingController();
  final _slots = TextEditingController(text: '1');
  // The service typed when "Other" is picked; "Other" is never sent.
  final _customService = TextEditingController();
  String? _skill;
  String? _barangay;
  String _scheduleType = 'One-Time';
  String _rateType = 'Per Day';
  DateTime? _startDate;
  DateTime? _endDate;

  /// The job site on the map. Opening the page or choosing a barangay puts
  /// it at the barangay's centre as a suggestion only; posting needs a pin
  /// the household chose -- a tap on the map or their current location --
  /// as on the web (useHouseholdJobLocation.isConfirmedJobPin). It used to
  /// default to the profile's home pin, accepted without a look.
  LatLng? _pin;
  bool _pinConfirmed = false;

  /// "Pin on Map Manually" pressed: the button then reads "Tap the Map to
  /// Pin", as the web's reads "Click the Map to Pin".
  bool _manualMode = false;

  /// What the yellow note under the map says about the pin, if anything.
  String _pinNote = '';

  /// Bumped to move the map to [_mapTarget].
  int _mapMoves = 0;
  LatLng? _mapTarget;

  final List<String> _imagePaths = [];
  final Map<String, int> _imageBytes = {};
  String _imageError = '';
  String _submitError = '';
  bool _posting = false;

  /// The form takes the household's saved barangay and street each time
  /// the page opens, like the web's openHouseholdPostJob.
  bool _prefilled = false;

  // The form fields and the map, so a refused Post Job can bring the first
  // problem into view: the errors sat above the screen while the person
  // looked at the button (mobile household audit, 2026-11-23).
  final _fieldsKey = GlobalKey();
  final _mapKey = GlobalKey();

  void _showFirstError() {
    final onlyPin = _errors.keys.every((key) => key == 'pin');
    final target = (onlyPin ? _mapKey : _fieldsKey).currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  // Set when a finished hire still waits to be marked done or rated; the
  // backend refuses the post until then (2026-11-02).
  PostingStatus? _postingStatus;

  /// Set when Post Job was pressed with something missing: from then on
  /// each field shows its own problem, updating as it's fixed. It used to be
  /// one snackbar: "Complete all required job, schedule, rate, and map
  /// fields." (Post a Job audit, 2026-11-13).
  bool _showErrors = false;

  /// Typing changes the red asterisks (they show only while a field is
  /// empty) and, once Post Job was pressed, the messages under the fields.
  void _onFieldText() {
    if (mounted) setState(() {});
  }

  /// The same rules as the website (frontend/src/utils/jobFormValidation.js):
  /// the title, barangay and street are optional there too.
  Map<String, String> get _errors {
    final errors = <String, String>{};
    final skill = _skill;
    if (skill == null) {
      errors['serviceType'] = 'Choose a service type.';
    } else if (isOtherSkillChoice(skill) && _serviceType == null) {
      errors['customService'] = 'Name the service.';
    }
    final slots = int.tryParse(_slots.text.trim());
    if (slots == null || slots < 1 || slots > 50) {
      errors['slots'] = 'Enter how many workers you need, from 1 to 50.';
    }
    final rate = _rate.text.trim();
    if (rate.isEmpty) {
      errors['rate'] = "Enter the rate you'll pay.";
    } else if ((double.tryParse(rate) ?? 0) < 1) {
      errors['rate'] = 'Enter a rate of at least PHP 1.00.';
    }
    if (_startDate == null) {
      errors['startDate'] = 'Choose the day the job starts.';
    }
    if (_startDate != null &&
        _endDate != null &&
        _endDate!.isBefore(_startDate!)) {
      errors['endDate'] = "The end date can't be before the start date.";
    }
    if (_pin == null || !_pinConfirmed) {
      errors['pin'] =
          'Pin the job site: use your current location, or pin it on the map.';
    }
    return errors;
  }

  @override
  void initState() {
    super.initState();
    for (final controller in [_rate, _slots, _customService]) {
      controller.addListener(_onFieldText);
    }
    _loadPostingStatus();
  }

  void _loadPostingStatus() {
    widget.repository.getPostingStatus().then(
      (status) {
        if (mounted) setState(() => _postingStatus = status);
      },
      // The backend still refuses the post with the same message.
      onError: (_) {},
    );
  }

  @override
  void didUpdateWidget(covariant _PostJob oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) {
      _loadPostingStatus();
      // Back on the page: start again from the saved barangay and street,
      // with the pin to confirm, as the web does on every visit.
      setState(() {
        _profileFuture = widget.repository.getProfile();
        _prefilled = false;
      });
    }
  }

  bool get _postBlocked => _postingStatus?.canPost == false;

  // Mirrors the web client's JobImageUpload (maxImages=5, maxFileSize=5MB) --
  // the backend enforces neither, so without this mobile could post jobs
  // with an unbounded number of arbitrarily large images.
  static const int _maxJobImages = 5;
  static const int _maxJobImageBytes = 5 * 1024 * 1024;

  @override
  void dispose() {
    for (final controller in [_rate, _slots, _customService]) {
      controller.removeListener(_onFieldText);
    }
    _title.dispose();
    _description.dispose();
    _location.dispose();
    _rate.dispose();
    _slots.dispose();
    _customService.dispose();
    super.dispose();
  }

  /// The household's saved barangay and street, and a suggested pin at the
  /// barangay's centre (the web's openHouseholdPostJob, then
  /// syncHouseholdJobBarangayLocation with the saved street kept).
  void _prefill(HouseholdProfile profile) {
    final saved = _savedJobLocation(profile.locationLabel);
    _barangay = saved.barangay;
    _location.text = saved.street.isNotEmpty
        ? saved.street
        : saved.barangay == null
        ? ''
        : _barangayStreetFiller(saved.barangay!);
    _suggestBarangayPin();
    _prefilled = true;
  }

  void _suggestBarangayPin() {
    final barangay = _barangay;
    final center = barangayCenter(barangay);
    _pin = center;
    _pinConfirmed = false;
    _manualMode = false;
    _pinNote = center == null || barangay == null
        ? ''
        : 'The pin is at the centre of $barangay. Pin the job site on the '
              'map, or use your current location before posting.';
    if (center != null) _moveMap(center);
  }

  void _moveMap(LatLng target) {
    _mapTarget = target;
    _mapMoves++;
  }

  void _changeBarangay(String? value) {
    setState(() {
      _barangay = value;
      if (value == null) {
        _pin = null;
        _pinConfirmed = false;
        _pinNote = '';
        return;
      }
      // Keeps a street the household typed; replaces only the filler.
      if (_isAutoFilledStreet(_location.text)) {
        _location.text = _barangayStreetFiller(value);
      }
      _suggestBarangayPin();
    });
  }

  /// A spot the household chose: a tap on the map or their device's fix.
  /// The barangay follows the pin, and the street filler with it.
  void _placePin(LatLng point, {double? accuracy}) {
    final device = accuracy != null;
    final previous = _barangay;
    final pinBarangay = _nearestBarangay(point) ?? previous;
    final notes = <String>[
      if (previous != null && pinBarangay != null && previous != pinBarangay)
        'The pin is in $pinBarangay, so the barangay was changed from '
            '$previous.',
      if (device && accuracy > 150)
        "Your device's location is only accurate to about "
            '${accuracy.round()} m. Check the pin and tap the exact spot if '
            "it's off.",
    ];
    setState(() {
      _pin = point;
      _pinConfirmed = true;
      if (pinBarangay != null) {
        _barangay = pinBarangay;
        if (_isAutoFilledStreet(_location.text)) {
          _location.text = _barangayStreetFiller(pinBarangay);
        }
      }
      if (device) {
        _manualMode = false;
        _moveMap(point);
      }
      _pinNote = notes.join(' ');
    });
    _message(
      notes.isNotEmpty
          ? notes.join(' ')
          : device
          ? 'Current location pinned. Check the pin, then post the job.'
          : 'Job site pinned. Tap the map again to move it.',
    );
  }

  /// Clears everything that describes one job; the location starts again
  /// from the saved one the next time the page opens.
  void _resetJobFields() {
    setState(() {
      _showErrors = false;
      _submitError = '';
      _imageError = '';
      _title.clear();
      _description.clear();
      _rate.clear();
      _slots.text = '1';
      _customService.clear();
      _skill = null;
      _scheduleType = 'One-Time';
      _rateType = 'Per Day';
      _startDate = null;
      _endDate = null;
      _imagePaths.clear();
      _imageBytes.clear();
    });
  }

  Future<void> _pickImages() async {
    const group = XTypeGroup(
      label: 'Job reference images',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
    );
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty) return;

    final problems = <String>[];
    final accepted = <String, int>{};
    for (final file in files) {
      // XFile.length() also works in the web build, where dart:io File
      // throws.
      final bytes = await file.length();
      if (bytes > _maxJobImageBytes) {
        problems.add('${file.name}: exceeds 5.0 MB.');
      } else {
        accepted[file.path] = bytes;
      }
    }
    if (!mounted) return;

    final combined = {..._imagePaths, ...accepted.keys}.toList();
    if (combined.length > _maxJobImages) {
      problems.add('You can only upload up to $_maxJobImages images.');
      combined.removeRange(_maxJobImages, combined.length);
    }

    setState(() {
      _imageBytes.addAll(accepted);
      _imagePaths
        ..clear()
        ..addAll(combined);
      _imageError = problems.join(' ');
    });
  }

  void _moveImage(int from, int to) {
    if (to < 0 || to >= _imagePaths.length) return;
    setState(() => _imagePaths.insert(to, _imagePaths.removeAt(from)));
  }

  Future<void> _locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission was denied.');
      }
      final value = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      _placePin(
        LatLng(value.latitude, value.longitude),
        accuracy: value.accuracy,
      );
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    }
  }

  /// The service the job is for: the picked catalog skill, or the typed one
  /// when "Other" is picked. Null when nothing usable was chosen.
  String? get _serviceType {
    final skill = _skill;
    if (skill == null) return null;
    if (!isOtherSkillChoice(skill)) return skill;
    final typed = resolveWorkerSkills([gawagoOtherSkill], _customService.text);
    return typed.isEmpty ? null : typed.first;
  }

  Future<void> _submit() async {
    if (_posting) return;
    if (_errors.isNotEmpty) {
      setState(() => _showErrors = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showFirstError();
      });
      return;
    }
    final serviceType = _serviceType!;
    setState(() {
      _posting = true;
      _submitError = '';
    });
    try {
      // The title and street are optional, as on the website: a job with no
      // title is named after its service. The label is the barangay and the
      // street, as the web builds it.
      final locationLabel = [
        _barangay ?? '',
        _location.text.trim(),
      ].where((part) => part.isNotEmpty).join(', ');
      final title = _title.text.trim();
      final created = await widget.repository.createJob({
        'title': title.isEmpty ? serviceType : title,
        'job_type': serviceType,
        'required_skill': serviceType,
        'schedule_type': _scheduleType,
        'description': _description.text.trim(),
        'rate_type': switch (_rateType) {
          'Per Hour' => 'per_hour',
          'Fixed Rate' => 'fixed',
          _ => 'per_day',
        },
        'location_label': locationLabel.isEmpty
            ? 'Location not set'
            : locationLabel,
        'latitude': _coordinateForApi(_pin!.latitude),
        'longitude': _coordinateForApi(_pin!.longitude),
        'service_rate': _rate.text.trim(),
        'worker_slots': int.tryParse(_slots.text) ?? 1,
        if (_startDate != null)
          'job_start_date': _startDate!.toIso8601String().split('T').first,
        if (_endDate != null)
          'job_end_date': _endDate!.toIso8601String().split('T').first,
        // Every job starts at the 1 km radius; the household widens it
        // from Edit Job if too few workers match (2026-11-05). The dates
        // alone set how long the job runs.
        'geographic_boundary': '1km',
        'max_distance_km': 1.0,
      }, imagePaths: _imagePaths);
      // This page stays alive in the IndexedStack, so without a reset coming
      // back to it showed the last job filled in, one tap from a duplicate.
      if (mounted) _resetJobFields();
      widget.onCreated(created);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.type == ApiErrorType.network) {
        // A timeout does not mean the job was not created: the server may
        // have finished after the client gave up, and posting again would
        // create a duplicate. Send the household to their job list to check
        // rather than inviting a second submission.
        _message(
          'We lost the connection before confirming. Check My Jobs -- the '
          'job may already have been posted.',
        );
        widget.onNetworkUncertainty?.call();
      } else {
        // In the form, above the buttons, as the web shows it.
        setState(() => _submitError = friendlyApiError(error));
      }
    } catch (error) {
      if (mounted) setState(() => _submitError = friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _dateLabel(DateTime? date) => date == null
      ? 'mm/dd/yyyy'
      : '${date.month.toString().padLeft(2, '0')}/'
            '${date.day.toString().padLeft(2, '0')}/${date.year}';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HouseholdProfile>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError && !snapshot.hasData) {
          return AppErrorState(
            error: snapshot.error,
            // markNeedsBuild() alone just rebuilt against the same already-
            // failed Future -- it never actually retried the request (F-25).
            onRetry: () => setState(() {
              _profileFuture = widget.repository.getProfile();
            }),
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final profile = snapshot.data!;
        if (!_prefilled && snapshot.connectionState == ConnectionState.done) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_prefilled) setState(() => _prefill(profile));
          });
        }
        final verified =
            profile.verificationStatus.trim().toLowerCase() == 'verified';
        final underReview =
            profile.verificationRequestStatus.trim().toLowerCase() == 'pending';
        final errors = _showErrors ? _errors : const <String, String>{};
        final canPost = verified && !_postBlocked;
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: GawaGoColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: GawaGoColors.line),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x141F2A19),
                    blurRadius: 16.5,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Post a New Job',
                    style: gawagoHeading(
                      fontSize: 24.8,
                      height: 1.2,
                    ).copyWith(letterSpacing: -0.248),
                  ),
                  if (_postBlocked)
                    _PostBlockedNote(
                      heading: _postingStatus!.kind == 'rate'
                          ? 'Rate your worker first.'
                          : 'Finish your last job first.',
                      message: _postingStatus!.message,
                      action: _postingStatus!.kind == 'rate'
                          ? 'Go to My Jobs'
                          : 'Go to the job',
                      onAction: _postingStatus!.kind == 'rate'
                          ? (widget.onOpenJobs ?? widget.onCancel)
                          : widget.onCancel,
                    ),
                  if (!verified)
                    _PostBlockedNote(
                      heading: underReview
                          ? 'Your verification is being reviewed.'
                          : 'Verify your household account first.',
                      message: underReview
                          ? 'You can post a job once the admin team approves '
                                'it.'
                          : 'Only verified households can post jobs, so '
                                'workers know the job is real.',
                      action: underReview ? 'See verification' : 'Get verified',
                      onAction: widget.onOpenVerification ?? widget.onCancel,
                    ),
                  const SizedBox(height: 16),
                  KeyedSubtree(
                    key: _fieldsKey,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: _buildFields(errors),
                    ),
                  ),
                  const SizedBox(height: 24),
                  KeyedSubtree(
                    key: _mapKey,
                    child: _JobSiteMap(
                      pin: _pin,
                      confirmed: _pinConfirmed,
                      manualMode: _manualMode,
                      note: _pinNote,
                      error: errors['pin'],
                      moves: _mapMoves,
                      target: _mapTarget,
                      onTap: (point) => _placePin(point),
                      onLocate: _locate,
                      onToggleManual: () =>
                          setState(() => _manualMode = !_manualMode),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _JobImagesField(
                    paths: _imagePaths,
                    bytes: _imageBytes,
                    error: _imageError,
                    canAdd: _imagePaths.length < _maxJobImages,
                    onPick: _pickImages,
                    onMove: _moveImage,
                    onRemove: (index) => setState(() {
                      _imageBytes.remove(_imagePaths.removeAt(index));
                      _imageError = '';
                    }),
                  ),
                  const SizedBox(height: 24),
                  if (_submitError.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 17,
                        vertical: 17,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8D7DA),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFF1AEB5)),
                      ),
                      child: Text(
                        _submitError,
                        style: _jobFormText(16, color: const Color(0xFF58151C)),
                      ),
                    ),
                  if (_showErrors && _errors.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Fix the fields marked in red, then press Post Job '
                        'again.',
                        key: const Key('post-job-error-summary'),
                        style: _jobFormText(
                          14.4,
                          weight: FontWeight.w600,
                          color: const Color(0xFF9B2F22),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _jobFormButton(
                        label: _posting ? 'Posting...' : 'Post Job',
                        onPressed: _posting || !canPost ? null : _submit,
                        filled: true,
                      ),
                      const SizedBox(width: 12),
                      _jobFormButton(
                        label: 'Cancel',
                        onPressed: _posting ? null : widget.onCancel,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// The fields in the web's order at phone width; on a tablet the web's
  /// col-md pairs sit side by side.
  Widget _buildFields(Map<String, String> errors) {
    final wide = MediaQuery.sizeOf(context).width >= 768;
    final other = _skill != null && isOtherSkillChoice(_skill!);
    final service = _JobField(
      label: 'Service Type',
      required: true,
      filled: _skill != null,
      error: errors['serviceType'],
      control: _JobSelectBox(
        value: _skill,
        hint: '---Select Service---',
        items: gawagoSkills,
        invalid: errors['serviceType'] != null,
        onChanged: (value) => setState(() {
          _skill = value;
          if (value == null || !isOtherSkillChoice(value)) {
            _customService.clear();
          }
        }),
      ),
      below: [
        if (other) ...[
          const SizedBox(height: 8),
          _JobField(
            key: const ValueKey('post-job-custom-service'),
            label: 'Specify Service Type',
            block: true,
            required: true,
            filled: _customService.text.trim().isNotEmpty,
            error: errors['customService'],
            control: _JobTextBox(
              controller: _customService,
              hint: 'e.g. Pet Grooming, Massage, etc.',
              maxLength: 100,
              invalid: errors['customService'] != null,
            ),
            below: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${_customService.text.length}/100',
                  textAlign: TextAlign.right,
                  style: _jobFormText(14, color: GawaGoColors.inkMuted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
    final schedule = _JobField(
      label: 'Schedule Type',
      control: _JobSelectBox(
        value: _scheduleType,
        items: const ['One-Time', 'Part-Time', 'Full-Time'],
        onChanged: (value) =>
            setState(() => _scheduleType = value ?? _scheduleType),
      ),
    );
    final barangay = _JobField(
      label: 'Barangay',
      control: _JobSelectBox(
        value: _barangay,
        hint: '---Select Barangay---',
        items: gawagoBarangays,
        onChanged: _changeBarangay,
      ),
    );
    final street = _JobField(
      label: 'Street / House No.',
      control: _JobTextBox(controller: _location),
    );
    final workers = _JobField(
      label: 'Workers Needed',
      required: true,
      filled: _slots.text.trim().isNotEmpty,
      error: errors['slots'],
      control: _JobTextBox(
        controller: _slots,
        keyboardType: TextInputType.number,
        invalid: errors['slots'] != null,
      ),
    );
    final rate = _JobField(
      label: 'Offered Rate',
      required: true,
      filled: _rate.text.trim().isNotEmpty,
      // The web flags a rate under PHP 1 as it's typed, not only on Post.
      error:
          errors['rate'] ??
          (_rate.text.trim().isNotEmpty &&
                  (double.tryParse(_rate.text.trim()) ?? 0) < 1
              ? 'Enter a rate of at least PHP 1.00.'
              : null),
      control: _JobTextBox(
        controller: _rate,
        hint: 'e.g. 600',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        invalid:
            errors['rate'] != null ||
            (_rate.text.trim().isNotEmpty &&
                (double.tryParse(_rate.text.trim()) ?? 0) < 1),
      ),
    );
    final rateType = _JobField(
      label: 'Rate Type',
      control: _JobSelectBox(
        value: _rateType,
        items: const ['Per Day', 'Per Hour', 'Fixed Rate'],
        onChanged: (value) => setState(() => _rateType = value ?? _rateType),
      ),
    );
    final start = _JobField(
      label: 'Job Start Date',
      required: true,
      filled: _startDate != null,
      error: errors['startDate'],
      control: _JobDateBox(
        value: _dateLabel(_startDate),
        invalid: errors['startDate'] != null,
        onTap: () async {
          final value = await showDatePicker(
            context: context,
            firstDate: DateTime.now(),
            lastDate: DateTime.now().add(const Duration(days: 730)),
          );
          if (value != null) setState(() => _startDate = value);
        },
      ),
    );
    final end = _JobField(
      label: 'Job End Date',
      optional: true,
      error: errors['endDate'],
      control: _JobDateBox(
        value: _dateLabel(_endDate),
        invalid: errors['endDate'] != null,
        onTap: () async {
          final value = await showDatePicker(
            context: context,
            firstDate: _startDate ?? DateTime.now(),
            lastDate: DateTime.now().add(const Duration(days: 730)),
          );
          if (value != null) setState(() => _endDate = value);
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Fields marked '),
              TextSpan(
                text: '*',
                style: _jobFormText(
                  14,
                  weight: FontWeight.w800,
                  color: _jobFormRed,
                ),
              ),
              const TextSpan(text: ' are required.'),
            ],
          ),
          style: _jobFormText(14, color: GawaGoColors.inkMuted),
        ),
        const SizedBox(height: 4 + 16),
        _JobField(
          label: 'Job Title',
          optional: true,
          block: true,
          control: _JobTextBox(
            controller: _title,
            hint: 'e.g. House Cleaning - 3 Bedroom',
          ),
        ),
        const SizedBox(height: 16),
        if (wide)
          _JobFieldRow(fields: [service, schedule])
        else ...[
          service.asBlock(),
          const SizedBox(height: 16),
          schedule.asBlock(),
        ],
        const SizedBox(height: 16),
        _JobField(
          label: 'Job Description',
          optional: true,
          block: true,
          control: _JobTextBox(
            controller: _description,
            hint: 'Describe the job in detail...',
            lines: 3,
          ),
        ),
        const SizedBox(height: 16),
        if (wide)
          _JobFieldRow(fields: [barangay, street])
        else ...[
          barangay.asBlock(),
          const SizedBox(height: 16),
          street.asBlock(),
        ],
        const SizedBox(height: 16),
        if (wide)
          _JobFieldRow(fields: [workers, rate, rateType])
        else ...[
          workers.asBlock(),
          const SizedBox(height: 16),
          // The rate and what it's per, side by side.
          _JobFieldRow(fields: [rate, rateType]),
        ],
        const SizedBox(height: 16),
        _RateGuideHint(
          skill: other ? _customService.text : _skill,
          rateType: _rateType,
          asOnWeb: true,
        ),
        const SizedBox(height: 16),
        _JobFieldRow(fields: [start, end]),
        const SizedBox(height: 16),
        Text(
          '${describeJobSpan(_startDate, _endDate)} Matching looks for '
          'workers within 1 km of the job; you can widen this later from '
          'Edit Job.',
          key: const Key('post-job-span-hint'),
          style: _jobFormText(14, color: GawaGoColors.inkMuted),
        ),
      ],
    );
  }
}

// The Post a Job form's look, measured from the website's form at phone
// width (Bootstrap's form-control and form-select in the workspace theme).
const _jobFormRed = Color(0xFFC44747);
const _jobFormErrorInk = Color(0xFFDC3545);

/// Body text with the web's 1.5 line height, the leading split evenly above
/// and below the way CSS does it.
TextStyle _jobFormText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  String family = GawaGoColors.fontBody,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.5,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: 0,
);

/// A label as the web writes it: Space Grotesk, a red asterisk while a
/// required field is still empty, or a grey "Optional".
Widget _jobFieldLabel(
  String text, {
  bool required = false,
  bool filled = false,
  bool optional = false,
  double size = 13.12,
}) {
  final style = _jobFormText(
    size,
    weight: FontWeight.w700,
    family: GawaGoColors.fontHeading,
  );
  return Text.rich(
    TextSpan(
      text: text,
      children: [
        if (required && !filled)
          TextSpan(
            text: ' *',
            style: style.copyWith(
              fontSize: 13.12,
              fontWeight: FontWeight.w800,
              color: _jobFormRed,
            ),
          ),
        if (optional) ...[
          const TextSpan(text: '  '),
          TextSpan(
            text: 'Optional',
            style: _jobFormText(
              12.48,
              weight: FontWeight.w500,
              color: GawaGoColors.textFaint,
              family: GawaGoColors.fontHeading,
            ),
          ),
        ],
      ],
    ),
    style: style,
  );
}

/// One field: label, control, and the message under it. A [block] field
/// fills its own row and starts 4 px lower, as a full-width Bootstrap column
/// does; fields side by side are laid out by [_JobFieldRow].
class _JobField extends StatelessWidget {
  const _JobField({
    super.key,
    required this.label,
    required this.control,
    this.required = false,
    this.filled = false,
    this.optional = false,
    this.error,
    this.below = const [],
    this.block = false,
  });

  final String label;
  final Widget control;
  final bool required;
  final bool filled;
  final bool optional;
  final String? error;
  final List<Widget> below;
  final bool block;

  _JobField asBlock() => _JobField(
    key: key,
    label: label,
    control: control,
    required: required,
    filled: filled,
    optional: optional,
    error: error,
    below: below,
    block: true,
  );

  Widget get labelWidget => _jobFieldLabel(
    label,
    required: required,
    filled: filled,
    optional: optional,
  );

  /// The control and what goes under it.
  Widget get body => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      control,
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(error!, style: _jobFormText(14, color: _jobFormErrorInk)),
        ),
      ...below,
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (block) const SizedBox(height: 4),
        labelWidget,
        const SizedBox(height: 7.2),
        body,
      ],
    );
  }
}

/// Fields side by side, 16 px apart, their labels sharing a baseline row so
/// the inputs line up even when one label wraps. (On the web a message under
/// one input pushed the other one down; here the inputs stay level.)
class _JobFieldRow extends StatelessWidget {
  const _JobFieldRow({required this.fields});

  final List<_JobField> fields;

  @override
  Widget build(BuildContext context) {
    List<Widget> spaced(Widget Function(_JobField field) build) => [
      for (var i = 0; i < fields.length; i++) ...[
        if (i > 0) const SizedBox(width: 16),
        Expanded(child: build(fields[i])),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: spaced((field) => field.labelWidget),
        ),
        const SizedBox(height: 7.2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: spaced((field) => field.body),
        ),
      ],
    );
  }
}

/// The web's input box: 38 px, beige fill, 10 px corners; red with a soft
/// ring when invalid.

class _JobTextBox extends StatelessWidget {
  const _JobTextBox({
    required this.controller,
    this.hint,
    this.keyboardType,
    this.lines = 1,
    this.maxLength,
    this.invalid = false,
  });

  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final int lines;
  final int? maxLength;
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    // The box draws the fill, border and ring; the field inside is bare, so
    // its lines are the web's 24 px (16 px text at 1.5) and one line makes
    // the box 38 px, three make it 86 px.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid ? _jobFormRed : GawaGoColors.inputBorder,
        ),
        boxShadow: invalid
            ? const [BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88)]
            : null,
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        minLines: lines,
        maxLines: lines,
        maxLength: maxLength,
        style: _jobFormText(16),
        strutStyle: const StrutStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 16,
          height: 1.5,
          leadingDistribution: TextLeadingDistribution.even,
          forceStrutHeight: true,
        ),
        // Every border, fill and padding off, or the app theme's input
        // style draws a second box inside this one.
        decoration: InputDecoration(
          isCollapsed: true,
          filled: false,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          counterText: '',
          hintText: hint,
          hintStyle: _jobFormText(16, color: GawaGoColors.textFaint),
        ),
      ),
    );
  }
}

/// The web's select box. It keeps a small arrow, which the website's
/// theme dropped, so it still reads as a list on a phone.
class _JobSelectBox extends StatelessWidget {
  const _JobSelectBox({
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.invalid = false,
  });

  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;
  final String? hint;
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.only(left: 13, right: 6),
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid ? _jobFormRed : GawaGoColors.inputBorder,
        ),
        boxShadow: invalid
            ? const [BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88)]
            : null,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          isDense: true,
          menuMaxHeight: 360,
          borderRadius: BorderRadius.circular(10),
          dropdownColor: GawaGoColors.surface,
          icon: const Icon(Icons.arrow_drop_down, color: GawaGoColors.inkMuted),
          style: _jobFormText(16),
          hint: hint == null ? null : Text(hint!, style: _jobFormText(16)),
          items: items
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// The web's date input: the date (or mm/dd/yyyy) with a calendar icon.
class _JobDateBox extends StatelessWidget {
  const _JobDateBox({
    required this.value,
    required this.onTap,
    this.invalid = false,
  });

  final String value;
  final VoidCallback onTap;
  final bool invalid;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: GawaGoColors.input,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: invalid ? _jobFormRed : GawaGoColors.inputBorder,
            ),
            boxShadow: invalid
                ? const [
                    BoxShadow(color: Color(0x38C44747), spreadRadius: 2.88),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: _jobFormText(16),
                ),
              ),
              const Icon(
                Icons.calendar_today_outlined,
                size: 16,
                color: GawaGoColors.ink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A web Bootstrap button: leaf green when [filled], otherwise outlined in
/// the theme's line colour; faded to 65% when disabled, as Bootstrap does.
ButtonStyle _jobButtonStyle({
  required bool filled,
  required EdgeInsets padding,
  required Size minimumSize,
  required double fontSize,
}) {
  final foreground = filled ? GawaGoColors.onPrimary : GawaGoColors.ink;
  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => !filled
          ? Colors.transparent
          : states.contains(WidgetState.disabled)
          ? GawaGoColors.primary.withValues(alpha: 0.65)
          : GawaGoColors.primary,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? foreground.withValues(alpha: 0.65)
          : foreground,
    ),
    overlayColor: WidgetStatePropertyAll(foreground.withValues(alpha: 0.08)),
    side: WidgetStatePropertyAll(
      BorderSide(
        color: filled ? GawaGoColors.primary : GawaGoColors.lineStrong,
      ),
    ),
    padding: WidgetStatePropertyAll(padding),
    minimumSize: WidgetStatePropertyAll(minimumSize),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    elevation: const WidgetStatePropertyAll(0),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    textStyle: WidgetStatePropertyAll(
      _jobFormText(fontSize, weight: FontWeight.w700),
    ),
  );
}

/// The web's small buttons under the map and in the image box: 31 px tall,
/// 14 px bold text.
ButtonStyle _jobSmallButton({required bool filled, double paddingX = 8}) =>
    _jobButtonStyle(
      filled: filled,
      padding: EdgeInsets.symmetric(horizontal: paddingX + 1, vertical: 5),
      minimumSize: const Size(0, 31),
      fontSize: 14,
    );

/// Post Job and Cancel: at least 110 px wide and 38 px tall, as on the web.
Widget _jobFormButton({
  required String label,
  required VoidCallback? onPressed,
  bool filled = false,
}) {
  final style = _jobButtonStyle(
    filled: filled,
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
    minimumSize: const Size(110, 38),
    fontSize: 16,
  );
  final text = Text(label);
  return filled
      ? FilledButton(onPressed: onPressed, style: style, child: text)
      : OutlinedButton(onPressed: onPressed, style: style, child: text);
}

/// Why the household can't post yet, as the web's note under the title: the
/// reason in bold, what to do, and a button there.
class _PostBlockedNote extends StatelessWidget {
  const _PostBlockedNote({
    required this.heading,
    required this.message,
    required this.action,
    required this.onAction,
  });

  final String heading;
  final String message;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF7A5216);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3DF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFECD2A2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: heading,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' $message'),
              ],
            ),
            style: _jobFormText(14, color: ink),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: onAction,
            style: _jobSmallButton(filled: true),
            child: Text(action),
          ),
        ],
      ),
    );
  }
}

/// The job site map as the web shows it on a phone: the map, "Use My
/// Current Location" and "Pin on Map Manually", then a yellow note about the
/// pin. One finger scrolls the page; two move or zoom the map; a tap pins.
class _JobSiteMap extends StatefulWidget {
  const _JobSiteMap({
    required this.pin,
    required this.confirmed,
    required this.manualMode,
    required this.note,
    required this.moves,
    required this.target,
    required this.onTap,
    required this.onLocate,
    required this.onToggleManual,
    this.error,
  });

  final LatLng? pin;
  final bool confirmed;
  final bool manualMode;
  final String note;
  final String? error;

  /// Bumped by the form to move the map to [target].
  final int moves;
  final LatLng? target;
  final ValueChanged<LatLng> onTap;
  final VoidCallback onLocate;
  final VoidCallback onToggleManual;

  @override
  State<_JobSiteMap> createState() => _JobSiteMapState();
}

class _JobSiteMapState extends State<_JobSiteMap> {
  final MapController _controller = MapController();

  /// Tayabas City, framed whole when there's no pin yet.
  static const _cityCenter = LatLng(14.0253, 121.5929);

  @override
  void didUpdateWidget(covariant _JobSiteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.target;
    if (widget.moves != oldWidget.moves && target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _controller.move(target, 15);
        } catch (_) {
          // The map isn't laid out yet; it opens on the pin anyway.
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pin = widget.pin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: GawaGoColors.input,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: GawaGoColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: 460,
            child: FlutterMap(
              mapController: _controller,
              options: MapOptions(
                // At 460 px with every gesture on, a swipe over the map
                // moved it instead of the page (mobile household audit,
                // 2026-11-23), so one finger scrolls the page.
                interactionOptions: const InteractionOptions(
                  flags:
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.pinchMove |
                      InteractiveFlag.doubleTapZoom,
                ),
                initialCenter: pin ?? _cityCenter,
                initialZoom: pin == null ? 11 : 15,
                onTap: (_, point) => widget.onTap(point),
              ),
              children: [
                if (shouldLoadMapTiles) _tiles(),
                if (pin != null)
                  MarkerLayer(
                    markers: [
                      // Leaflet's blue pin, its tip on the spot.
                      Marker(
                        point: pin,
                        width: 41,
                        height: 41,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_on,
                          color: Color(0xFF2A81CB),
                          size: 41,
                        ),
                      ),
                    ],
                  ),
                if (shouldLoadMapTiles) osmAttribution(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10.4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 176),
              child: FilledButton(
                onPressed: widget.onLocate,
                style: _jobSmallButton(filled: true, paddingX: 16),
                child: Text(
                  widget.confirmed
                      ? 'Location Ready'
                      : 'Use My Current Location',
                ),
              ),
            ),
            OutlinedButton(
              onPressed: widget.onToggleManual,
              style: _jobSmallButton(filled: false),
              child: Text(
                widget.manualMode
                    ? 'Tap the Map to Pin'
                    : 'Pin on Map Manually',
              ),
            ),
          ],
        ),
        if (widget.note.isNotEmpty)
          Container(
            key: const Key('post-job-pin-note'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xF2FFF8DF),
              borderRadius: BorderRadius.circular(13.6),
              border: Border.all(color: const Color(0xF2EBD587)),
            ),
            child: Text(widget.note, style: _jobFormText(14)),
          ),
        if (widget.error != null)
          Padding(
            padding: EdgeInsets.only(
              top: widget.note.isEmpty ? 4 : 0,
              bottom: 8,
            ),
            child: Text(
              widget.error!,
              key: const Key('post-job-pin-error'),
              style: _jobFormText(14, color: _jobFormErrorInk),
            ),
          ),
      ],
    );
  }
}

/// A rounded box with a dashed outline, like the web's 2px dashed border.
class _DashedBoxPainter extends CustomPainter {
  const _DashedBoxPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final inset = strokeWidth / 2;
    final path = ui.Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            inset,
            inset,
            size.width - strokeWidth,
            size.height - strokeWidth,
          ),
          Radius.circular(radius - inset),
        ),
      );
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + dash), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBoxPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// "Reference Images", laid out as the web's JobImageUpload: a dashed box
/// with Select Images, a line on the limits, any problem, then each photo
/// with its size, move up/down and Remove. The wording is for a phone:
/// there's nothing to drag or click (mobile household audit, 2026-11-23).
class _JobImagesField extends StatelessWidget {
  const _JobImagesField({
    required this.paths,
    required this.bytes,
    required this.error,
    required this.canAdd,
    required this.onPick,
    required this.onMove,
    required this.onRemove,
  });

  final List<String> paths;
  final Map<String, int> bytes;
  final String error;
  final bool canAdd;
  final VoidCallback onPick;
  final void Function(int from, int to) onMove;
  final ValueChanged<int> onRemove;

  static String _size(int? value) {
    if (value == null || value <= 0) return '0 KB';
    if (value >= 1024 * 1024) {
      return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${math.max(1, (value / 1024).round())} KB';
  }

  @override
  Widget build(BuildContext context) {
    final hasItems = paths.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _jobFieldLabel('Reference Images', optional: true, size: 16),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0x80F1E7CC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: GawaGoColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: GawaGoColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: hasItems
                      ? const [
                          BoxShadow(
                            color: Color(0x1F5C7A34),
                            blurRadius: 16.5,
                            offset: Offset(0, 8),
                          ),
                        ]
                      : null,
                ),
                child: CustomPaint(
                  painter: _DashedBoxPainter(
                    color: hasItems
                        ? GawaGoColors.primary
                        : GawaGoColors.leafLine,
                    radius: 12,
                    strokeWidth: 2,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 110),
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Add photos of the job',
                            textAlign: TextAlign.center,
                            style: _jobFormText(16, weight: FontWeight.w600),
                          ),
                          Text(
                            'Choose them from your phone',
                            textAlign: TextAlign.center,
                            style: _jobFormText(
                              14,
                              color: GawaGoColors.inkMuted,
                            ),
                          ),
                          OutlinedButton(
                            onPressed: canAdd ? onPick : null,
                            style: _jobSmallButton(filled: false).copyWith(
                              foregroundColor: WidgetStateProperty.resolveWith(
                                (states) => GawaGoColors.leafDeep.withValues(
                                  alpha: states.contains(WidgetState.disabled)
                                      ? 0.65
                                      : 1,
                                ),
                              ),
                              side: const WidgetStatePropertyAll(
                                BorderSide(color: GawaGoColors.primary),
                              ),
                            ),
                            child: const Text('Select Images'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  hasItems
                      ? '${paths.length} of 5 images selected.'
                      : 'Add up to 5 images (JPG, PNG, WebP, HEIC). Max 5.0 '
                            'MB each.',
                  style: _jobFormText(14, color: GawaGoColors.inkMuted),
                ),
              ),
              if (error.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x387A5200)),
                  ),
                  child: Text(
                    error,
                    style: _jobFormText(16, color: const Color(0xFF7A5200)),
                  ),
                ),
              if (hasItems)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 8) / 2;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < paths.length; i++)
                          SizedBox(
                            width: width,
                            child: _JobImagePreview(
                              path: paths[i],
                              size: _size(bytes[paths[i]]),
                              first: i == 0,
                              last: i == paths.length - 1,
                              onUp: () => onMove(i, i - 1),
                              onDown: () => onMove(i, i + 1),
                              onRemove: () => onRemove(i),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One chosen photo: the picture, its size, and ↑ ↓ Remove.
class _JobImagePreview extends StatelessWidget {
  const _JobImagePreview({
    required this.path,
    required this.size,
    required this.first,
    required this.last,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final String path;
  final String size;
  final bool first;
  final bool last;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final name = path.split(RegExp(r'[/\\]')).last;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5EAF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 140,
              child: kIsWeb
                  ? Image.network(
                      path,
                      fit: BoxFit.cover,
                      semanticLabel: name,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    )
                  : Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      semanticLabel: name,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(size, style: _jobFormText(14, color: GawaGoColors.inkMuted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: first ? null : onUp,
                style: _jobSmallButton(filled: false),
                child: Text('↑', semanticsLabel: 'Move $name up'),
              ),
              OutlinedButton(
                onPressed: last ? null : onDown,
                style: _jobSmallButton(filled: false),
                child: Text('↓', semanticsLabel: 'Move $name down'),
              ),
              FilledButton(
                onPressed: onRemove,
                style: _jobSmallButton(filled: true).copyWith(
                  backgroundColor: const WidgetStatePropertyAll(
                    Color(0xFFDC3545),
                  ),
                  foregroundColor: const WidgetStatePropertyAll(Colors.white),
                  side: const WidgetStatePropertyAll(
                    BorderSide(color: Color(0xFFDC3545)),
                  ),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  textStyle: WidgetStatePropertyAll(_jobFormText(14)),
                ),
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostJobMapPanel extends StatefulWidget {
  const _PostJobMapPanel({
    required this.pin,
    required this.profilePin,
    required this.onSetPin,
    required this.onLocate,
  });

  final LatLng? pin;
  final LatLng? profilePin;
  final ValueChanged<LatLng> onSetPin;
  final VoidCallback onLocate;

  @override
  State<_PostJobMapPanel> createState() => _PostJobMapPanelState();
}

/// The household's own pin on My Profile. Post a Job has its own map
/// (_JobSiteMap), laid out like the web's.
class _PostJobMapPanelState extends State<_PostJobMapPanel> {
  final MapController _controller = MapController();

  LatLng? get pin => widget.pin;
  LatLng? get profilePin => widget.profilePin;
  ValueChanged<LatLng> get onSetPin => widget.onSetPin;
  VoidCallback get onLocate => widget.onLocate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            // Shorter, and one finger scrolls the page: at 462 px with every
            // gesture on, a swipe over the map moved it instead of the page,
            // and the form couldn't be scrolled past (mobile household audit,
            // 2026-11-23). Two fingers move or zoom the map; a tap pins.
            height: 320,
            child: FlutterMap(
              mapController: _controller,
              options: MapOptions(
                interactionOptions: const InteractionOptions(
                  flags:
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.pinchMove |
                      InteractiveFlag.doubleTapZoom,
                ),
                // Fallback is Tayabas City (the service area), the same
                // center the worker screens use -- not the whole country,
                // where a tap can't place a usable pin.
                initialCenter:
                    pin ?? profilePin ?? const LatLng(14.0253, 121.5929),
                initialZoom: pin == null && profilePin == null ? 13 : 14,
                onTap: (_, point) => onSetPin(point),
              ),
              children: [
                if (shouldLoadMapTiles) _tiles(),
                if (pin != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: pin!,
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.deepOrange,
                          size: 38,
                        ),
                      ),
                    ],
                  ),
                if (shouldLoadMapTiles) osmAttribution(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Tap the map to place the pin. Use two fingers to move or zoom it.',
          style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: onLocate,
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('Use My Current Location'),
              style: FilledButton.styleFrom(
                backgroundColor: GawaGoColors.primary,
                foregroundColor: GawaGoColors.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            OutlinedButton(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Tap the map to place a pin.')),
                );
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: GawaGoColors.ink,
                side: const BorderSide(color: GawaGoColors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Pin on Map Manually'),
            ),
            if (profilePin != null)
              OutlinedButton.icon(
                onPressed: () => onSetPin(profilePin!),
                icon: const Icon(Icons.home_work_outlined, size: 18),
                label: const Text('Use Profile Pin'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: GawaGoColors.ink,
                  side: const BorderSide(color: GawaGoColors.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _HouseholdMyReports extends StatelessWidget {
  const _HouseholdMyReports({
    required this.repository,
    required this.onGoToDashboard,
    required this.onGoToMyJobs,
  });

  final HouseholdRepository repository;
  final VoidCallback onGoToDashboard;
  final VoidCallback onGoToMyJobs;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HouseholdProfile>(
      future: repository.getProfile(),
      builder: (context, snapshot) {
        return MyComplaintsView(
          currentUsername: snapshot.data?.username,
          emptyMessage:
              'To file one, open the job on your Dashboard or in My Jobs '
              'and choose File a Complaint.',
          emptyActions: [
            ('Go to Dashboard', onGoToDashboard),
            ('Go to My Jobs', onGoToMyJobs),
          ],
        );
      },
    );
  }
}

class _MyJobs extends StatefulWidget {
  const _MyJobs({
    required this.repository,
    required this.onChanged,
    required this.onPostNew,
  });

  final HouseholdRepository repository;
  final VoidCallback onChanged;
  final VoidCallback onPostNew;

  @override
  State<_MyJobs> createState() => _MyJobsState();
}

class _MyJobsState extends State<_MyJobs> {
  String _filter = 'all';
  late Future<(List<HouseholdJob>, List<GawaGoReview>)> _future = _load();

  Future<(List<HouseholdJob>, List<GawaGoReview>)> _load() async {
    final values = await Future.wait([
      widget.repository.getMyJobs(),
      widget.repository.getGivenReviews(),
    ]);
    return (values[0] as List<HouseholdJob>, values[1] as List<GawaGoReview>);
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _openJobDetail(int jobId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _JobDetail(
          repository: widget.repository,
          jobId: jobId,
          onChanged: widget.onChanged,
        ),
      ),
    );
    widget.onChanged();
    _reload();
  }

  Future<void> _rateWorker(HouseholdJob job) async {
    final worker = _workerToReview(job);
    if (worker == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No worker is assigned to this job yet.')),
      );
      return;
    }
    final submitted = await showRateReviewDialog(
      context: context,
      workerName: worker.workerName,
      workerInitial: _initial(worker.workerName),
      workerVerified:
          worker.workerVerificationStatus.toLowerCase() == 'verified',
      onSubmit:
          ({
            required rating,
            required feedback,
            qualityOfWork,
            punctuality,
            communication,
            professionalism,
          }) => widget.repository.reviewWorker(
            job,
            worker,
            rating: rating,
            feedback: feedback,
            qualityOfWork: qualityOfWork,
            punctuality: punctuality,
            communication: communication,
            professionalism: professionalism,
          ),
    );
    if (submitted) {
      if (mounted) {
        await _offerSkillRatings(context, widget.repository, job, worker);
      }
      widget.onChanged();
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Review submitted.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<HouseholdJob>, List<GawaGoReview>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final jobs = snapshot.data!.$1;
        final givenReviews = snapshot.data!.$2;
        // Mirrors web's historyHouseholdJobs (AppViews.jsx): the complete
        // record of every finished job, rated or not -- still-active jobs
        // live on the Dashboard instead.
        final historyJobs = jobs
            .where(
              (job) =>
                  _normalizedJobStatus(job.status) == 'completed' ||
                  _normalizedJobStatus(job.status) == 'cancelled',
            )
            .toList();
        final completedJobs = historyJobs
            .where((job) => _normalizedJobStatus(job.status) == 'completed')
            .toList();
        final cancelledJobs = historyJobs
            .where((job) => _normalizedJobStatus(job.status) == 'cancelled')
            .toList();
        // Only ratings the household gave: the automatic 3.5 for a job it
        // didn't rate in time was counted as its own.
        final ratingsGiven = givenReviews
            .where((review) => !review.isAutomatic)
            .map((review) => review.rating)
            .whereType<double>()
            .toList();
        final avgRatingGiven = ratingsGiven.isEmpty
            ? null
            : ratingsGiven.reduce((a, b) => a + b) / ratingsGiven.length;
        // The backend's estimate (rate x working days x workers); adding the
        // bare rates made a five-day PHP 700-a-day job count as PHP 700.
        // Hourly jobs have none: their hours aren't recorded.
        final totalSpent = completedJobs.fold<double>(
          0,
          (sum, job) => sum + (job.estimatedValue ?? 0),
        );
        final hourlyLeftOut = completedJobs
            .where(
              (job) =>
                  job.estimatedValue == null &&
                  job.rateTypeLabel.toLowerCase().contains('hour'),
            )
            .length;
        final visible = switch (_filter) {
          'completed' => completedJobs,
          'cancelled' => cancelledJobs,
          _ => historyJobs,
        };

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              const Text(
                'My Jobs',
                style: TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  color: GawaGoColors.ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your complete job history — every completed and cancelled '
                'job in one place.',
                style: TextStyle(
                  color: GawaGoColors.textMuted,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              _HistoryStatCard(
                icon: Icons.check_circle_outline,
                iconColor: GawaGoColors.onPrimary,
                background: GawaGoColors.primary,
                value: '${completedJobs.length}',
                label: 'Jobs Completed',
              ),
              const SizedBox(height: 10),
              _HistoryStatCard(
                glyph: '₱',
                iconColor: GawaGoColors.cream,
                background: GawaGoColors.leafDeep,
                value: 'PHP ${totalSpent.toStringAsFixed(2)}',
                label: hourlyLeftOut > 0
                    ? 'Estimated Spend ($hourlyLeftOut hourly '
                          'job${hourlyLeftOut == 1 ? '' : 's'} not counted)'
                    : 'Estimated Spend',
              ),
              const SizedBox(height: 10),
              _HistoryStatCard(
                icon: Icons.star_rounded,
                iconColor: GawaGoColors.leafDeep,
                background: const Color(0x4D9EBF5E),
                value: avgRatingGiven == null
                    ? '—'
                    : avgRatingGiven.toStringAsFixed(1),
                label: 'Avg Rating Given',
              ),
              const SizedBox(height: 18),
              _MyJobsTabs(
                selected: _filter,
                allCount: historyJobs.length,
                completedCount: completedJobs.length,
                cancelledCount: cancelledJobs.length,
                onChanged: (value) => setState(() => _filter = value),
              ),
              const SizedBox(height: 14),
              if (historyJobs.isEmpty)
                _Card(
                  child: Column(
                    children: [
                      const Text(
                        'No finished jobs yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          color: GawaGoColors.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Once a job is completed or cancelled, it will show '
                        'up here. Still-active jobs live on your Dashboard.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: GawaGoColors.textMuted,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: widget.onPostNew,
                        icon: const Icon(Icons.post_add),
                        label: const Text('Post a New Job'),
                      ),
                    ],
                  ),
                )
              else if (visible.isEmpty)
                const _Card(
                  child: Text(
                    'Nothing matches this filter yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: GawaGoColors.textMuted),
                  ),
                )
              else
                ...visible.map(
                  (job) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _HistoryJobCard(
                      job: job,
                      review: givenReviews
                          .where((review) => review.jobId == job.id)
                          .firstOrNull,
                      onRate: () => _rateWorker(job),
                      onViewDetails: () => _openJobDetail(job.id),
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

class _HistoryStatCard extends StatelessWidget {
  const _HistoryStatCard({
    this.icon,
    this.glyph,
    required this.iconColor,
    required this.background,
    required this.value,
    required this.label,
  });

  // An icon, or a currency sign Material has no icon for (the peso).
  final IconData? icon;
  final String? glyph;
  final Color iconColor;
  final Color background;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: gawagoCardShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: glyph != null
                ? Text(
                    glyph!,
                    style: TextStyle(
                      fontSize: 20,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: iconColor,
                    ),
                  )
                : Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: GawaGoColors.ink,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: GawaGoColors.textMuted,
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

class _MyJobsTabs extends StatelessWidget {
  const _MyJobsTabs({
    required this.selected,
    required this.allCount,
    required this.completedCount,
    required this.cancelledCount,
    required this.onChanged,
  });

  final String selected;
  final int allCount;
  final int completedCount;
  final int cancelledCount;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.start,
      children: [
        _MyJobsTabButton(
          label: 'All Jobs',
          count: allCount,
          value: 'all',
          selected: selected == 'all',
          onChanged: onChanged,
        ),
        _MyJobsTabButton(
          label: 'Completed',
          count: completedCount,
          value: 'completed',
          selected: selected == 'completed',
          onChanged: onChanged,
        ),
        _MyJobsTabButton(
          label: 'Cancelled',
          count: cancelledCount,
          value: 'cancelled',
          selected: selected == 'cancelled',
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _MyJobsTabButton extends StatelessWidget {
  const _MyJobsTabButton({
    required this.label,
    required this.count,
    required this.value,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final int count;
  final String value;
  final bool selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: OutlinedButton(
        onPressed: () => onChanged(value),
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? GawaGoColors.ink : Colors.transparent,
          foregroundColor: selected
              ? GawaGoColors.cream
              : GawaGoColors.textMuted,
          side: BorderSide(
            color: selected ? GawaGoColors.ink : GawaGoColors.lineStrong,
            width: 1.2,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontFamily: GawaGoColors.fontBody,
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
        child: Text('$label $count'),
      ),
    );
  }
}

/// One finished-job row on My Jobs -- mirrors web's .household-history-card
/// (AppViews.jsx / main.css): a status pill, either a "no worker was hired"
/// note (cancelled) or the assigned worker's avatar/name/rating/tags plus
/// the rate and, once given, the household's own star rating.
class _HistoryJobCard extends StatelessWidget {
  const _HistoryJobCard({
    required this.job,
    required this.review,
    required this.onRate,
    required this.onViewDetails,
  });

  final HouseholdJob job;
  final GawaGoReview? review;
  final VoidCallback onRate;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final isCancelled = _normalizedJobStatus(job.status) == 'cancelled';
    final assignedApp = _selectedWorker(job);
    final workerName = assignedApp?.workerName ?? '';
    // Who was booked when the job was called off (hires stay on record).
    final bookedNames = job.applications
        .where(
          (application) =>
              application.status == 'hired' ||
              application.status == 'completed',
        )
        .map((application) => application.workerName)
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GawaGoColors.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  job.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: GawaGoColors.ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isCancelled
                      ? const Color(0xFFFBE2E2)
                      : GawaGoColors.leafTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusText(job.statusLabel, job.status),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isCancelled
                        ? GawaGoColors.danger
                        : GawaGoColors.leafDeep,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${job.jobType} · '
            '${job.locationLabel.trim().isEmpty ? "Location not set" : _barangay(job)}',
            style: const TextStyle(fontSize: 12, color: GawaGoColors.textMuted),
          ),
          if ((job.jobStartDate ?? '').isNotEmpty ||
              (job.jobEndDate ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            JobScheduleBox(
              startDate: job.jobStartDate,
              endDate: job.jobEndDate,
              workingDays: job.estimatedWorkingDays,
              finished: _normalizedJobStatus(job.status) == 'completed',
              cancelled: _normalizedJobStatus(job.status) == 'cancelled',
            ),
          ] else ...[
            const SizedBox(height: 2),
            Text(
              _jobScheduleDisplay(job),
              style: const TextStyle(
                fontSize: 12,
                color: GawaGoColors.textMuted,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (isCancelled)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: GawaGoColors.surfaceMuted,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close,
                    size: 15,
                    color: GawaGoColors.textFaint,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    // Every cancelled job said nobody was hired, even one
                    // called off after hiring (My Jobs audit, 2026-11-13).
                    children: [
                      Text(
                        bookedNames.isEmpty
                            ? 'No worker was hired'
                            : 'Cancelled after hiring ${bookedNames.join(', ')}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: GawaGoColors.ink,
                        ),
                      ),
                      Text(
                        [
                          if (bookedNames.isEmpty)
                            'Job was cancelled before a worker was hired.',
                          if (job.cancelReason.isNotEmpty)
                            'Your reason: \u201c${job.cancelReason}\u201d'
                          else if (bookedNames.isNotEmpty)
                            'No reason was recorded.',
                        ].join(' '),
                        style: const TextStyle(
                          fontSize: 12,
                          color: GawaGoColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: assignedApp != null
                      ? GawaGoColors.primary
                      : GawaGoColors.surfaceMuted,
                  child: Text(
                    assignedApp != null ? _initial(workerName) : '?',
                    style: TextStyle(
                      color: assignedApp != null
                          ? GawaGoColors.onPrimary
                          : GawaGoColors.textFaint,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              assignedApp != null
                                  ? workerName
                                  : 'Worker record unavailable',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: GawaGoColors.ink,
                              ),
                            ),
                          ),
                          if ((assignedApp?.workerVerificationStatus ?? '')
                                  .toLowerCase() ==
                              'verified') ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.check_circle,
                              size: 14,
                              color: GawaGoColors.leafDeep,
                            ),
                          ],
                        ],
                      ),
                      if (assignedApp != null)
                        Text(
                          assignedApp.workerRatingLabel,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: GawaGoColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  _rateLabel(job),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: GawaGoColors.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (review != null) ...[
              Row(
                children: [
                  ...List.generate(5, (index) {
                    final starRating = (review!.rating ?? 0).round();
                    return Icon(
                      index < starRating
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      size: 16,
                      color: const Color(0xFFE0A82E),
                    );
                  }),
                  const SizedBox(width: 6),
                  Text(
                    '${(review!.rating ?? 0).toStringAsFixed(1)}/5',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: GawaGoColors.ink,
                    ),
                  ),
                ],
              ),
              if (review!.isAutomatic) ...[
                const SizedBox(height: 4),
                const Text(
                  'Automatic rating: given because the job wasn\'t rated in time.',
                  style: TextStyle(fontSize: 12, color: GawaGoColors.textMuted),
                ),
              ],
              if (review!.feedback.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '"${review!.feedback}"',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: GawaGoColors.textMuted,
                  ),
                ),
              ],
            ],
            if (job.canReview && (review == null || review!.isAutomatic))
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onRate,
                  icon: const Icon(Icons.star_border_rounded, size: 16),
                  label: const Text('Rate Worker'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: GawaGoColors.ink,
                    side: const BorderSide(color: GawaGoColors.ink, width: 1.4),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              )
            else
              TextButton(
                onPressed: onViewDetails,
                style: TextButton.styleFrom(
                  foregroundColor: GawaGoColors.leafDeep,
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                ),
                child: const Text('View Details'),
              ),
          ],
        ],
      ),
    );
  }
}

class _JobDetail extends StatefulWidget {
  const _JobDetail({
    required this.repository,
    required this.jobId,
    required this.onChanged,
  });

  final HouseholdRepository repository;
  final int jobId;
  final VoidCallback onChanged;

  @override
  State<_JobDetail> createState() => _JobDetailState();
}

class _JobDetailState extends State<_JobDetail> {
  late Future<HouseholdJob> _future = widget.repository.getJob(widget.jobId);
  bool _busy = false;

  void _reload() => setState(() {
    _future = widget.repository.getJob(widget.jobId);
  });

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      widget.onChanged();
      _reload();
      if (mounted) _message('Action completed.');
    } catch (error) {
      if (mounted) _message(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    return AuthenticatedDetailScaffold(
      title: 'Job Details',
      child: FutureBuilder<HouseholdJob>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppErrorState(error: snapshot.error, onRetry: _reload);
          }
          if (!snapshot.hasData) return const AppLoadingState();
          final job = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              _JobDetailsSummaryCard(
                job: job,
                busy: _busy,
                // Editable until someone is hired; the empty matches screen
                // tells households to widen the radius here.
                onEdit: job.status == 'open'
                    ? () async {
                        final changes = await showDialog<Map<String, dynamic>>(
                          context: context,
                          builder: (_) => _EditJobDialog(job: job),
                        );
                        if (changes == null || changes.isEmpty) return;
                        await _run(
                          () => widget.repository.updateJob(job.id, changes),
                        );
                      }
                    : null,
                onCancel: job.canCancel
                    ? () async {
                        var reason = '';
                        if (job.cancelNeedsReason) {
                          final answer = await showReasonDialog(
                            context,
                            title: 'Cancel this job?',
                            message:
                                'The hired worker will see your reason. '
                                "This can't be undone.",
                            label: 'Why are you cancelling?',
                            actionLabel: 'Cancel Job',
                          );
                          if (answer == null || !mounted) return;
                          reason = answer;
                        } else {
                          final confirmed = await _confirmDialog(
                            context,
                            title: 'Cancel this job?',
                            message: "This can't be undone.",
                            destructive: true,
                          );
                          if (!confirmed) return;
                        }
                        await _run(
                          () => widget.repository.updateJobStatus(
                            job.id,
                            'cancelled',
                            reason: reason,
                          ),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: 26),
              _CompletionReviewPanel(
                job: job,
                busy: _busy,
                // The household marks a job done (AGENTS.md I.A); the backend
                // decides when (a hired worker, a verified household, the
                // start date reached) through can_mark_done.
                onMarkDone: job.canMarkDone
                    ? () async {
                        final confirmed = await _confirmDialog(
                          context,
                          title: 'Mark this job as done?',
                          message:
                              "The worker will be notified and you can both "
                              "leave a review. This can't be undone.",
                        );
                        if (!confirmed) return;
                        await _run(
                          () => widget.repository.updateJobStatus(
                            job.id,
                            'completed',
                          ),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: 26),
              _ApplicantsPanel(
                job: job,
                repository: widget.repository,
                onChanged: _reload,
                onOpenApplicant: (application) async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _ApplicantDetail(
                        job: job,
                        application: application,
                        repository: widget.repository,
                        onChanged: _reload,
                      ),
                    ),
                  );
                  _reload();
                },
              ),
              const SizedBox(height: 26),
              _SmartMatchedWorkersPanel(
                job: job,
                repository: widget.repository,
                onChanged: _reload,
              ),
              const SizedBox(height: 26),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () async {
                    final submitted = await showReportIssueDialog(
                      context: context,
                      jobId: job.id,
                      jobTitle: job.title,
                      isHousehold: true,
                      applicants: job.applications
                          .map(
                            (application) => ReportApplicantOption(
                              workerId: application.workerId,
                              label: application.workerName.isEmpty
                                  ? application.workerUsername
                                  : application.workerName,
                            ),
                          )
                          .toList(),
                    );
                    if (submitted && context.mounted) {
                      _message(
                        'Complaint submitted. Our admin team will review it.',
                      );
                    }
                  },
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('File a Complaint'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Edits an open job's wording, rate, dates, worker count and search
/// radius. Pops with only the fields that changed (an unchanged past start
/// date would otherwise be refused as a past date), or null on cancel.
class _EditJobDialog extends StatefulWidget {
  const _EditJobDialog({required this.job});

  final HouseholdJob job;

  @override
  State<_EditJobDialog> createState() => _EditJobDialogState();
}

class _EditJobDialogState extends State<_EditJobDialog> {
  static const _radii = ['1km', '2km', '5km', '10km', 'unlimited'];
  static const _rateTypes = ['Per Day', 'Per Hour', 'Fixed Rate'];

  late final _title = TextEditingController(text: widget.job.title);
  late final _description = TextEditingController(text: widget.job.description);
  late final _rate = TextEditingController(
    text: widget.job.serviceRate.toStringAsFixed(2),
  );
  late final _slots = TextEditingController(text: '${widget.job.workerSlots}');
  late String _rateType = _rateTypes.contains(widget.job.rateTypeLabel)
      ? widget.job.rateTypeLabel
      : 'Per Day';
  late String _radius = _radii.contains(widget.job.geographicBoundary)
      ? widget.job.geographicBoundary
      : '1km';
  late DateTime? _start = DateTime.tryParse(widget.job.jobStartDate ?? '');
  late DateTime? _end = DateTime.tryParse(widget.job.jobEndDate ?? '');
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _rate.dispose();
    _slots.dispose();
    super.dispose();
  }

  String _iso(DateTime? date) => date == null
      ? ''
      : '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String _rateTypeValue(String label) => switch (label) {
    'Per Hour' => 'per_hour',
    'Fixed Rate' => 'fixed',
    _ => 'per_day',
  };

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = start ? _start : _end;
    final first = start ? today : (_start ?? today);
    final picked = await showDatePicker(
      context: context,
      initialDate: current != null && !current.isBefore(first)
          ? current
          : first,
      firstDate: first,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      _error = null;
      if (start) {
        _start = picked;
        if (_end != null && _end!.isBefore(picked)) _end = null;
      } else {
        _end = picked;
      }
    });
  }

  void _save() {
    final job = widget.job;
    final rate = double.tryParse(_rate.text.trim());
    final slots = int.tryParse(_slots.text.trim());
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Give the job a title.');
      return;
    }
    if (rate == null || rate < 1) {
      setState(() => _error = 'Enter an offered rate of at least PHP 1.00.');
      return;
    }
    if (slots == null || slots < 1 || slots > 50) {
      setState(() => _error = 'Workers needed must be between 1 and 50.');
      return;
    }
    if (_start == null) {
      setState(() => _error = 'A job needs a start date.');
      return;
    }
    final changes = <String, dynamic>{};
    if (_title.text.trim() != job.title) changes['title'] = _title.text.trim();
    if (_description.text.trim() != job.description) {
      changes['description'] = _description.text.trim();
    }
    if ((rate - job.serviceRate).abs() > 0.001) {
      changes['service_rate'] = rate.toStringAsFixed(2);
    }
    if (_rateTypeValue(_rateType) != _rateTypeValue(job.rateTypeLabel)) {
      changes['rate_type'] = _rateTypeValue(_rateType);
    }
    if (slots != job.workerSlots) changes['worker_slots'] = slots;
    if (_iso(_start) != (job.jobStartDate ?? '')) {
      changes['job_start_date'] = _iso(_start);
    }
    if (_iso(_end) != (job.jobEndDate ?? '')) {
      changes['job_end_date'] = _end == null ? null : _iso(_end);
    }
    // Working days are no longer typed in: the dates set how long a job
    // runs. A job posted with a count drops it once its dates change to
    // include an end date, so the old count can't conflict with the new
    // schedule; without an end date the count still sets its length. Same
    // rule as the web's Edit Job.
    if (job.estimatedWorkingDays != null &&
        _end != null &&
        (changes.containsKey('job_start_date') ||
            changes.containsKey('job_end_date'))) {
      changes['estimated_working_days'] = null;
    }
    if (_radius != job.geographicBoundary) {
      changes['geographic_boundary'] = _radius;
    }
    Navigator.pop(context, changes);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit job'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Job title'),
            ),
            TextField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            TextField(
              controller: _rate,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Offered rate (PHP)',
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _rateType,
              decoration: const InputDecoration(labelText: 'Rate type'),
              items: _rateTypes
                  .map(
                    (item) => DropdownMenuItem(value: item, child: Text(item)),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _rateType = value ?? _rateType),
            ),
            TextField(
              controller: _slots,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Workers needed'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Start date'),
              trailing: Text(_start == null ? 'Pick' : _iso(_start)),
              onTap: () => _pickDate(start: true),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('End date (optional)'),
              trailing: Text(_end == null ? 'None' : _iso(_end)),
              onTap: () => _pickDate(start: false),
            ),
            DropdownButtonFormField<String>(
              key: const ValueKey('edit-job-radius'),
              initialValue: _radius,
              decoration: const InputDecoration(labelText: 'Search radius'),
              items: _radii
                  .map(
                    (item) => DropdownMenuItem(value: item, child: Text(item)),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _radius = value ?? _radius),
            ),
            const SizedBox(height: 8),
            const Text(
              "The job site can't be moved after posting.",
              style: TextStyle(fontSize: 12, color: GawaGoColors.textMuted),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: GawaGoColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save changes')),
      ],
    );
  }
}

class _JobDetailsSummaryCard extends StatelessWidget {
  const _JobDetailsSummaryCard({
    required this.job,
    required this.busy,
    required this.onCancel,
    this.onEdit,
  });

  final HouseholdJob job;
  final bool busy;
  final VoidCallback? onCancel;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                job.title.toUpperCase(),
                style: const TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  color: GawaGoColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              _JobStatusPill(status: job.status),
            ],
          ),
          const SizedBox(height: 16),
          _LargeDetailBox(label: 'Service Type', value: job.jobType),
          _LargeDetailBox(label: 'Location', value: _barangay(job)),
          _LargeDetailBox(label: 'Offered Rate', value: _rateLabel(job)),
          _LargeDetailBox(label: 'Schedule', value: _jobScheduleDisplay(job)),
          if (job.jobStartDate != null || job.jobEndDate != null)
            _LargeDetailBox(
              label: 'Job Period',
              value: formatJobPeriod(job.jobStartDate, job.jobEndDate),
            ),
          if (job.estimatedWorkingDays != null)
            _LargeDetailBox(
              label: 'Estimated Working Days',
              value: '${job.estimatedWorkingDays}',
            ),
          _LargeDetailBox(
            label: 'Search Radius',
            value: job.geographicBoundary,
          ),
          _LargeDetailBox(
            label: 'Workers Needed',
            value: '${job.workerSlots} worker(s)',
          ),
          _LargeDetailBox(
            label: 'Hiring Status',
            value: '${job.hiredCount}/${job.workerSlots} Hired',
          ),
          if (onEdit != null) ...[
            OutlinedButton.icon(
              key: const ValueKey('household-edit-job'),
              onPressed: busy ? null : onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit Job'),
            ),
            const SizedBox(height: 10),
          ],
          if (onCancel != null)
            OutlinedButton(
              onPressed: busy ? null : onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF2E45),
                side: const BorderSide(color: Color(0xFFFF2E45)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0,
                ),
              ),
              child: const Text('Cancel Job'),
            ),
        ],
      ),
    );
  }
}

/// After a review is saved, offers the optional per-skill ratings the web
/// shows. A failure to load the worker's skills is not worth interrupting the
/// flow for -- the review itself is already in -- so it just skips.
Future<void> _offerSkillRatings(
  BuildContext context,
  HouseholdRepository repository,
  HouseholdJob job,
  HouseholdApplication application,
) async {
  final List<RatableSkill> skills;
  // The job's own skill is always rateable, even if the worker never listed
  // it -- otherwise the household can't rate the very work it hired them for
  // (the web client offers it too). It has no portfolio id yet, so it rides
  // on a placeholder id and is sent by name.
  const unlistedJobSkillId = -1;
  final unlistedSkillNames = <int, String>{};
  try {
    final portfolio = await repository.getWorkerPortfolio(application.workerId);
    skills = [
      for (final skill in portfolio.skills)
        RatableSkill(id: skill.id, name: skill.skillName),
    ];
    final jobSkill = job.requiredSkill.trim();
    final listed = skills.any(
      (skill) => skill.name.toLowerCase() == jobSkill.toLowerCase(),
    );
    if (jobSkill.isNotEmpty && !listed) {
      skills.add(RatableSkill(id: unlistedJobSkillId, name: jobSkill));
      unlistedSkillNames[unlistedJobSkillId] = jobSkill;
    }
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  final saved = await showRateSkillsDialog(
    context: context,
    workerName: application.workerName,
    skills: skills,
    onSubmit: (ratings) => repository.rateSkills(
      job,
      ratings,
      workerId: application.workerId,
      unlistedSkillNames: unlistedSkillNames,
    ),
  );
  if (saved && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Skill ratings saved.')));
  }
}

class _CompletionReviewPanel extends StatelessWidget {
  const _CompletionReviewPanel({
    required this.job,
    required this.busy,
    required this.onMarkDone,
  });

  final HouseholdJob job;
  final bool busy;
  final VoidCallback? onMarkDone;

  @override
  Widget build(BuildContext context) {
    final worker = _selectedWorker(job);
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(bottom: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Text(
              'Completion & Review',
              style: gawagoHeading(fontSize: 18),
            ),
          ),
          const SizedBox(height: 14),
          _ServiceReviewCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.title,
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    color: GawaGoColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 12),
                const _SmallLabel('Worker'),
                Text(
                  worker?.workerName ?? 'No worker selected',
                  style: const TextStyle(
                    color: GawaGoColors.textMuted,
                    fontSize: 15,
                    height: 1.4,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 12),
                const _SmallLabel('Status'),
                Text(
                  statusText(job.statusLabel, job.status),
                  style: const TextStyle(
                    color: GawaGoColors.textMuted,
                    fontSize: 15,
                    letterSpacing: 0,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (worker == null)
            _WarningBox(
              message:
                  'No worker is assigned yet, so completion controls are not available.',
            )
          else if (job.markDoneNote.isNotEmpty)
            _WarningBox(message: job.markDoneNote),
          const SizedBox(height: 14),
          const Divider(color: GawaGoColors.border),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : onMarkDone,
            style: FilledButton.styleFrom(
              backgroundColor: onMarkDone == null
                  ? GawaGoColors.textFaint
                  : GawaGoColors.primary,
              foregroundColor: GawaGoColors.onPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 14,
                letterSpacing: 0,
              ),
            ),
            child: Text(busy ? 'Saving...' : 'Mark as done'),
          ),
        ],
      ),
    );
  }
}

class _ApplicantsPanel extends StatelessWidget {
  const _ApplicantsPanel({
    required this.job,
    required this.repository,
    required this.onOpenApplicant,
    required this.onChanged,
  });

  final HouseholdJob job;
  final HouseholdRepository repository;
  final ValueChanged<HouseholdApplication> onOpenApplicant;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final applicants = _visibleApplicants(job);
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Applicants',
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Workers who submitted an application for this job.',
            style: TextStyle(
              color: GawaGoColors.ink,
              fontSize: 13,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 16),
          if (applicants.isEmpty)
            const _DashedEmptyBox(message: 'No worker applications yet.')
          else
            ...applicants.map(
              (application) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildApplicantCard(
                  context: context,
                  job: job,
                  repository: repository,
                  application: application,
                  topMatchId: _topApplicantId(applicants),
                  onOpenApplicant: onOpenApplicant,
                  onChanged: onChanged,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The "Applicants" modal the dashboard opens: every worker waiting on a
/// response for one job, with the three responses on each card.
Future<void> showApplicantsDialog({
  required BuildContext context,
  required HouseholdJob job,
  required HouseholdRepository repository,
  required ValueChanged<HouseholdApplication> onOpenApplicant,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) {
      final applicants = _visibleApplicants(job);
      final topMatchId = _topApplicantId(applicants);
      return Dialog(
        backgroundColor: GawaGoColors.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
              color: GawaGoColors.deepGreen,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'APPLICANTS',
                          style: TextStyle(
                            color: GawaGoColors.primaryLight,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          job.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: GawaGoColors.fontHeading,
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${applicants.length} applicant'
                          '${applicants.length == 1 ? '' : 's'} waiting · '
                          'review and respond below',
                          style: const TextStyle(
                            color: GawaGoColors.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            if (applicants.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                color: GawaGoColors.cream,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: applicants
                      .map(
                        (application) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            WorkerPhoto(
                              photoUrl: application.workerProfilePhotoUrl,
                              name: application.workerName,
                              size: 26,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              application.workerName.split(' ').first,
                              style: const TextStyle(
                                color: GawaGoColors.textMuted,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
            Flexible(
              child: applicants.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'No workers have applied to this job yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: GawaGoColors.textMuted),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(14),
                      itemCount: applicants.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => _buildApplicantCard(
                        context: context,
                        job: job,
                        repository: repository,
                        application: applicants[index],
                        topMatchId: topMatchId,
                        onOpenApplicant: (application) {
                          Navigator.of(context).pop();
                          onOpenApplicant(application);
                        },
                        onChanged: () {
                          Navigator.of(context).pop();
                          onChanged();
                        },
                      ),
                    ),
            ),
            const Divider(height: 1, color: GawaGoColors.border),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: GawaGoColors.textMuted,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    },
  );
}

/// Rejected/closed applications are history, not something the household
/// still has to respond to, so the applicant lists leave them out.
List<HouseholdApplication> _visibleApplicants(HouseholdJob job) => job
    .applications
    .where(
      (application) =>
          application.status.toLowerCase() != 'rejected' &&
          application.status.toLowerCase() != 'closed' &&
          application.status.toLowerCase() != 'withdrawn',
    )
    .toList();

/// Only badge a "Top match" when there is something to compare against.
int? _topApplicantId(List<HouseholdApplication> applicants) {
  final scored = applicants
      .where((application) => (application.workerMatchScore ?? 0) > 0)
      .toList();
  if (scored.length < 2) return null;
  scored.sort(
    (a, b) => (b.workerMatchScore ?? 0).compareTo(a.workerMatchScore ?? 0),
  );
  return scored.first.id;
}

Widget _buildApplicantCard({
  required BuildContext context,
  required HouseholdJob job,
  required HouseholdRepository repository,
  required HouseholdApplication application,
  required int? topMatchId,
  required ValueChanged<HouseholdApplication> onOpenApplicant,
  required VoidCallback onChanged,
}) {
  final status = application.status.trim().toLowerCase();
  final settled =
      status == 'hired' || status == 'completed' || status == 'hire_requested';
  final unavailable = !settled && !application.workerAvailable;

  Future<void> respond(String next) async {
    try {
      await repository.setApplicationStatus(application.id, next);
      onChanged();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              next == 'rejected'
                  ? status == 'hire_requested'
                        ? 'Invitation withdrawn. ${application.workerName} has been told.'
                        : 'Application declined.'
                  : '${application.workerName} is hired. The job is now in progress.',
            ),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    }
  }

  return ApplicantCard(
    name: application.workerName,
    locationLabel: application.locationLabel,
    photoUrl: application.workerProfilePhotoUrl,
    verified: application.workerVerificationStatus.toLowerCase() == 'verified',
    matchScore: application.workerMatchScore,
    ratingLabel: application.workerRatingLabel,
    ratingCount: application.workerRatingCount,
    rateLabel: _shortRate(application.workerRateLabel),
    completedJobs: application.workerCompletedJobs,
    skills: application.workerSkills,
    bio: application.workerBio,
    appliedAgo: formatTimeAgo(application.appliedAt),
    invited: application.invited || status == 'hire_requested',
    // A request still waiting can be taken back, as on the website; the
    // app had no way to (mobile household audit, 2026-11-23).
    onWithdrawInvite: status == 'hire_requested'
        ? () async {
            final confirmed = await _confirmDialog(
              context,
              title: 'Withdraw your invitation to ${application.workerName}?',
              message: "They're told you withdrew it. This can't be undone.",
              destructive: true,
            );
            if (confirmed) await respond('rejected');
          }
        : null,
    isTopMatch: topMatchId != null && topMatchId == application.id,
    statusLabel: unavailable
        ? 'Not available right now'
        : settled
        ? (application.statusLabel.isNotEmpty
              ? application.statusLabel
              : applicationStatusLabel(application.status))
        : null,
    onDecline: () async {
      final confirmed = await _confirmDialog(
        context,
        title: 'Decline this application?',
        message: "This can't be undone.",
        destructive: true,
      );
      if (confirmed) await respond('rejected');
    },
    onViewProfile: () => onOpenApplicant(application),
    // Applying is consent, so accepting an applicant hires them outright,
    // as on the website; only invited workers get a request to confirm.
    onAccept: () async {
      final confirmed = await _confirmDialog(
        context,
        title: 'Accept ${application.workerName}?',
        message: 'They will be hired and the job moves to In progress.',
      );
      if (confirmed) await respond('hired');
    },
  );
}

class _SmartMatchedWorkersPanel extends StatelessWidget {
  const _SmartMatchedWorkersPanel({
    required this.job,
    required this.repository,
    required this.onChanged,
  });

  final HouseholdJob job;
  final HouseholdRepository repository;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Smart Matched Workers',
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Suggested workers ranked by skill, verification status, distance, ratings, and service rate.',
            style: TextStyle(
              color: GawaGoColors.ink,
              fontSize: 13,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 16),
          FutureBuilder<List<RecommendedWorker>>(
            future: repository.getRecommendedWorkers(job.id),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return AppErrorState(
                  error: snapshot.error,
                  onRetry: () => (context as Element).markNeedsBuild(),
                );
              }
              if (!snapshot.hasData) return const AppLoadingState();
              final workers = snapshot.data!;
              if (workers.isEmpty) {
                return const _DashedEmptyBox(
                  message:
                      'No recommended workers are available yet. Check again after workers add skills, verification, or location details.',
                );
              }
              return Column(
                children: workers
                    .map(
                      (worker) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: WorkerMatchCard(
                          name: worker.displayName,
                          locationLabel: worker.locationLabel,
                          photoUrl: worker.profilePhotoUrl,
                          verified:
                              worker.verificationStatus.toLowerCase() ==
                              'verified',
                          matchScore: worker.aiScore,
                          ratingLabel: worker.ratingLabel,
                          ratingCount: worker.ratingCount,
                          distanceLabel: worker.distanceLabel,
                          completedJobs: worker.completedJobs,
                          rateLabel: _shortRate(worker.displayRate),
                          skills: worker.skills,
                          bio: worker.bio,
                          // Smart Matching order; it has no AI score.
                          showScore: false,
                          requestSent:
                              _applicationForWorker(
                                job,
                                worker,
                              )?.status.toLowerCase() ==
                              'hire_requested',
                          requestBlockedLabel: _inviteBlockedLabel(job, worker),
                          onViewProfile: () => _showWorkerMatchProfile(
                            context,
                            repository: repository,
                            job: job,
                            worker: worker,
                            onChanged: onChanged,
                          ),
                          onSendRequest: () => _hireRecommendedWorker(
                            context: context,
                            repository: repository,
                            job: job,
                            worker: worker,
                            onChanged: onChanged,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: child,
    );
  }
}

class _LargeDetailBox extends StatelessWidget {
  const _LargeDetailBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SmallLabel(label),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallLabel extends StatelessWidget {
  const _SmallLabel(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    return Text(
      value,
      style: const TextStyle(
        color: GawaGoColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w900,
        letterSpacing: 0,
      ),
    );
  }
}

class _WarningBox extends StatelessWidget {
  const _WarningBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFFC04D)),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: Color(0xFF8A5B00),
          fontSize: 13,
          height: 1.35,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _DashedEmptyBox extends StatelessWidget {
  const _DashedEmptyBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      alignment: Alignment.center,
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: GawaGoColors.textMuted,
          fontSize: 14,
          height: 1.35,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// A match card's "View Profile" opens the same household-facing profile an
/// applicant gets, so a worker looks the same however the household reached
/// them.
Future<void> _showWorkerMatchProfile(
  BuildContext context, {
  required HouseholdRepository repository,
  required HouseholdJob job,
  required RecommendedWorker worker,
  required VoidCallback onChanged,
  ValueChanged<int>? onRequestSent,
}) {
  final requested = _applicationForWorker(
    job,
    worker,
  )?.status.trim().toLowerCase();
  // The same rule as the list's button: hired, already asked, withdrew,
  // declined or closed, or not verified. The profile offered "Send Hire
  // Request" to a worker the list showed as Not Available, and the server
  // refused it (mobile household audit, 2026-11-23).
  final blocked = _inviteBlockedLabel(job, worker);
  final unverified = blocked == 'Not Verified Yet';
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => _WorkerProfileScreen(
        subject: _WorkerProfileSubject.fromRecommendation(worker),
        repository: repository,
        hireEnabled: blocked == null,
        hireLocked: unverified,
        // A worker who applied is hired outright; anyone else is sent a
        // request to confirm, and the button says so. "Hire Ben" read as if
        // it hired them (mobile household audit, 2026-11-23).
        hireLabel:
            blocked ?? (requested == 'pending' ? null : 'Send Hire Request'),
        doneLabel: requested == 'pending' ? 'Hired' : 'Request Sent',
        matchBreakdown: AiMatchBreakdown(
          skillContribution: worker.skillContribution,
          proximityContribution: worker.proximityContribution,
          skillSimilarity: worker.skillSimilarity,
          distanceKm: worker.distanceKm,
          exactSkillMatch: worker.exactSkillMatch,
        ),
        onHire: () {},
        onHireAsync: () async {
          final sent = await _hireRecommendedWorker(
            context: context,
            repository: repository,
            job: job,
            worker: worker,
            onChanged: onChanged,
          );
          if (sent) onRequestSent?.call(worker.id);
          return sent;
        },
      ),
    ),
  );
}

class _CompactProfileFact extends StatelessWidget {
  const _CompactProfileFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
              color: GawaGoColors.ink,
              fontSize: 13,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value.isEmpty ? 'Not available' : value,
            style: const TextStyle(
              color: GawaGoColors.textMuted,
              fontSize: 15,
              height: 1.25,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

class _ApplicantFeedbackItem extends StatelessWidget {
  const _ApplicantFeedbackItem({required this.review});

  final GawaGoReview review;

  @override
  Widget build(BuildContext context) {
    final rating = review.rating == null
        ? ''
        : '${review.rating!.toStringAsFixed(1)} / 5';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rating.isNotEmpty)
            Text(
              rating,
              style: const TextStyle(
                color: GawaGoColors.leafDeep,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          if (review.feedback.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              review.feedback,
              style: const TextStyle(
                color: GawaGoColors.ink,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          if (review.jobTitle.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              review.jobTitle,
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ServiceReviewCard extends StatelessWidget {
  const _ServiceReviewCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: child,
    );
  }
}

class _ApplicantDetail extends StatefulWidget {
  const _ApplicantDetail({
    required this.job,
    required this.application,
    required this.repository,
    required this.onChanged,
  });

  final HouseholdJob job;
  final HouseholdApplication application;
  final HouseholdRepository repository;
  final VoidCallback onChanged;

  @override
  State<_ApplicantDetail> createState() => _ApplicantDetailState();
}

class _ApplicantDetailState extends State<_ApplicantDetail> {
  bool _busy = false;

  HouseholdJob get job => widget.job;
  HouseholdApplication get application => widget.application;
  HouseholdRepository get repository => widget.repository;

  Future<void> _action(BuildContext context, String status) async {
    if (_busy) return;
    final isHire = status == 'hired';
    final confirmed = await _confirmDialog(
      context,
      title: isHire ? 'Hire this worker?' : 'Reject this application?',
      message: isHire
          ? '${application.workerName.isEmpty ? application.workerUsername : application.workerName} will be hired for this job.'
          : "This can't be undone.",
      destructive: !isHire,
    );
    if (!confirmed || !context.mounted) return;
    setState(() => _busy = true);
    try {
      await repository.setApplicationStatus(application.id, status);
      widget.onChanged();
      if (context.mounted) Navigator.pop(context);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(BuildContext context) async {
    final submitted = await showRateReviewDialog(
      context: context,
      workerName: application.workerName,
      workerInitial: _initial(application.workerName),
      workerVerified:
          application.workerVerificationStatus.toLowerCase() == 'verified',
      onSubmit:
          ({
            required rating,
            required feedback,
            qualityOfWork,
            punctuality,
            communication,
            professionalism,
          }) => repository.reviewWorker(
            job,
            application,
            rating: rating,
            feedback: feedback,
            qualityOfWork: qualityOfWork,
            punctuality: punctuality,
            communication: communication,
            professionalism: professionalism,
          ),
    );
    if (submitted) {
      if (context.mounted) {
        await _offerSkillRatings(context, repository, job, application);
      }
      widget.onChanged();
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (application.status == 'pending')
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _action(context, 'rejected'),
          icon: const Icon(Icons.close),
          label: const Text('Reject'),
        ),
      if (job.status == 'completed' &&
          application.status == 'completed' &&
          application.householdCanReview)
        FilledButton.icon(
          onPressed: () => _review(context),
          icon: const Icon(Icons.star_outline),
          label: const Text('Review Worker'),
        ),
    ];
    return _WorkerProfileScreen(
      subject: _WorkerProfileSubject.fromApplication(application),
      repository: repository,
      hireEnabled:
          application.status == 'pending' &&
          application.workerAvailable &&
          !_busy,
      hireLabel: application.status == 'pending'
          ? null
          : (application.statusLabel.isNotEmpty
                ? application.statusLabel
                : applicationStatusLabel(application.status)),
      onHire: () => _action(context, 'hired'),
      bottomActions: actions,
      // Coordinates arrive for any applicant now, so this fallback only
      // means the worker never pinned a location on their profile.
      mapPanel:
          application.workerLatitude == null ||
              application.workerLongitude == null
          ? _WorkerLocationPrivatePanel(
              distanceLabel: application.distanceLabel,
            )
          : LocationRouteMap(
              start: LatLng(
                application.workerLatitude!,
                application.workerLongitude!,
              ),
              end: LatLng(job.latitude, job.longitude),
              startLabel: 'Worker',
              endLabel: 'Job',
              routePoints: application.routePoints
                  .map((point) => LatLng(point.latitude, point.longitude))
                  .toList(),
              roadDistanceKm: application.distanceKm,
            ),
    );
  }
}

class _Profile extends StatefulWidget {
  const _Profile({required this.repository, required this.onSaved});

  final HouseholdRepository repository;
  final VoidCallback onSaved;

  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Future.wait([
        widget.repository.getProfile(),
        widget.repository.getReceivedReviews(),
        widget.repository.getGivenReviews(),
      ]),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            onRetry: () => (context as Element).markNeedsBuild(),
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final profile = snapshot.data![0] as HouseholdProfile;
        final received = snapshot.data![1] as List<GawaGoReview>;
        final given = snapshot.data![2] as List<GawaGoReview>;
        return _ProfileForm(
          profile: profile,
          receivedReviews: received,
          givenReviews: given,
          repository: widget.repository,
          onSaved: () {
            widget.onSaved();
            setState(() {});
          },
        );
      },
    );
  }
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({
    required this.profile,
    required this.receivedReviews,
    required this.givenReviews,
    required this.repository,
    required this.onSaved,
  });

  final HouseholdProfile profile;
  final List<GawaGoReview> receivedReviews;
  final List<GawaGoReview> givenReviews;
  final HouseholdRepository repository;
  final VoidCallback onSaved;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final _first = TextEditingController(text: widget.profile.firstName);
  late final _last = TextEditingController(text: widget.profile.lastName);
  late final _email = TextEditingController(text: widget.profile.email);
  // The ten digits after +63, as at sign-up; the box shows the +63 itself.
  late final _phone = TextEditingController(
    text: sanitizePhilippinesPhone(widget.profile.phone),
  );
  late final _username = TextEditingController(text: widget.profile.username);
  // The backend asks for it before an email change, and this form had
  // nowhere to type it, so changing the email always failed.
  final _emailPassword = TextEditingController();
  bool get _emailChanged =>
      _email.text.trim().toLowerCase() !=
      widget.profile.email.trim().toLowerCase();

  @override
  void dispose() {
    for (final controller in [
      _first,
      _last,
      _email,
      _phone,
      _username,
      _street,
      _emailPassword,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  late final _street = TextEditingController(
    text: _streetFromLocation(widget.profile.locationLabel),
  );
  late String? _barangay = _barangayFromText(widget.profile.locationLabel);
  // Mutable, and with a map picker below to set it: this used to be
  // `late final`, computed once from the profile's (possibly null -- web
  // registration can save a label with no coordinates, see P-07)
  // lat/lng and never settable afterward, so a household with no pin
  // saved was told "select your location" with no way to do it (F-12).
  late LatLng? _profilePin =
      widget.profile.latitude == null || widget.profile.longitude == null
      ? null
      : LatLng(widget.profile.latitude!, widget.profile.longitude!);
  String? _photoPath;
  bool _saving = false;
  int _tab = 0;

  /// Problems shown under each field. The phone (and any other refusal) only
  /// came back as a passing SnackBar from the server (mobile household
  /// audit, 2026-11-23).
  Map<String, String> _fieldErrors = {};

  void _clearFieldError(String field) {
    if (_fieldErrors.containsKey(field)) {
      setState(() => _fieldErrors = {..._fieldErrors}..remove(field));
    }
  }

  Future<void> _locateProfilePin() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission was denied.');
      }
      final value = await Geolocator.getCurrentPosition();
      if (mounted) {
        setState(() => _profilePin = LatLng(value.latitude, value.longitude));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    }
  }

  Future<void> _pickPhoto() async {
    const group = XTypeGroup(
      label: 'Profile photo',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    setState(() => _photoPath = file.path);
  }

  Future<void> _save() async {
    if (_saving) return;
    final pin = _profilePin;
    if (pin == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select your exact Tayabas location on the map.'),
        ),
      );
      return;
    }
    if (_barangay == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Select your barangay.')));
      return;
    }
    final errors = <String, String>{};
    if (_first.text.trim().isEmpty) errors['first'] = 'Enter your first name.';
    if (_last.text.trim().isEmpty) errors['last'] = 'Enter your last name.';
    if (!isValidEmailAddress(_email.text)) {
      errors['email'] =
          'Enter a complete email address, e.g. juan@example.com.';
    }
    if (_emailChanged && _emailPassword.text.isEmpty) {
      errors['emailPassword'] =
          'Enter your current password to change your email.';
    }
    if (!isValidMobileNumber(_phone.text)) {
      errors['phone'] = phoneFormatMessage;
    }
    setState(() => _fieldErrors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.repository.updateProfile({
        'first_name': _first.text.trim(),
        'last_name': _last.text.trim(),
        'email': _email.text.trim(),
        if (_emailChanged) 'current_password': _emailPassword.text,
        'phone': sanitizePhilippinesPhone(_phone.text),
        'location_label': [
          _barangay!,
          _street.text.trim(),
        ].where((part) => part.trim().isNotEmpty).join(', '),
        'latitude': _coordinateForApi(pin.latitude),
        'longitude': _coordinateForApi(pin.longitude),
      }, profilePhotoPath: _photoPath);
      _emailPassword.clear();
      widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile saved.')));
      }
    } catch (error) {
      if (!mounted) return;
      final fieldErrors = error is ApiException
          ? serverFieldErrors(error.data, const {
              'first_name': 'first',
              'last_name': 'last',
              'email': 'email',
              'current_password': 'emailPassword',
              'phone': 'phone',
            })
          : const <String, String>{};
      if (fieldErrors.isNotEmpty) {
        setState(() => _fieldErrors = fieldErrors);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final latestReceived = widget.receivedReviews.take(1).toList();
    // Only what the household wrote: the automatic 3.5 for a job it didn't
    // rate in time isn't a review it submitted (it can still replace it
    // from My Jobs).
    final writtenReviews = widget.givenReviews
        .where((review) => !review.isAutomatic)
        .toList();
    final latestGiven = writtenReviews.take(1).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        const Text(
          'My Profile',
          style: TextStyle(
            fontFamily: GawaGoColors.fontHeading,
            color: GawaGoColors.ink,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 14),
        ProfileTabs(
          labels: const ['Profile', 'Feedback & Reviews', 'Password'],
          selected: _tab,
          onChanged: (index) => setState(() => _tab = index),
        ),
        const SizedBox(height: 16),
        if (_tab == 0) ...[
          _ProfilePanel(
            title: 'My Profile',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Column(
                    children: [
                      _ProfileAvatar(
                        profile: widget.profile,
                        localPhotoPath: _photoPath,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        widget.profile.fullName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          color: GawaGoColors.ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '@${widget.profile.username}',
                        style: const TextStyle(
                          color: GawaGoColors.textMuted,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          const _ProfileChip(label: 'Household'),
                          _ProfileChip(
                            label: formatStatus(
                              widget.profile.verificationStatus,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _ProfileInfoLine(label: 'Account Type', value: 'Household'),
                _ProfileInfoLine(
                  label: 'Barangay',
                  value: _barangay ?? _profileBarangay(widget.profile),
                ),
                _ProfileInfoLine(
                  label: 'Phone Number',
                  value: widget.profile.phone.isEmpty
                      ? 'Not set'
                      : '+63 ${sanitizePhilippinesPhone(widget.profile.phone)}',
                ),
                _ProfileInfoLine(
                  label: 'Email',
                  value: widget.profile.email.isEmpty
                      ? 'Not set'
                      : widget.profile.email,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _ProfilePanel(
            title: 'Edit Profile Information',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Profile Photo',
                  style: TextStyle(
                    color: GawaGoColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                _FileChooserRow(
                  filename: _photoPath == null
                      ? 'No file chosen'
                      : _photoPath!.split(RegExp(r'[/\\]')).last,
                  onChoose: _pickPhoto,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Choose a clear photo from your phone.',
                  style: TextStyle(color: GawaGoColors.ink, fontSize: 13),
                ),
                const SizedBox(height: 16),
                _ProfileTextField(
                  label: 'First Name',
                  controller: _first,
                  errorText: _fieldErrors['first'],
                  onChanged: (_) => _clearFieldError('first'),
                ),
                _ProfileTextField(
                  label: 'Last Name',
                  controller: _last,
                  errorText: _fieldErrors['last'],
                  onChanged: (_) => _clearFieldError('last'),
                ),
                _ProfileTextField(
                  label: 'Username',
                  controller: _username,
                  enabled: false,
                ),
                _ProfileTextField(
                  label: 'Email',
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  errorText: _fieldErrors['email'],
                  onChanged: (_) => setState(
                    () => _fieldErrors = {..._fieldErrors}..remove('email'),
                  ),
                ),
                if (_emailChanged)
                  _ProfileTextField(
                    key: const ValueKey('household-email-password'),
                    label: 'Current password (needed to change your email)',
                    controller: _emailPassword,
                    obscureText: true,
                    errorText: _fieldErrors['emailPassword'],
                    onChanged: (_) => _clearFieldError('emailPassword'),
                  ),
                _ProfileTextField(
                  key: const ValueKey('household-profile-phone'),
                  label: 'Phone Number',
                  controller: _phone,
                  prefixText: '+63 ',
                  hint: '9XXXXXXXXX',
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  errorText: _fieldErrors['phone'],
                  onChanged: (_) => _clearFieldError('phone'),
                ),
                _ProfileDropdownField(
                  label: 'Barangay',
                  value: _barangay,
                  hint: '---Select Barangay---',
                  items: gawagoBarangays,
                  onChanged: (value) => setState(() => _barangay = value),
                ),
                _ProfileTextField(
                  label: 'Street / House No.',
                  controller: _street,
                  hint: 'QZ, Philippines',
                ),
                const SizedBox(height: 14),
                const Text(
                  'Exact Household Location',
                  style: TextStyle(
                    color: GawaGoColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 7),
                _PostJobMapPanel(
                  pin: _profilePin,
                  profilePin: null,
                  onSetPin: (point) => setState(() => _profilePin = point),
                  onLocate: _locateProfilePin,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: GawaGoColors.primary,
                      foregroundColor: GawaGoColors.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: GawaGoColors.fontBody,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0,
                      ),
                    ),
                    // The form is always open here; the button saves.
                    child: Text(_saving ? 'Saving...' : 'Save Changes'),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_tab == 1) ...[
          const Text(
            'Feedback & Rating',
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 14),
          _ReviewsPanel(
            title: 'Feedback from Workers',
            reviews: latestReceived,
            allReviews: widget.receivedReviews,
            emptyMessage: 'No feedback from workers yet.',
          ),
          const SizedBox(height: 18),
          _ReviewsPanel(
            title: 'Reviews You Submitted',
            reviews: latestGiven,
            allReviews: writtenReviews,
            given: true,
            emptyMessage: 'No submitted reviews yet.',
          ),
        ],
        if (_tab == 2)
          const ProfileSection(
            title: 'Change Password',
            child: ChangePasswordForm(),
          ),
      ],
    );
  }
}

class _ProfilePanel extends StatelessWidget {
  const _ProfilePanel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: gawagoCardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Text(title, style: gawagoHeading(fontSize: 17)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.profile, required this.localPhotoPath});

  final HouseholdProfile profile;
  final String? localPhotoPath;

  @override
  Widget build(BuildContext context) {
    final initial = _initial(profile.fullName);
    ImageProvider? image;
    if (localPhotoPath != null) {
      image = FileImage(File(localPhotoPath!));
    } else if (profile.profilePhotoUrl.isNotEmpty) {
      image = NetworkImage(profile.profilePhotoUrl);
    }
    return CircleAvatar(
      radius: 68,
      backgroundColor: GawaGoColors.surfaceMuted,
      backgroundImage: image,
      child: image == null
          ? Text(
              initial,
              style: const TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                color: GawaGoColors.leafDeep,
                fontSize: 32,
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
      decoration: BoxDecoration(
        color: GawaGoColors.leafTint,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: GawaGoColors.leafLine),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GawaGoColors.leafDeep,
          fontSize: 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _ProfileInfoLine extends StatelessWidget {
  const _ProfileInfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Text.rich(
        TextSpan(
          style: const TextStyle(
            color: GawaGoColors.ink,
            fontSize: 14,
            height: 1.25,
            letterSpacing: 0,
          ),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            TextSpan(text: value.isEmpty ? 'Not set' : value),
          ],
        ),
      ),
    );
  }
}

class _FileChooserRow extends StatelessWidget {
  const _FileChooserRow({required this.filename, required this.onChoose});

  final String filename;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GawaGoColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          TextButton(
            onPressed: onChoose,
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xFFF2F2F2),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const RoundedRectangleBorder(),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 14,
                letterSpacing: 0,
              ),
            ),
            child: const Text('Choose File'),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                filename,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: GawaGoColors.ink,
                  fontSize: 14,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileTextField extends StatelessWidget {
  const _ProfileTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.enabled = true,
    this.obscureText = false,
    this.prefixText,
    this.keyboardType,
    this.maxLength,
    this.onChanged,
    this.errorText,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool enabled;
  final bool obscureText;
  final String? prefixText;
  final TextInputType? keyboardType;
  final int? maxLength;
  final ValueChanged<String>? onChanged;

  /// Shown under the box in red (mobile household audit, 2026-11-23).
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return _ProfileFieldShell(
      label: label,
      child: TextField(
        controller: controller,
        enabled: enabled,
        obscureText: obscureText,
        keyboardType: keyboardType,
        maxLength: maxLength,
        onChanged: onChanged,
        style: const TextStyle(
          color: GawaGoColors.ink,
          fontSize: 14,
          letterSpacing: 0,
        ),
        decoration: InputDecoration(
          hintText: hint,
          prefixText: prefixText,
          counterText: '',
          errorText: errorText,
          errorMaxLines: 3,
          filled: true,
          fillColor: GawaGoColors.surfaceMuted,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: GawaGoColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: GawaGoColors.border),
          ),
        ),
      ),
    );
  }
}

class _ProfileDropdownField extends StatelessWidget {
  const _ProfileDropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String? value;
  final String? hint;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return _ProfileFieldShell(
      label: label,
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          filled: true,
          fillColor: GawaGoColors.surfaceMuted,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: GawaGoColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: GawaGoColors.border),
          ),
        ),
        hint: hint == null ? null : Text(hint!),
        items: items
            .map((item) => DropdownMenuItem(value: item, child: Text(item)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }
}

class _ProfileFieldShell extends StatelessWidget {
  const _ProfileFieldShell({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 14,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _ReviewsPanel extends StatelessWidget {
  const _ReviewsPanel({
    required this.title,
    required this.reviews,
    required this.allReviews,
    required this.emptyMessage,
    this.given = false,
  });

  final String title;

  /// The latest, shown on the page.
  final List<GawaGoReview> reviews;

  /// Every one, for View All: it used to open the same single latest review.
  final List<GawaGoReview> allReviews;
  final String emptyMessage;

  /// Reviews the household wrote, named by the worker and the job.
  final bool given;

  void _showAll(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              title,
              style: const TextStyle(
                fontFamily: GawaGoColors.fontHeading,
                color: GawaGoColors.ink,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            if (allReviews.isEmpty)
              _DashedEmptyBox(message: emptyMessage)
            else
              ...allReviews.map(
                (review) => _ReviewPreviewCard(review, given: given),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ProfilePanel(
      title: title,
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: () => _showAll(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: GawaGoColors.leafDeep,
                backgroundColor: Colors.transparent,
                side: const BorderSide(
                  color: GawaGoColors.lineStrong,
                  width: 1.5,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                textStyle: const TextStyle(
                  fontFamily: GawaGoColors.fontBody,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('View All'),
            ),
          ),
          const SizedBox(height: 8),
          if (reviews.isEmpty)
            _DashedEmptyBox(message: emptyMessage)
          else
            ...reviews.map(
              (review) => _ReviewPreviewCard(review, given: given),
            ),
        ],
      ),
    );
  }
}

class _ReviewPreviewCard extends StatelessWidget {
  const _ReviewPreviewCard(this.review, {this.given = false});

  final GawaGoReview review;

  /// A review the household wrote: named by the worker it's about. It used
  /// to show the author -- the household's own name.
  final bool given;

  @override
  Widget build(BuildContext context) {
    final name = given
        ? review.targetName
        : (review.authorName.isNotEmpty ? review.authorName : 'Masked Worker');
    final rating = review.rating == null
        ? 'No rating'
        : '${review.rating!.toStringAsFixed(1)}/5';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontFamily: GawaGoColors.fontHeading,
                    color: GawaGoColors.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                ),
              ),
              Text(
                rating,
                style: const TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  color: GawaGoColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
          // Which job: a worker hired twice had two reviews that couldn't be
          // told apart. Worker feedback stays without one -- the job would
          // say who wrote it.
          if (given && review.jobTitle.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'For ${review.jobTitle}',
              style: const TextStyle(
                color: GawaGoColors.textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            review.feedback.isEmpty ? 'No written feedback.' : review.feedback,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 18,
              height: 1.3,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            formatJobDate(review.createdAt, fallback: review.displayDate),
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 17,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

class _Verification extends StatefulWidget {
  const _Verification({required this.repository, required this.onSubmitted});

  final HouseholdRepository repository;
  final VoidCallback onSubmitted;

  @override
  State<_Verification> createState() => _VerificationState();
}

class _VerificationState extends State<_Verification> {
  String? _primary;
  String? _secondary;
  String? _idType;
  final _idOtherName = TextEditingController();
  final _idNumber = TextEditingController();
  final _notes = TextEditingController();
  bool _submitting = false;
  late Future<List<VerificationRequest>> _future = widget.repository
      .getVerificationRequests();

  Future<String?> _pick() async {
    const group = XTypeGroup(
      label: 'Verification documents',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'pdf'],
    );
    return (await openFile(acceptedTypeGroups: [group]))?.path;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_primary == null || _secondary == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose both required documents.')),
      );
      return;
    }
    if (_idType == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose which government ID you are uploading.'),
        ),
      );
      return;
    }
    if (_idType == 'other' && _idOtherName.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Name the government ID you are uploading.'),
        ),
      );
      return;
    }
    // Same bounds as the backend: 4 to 30 letters and digits once dashes
    // and spaces are dropped.
    final idNumberLength = _idNumber.text
        .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
        .length;
    if (idNumberLength < 4 || idNumberLength > 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter the ID number exactly as it is printed on your ID.',
          ),
        ),
      );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(rejectedNote ?? 'Verification submitted for review.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<VerificationRequest>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            onRetry: () => setState(
              () => _future = widget.repository.getVerificationRequests(),
            ),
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
              _VerificationReadonlyCard(latest: latest, verified: verified),
            if (locked)
              StatusCard(
                icon: verified
                    ? Icons.verified_outlined
                    : Icons.pending_actions_outlined,
                title: verified
                    ? "You're verified"
                    : 'Verification is under review',
                subtitle: verified
                    ? "${latest.approvedOnSentence}Your documents were approved. There's nothing else you need to do."
                    : 'Your documents are locked while the admin reviews your household account.',
                status: latest.status,
              )
            else ...[
              if (latest != null) ...[
                RejectedSubmissionNote(reason: latest.reviewNote),
                const SizedBox(height: 12),
              ],
              const _VerificationIntro(
                text:
                    'Verification helps workers trust that job postings come from a reviewed household account.',
              ),
              const SizedBox(height: 16),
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
              _VerificationDocumentPicker(
                title: 'Primary ID document',
                subtitle: 'A clear photo or scan of the ID you chose above.',
                path: _primary,
                icon: Icons.badge_outlined,
                onPick: () async {
                  final value = await _pick();
                  if (value != null) setState(() => _primary = value);
                },
              ),
              const SizedBox(height: 12),
              _VerificationDocumentPicker(
                title: 'Supporting document',
                subtitle:
                    'Barangay clearance, employment record, or another supporting file.',
                path: _secondary,
                icon: Icons.description_outlined,
                onPick: () async {
                  final value = await _pick();
                  if (value != null) setState(() => _secondary = value);
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Additional notes (optional)',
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

class _VerificationIntro extends StatelessWidget {
  const _VerificationIntro({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GawaGoColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.primary.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: const TextStyle(color: GawaGoColors.ink, height: 1.4),
      ),
    );
  }
}

class _VerificationDocumentPicker extends StatelessWidget {
  const _VerificationDocumentPicker({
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

class _VerificationReadonlyCard extends StatelessWidget {
  const _VerificationReadonlyCard({
    required this.latest,
    required this.verified,
  });

  final VerificationRequest latest;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: StatusBadge(
              status: latest.status,
              prefix: verified ? null : 'Status',
            ),
          ),
          const SizedBox(height: 16),
          _VerificationDocumentRow(
            title: 'Primary ID',
            value: latest.primaryName,
            actionLabel: 'View Primary ID',
          ),
          _VerificationDocumentRow(
            title: 'Supporting Document',
            value: latest.secondaryName,
            actionLabel: 'View Supporting Document',
          ),
          if (latest.reviewNote.isNotEmpty)
            _VerificationDocumentRow(
              title: 'Admin Note',
              value: latest.reviewNote,
            ),
        ],
      ),
    );
  }
}

class _VerificationDocumentRow extends StatelessWidget {
  const _VerificationDocumentRow({
    required this.title,
    required this.value,
    this.actionLabel,
  });

  final String title;
  final String value;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(value.isEmpty ? 'Not available' : value),
          if (actionLabel != null) ...[
            const SizedBox(height: 10),
            Text(
              actionLabel!,
              style: const TextStyle(
                color: GawaGoColors.panelGreen,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Notifications extends StatefulWidget {
  const _Notifications({
    super.key,
    required this.repository,
    required this.onOpenJob,
    required this.onOpenMyReports,
    required this.onToolbarChanged,
    required this.onNotificationsChanged,
  });

  final HouseholdRepository repository;
  final ValueChanged<int> onOpenJob;

  /// A complaint update: My Complaints shows its status and resolution.
  final VoidCallback onOpenMyReports;
  final VoidCallback onToolbarChanged;
  final VoidCallback onNotificationsChanged;

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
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
      try {
        await widget.repository.markNotificationRead(item.id);
      } catch (_) {
        // Still show the notification; it just stays marked unread.
      }
    }
    if (!mounted) return;
    // A complaint update goes where the resolution can be read (mobile
    // worker audit, 2026-11-23).
    if (item.actionType == 'complaint') {
      widget.onOpenMyReports();
      _reload();
      return;
    }
    final jobId = item.targetJobId;
    HouseholdJob? job;
    if (jobId != null) {
      try {
        job = await widget.repository.getJob(jobId);
      } catch (_) {
        job = null;
      }
    }
    if (!mounted) return;
    await _showDetails(item, job: job);
    _reload();
  }

  Future<void> _showDetails(WorkerNotification item, {HouseholdJob? job}) {
    final application = job == null
        ? null
        : _applicationById(job, item.applicationId);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Notification Details'),
        content: _HouseholdNotificationPreview(
          notification: item,
          job: job,
          application: application,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          // Not for a job that's over: it opened a hiring screen for a
          // cancelled job (mobile household audit, 2026-11-23).
          if (application != null &&
              job != null &&
              job.status != 'cancelled' &&
              job.status != 'completed')
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.of(this.context).push(
                  MaterialPageRoute(
                    builder: (_) => _ApplicantDetail(
                      job: job,
                      application: application,
                      repository: widget.repository,
                      onChanged: _reload,
                    ),
                  ),
                );
              },
              child: Text(
                application.status == 'hired' ||
                        application.status == 'completed'
                    ? 'View worker'
                    : 'View applicant',
              ),
            ),
          if (item.targetJobId != null &&
              (application == null ||
                  job?.status == 'cancelled' ||
                  job?.status == 'completed'))
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                widget.onOpenJob(item.targetJobId!);
              },
              child: const Text('View job'),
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
                  onSelected: (value) async {
                    if (value == 'details') {
                      await _viewDetails(item);
                    } else if (value == 'read') {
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

class _HouseholdNotificationPreview extends StatelessWidget {
  const _HouseholdNotificationPreview({
    required this.notification,
    required this.job,
    required this.application,
  });

  final WorkerNotification notification;
  final HouseholdJob? job;
  final HouseholdApplication? application;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(notification.message),
          const SizedBox(height: 12),
          Text(
            notification.displayDate,
            style: const TextStyle(color: GawaGoColors.textMuted),
          ),
          if (application != null) ...[
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: GawaGoColors.surfaceMuted,
                  child: Text(
                    _initial(application!.workerName),
                    style: const TextStyle(
                      fontFamily: GawaGoColors.fontHeading,
                      color: GawaGoColors.textMuted,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        application!.workerName.isEmpty
                            ? application!.workerUsername
                            : application!.workerName,
                        style: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          color: GawaGoColors.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Where this worker stands on the job, instead of the
                      // placeholder "Worker profile summary is available in
                      // full details." (mobile household audit, 2026-11-23).
                      Text(
                        application!.statusLabel.isNotEmpty
                            ? application!.statusLabel
                            : applicationStatusLabel(application!.status),
                        style: const TextStyle(color: GawaGoColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _CompactProfileFact(
              label: 'Verification',
              value: formatStatus(application!.workerVerificationStatus),
            ),
            _CompactProfileFact(
              label: 'Rating',
              value: application!.workerRatingLabel,
            ),
            _CompactProfileFact(
              label: 'Worker Rate',
              value: application!.workerRateLabel,
            ),
          ],
          if (job != null) ...[
            const SizedBox(height: 12),
            _CompactProfileFact(label: 'Job', value: job!.title),
            _CompactProfileFact(label: 'Location', value: job!.locationLabel),
            _CompactProfileFact(
              label: 'Rate',
              value: formatJobRate(job!.serviceRate, job!.rateTypeLabel),
            ),
          ],
        ],
      ),
    );
  }
}

TileLayer _tiles() => osmTileLayer();

/// Why a match card can't ask this worker, as the button's label, or null
/// when it can (fourth scan, 2026-11-01). The button used to stay live for
/// these and only then refuse.
String? _inviteBlockedLabel(HouseholdJob job, RecommendedWorker worker) {
  final status =
      _applicationForWorker(job, worker)?.status.trim().toLowerCase() ?? '';
  if (status == 'hired' || status == 'completed') return 'Hired';
  if (status == 'hire_requested') return 'Request Sent';
  if (status == 'withdrawn') return 'Withdrew';
  if (status == 'rejected' || status == 'closed') return 'Not Available';
  if (worker.verificationStatus.trim().toLowerCase() != 'verified') {
    return 'Not Verified Yet';
  }
  return null;
}

HouseholdApplication? _applicationForWorker(
  HouseholdJob job,
  RecommendedWorker worker,
) {
  for (final application in job.applications) {
    if (application.workerUsername.isNotEmpty &&
        application.workerUsername == worker.username) {
      return application;
    }
    if (application.workerName.isNotEmpty &&
        application.workerName == worker.username) {
      return application;
    }
  }
  return null;
}

HouseholdApplication? _applicationById(HouseholdJob job, int? applicationId) {
  if (applicationId == null) return null;
  for (final application in job.applications) {
    if (application.id == applicationId) return application;
  }
  return null;
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: GawaGoColors.border),
    ),
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

/// Post-a-job landing screen: the workers the AI recommender ranked highest
/// for the job that was just created.
typedef _ScatterTag = ({
  String label,
  double baseLeft,
  double baseTop,
  double left,
  double top,
  double rotate,
});

/// The animated "finding workers" moment shown right after posting a job,
/// while the AI match is computed -- mirrors web's .worker-ai-hero
/// (AppViews.jsx: HOUSEHOLD_SCAN_STATUS_PHASES, householdScatterTags).
/// Floating skill-tag chips jitter in place and the status line cycles
/// through the same three phases web uses, so posting a job feels the same
/// on both platforms instead of mobile just showing a bare spinner.
class _FindingWorkersHero extends StatefulWidget {
  const _FindingWorkersHero({required this.job});

  final HouseholdJob job;

  @override
  State<_FindingWorkersHero> createState() => _FindingWorkersHeroState();
}

class _FindingWorkersHeroState extends State<_FindingWorkersHero> {
  static const _phases = [
    'Scanning available workers nearby…',
    'Comparing worker skills to your job…',
    'Ranking by skill fit and travel distance…',
  ];

  final _random = math.Random();
  int _phaseIndex = 0;
  late List<_ScatterTag> _tags = _buildTags();
  Timer? _phaseTimer;
  Timer? _jitterTimer;

  @override
  void initState() {
    super.initState();
    _phaseTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (!mounted) return;
      setState(() => _phaseIndex = (_phaseIndex + 1) % _phases.length);
    });
    _jitterTimer = Timer.periodic(const Duration(milliseconds: 620), (_) {
      if (!mounted) return;
      setState(() => _tags = _tags.map(_jitter).toList());
    });
  }

  @override
  void dispose() {
    _phaseTimer?.cancel();
    _jitterTimer?.cancel();
    super.dispose();
  }

  List<_ScatterTag> _buildTags() {
    final labels = <String>{
      widget.job.requiredSkill,
      widget.job.jobType,
      'Skill match',
      'Verified workers',
      'Travel distance',
      'Nearby workers',
    }.where((label) => label.trim().isNotEmpty).take(6).toList();
    final tags = <_ScatterTag>[
      for (var i = 0; i < labels.length; i++)
        (
          label: labels[i],
          baseLeft: (i % 3) * 30.0 + 4,
          baseTop: (i ~/ 3) * 38.0 + 6,
          left: 0,
          top: 0,
          rotate: 0,
        ),
    ];
    return tags.map(_jitter).toList();
  }

  _ScatterTag _jitter(_ScatterTag tag) => (
    label: tag.label,
    baseLeft: tag.baseLeft,
    baseTop: tag.baseTop,
    left: tag.baseLeft + _random.nextDouble() * 8,
    top: tag.baseTop + _random.nextDouble() * 10,
    rotate: _random.nextDouble() * 16 - 8,
  );

  @override
  Widget build(BuildContext context) {
    final stageWidth = MediaQuery.sizeOf(context).width - 24 - 40;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [GawaGoColors.deepGreen, GawaGoColors.cardGreen],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'JOB POSTED',
            style: TextStyle(
              color: GawaGoColors.mutedText,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Finding workers for your job',
            style: TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${widget.job.title.isEmpty ? "Your job" : widget.job.title} is live. '
            "We're matching it to available workers nearby by skill fit and "
            'travel distance.',
            style: const TextStyle(
              color: GawaGoColors.leafLine,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 22),
          SizedBox(
            height: 130,
            width: double.infinity,
            child: Stack(
              children: _tags
                  .map(
                    (tag) => AnimatedPositioned(
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeInOut,
                      left: stageWidth > 0
                          ? (tag.left / 100).clamp(0.0, 1.0) * stageWidth
                          : 0,
                      top: tag.top,
                      child: Transform.rotate(
                        angle: tag.rotate * math.pi / 180,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                            ),
                          ),
                          child: Text(
                            tag.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                _phases[_phaseIndex],
                key: ValueKey(_phaseIndex),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _JobMatches extends StatefulWidget {
  const _JobMatches({
    required this.repository,
    required this.job,
    required this.onChanged,
    required this.onOpenJob,
  });

  final HouseholdRepository repository;
  final HouseholdJob job;
  final VoidCallback onChanged;
  final Future<void> Function(int jobId) onOpenJob;

  @override
  State<_JobMatches> createState() => _JobMatchesState();
}

class _JobMatchesState extends State<_JobMatches> {
  // Mirrors web's AI_SCAN_MIN_DURATION_MS (AppViews.jsx): the animated
  // "finding workers" moment stays up at least this long even if the API
  // responds instantly, so it reads as a real search rather than a flicker.
  static const _minScanDuration = Duration(milliseconds: 2400);

  late Future<List<RecommendedWorker>> _future = _load();
  bool _minDurationElapsed = false;
  String _skillFilter = 'All';
  bool _mapView = false;
  // widget.job is a snapshot from when this screen opened and never
  // refreshes, so a sent request never showed on the card and a second tap
  // could re-POST it (F-10). These track what's actually happened this
  // session, independent of that stale snapshot.
  final Set<int> _sendingWorkerIds = {};
  final Set<int> _sentWorkerIds = {};

  /// A request sent from the worker's profile shows on this list too.
  void _markRequestSent(int workerId) {
    if (mounted) setState(() => _sentWorkerIds.add(workerId));
  }

  Future<void> _sendRequest(RecommendedWorker worker) async {
    if (_sendingWorkerIds.contains(worker.id)) return;
    setState(() => _sendingWorkerIds.add(worker.id));
    try {
      final sent = await _hireRecommendedWorker(
        context: context,
        repository: widget.repository,
        job: widget.job,
        worker: worker,
        onChanged: widget.onChanged,
      );
      if (mounted && sent) setState(() => _sentWorkerIds.add(worker.id));
    } finally {
      if (mounted) setState(() => _sendingWorkerIds.remove(worker.id));
    }
  }

  @override
  void initState() {
    super.initState();
    Future.delayed(_minScanDuration, () {
      if (mounted) setState(() => _minDurationElapsed = true);
    });
  }

  Future<List<RecommendedWorker>> _load() =>
      widget.repository.getRecommendedWorkers(widget.job.id, rank: 'ai');

  void _reload() {
    // Block body, not an arrow body -- see the other _reload() fixes above
    // for why an arrow body here throws "setState() callback argument
    // returned a Future" at runtime.
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AuthenticatedDetailScaffold(
      title: 'Recommended Workers',
      child: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<RecommendedWorker>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  AppErrorState(error: snapshot.error, onRetry: _reload),
                ],
              );
            }
            if (!snapshot.hasData || !_minDurationElapsed) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [_FindingWorkersHero(job: widget.job)],
              );
            }
            final workers = snapshot.data!;
            // Chips come from the skills these matches actually list, so the
            // row never offers a filter that empties the list.
            final skillOptions = <String>[
              'All',
              ...{for (final worker in workers) ...worker.skills},
            ];
            if (!skillOptions.contains(_skillFilter)) {
              _skillFilter = 'All';
            }
            final visible = _skillFilter == 'All'
                ? workers
                : workers
                      .where((worker) => worker.skills.contains(_skillFilter))
                      .toList();
            final viewToggle = ListMapViewToggle(
              mapView: _mapView,
              onChanged: (value) => setState(() => _mapView = value),
            );

            // The map owns drag gestures, so it can't sit inside the
            // scrolling list: Map View fills the screen below the toggle
            // instead. Mirrors the worker's Find Jobs map.
            if (_mapView) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    viewToggle,
                    const SizedBox(height: 10),
                    const Text(
                      'Every matched worker is pinned by their general area. '
                      "Tap a pin to see who's available there.",
                      style: TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: HouseholdWorkersMap(
                        workers: visible,
                        // HouseholdJob defaults a missing coordinate to 0,
                        // which would pin the job site off the coast of
                        // Africa rather than nowhere.
                        jobLatitude: widget.job.latitude == 0
                            ? null
                            : widget.job.latitude,
                        jobLongitude: widget.job.longitude == 0
                            ? null
                            : widget.job.longitude,
                        onViewProfile: (worker) => _showWorkerMatchProfile(
                          context,
                          repository: widget.repository,
                          job: widget.job,
                          worker: worker,
                          onChanged: widget.onChanged,
                          onRequestSent: _markRequestSent,
                        ),
                        onHire: (worker) => _sendRequest(worker),
                        requestBlockedLabel: (worker) =>
                            _sentWorkerIds.contains(worker.id)
                            ? 'Request Sent'
                            : _inviteBlockedLabel(widget.job, worker),
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                _MatchesHeader(
                  jobTitle: widget.job.title,
                  skillOptions: skillOptions,
                  selected: _skillFilter,
                  onSelect: (value) => setState(() => _skillFilter = value),
                ),
                const SizedBox(height: 14),
                viewToggle,
                const SizedBox(height: 14),
                if (visible.isEmpty)
                  _DashedEmptyBox(
                    message: workers.isEmpty
                        ? 'No workers matched this job yet. Workers need listed '
                              'skills, a saved location, and must fall inside the '
                              "job's search radius."
                        : 'No matched worker lists $_skillFilter yet. Pick another '
                              'category to see the rest.',
                  )
                else
                  ...visible.map(
                    (worker) => Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: WorkerMatchCard(
                        name: worker.displayName,
                        locationLabel: worker.locationLabel,
                        photoUrl: worker.profilePhotoUrl,
                        verified:
                            worker.verificationStatus.toLowerCase() ==
                            'verified',
                        matchScore: worker.aiScore,
                        ratingLabel: worker.ratingLabel,
                        ratingCount: worker.ratingCount,
                        distanceLabel: worker.distanceLabel,
                        completedJobs: worker.completedJobs,
                        rateLabel: _shortRate(worker.displayRate),
                        skills: worker.skills,
                        bio: worker.bio,
                        breakdown: AiMatchBreakdown(
                          skillContribution: worker.skillContribution,
                          proximityContribution: worker.proximityContribution,
                          skillSimilarity: worker.skillSimilarity,
                          distanceKm: worker.distanceKm,
                          exactSkillMatch: worker.exactSkillMatch,
                        ),
                        requestSent:
                            _sentWorkerIds.contains(worker.id) ||
                            _applicationForWorker(
                                  widget.job,
                                  worker,
                                )?.status.toLowerCase() ==
                                'hire_requested',
                        requestBlockedLabel: _sentWorkerIds.contains(worker.id)
                            ? null
                            : _inviteBlockedLabel(widget.job, worker),
                        onViewProfile: () => _showWorkerMatchProfile(
                          context,
                          repository: widget.repository,
                          job: widget.job,
                          worker: worker,
                          onChanged: widget.onChanged,
                          onRequestSent: _markRequestSent,
                        ),
                        onSendRequest: _sendingWorkerIds.contains(worker.id)
                            ? () {}
                            : () => _sendRequest(worker),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                OutlinedButton(
                  onPressed: () => widget.onOpenJob(widget.job.id),
                  child: const Text('View Job Details'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "PHP 650.00 / Per Day" -> "PHP 650/day", so the rate still fits the pill
/// that sits over a match card's photo.
String _shortRate(String rate) {
  final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(rate);
  if (match == null) return rate;
  final amount = double.tryParse(match.group(1)!);
  if (amount == null) return rate;
  final whole = amount.truncateToDouble() == amount
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);
  final lower = rate.toLowerCase();
  if (lower.contains('hour')) return 'PHP $whole/hr';
  if (lower.contains('fixed')) return 'PHP $whole fixed';
  return 'PHP $whole/day';
}

/// Page heading for the AI match list: the eyebrow/title/weights line, the
/// live-matches badge, and the skill filter row.
class _MatchesHeader extends StatelessWidget {
  const _MatchesHeader({
    required this.jobTitle,
    required this.skillOptions,
    required this.selected,
    required this.onSelect,
  });

  final String jobTitle;
  final List<String> skillOptions;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Text(
                'AI MATCHED WORKERS',
                style: TextStyle(
                  color: GawaGoColors.leafDeep,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: GawaGoColors.leafTint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  CircleAvatar(
                    radius: 3,
                    backgroundColor: GawaGoColors.primary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Live matches',
                    style: TextStyle(
                      color: GawaGoColors.leafDeep,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          jobTitle,
          style: const TextStyle(
            fontFamily: GawaGoColors.fontHeading,
            color: GawaGoColors.ink,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Ranked by skill fit (70%) and travel distance (30%).',
          style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: skillOptions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final skill = skillOptions[index];
              final active = skill == selected;
              return GestureDetector(
                onTap: () => onSelect(skill),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: active ? GawaGoColors.ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: active
                          ? GawaGoColors.ink
                          : GawaGoColors.lineStrong,
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    skill,
                    style: TextStyle(
                      color: active
                          ? GawaGoColors.cream
                          : GawaGoColors.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Send a hire request to a recommended worker.
///
/// Shared by the job detail panel and the post-a-job matches screen. The
/// guards mirror the backend's own rules so the household gets an immediate
/// answer instead of a round-trip failure.
/// Returns true when a hire or a hire request actually went through, so
/// callers that track their own "sent" state (e.g. _JobMatches, F-10) know
/// to update it -- this function swallows its own errors into a snackbar
/// rather than throwing, so the return value is the only success signal.
Future<bool> _hireRecommendedWorker({
  required BuildContext context,
  required HouseholdRepository repository,
  required HouseholdJob job,
  required RecommendedWorker worker,
  required VoidCallback onChanged,
}) async {
  void notify(String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  if (worker.verificationStatus.trim().toLowerCase() != 'verified') {
    notify('This worker must be verified before they can be hired.');
    return false;
  }
  if (job.hiredCount >= job.workerSlots) {
    notify('This job already has enough hired workers.');
    return false;
  }

  final existing = _applicationForWorker(job, worker);
  final existingStatus = existing?.status.trim().toLowerCase();
  if (existingStatus == 'hired') {
    notify('This worker is already hired for this job.');
    return false;
  }
  if (existingStatus == 'hire_requested') {
    notify('A hire request was already sent to this worker.');
    return false;
  }
  if (existingStatus == 'withdrawn') {
    notify('This worker withdrew from this job.');
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await _confirmDialog(
    context,
    title: existingStatus == 'pending'
        ? 'Accept ${worker.name}?'
        : 'Send a hire request to ${worker.name}?',
    message: existingStatus == 'pending'
        ? 'They applied, so they will be hired and the job moves to In '
              'progress.'
        : 'They will be asked to accept or decline ${job.title}.',
  );
  if (!confirmed) return false;

  try {
    // Same hybrid rule as the website: a worker who applied is hired
    // outright (applying is consent); one who never applied is invited and
    // confirms first.
    if (existingStatus == 'pending') {
      await repository.setApplicationStatus(existing!.id, 'hired');
      onChanged();
      notify('${worker.name} is hired. The job is now in progress.');
      return true;
    }
    if (existing != null) {
      await repository.setApplicationStatus(existing.id, 'hire_requested');
    } else {
      await repository.sendHireRequest(job.id, worker.id);
    }
    onChanged();
    notify('Request sent. The worker can accept or reject it.');
    return true;
  } catch (error) {
    notify(friendlyApiError(error));
    return false;
  }
}

String _title(_Page page) => switch (page) {
  _Page.dashboard => 'Dashboard',
  _Page.postJob => 'Post a Job',
  _Page.jobs => 'My Jobs',
  _Page.myReports => 'My Complaints',
  _Page.profile => 'My Profile',
  _Page.reviews => 'Reviews & Feedback',
  _Page.verification => 'Get Verified',
  _Page.notifications => 'Notifications',
};

IconData _icon(_Page page) => switch (page) {
  _Page.dashboard => Icons.dashboard_outlined,
  _Page.postJob => Icons.post_add,
  _Page.jobs => Icons.work_outline,
  _Page.myReports => Icons.flag_outlined,
  _Page.profile => Icons.person_outline,
  _Page.reviews => Icons.star_outline,
  _Page.verification => Icons.verified_outlined,
  _Page.notifications => Icons.notifications_none,
};

double _coordinateForApi(double value) =>
    double.parse(value.toStringAsFixed(7));

/// Everything the household-facing worker profile renders, normalised so the
/// same screen serves an applicant and a Smart-Matched / AI-recommended
/// worker. The two sources carry different shapes; only this class knows.
class _WorkerProfileSubject {
  const _WorkerProfileSubject({
    required this.workerId,
    required this.username,
    required this.displayName,
    required this.photoUrl,
    required this.verificationStatus,
    required this.locationLabel,
    required this.ratingLabel,
    required this.completedJobs,
    required this.bio,
    required this.skills,
    required this.hourlyRate,
    required this.dailyRate,
    required this.rateFallback,
    required this.yearsExperience,
    required this.distanceKm,
    required this.distanceLabel,
    required this.matchScore,
    required this.matchBasis,
  });

  final int workerId;
  final String username;
  final String displayName;
  final String photoUrl;
  final String verificationStatus;
  final String locationLabel;
  final String ratingLabel;
  final int completedJobs;
  final String bio;
  final List<String> skills;

  /// Applicants expose the two numeric rates; a recommendation only carries
  /// a pre-formatted label, so exactly one of these paths has data.
  final double? hourlyRate;
  final double? dailyRate;
  final String rateFallback;

  final int? yearsExperience;
  final double? distanceKm;
  final String distanceLabel;

  /// 0-1. Null hides the Match Score card entirely rather than showing 0%.
  final double? matchScore;

  /// What that score was computed from. Smart Matching and the AI recommender
  /// rank on different things and are specified as complementary, so the card
  /// never claims one did the other's job.
  final String matchBasis;

  bool get isVerified => verificationStatus.trim().toLowerCase() == 'verified';

  /// "Hire Maria" reads better than "Hire Maria Santos" in a top bar.
  String get firstName {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? displayName : parts.first;
  }

  factory _WorkerProfileSubject.fromApplication(HouseholdApplication item) {
    final name = item.workerName.trim().isEmpty
        ? item.workerUsername
        : item.workerName;
    return _WorkerProfileSubject(
      workerId: item.workerId,
      username: item.workerUsername,
      displayName: name,
      photoUrl: item.workerProfilePhotoUrl,
      verificationStatus: item.workerVerificationStatus,
      locationLabel: item.locationLabel,
      ratingLabel: item.workerRatingLabel,
      completedJobs: item.workerCompletedJobs,
      bio: item.workerBio,
      skills: item.workerSkills,
      hourlyRate: item.workerHourlyRate,
      dailyRate: item.workerDailyRate,
      rateFallback: item.workerRateLabel,
      yearsExperience: item.workerYearsExperience,
      distanceKm: item.distanceKm,
      distanceLabel: item.distanceLabel,
      matchScore: item.workerMatchScore,
      // The applicant's score is the same AI skill-and-distance score as a
      // recommendation's; it said verification counted (mobile household
      // audit, 2026-11-23).
      matchBasis: 'Based on skill fit & distance',
    );
  }

  factory _WorkerProfileSubject.fromRecommendation(RecommendedWorker worker) {
    return _WorkerProfileSubject(
      workerId: worker.id,
      username: worker.username,
      displayName: worker.displayName,
      photoUrl: worker.profilePhotoUrl,
      verificationStatus: worker.verificationStatus,
      locationLabel: worker.locationLabel,
      ratingLabel: worker.ratingLabel,
      completedJobs: worker.completedJobs,
      bio: worker.bio,
      skills: worker.skills,
      hourlyRate: null,
      dailyRate: null,
      rateFallback: worker.displayRate,
      yearsExperience: null,
      distanceKm: worker.distanceKm,
      distanceLabel: worker.distanceLabel,
      matchScore: worker.aiScore > 0 ? worker.aiScore : null,
      matchBasis: 'Based on skill fit & distance',
    );
  }
}

/// The profile a household reads before hiring. Replaces the old applicant
/// summary, which only showed what the application payload happened to
/// carry; this also pulls the worker's public portfolio and job history.
class _WorkerProfileScreen extends StatefulWidget {
  const _WorkerProfileScreen({
    required this.subject,
    required this.repository,
    required this.onHire,
    required this.hireEnabled,
    this.hireLocked = false,
    this.hireLabel,
    this.onHireAsync,
    this.doneLabel = 'Request Sent',
    this.matchBreakdown,
    this.mapPanel,
    this.bottomActions = const [],
  });

  final _WorkerProfileSubject subject;
  final HouseholdRepository repository;
  final VoidCallback onHire;
  final bool hireEnabled;

  /// Used instead of [onHire] when the screen should show the outcome: true
  /// once the request went through, and the button then reads [doneLabel]
  /// and is off. A request sent from here left "Hire Ben" on the button
  /// (mobile household audit, 2026-11-23).
  final Future<bool> Function()? onHireAsync;
  final String doneLabel;

  /// The worker isn't verified yet: the hire button shows as locked, with a
  /// line saying when it opens.
  final bool hireLocked;

  /// Overrides `Hire <first name>` when the offer has already been made, so
  /// the button states what happened instead of sitting there dead.
  final String? hireLabel;

  /// The skill-vs-proximity bar that explains an AI score. Smart Matching
  /// ranks on a rule order rather than weighted contributions, so an
  /// applicant has nothing to break down and passes null.
  final Widget? matchBreakdown;

  /// The applicant route shows the worker-to-job driving route; a
  /// recommendation card has already shown its own distance.
  final Widget? mapPanel;

  final List<Widget> bottomActions;

  @override
  State<_WorkerProfileScreen> createState() => _WorkerProfileScreenState();
}

class _WorkerProfileScreenState extends State<_WorkerProfileScreen> {
  late final Future<WorkerPortfolio> _portfolio = widget.repository
      .getWorkerPortfolio(widget.subject.workerId);
  late final Future<List<WorkerJobHistoryEntry>> _history = widget.repository
      .getWorkerJobHistory(widget.subject.workerId);
  late final Future<List<GawaGoReview>> _reviews = widget.repository
      .getWorkerReviews(widget.subject.username);

  bool _done = false;
  bool _busy = false;

  String get _hireText => _done
      ? widget.doneLabel
      : widget.hireLabel ?? 'Hire ${widget.subject.firstName}';

  bool get _hireEnabled => widget.hireEnabled && !_done && !_busy;

  Future<void> _hire() async {
    final send = widget.onHireAsync;
    if (send == null) {
      widget.onHire();
      return;
    }
    setState(() => _busy = true);
    try {
      final sent = await send();
      if (mounted && sent) setState(() => _done = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subject = widget.subject;
    return AuthenticatedDetailScaffold(
      title: 'Worker Profile',
      actions: [
        // The detail top bar is deep green, so this pill uses the lighter
        // brand green rather than the card button's deepGreen -- that would
        // vanish into the bar.
        SizedBox(
          height: 38,
          child: FilledButton(
            onPressed: _hireEnabled ? _hire : null,
            style: FilledButton.styleFrom(
              backgroundColor: GawaGoColors.primary,
              foregroundColor: GawaGoColors.onPrimary,
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.16),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
            child: Text(_hireText, maxLines: 1),
          ),
        ),
      ],
      bottomNavigationBar: widget.bottomActions.isEmpty
          ? null
          : PersistentActionBar(children: widget.bottomActions),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          _WorkerProfileHeaderCard(
            subject: subject,
            hireLabel: _hireText,
            onHire: _hireEnabled ? _hire : null,
            locked: widget.hireLocked,
          ),
          if (subject.matchScore != null) ...[
            const SizedBox(height: 14),
            _MatchScoreCard(
              score: subject.matchScore!,
              basis: subject.matchBasis,
              breakdown: widget.matchBreakdown,
            ),
          ],
          const SizedBox(height: 14),
          ProfileSection(
            title: 'About',
            child: subject.bio.trim().isEmpty
                ? const SectionEmptyText('No description provided yet.')
                : Text(
                    subject.bio.trim(),
                    style: const TextStyle(
                      color: GawaGoColors.text,
                      fontSize: 14.5,
                      height: 1.45,
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          FutureBuilder<WorkerPortfolio>(
            future: _portfolio,
            builder: (context, snapshot) {
              final portfolio = snapshot.data ?? WorkerPortfolio.empty;
              final failed = snapshot.hasError;
              final loading = !snapshot.hasData && !failed;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProfileSection(
                    title: 'Skills & Expertise',
                    child: _portfolioBody(
                      loading: loading,
                      failed: failed,
                      empty: portfolio.skills.isEmpty,
                      emptyText: 'No skills added yet.',
                      builder: () => Column(
                        children: portfolio.skills
                            .map(
                              (skill) => ProfileSkillTile(
                                skillName: skill.skillName,
                                proficiencyLabel: skill.proficiencyLabel,
                                averageRating: skill.averageRating,
                                ratingCount: skill.ratingCount,
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ProfileSection(
                    title: 'Certifications',
                    child: _portfolioBody(
                      loading: loading,
                      failed: failed,
                      empty: portfolio.certifications.isEmpty,
                      emptyText: 'No certifications added yet.',
                      builder: () => Column(
                        children: portfolio.certifications
                            .map(
                              (certificate) => _ReadOnlyCertificationTile(
                                certificate: certificate,
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ProfileSection(
                    title: 'Work Samples',
                    child: _portfolioBody(
                      loading: loading,
                      failed: failed,
                      empty: portfolio.workSamples.isEmpty,
                      emptyText: 'No work samples uploaded yet.',
                      builder: () => Column(
                        children: portfolio.workSamples
                            .map(
                              (sample) =>
                                  _ReadOnlyWorkSampleTile(sample: sample),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          ProfileSection(
            title: 'Employment History',
            child: FutureBuilder<List<WorkerJobHistoryEntry>>(
              future: _history,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const SectionEmptyText(
                    'Could not load this worker\'s job history right now.',
                  );
                }
                final jobs = snapshot.data;
                if (jobs == null) return const _SectionLoading();
                if (jobs.isEmpty) {
                  return const SectionEmptyText('No completed jobs yet.');
                }
                return Column(
                  children: jobs
                      .map((entry) => _EmploymentHistoryRow(entry: entry))
                      .toList(),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          ProfileSection(
            title: 'Recent Feedback',
            child: FutureBuilder<List<GawaGoReview>>(
              future: _reviews,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const SectionEmptyText(
                    'Could not load feedback right now.',
                  );
                }
                final reviews = snapshot.data;
                if (reviews == null) return const _SectionLoading();
                final withContent = reviews
                    .where(
                      (review) =>
                          review.feedback.trim().isNotEmpty ||
                          review.rating != null,
                    )
                    .take(3)
                    .toList();
                if (withContent.isEmpty) {
                  return const SectionEmptyText('No feedback submitted yet.');
                }
                return Column(
                  children: withContent
                      .map((review) => _ApplicantFeedbackItem(review: review))
                      .toList(),
                );
              },
            ),
          ),
          if (widget.mapPanel != null) ...[
            const SizedBox(height: 18),
            widget.mapPanel!,
          ],
        ],
      ),
    );
  }

  Widget _portfolioBody({
    required bool loading,
    required bool failed,
    required bool empty,
    required String emptyText,
    required Widget Function() builder,
  }) {
    if (failed) {
      return const SectionEmptyText(
        'Could not load this worker\'s portfolio right now.',
      );
    }
    if (loading) return const _SectionLoading();
    if (empty) return SectionEmptyText(emptyText);
    return builder();
  }
}

class _SectionLoading extends StatelessWidget {
  const _SectionLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      ),
    );
  }
}

/// Cover photo, identity, the facts a household decides on, and the primary
/// hire action.
class _WorkerProfileHeaderCard extends StatelessWidget {
  const _WorkerProfileHeaderCard({
    required this.subject,
    required this.hireLabel,
    required this.onHire,
    this.locked = false,
  });

  final _WorkerProfileSubject subject;
  final String hireLabel;
  final VoidCallback? onHire;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    const bannerHeight = 168.0;
    const avatarRadius = 38.0;
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GawaGoColors.border, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: bannerHeight + avatarRadius,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: bannerHeight,
                  child: _ProfileBanner(subject: subject),
                ),
                if (subject.isVerified)
                  const Positioned(
                    top: 14,
                    left: 14,
                    child: _VerifiedOverlayPill(),
                  ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: GawaGoColors.surface,
                        shape: BoxShape.circle,
                      ),
                      child: WorkerPhoto(
                        photoUrl: subject.photoUrl,
                        name: subject.displayName,
                        size: avatarRadius * 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            subject.displayName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              color: GawaGoColors.ink,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '@${subject.username}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: GawaGoColors.textMuted, fontSize: 15),
          ),
          const SizedBox(height: 10),
          const Center(child: SoftGreenPill(label: 'Worker')),
          const SizedBox(height: 18),
          const Divider(height: 1, color: GawaGoColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ProfileFactRow(
                  label: 'Barangay',
                  value: subject.locationLabel.isEmpty
                      ? 'Not set'
                      : subject.locationLabel,
                ),
                if (subject.yearsExperience != null)
                  _ProfileFactRow(
                    label: 'Experience',
                    value:
                        '${subject.yearsExperience} '
                        '${subject.yearsExperience == 1 ? 'year' : 'years'}',
                  ),
                if (subject.distanceKm != null)
                  _ProfileFactRow(
                    label: 'Distance',
                    // The backend's distance wording: "0.0 km away" read
                    // oddly under 1 km (mobile household audit, 2026-11-23).
                    value: subject.distanceKm! < 1
                        ? 'Within 1 km'
                        : '${subject.distanceKm!.toStringAsFixed(1)} km away',
                  )
                else if (subject.distanceLabel.isNotEmpty)
                  _ProfileFactRow(
                    label: 'Distance',
                    value: subject.distanceLabel,
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: GawaGoColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Verification: ',
                      style: TextStyle(
                        color: GawaGoColors.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0,
                      ),
                    ),
                    StatusBadge(status: subject.verificationStatus),
                  ],
                ),
                const SizedBox(height: 8),
                _ProfileFactRow(
                  label: 'Rating',
                  value: subject.ratingLabel.isEmpty
                      ? 'No ratings yet'
                      : subject.ratingLabel,
                ),
                _ProfileFactRow(
                  label: 'Jobs Done',
                  value: '${subject.completedJobs}',
                ),
                if (subject.hourlyRate != null ||
                    subject.dailyRate != null) ...[
                  _ProfileFactRow(
                    label: 'Hourly Rate',
                    value: subject.hourlyRate == null
                        ? 'Not disclosed'
                        : 'PHP ${subject.hourlyRate!.toStringAsFixed(2)}',
                  ),
                  _ProfileFactRow(
                    label: 'Daily Rate',
                    value: subject.dailyRate == null
                        ? 'Not disclosed'
                        : 'PHP ${subject.dailyRate!.toStringAsFixed(2)}',
                  ),
                ] else
                  _ProfileFactRow(
                    label: 'Rate',
                    value: subject.rateFallback.isEmpty
                        ? 'Not disclosed'
                        : subject.rateFallback,
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: GawaGoColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (subject.skills.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: subject.skills
                        .map((skill) => _NeutralChip(label: skill))
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                ],
                if (locked) ...[
                  SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: Text(hireLabel),
                      style: OutlinedButton.styleFrom(
                        disabledBackgroundColor: const Color(0xFFECE6D4),
                        disabledForegroundColor: const Color(0xFF6B6656),
                        side: const BorderSide(
                          color: Color(0xFFC9C1A9),
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    "You can send a hire request once this worker's ID is approved.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: GawaGoColors.textMuted,
                    ),
                  ),
                ] else
                  SizedBox(
                    height: 54,
                    child: FilledButton(
                      onPressed: onHire,
                      style: FilledButton.styleFrom(
                        backgroundColor: GawaGoColors.primary,
                        foregroundColor: GawaGoColors.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: GawaGoColors.fontHeading,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                      child: Text(hireLabel),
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

/// The worker's own photo as a cover image. There is only one photo on a
/// profile, so it doubles as the banner; with none, a flat brand panel keeps
/// the card's shape instead of collapsing it.
class _ProfileBanner extends StatelessWidget {
  const _ProfileBanner({required this.subject});

  final _WorkerProfileSubject subject;

  @override
  Widget build(BuildContext context) {
    if (subject.photoUrl.isEmpty) {
      return Container(color: GawaGoColors.deepGreen);
    }
    return Image.network(
      subject.photoUrl,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(color: GawaGoColors.deepGreen),
    );
  }
}

class _VerifiedOverlayPill extends StatelessWidget {
  const _VerifiedOverlayPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: GawaGoColors.deepGreen,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        '✓ Verified',
        style: TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _MatchScoreCard extends StatelessWidget {
  const _MatchScoreCard({
    required this.score,
    required this.basis,
    this.breakdown,
  });

  final double score;
  final String basis;
  final Widget? breakdown;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GawaGoColors.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              WorkerMatchRing(score: score, size: 58),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Match Score',
                      style: TextStyle(
                        fontFamily: GawaGoColors.fontHeading,
                        color: GawaGoColors.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      basis,
                      style: const TextStyle(
                        color: GawaGoColors.textMuted,
                        fontSize: 13.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?breakdown,
        ],
      ),
    );
  }
}

class _ProfileFactRow extends StatelessWidget {
  const _ProfileFactRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(color: GawaGoColors.textMuted),
            ),
          ],
        ),
        style: const TextStyle(
          color: GawaGoColors.ink,
          fontSize: 15,
          height: 1.35,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _NeutralChip extends StatelessWidget {
  const _NeutralChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: GawaGoColors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: GawaGoColors.ink,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// Shown on an applicant's profile until they are hired for this job: the
/// road distance only, since the API withholds their exact location and
/// route before then.
class _WorkerLocationPrivatePanel extends StatelessWidget {
  const _WorkerLocationPrivatePanel({required this.distanceLabel});

  final String distanceLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GawaGoColors.cream,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GawaGoColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_outline, color: GawaGoColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  distanceLabel.isEmpty
                      ? 'Road distance unavailable'
                      : distanceLabel,
                  style: const TextStyle(
                    color: GawaGoColors.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  "This worker hasn't pinned a location on their profile "
                  'yet, so there is nothing to show on the map.',
                  style: TextStyle(color: GawaGoColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What households usually offer for the chosen service, worded by the
/// backend (jobs/rate-guide/), under the rate so a new post starts from a
/// fair figure (spec II.B) -- the twin of the web's RateGuideHint.
class _RateGuideHint extends StatefulWidget {
  const _RateGuideHint({
    required this.skill,
    required this.rateType,
    this.asOnWeb = false,
  });

  final String? skill;
  final String rateType;

  /// The web's .rate-guide-hint (12.5px, #5d6450, 4px above), for Post a Job.
  final bool asOnWeb;

  @override
  State<_RateGuideHint> createState() => _RateGuideHintState();
}

class _RateGuideHintState extends State<_RateGuideHint> {
  String _label = '';
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_RateGuideHint old) {
    super.didUpdateWidget(old);
    if (old.skill != widget.skill || old.rateType != widget.rateType) _load();
  }

  Future<void> _load() async {
    final skill = (widget.skill ?? '').trim();
    final request = ++_request;
    if (skill.isEmpty) {
      if (mounted) setState(() => _label = '');
      return;
    }
    final rateType = switch (widget.rateType) {
      'Per Hour' => 'per_hour',
      'Fixed Rate' => 'fixed',
      _ => 'per_day',
    };
    try {
      final guide = await GawaGoApi.get(
        Uri(
          path: '/jobs/rate-guide/',
          queryParameters: {'skill': skill, 'rate_type': rateType},
        ).toString(),
      );
      if (!mounted || request != _request) return;
      setState(() => _label = (guide['label'] ?? '').toString());
    } catch (_) {
      if (mounted && request == _request) setState(() => _label = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_label.isEmpty) return const SizedBox.shrink();
    if (widget.asOnWeb) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          _label,
          style: const TextStyle(
            fontFamily: GawaGoColors.fontBody,
            fontSize: 12.5,
            height: 1.5,
            color: Color(0xFF5D6450),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text(
        _label,
        style: const TextStyle(fontSize: 12.5, color: GawaGoColors.textMuted),
      ),
    );
  }
}

class _ReadOnlyCertificationTile extends StatelessWidget {
  const _ReadOnlyCertificationTile({required this.certificate});

  final WorkerCertificate certificate;

  @override
  Widget build(BuildContext context) {
    return PortfolioCertificateCard(certificate: certificate);
  }
}

class _ReadOnlyWorkSampleTile extends StatelessWidget {
  const _ReadOnlyWorkSampleTile({required this.sample});

  final WorkSample sample;

  @override
  Widget build(BuildContext context) {
    return PortfolioWorkSampleCard(sample: sample);
  }
}

class _EmploymentHistoryRow extends StatelessWidget {
  const _EmploymentHistoryRow({required this.entry});

  final WorkerJobHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    return EmploymentHistoryCard(
      title: entry.title.isEmpty ? entry.jobType : entry.title,
      householdName: entry.householdName,
      locationLabel: entry.locationLabel,
      completedAt: entry.completedAt,
      skillRatings: entry.skillRatings,
      householdRating: entry.householdRating,
    );
  }
}
