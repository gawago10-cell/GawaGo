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
import '../../../shared/widgets/authenticated_image.dart';
import '../../../shared/widgets/authenticated_shell.dart';
import '../../../shared/widgets/change_password_dialog.dart';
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
import '../../worker/data/worker_models.dart' hide parseBackendDateTime;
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
  // Which My Profile tab opens next: 1 (Feedback & Reviews) when a
  // worker's review notification is tapped, as on the web.
  int _profileTab = 0;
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
        // The web's top bar has no notification tools; the page has its
        // own date filter and "Mark all as read".
        actions: _page == _Page.notifications
            ? const []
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
        onOpenDashboard: () => _select(_Page.dashboard),
      ),
      _Page.myReports => _HouseholdMyReports(
        repository: _repository,
        onGoToDashboard: () => _select(_Page.dashboard),
        onGoToMyJobs: () => _select(_Page.jobs),
      ),
      _Page.profile => _Profile(
        repository: _repository,
        // The Dashboard greets the household by name; this page keeps its
        // own state, so its "Profile saved." line stays.
        onSaved: () => _changed(page: _Page.dashboard),
        onReviewed: () => _changed(page: _Page.jobs),
        initialTab: _profileTab,
      ),
      _Page.reviews => ReviewHistory(
        receivedLoader: _repository.getReceivedReviews,
        givenLoader: _repository.getGivenReviews,
        receivedTitle: 'Feedback from Workers',
        givenTitle: 'Reviews You Gave Workers',
      ),
      _Page.verification => _Verification(
        repository: _repository,
        onSubmitted: _changed,
        onCancel: () => _select(_Page.dashboard),
      ),
      _Page.notifications => _Notifications(
        repository: _repository,
        onOpenPage: _openFromNotification,
        onOpenProfileFeedback: () {
          _profileTab = 1;
          _openFromNotification(_Page.profile);
          // Later reloads of My Profile open on its first tab again.
          WidgetsBinding.instance.addPostFrameCallback((_) => _profileTab = 0);
        },
        onNotificationsChanged: _refreshUnreadCount,
      ),
    };
  }

  /// A tapped notification opens its page freshly loaded, as on the web.
  void _openFromNotification(_Page page) {
    _changed(page: page);
    _select(page);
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
  Future<void> _reportJob(HouseholdJob job) => _fileJobComplaint(context, job);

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
    this.dash = 6,
    this.gap = 4,
  });

  final Color color;
  final double radius;
  final double strokeWidth;
  final double dash;
  final double gap;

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
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dash != dash ||
      oldDelegate.gap != gap;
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
    required this.onOpenDashboard,
  });

  final HouseholdRepository repository;
  final VoidCallback onChanged;

  /// The empty page's "Dashboard" link, where still-active jobs live.
  final VoidCallback onOpenDashboard;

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
        Widget padded(Widget child) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: child,
        );

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            // The web's 12 px page padding; the bottom leaves room for the
            // chat button. The tabs run to the screen's edge, as on the web.
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 96),
            children: [
              padded(
                Semantics(
                  header: true,
                  child: Text(
                    'My Jobs',
                    style: gawagoHeading(
                      fontSize: 24.8,
                      height: 1.15,
                    ).copyWith(letterSpacing: -0.248),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              padded(
                const Text(
                  'Your complete job history — every completed and cancelled '
                  'job in one place.',
                  style: TextStyle(
                    color: GawaGoColors.inkMuted,
                    fontSize: 14.08,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              padded(
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _HistoryStatCard(
                          icon: Icons.check,
                          iconColor: GawaGoColors.onPrimary,
                          background: GawaGoColors.primary,
                          value: '${completedJobs.length}',
                          label: 'Jobs Completed',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HistoryStatCard(
                          glyph: '₱',
                          iconColor: GawaGoColors.cream,
                          background: GawaGoColors.leafDeep,
                          value: 'PHP ${totalSpent.toStringAsFixed(2)}',
                          label: 'Estimated Spend',
                          note: hourlyLeftOut > 0
                              ? 'At the agreed rates; $hourlyLeftOut hourly '
                                    'job${hourlyLeftOut == 1 ? '' : 's'} not '
                                    'counted'
                              : 'At the agreed rates',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HistoryStatCard(
                          icon: Icons.star_rounded,
                          iconColor: GawaGoColors.leafDeep,
                          background: const Color(0x4D9EBF5E),
                          value: avgRatingGiven == null
                              ? '—'
                              : avgRatingGiven.toStringAsFixed(1),
                          label: 'Avg Rating Given',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (historyJobs.isEmpty)
                padded(
                  _MyJobsEmptyCard(onOpenDashboard: widget.onOpenDashboard),
                )
              else ...[
                _MyJobsTabs(
                  selected: _filter,
                  allCount: historyJobs.length,
                  completedCount: completedJobs.length,
                  cancelledCount: cancelledJobs.length,
                  onChanged: (value) => setState(() => _filter = value),
                ),
                const SizedBox(height: 17.6),
                for (final (index, job) in visible.indexed) ...[
                  if (index > 0) const SizedBox(height: 24),
                  padded(
                    _HistoryJobCard(
                      job: job,
                      review: givenReviews
                          .where((review) => review.jobId == job.id)
                          .firstOrNull,
                      onRate: () => _rateWorker(job),
                      onReport: () => _fileJobComplaint(context, job),
                    ),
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

/// One of the three tiles over My Jobs (the web's .household-history-stat):
/// a small coloured icon, the figure, and its label, side by side.
class _HistoryStatCard extends StatelessWidget {
  const _HistoryStatCard({
    this.icon,
    this.glyph,
    required this.iconColor,
    required this.background,
    required this.value,
    required this.label,
    this.note,
  });

  // An icon, or a currency sign Material has no icon for (the peso).
  final IconData? icon;
  final String? glyph;
  final Color iconColor;
  final Color background;
  final String value;
  final String label;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30.4,
            height: 30.4,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: glyph != null
                ? Text(
                    glyph!,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: iconColor,
                    ),
                  )
                : Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(height: 5.6),
          Text(
            value,
            style: const TextStyle(
              fontFamily: GawaGoColors.fontHeading,
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w800,
              color: GawaGoColors.ink,
            ),
          ),
          // A small label on the card's 24 px lines, as on the web.
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.52,
              height: 24 / 11.52,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w600,
              color: GawaGoColors.inkMuted,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(
              note!,
              style: const TextStyle(
                fontSize: 11.84,
                height: 1.5,
                color: GawaGoColors.textFaint,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// No finished jobs: the web's centred note pointing to the Dashboard.
class _MyJobsEmptyCard extends StatefulWidget {
  const _MyJobsEmptyCard({required this.onOpenDashboard});

  final VoidCallback onOpenDashboard;

  @override
  State<_MyJobsEmptyCard> createState() => _MyJobsEmptyCardState();
}

class _MyJobsEmptyCardState extends State<_MyJobsEmptyCard> {
  late final _link = TapGestureRecognizer()
    ..onTap = () => widget.onOpenDashboard();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text:
                  'No finished jobs yet. Once a job is completed or '
                  'cancelled, it’ll show up here. Still-active jobs live '
                  'on your ',
            ),
            TextSpan(
              text: 'Dashboard',
              recognizer: _link,
              style: const TextStyle(
                color: GawaGoColors.leafText,
                decoration: TextDecoration.underline,
                decorationColor: GawaGoColors.leafText,
              ),
            ),
            const TextSpan(text: '.'),
          ],
        ),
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

/// All Jobs / Completed / Cancelled in one pale bar (the web's
/// .household-history-tabs). Like the web it is wider than a phone; here it
/// scrolls sideways.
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
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: GawaGoColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: GawaGoColors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, (value, label, count)) in [
              ('all', 'All Jobs', allCount),
              ('completed', 'Completed', completedCount),
              ('cancelled', 'Cancelled', cancelledCount),
            ].indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              _MyJobsTabButton(
                label: label,
                count: count,
                selected: selected == value,
                onTap: () => onChanged(value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MyJobsTabButton extends StatelessWidget {
  const _MyJobsTabButton({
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
    final ink = selected ? GawaGoColors.cream : GawaGoColors.inkMuted;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? GawaGoColors.ink : Colors.transparent,
        shadowColor: const Color(0x0F000000),
        elevation: selected ? 1 : 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(
            color: selected ? GawaGoColors.ink : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 40.5,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.92,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 7.2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 0.8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? GawaGoColors.cream.withValues(alpha: 0.2)
                          : GawaGoColors.line,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11.52,
                        height: 1.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _historyCancelledStripe = Color(0xFFB6AA8F);
const _historyMutedChip = Color(0xFFF0EFE9);

/// One finished job on My Jobs, part for part the web's
/// .household-history-card: a 4 px stripe (green, or grey when cancelled),
/// the title and status, the dates, then either the cancellation note or
/// the worker, the rate and the household's rating.
class _HistoryJobCard extends StatelessWidget {
  const _HistoryJobCard({
    required this.job,
    required this.review,
    required this.onRate,
    required this.onReport,
  });

  final HouseholdJob job;
  final GawaGoReview? review;
  final VoidCallback onRate;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final isCancelled = _normalizedJobStatus(job.status) == 'cancelled';
    final card = Container(
      decoration: BoxDecoration(
        color: isCancelled ? GawaGoColors.surfaceMuted : GawaGoColors.surface,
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
            Container(
              height: 4,
              color: isCancelled
                  ? _historyCancelledStripe
                  : GawaGoColors.primary,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      job.title,
                      style: const TextStyle(
                        fontFamily: GawaGoColors.fontHeading,
                        fontSize: 16.8,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.168,
                        color: GawaGoColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 11.2),
                  _HistoryPill(
                    label: statusText(job.statusLabel, job.status),
                    color: isCancelled
                        ? const Color(0xFF6A6A62)
                        : GawaGoColors.leafText,
                    background: isCancelled
                        ? _historyMutedChip
                        : GawaGoColors.leafTint,
                    vertical: 3.52,
                    horizontal: 10.4,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 5.6, 16, 0),
              child: Text(
                '${job.jobType} · '
                '${job.locationLabel.trim().isEmpty ? "Location not set" : _barangay(job)}',
                style: const TextStyle(
                  fontSize: 13.28,
                  height: 1.5,
                  color: GawaGoColors.inkMuted,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10.4, 16, 6.4),
              child: JobScheduleBox(
                startDate: job.jobStartDate,
                endDate: job.jobEndDate,
                workingDays: job.estimatedWorkingDays,
                finished: _normalizedJobStatus(job.status) == 'completed',
                cancelled: isCancelled,
              ),
            ),
            if (isCancelled)
              _HistoryCancelledNote(job: job, onReport: onReport)
            else
              _HistoryCardBody(
                job: job,
                review: review,
                onRate: onRate,
                onReport: onReport,
              ),
          ],
        ),
      ),
    );
    // The web fades a cancelled card a little (opacity: 0.88).
    return isCancelled ? Opacity(opacity: 0.88, child: card) : card;
  }
}

class _HistoryPill extends StatelessWidget {
  const _HistoryPill({
    required this.label,
    required this.color,
    required this.background,
    required this.vertical,
    required this.horizontal,
  });

  final String label;
  final Color color;
  final Color background;
  final double vertical;
  final double horizontal;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.52,
          height: 1.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// "File a Complaint" in the web's small red link style, flag optional.
class _HistoryComplaintLink extends StatelessWidget {
  const _HistoryComplaintLink({required this.onTap, this.flag = true});

  final VoidCallback onTap;
  final bool flag;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: _complaintInk,
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 19.2),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        alignment: Alignment.centerLeft,
        textStyle: _complaintStyle,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (flag) ...[
            const Icon(Icons.flag_outlined, size: 12, color: _complaintInk),
            const SizedBox(width: 5.6),
          ],
          const Text('File a Complaint'),
        ],
      ),
    );
  }
}

/// The dark round "Rate Worker" / "Rate now" button.
class _HistoryRateButton extends StatelessWidget {
  const _HistoryRateButton({
    required this.label,
    required this.onPressed,
    this.star = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool star;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: GawaGoColors.ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: GawaGoColors.ink.withValues(alpha: 0.5),
        disabledForegroundColor: Colors.white,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: GawaGoColors.fontBody,
          fontSize: 13.28,
          fontWeight: FontWeight.w700,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (star) ...[
            const Icon(
              Icons.star_rounded,
              size: 15,
              color: GawaGoColors.primary,
            ),
            const SizedBox(width: 6.4),
          ],
          Text(label),
        ],
      ),
    );
  }
}

/// "×" and who, if anyone, was booked when the job was called off.
class _HistoryCancelledNote extends StatelessWidget {
  const _HistoryCancelledNote({required this.job, required this.onReport});

  final HouseholdJob job;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    // Who was booked when the job was called off (hires stay on record).
    // Every cancelled job said nobody was hired, even one called off after
    // hiring (My Jobs audit, 2026-11-13).
    final bookedNames = job.applications
        .where(
          (application) =>
              application.status == 'hired' ||
              application.status == 'completed',
        )
        .map(
          (application) => application.workerName.isNotEmpty
              ? application.workerName
              : (application.workerUsername.isNotEmpty
                    ? application.workerUsername
                    : 'A worker'),
        )
        .toList();
    final reason = job.cancelReason.trim();
    // 14.4 px above on the web, its margin merging with the dates' 6.4.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 29,
            height: 29,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: _historyMutedChip,
              shape: BoxShape.circle,
            ),
            child: const Text(
              '×',
              style: TextStyle(
                fontSize: 17.6,
                height: 1,
                color: Color(0xFF888275),
              ),
            ),
          ),
          const SizedBox(width: 11.2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bookedNames.isEmpty
                      ? 'No worker was hired'
                      : 'Cancelled after hiring ${bookedNames.join(', ')}',
                  style: const TextStyle(
                    fontSize: 14.4,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                    color: GawaGoColors.ink,
                  ),
                ),
                const SizedBox(height: 2.4),
                Text(
                  bookedNames.isEmpty
                      ? 'Job was cancelled before a worker was hired.'
                            '${reason.isEmpty ? '' : ' Your reason: “$reason”'}'
                      : (reason.isEmpty
                            ? 'No reason was recorded.'
                            : 'Your reason: “$reason”'),
                  style: const TextStyle(
                    fontSize: 13.28,
                    height: 1.5,
                    color: GawaGoColors.inkMuted,
                  ),
                ),
                if (job.applications.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _HistoryComplaintLink(onTap: onReport, flag: false),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Under a rule: the worker (avatar, name, rating, tags), the rate, then
/// the household's rating or the Rate Worker button.
class _HistoryCardBody extends StatelessWidget {
  const _HistoryCardBody({
    required this.job,
    required this.review,
    required this.onRate,
    required this.onReport,
  });

  final HouseholdJob job;
  final GawaGoReview? review;
  final VoidCallback onRate;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final worker = _workerToReview(job);
    final name = worker == null
        ? ''
        : (worker.workerName.isNotEmpty
              ? worker.workerName
              : worker.workerUsername);
    final verified =
        (worker?.workerVerificationStatus ?? '').toLowerCase() == 'verified';
    final ratingLabel = worker == null
        ? ''
        : (double.tryParse(worker.workerRatingLabel) ?? 0) > 0
        ? worker.workerRatingLabel
        : 'New';
    final reviews = worker?.workerRatingCount ?? 0;
    final skill = worker?.workerSkills.firstOrNull;
    final given = review;
    final score = given?.rating ?? 0;
    final stars = score.round();
    return Container(
      // 12 px above on the web, its margin merging with the dates' 6.4.
      margin: const EdgeInsets.only(top: 5.6),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: GawaGoColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: GawaGoColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  worker == null
                      ? '?'
                      : name.characters.take(2).toString().toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12.48,
                    fontWeight: FontWeight.w800,
                    color: GawaGoColors.onPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: worker == null
                            ? 'Worker record unavailable'
                            : name,
                        children: [
                          if (verified)
                            const TextSpan(
                              text: '  ✓',
                              semanticsLabel: ', verified',
                              style: TextStyle(
                                fontSize: 12.8,
                                color: GawaGoColors.leafText,
                              ),
                            ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 15.2,
                        height: 1.5,
                        fontWeight: FontWeight.w800,
                        color: GawaGoColors.ink,
                      ),
                    ),
                    if (worker != null) ...[
                      const SizedBox(height: 3.2),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: GawaGoColors.primary,
                          ),
                          const SizedBox(width: 4.8),
                          Flexible(
                            child: Text(
                              '$ratingLabel · $reviews '
                              '${reviews == 1 ? 'review' : 'reviews'}',
                              style: const TextStyle(
                                fontSize: 12.8,
                                height: 1.5,
                                color: GawaGoColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7.2),
                      Wrap(
                        spacing: 5.6,
                        runSpacing: 5.6,
                        children: [
                          if (skill != null)
                            _HistoryPill(
                              label: skill,
                              color: GawaGoColors.inkMuted,
                              background: const Color(0xFFF1EFE8),
                              vertical: 2.56,
                              horizontal: 9.6,
                            ),
                          _HistoryPill(
                            label: verified ? 'Verified' : 'Not Yet Verified',
                            color: GawaGoColors.leafText,
                            background: GawaGoColors.leafTint,
                            vertical: 2.56,
                            horizontal: 9.6,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9.6),
          Text(
            _rateLabel(job),
            style: const TextStyle(
              fontSize: 16.8,
              height: 1.5,
              fontWeight: FontWeight.w800,
              color: GawaGoColors.ink,
            ),
          ),
          const SizedBox(height: 8.8),
          if (given != null) ...[
            Text(
              given.isAutomatic ? 'AUTOMATIC RATING' : 'YOUR RATING',
              style: const TextStyle(
                fontSize: 11.2,
                height: 1.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.56,
                color: GawaGoColors.inkMuted,
              ),
            ),
            const SizedBox(height: 3.2),
            Semantics(
              label: 'Rated ${score.toStringAsFixed(1)} out of 5',
              excludeSemantics: true,
              child: Row(
                children: [
                  for (var star = 1; star <= 5; star++) ...[
                    Icon(
                      Icons.star_rounded,
                      size: 15,
                      color: star > stars
                          ? GawaGoColors.line
                          : GawaGoColors.primary,
                    ),
                    const SizedBox(width: 6),
                  ],
                  const SizedBox(width: 2),
                  Text(
                    '${score.toStringAsFixed(1)}/5',
                    style: const TextStyle(
                      fontSize: 13.6,
                      height: 1.5,
                      fontWeight: FontWeight.w700,
                      color: GawaGoColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            if (given.isAutomatic) ...[
              const SizedBox(height: 4),
              const Text(
                'Given automatically because the job wasn’t rated in '
                'time.',
                style: TextStyle(
                  fontSize: 12.48,
                  height: 1.5,
                  color: GawaGoColors.textFaint,
                ),
              ),
            ],
            // The automatic 3.5 hid the Rate button, though a real rating
            // still replaces it.
            if (given.isAutomatic && job.canReview) ...[
              const SizedBox(height: 8),
              _HistoryRateButton(
                label: 'Rate now',
                onPressed: worker == null ? null : onRate,
              ),
            ],
            if (given.feedback.trim().isNotEmpty) ...[
              const SizedBox(height: 5.6),
              Text(
                '“${given.feedback.trim()}”',
                style: const TextStyle(
                  fontSize: 13.76,
                  height: 1.45,
                  fontStyle: FontStyle.italic,
                  color: GawaGoColors.ink,
                ),
              ),
            ],
            const SizedBox(height: 8),
            _HistoryComplaintLink(onTap: onReport),
          ] else
            Wrap(
              spacing: 11.2,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _HistoryRateButton(
                  label: 'Rate Worker',
                  star: true,
                  onPressed: worker == null ? null : onRate,
                ),
                _HistoryComplaintLink(onTap: onReport),
              ],
            ),
        ],
      ),
    );
  }
}

/// The complaint form for one of the household's jobs, with its applicants
/// to choose from (Dashboard and My Jobs).
Future<void> _fileJobComplaint(BuildContext context, HouseholdJob job) async {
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
  if (!submitted || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Complaint submitted. Our admin team will review it.'),
    ),
  );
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
  final unverified = blocked == 'Not verified yet';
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
        // A worker who has not applied or been invited still shows on the
        // map, as their general area; the exact pin comes with an application.
        mapPanel: _approximateWorkerMap(job, worker),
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

/// The worker's general area (about 1 km) against the job site, for a worker
/// the household has not heard from yet. Null without a saved pin.
Widget? _approximateWorkerMap(HouseholdJob job, RecommendedWorker worker) {
  final lat = worker.approximateLatitude;
  final lng = worker.approximateLongitude;
  if (lat == null || lng == null) return null;
  return LocationRouteMap(
    start: LatLng(lat, lng),
    end: LatLng(job.latitude, job.longitude),
    startLabel: 'Worker',
    endLabel: 'Job',
    approximateStart: true,
    routePoints: worker.approximateRoute
        .map((point) => LatLng(point[0], point[1]))
        .toList(),
    headline: worker.distanceLabel.isEmpty
        ? 'Road distance unavailable'
        : worker.distanceLabel,
  );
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
  const _Profile({
    required this.repository,
    required this.onSaved,
    required this.onReviewed,
    this.initialTab = 0,
  });

  final HouseholdRepository repository;
  final VoidCallback onSaved;

  /// A worker was rated from the Feedback tab: My Jobs changes too.
  final VoidCallback onReviewed;

  /// 0 Profile, 1 Feedback & Reviews, 2 Password.
  final int initialTab;

  @override
  State<_Profile> createState() => _ProfileState();
}

typedef _ProfileData = (
  HouseholdProfile,
  List<GawaGoReview>,
  List<GawaGoReview>,
  List<HouseholdJob>,
);

class _ProfileState extends State<_Profile> {
  late final int _initialTab = widget.initialTab;
  late Future<_ProfileData> _future = _load();

  Future<_ProfileData> _load() async {
    final values = await Future.wait([
      widget.repository.getProfile(),
      widget.repository.getReceivedReviews(),
      widget.repository.getGivenReviews(),
      widget.repository.getMyJobs(),
    ]);
    return (
      values[0] as HouseholdProfile,
      values[1] as List<GawaGoReview>,
      values[2] as List<GawaGoReview>,
      values[3] as List<HouseholdJob>,
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ProfileData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError && !snapshot.hasData) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final (profile, received, given, jobs) = snapshot.data!;
        return _ProfileForm(
          profile: profile,
          receivedReviews: received,
          givenReviews: given,
          jobs: jobs,
          repository: widget.repository,
          initialTab: _initialTab,
          onSaved: () {
            widget.onSaved();
            _reload();
          },
          onReviewed: () {
            widget.onReviewed();
            _reload();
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
    required this.jobs,
    required this.repository,
    required this.onSaved,
    required this.onReviewed,
    this.initialTab = 0,
  });

  final HouseholdProfile profile;
  final List<GawaGoReview> receivedReviews;
  final List<GawaGoReview> givenReviews;
  final List<HouseholdJob> jobs;
  final HouseholdRepository repository;
  final VoidCallback onSaved;
  final VoidCallback onReviewed;
  final int initialTab;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

/// The household's My Profile, laid out as the website's at phone width:
/// the summary card, then "Edit Profile Information" -- locked (dashed
/// boxes) until Edit Profile is pressed, as on the web. Feedback & Reviews
/// and Password are the other two tabs.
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
  late final _street = TextEditingController(
    text: _streetFromLocation(widget.profile.locationLabel),
  );
  late String? _barangay = _barangayFromText(widget.profile.locationLabel);
  String? _photoPath;
  bool _saving = false;
  late int _tab = widget.initialTab;

  /// The web's form is locked until Edit Profile is pressed.
  bool _editing = false;

  /// The line under the form after a save: "Profile saved." or what went
  /// wrong (the web's .household-profile-notice).
  ({bool ok, String message})? _notice;

  /// Problems shown under each field. The phone (and any other refusal) only
  /// came back as a passing SnackBar from the server (mobile household
  /// audit, 2026-11-23).
  Map<String, String> _fieldErrors = {};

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

  void _clearFieldError(String field) {
    setState(() => _fieldErrors = {..._fieldErrors}..remove(field));
  }

  void _startEditing() {
    setState(() {
      _editing = true;
      _notice = null;
    });
  }

  /// Back out of editing: the saved details come back, as on the web.
  void _cancelEditing() {
    final profile = widget.profile;
    setState(() {
      _first.text = profile.firstName;
      _last.text = profile.lastName;
      _email.text = profile.email;
      _phone.text = sanitizePhilippinesPhone(profile.phone);
      _street.text = _streetFromLocation(profile.locationLabel);
      _barangay = _barangayFromText(profile.locationLabel);
      _emailPassword.clear();
      _photoPath = null;
      _fieldErrors = {};
      _notice = null;
      _editing = false;
    });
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
    if (_barangay == null) errors['barangay'] = 'Select your barangay.';
    setState(() {
      _fieldErrors = errors;
      _notice = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      // The website sends no map pin from here; the saved one is kept.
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
      }, profilePhotoPath: _photoPath);
      if (!mounted) return;
      setState(() {
        _emailPassword.clear();
        _editing = false;
        _notice = (ok: true, message: 'Profile saved.');
      });
      widget.onSaved();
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
      setState(() {
        if (fieldErrors.isNotEmpty) {
          _fieldErrors = fieldErrors;
        } else {
          _notice = (ok: false, message: friendlyApiError(error));
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rate(HouseholdJob job) async {
    final submitted = await _rateJobWorker(context, widget.repository, job);
    if (submitted) widget.onReviewed();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      // The web's 12 px page padding; the bottom leaves room for the chat
      // button.
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Semantics(
          header: true,
          child: Text(
            'My Profile',
            style: gawagoHeading(
              fontSize: 24.8,
              height: 1.2,
            ).copyWith(letterSpacing: -0.248),
          ),
        ),
        const SizedBox(height: 12),
        ProfileTabs(
          labels: const ['Profile', 'Feedback & Reviews', 'Password'],
          selected: _tab,
          onChanged: (index) => setState(() => _tab = index),
        ),
        const SizedBox(height: 16),
        if (_tab == 0) ..._profileTab(),
        if (_tab == 1) ..._feedbackTab(),
        if (_tab == 2)
          const _ProfileCard(
            title: 'Change Password',
            headerInset: false,
            // The web's form sits 16 px under the header with 16/20 px
            // padding of its own.
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 32, 20, 16),
              child: ChangePasswordForm(),
            ),
          ),
      ],
    );
  }

  List<Widget> _profileTab() {
    final profile = widget.profile;
    final name = [
      _first.text.trim(),
      _last.text.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    final phone = sanitizePhilippinesPhone(_phone.text);
    final email = _email.text.trim();
    final locked = !_editing;
    return [
      _ProfileCard(
        title: 'My Profile',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              child: Column(
                children: [
                  _ProfileAvatar(
                    letter: _first.text.trim().isEmpty
                        ? 'H'
                        : _first.text.trim().characters.first.toUpperCase(),
                    localPhotoPath: _photoPath,
                    photoUrl: profile.profilePhotoUrl,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    name.isEmpty ? profile.username : name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: GawaGoColors.fontHeading,
                      fontSize: 20,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.2,
                      color: GawaGoColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '@${profile.username.isEmpty ? 'household' : profile.username}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      const _ProfileBadge(
                        label: 'Household',
                        tone: _ProfileBadgeTone.leaf,
                      ),
                      _verificationBadge(profile),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _ProfileFact(label: 'Account Type', value: 'Household'),
                  _ProfileFact(label: 'Barangay', value: _barangay ?? ''),
                  _ProfileFact(
                    label: 'Phone Number',
                    value: phone.isEmpty ? '' : '+63 $phone',
                  ),
                  _ProfileFact(label: 'Email', value: email),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      _ProfileCard(
        title: 'Edit Profile Information',
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (locked) ...[
                const Text(
                  'Press Edit Profile to change these details.',
                  style: TextStyle(
                    fontSize: 13.6,
                    height: 1.5,
                    color: GawaGoColors.textFaint,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _ProfileFormLabel('Profile Photo'),
              const SizedBox(height: 4),
              _ProfileFileBox(
                locked: locked,
                filename: _photoPath == null
                    ? 'No file chosen'
                    : _photoPath!.split(RegExp(r'[/\\]')).last,
                onChoose: _pickPhoto,
              ),
              const SizedBox(height: 4),
              const Text(
                'Accepted: JPG, PNG. Use a clear profile photo.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: GawaGoColors.inkMuted,
                ),
              ),
              if (_photoPath != null || profile.profilePhotoUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: GawaGoColors.inputBorder),
                    ),
                    child: _photoPath != null
                        ? (kIsWeb
                              ? Image.network(_photoPath!, fit: BoxFit.cover)
                              : Image.file(
                                  File(_photoPath!),
                                  fit: BoxFit.cover,
                                ))
                        : Image.network(
                            profile.profilePhotoUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ..._spacedFields([
                _ProfileFormField(
                  label: 'First Name',
                  error: _fieldErrors['first'],
                  child: _ProfileInputBox(
                    controller: _first,
                    locked: locked,
                    onChanged: (_) => _clearFieldError('first'),
                  ),
                ),
                _ProfileFormField(
                  label: 'Last Name',
                  error: _fieldErrors['last'],
                  child: _ProfileInputBox(
                    controller: _last,
                    locked: locked,
                    onChanged: (_) => _clearFieldError('last'),
                  ),
                ),
                _ProfileFormField(
                  label: 'Username',
                  // Never editable, as on the web, but drawn like the rest.
                  child: _ProfileInputBox(
                    controller: _username,
                    locked: locked,
                    editable: false,
                  ),
                ),
                _ProfileFormField(
                  label: 'Email',
                  error: _fieldErrors['email'],
                  child: _ProfileInputBox(
                    controller: _email,
                    locked: locked,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) => _clearFieldError('email'),
                  ),
                ),
                _ProfileFormField(
                  key: const ValueKey('household-profile-phone'),
                  label: 'Phone Number',
                  error: _fieldErrors['phone'],
                  child: Row(
                    children: [
                      _ProfileBoxFrame(
                        locked: locked,
                        width: 55,
                        child: Text('+63', style: _jobFormText(16)),
                      ),
                      Expanded(
                        child: Transform.translate(
                          // The input group's boxes share their middle line.
                          offset: const Offset(-1, 0),
                          child: _ProfileInputBox(
                            controller: _phone,
                            locked: locked,
                            hint: '9XXXXXXXXX',
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            onChanged: (_) => _clearFieldError('phone'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_editing && _emailChanged)
                  _ProfileFormField(
                    key: const ValueKey('household-email-password'),
                    label: 'Current password',
                    error: _fieldErrors['emailPassword'],
                    help: 'Needed to change your email.',
                    child: _ProfileInputBox(
                      controller: _emailPassword,
                      locked: false,
                      obscureText: true,
                      onChanged: (_) => _clearFieldError('emailPassword'),
                    ),
                  ),
                _ProfileFormField(
                  label: 'Barangay',
                  error: _fieldErrors['barangay'],
                  child: locked
                      ? _ProfileBoxFrame(
                          locked: true,
                          child: Text(
                            _barangay ?? '---Select Barangay---',
                            style: _jobFormText(16),
                          ),
                        )
                      : _JobSelectBox(
                          value: _barangay,
                          hint: '---Select Barangay---',
                          items: gawagoBarangays,
                          invalid: _fieldErrors['barangay'] != null,
                          onChanged: (value) => setState(() {
                            _barangay = value;
                            _fieldErrors = {..._fieldErrors}
                              ..remove('barangay');
                          }),
                        ),
                ),
                _ProfileFormField(
                  label: 'Street / House No.',
                  child: _ProfileInputBox(controller: _street, locked: locked),
                ),
              ]),
              if (_notice != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _notice!.message,
                      style: TextStyle(
                        fontSize: 14.72,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                        color: _notice!.ok
                            ? GawaGoColors.leafDeep
                            : const Color(0xFF9B2F22),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 36),
              Row(
                children: [
                  if (_editing) ...[
                    OutlinedButton(
                      onPressed: _saving ? null : _cancelEditing,
                      style: _jobButtonStyle(
                        filled: false,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 44),
                        fontSize: 16,
                      ),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving
                          ? null
                          : (_editing ? _save : _startEditing),
                      style: _jobButtonStyle(
                        filled: true,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 44),
                        fontSize: 16,
                      ),
                      child: Text(
                        _saving
                            ? 'Saving...'
                            : (_editing ? 'Save Changes' : 'Edit Profile'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }

  /// The web's grid puts 12 px between fields.
  List<Widget> _spacedFields(List<Widget> fields) => [
    for (var i = 0; i < fields.length; i++) ...[
      if (i > 0) const SizedBox(height: 12),
      fields[i],
    ],
  ];

  Widget _verificationBadge(HouseholdProfile profile) {
    final status = profile.verificationStatus.trim().toLowerCase();
    final request = profile.verificationRequestStatus.trim().toLowerCase();
    if (status == 'verified') {
      return const _ProfileBadge(
        label: 'Verified',
        tone: _ProfileBadgeTone.leaf,
      );
    }
    if (request == 'pending') {
      return const _ProfileBadge(
        label: 'Under Review',
        tone: _ProfileBadgeTone.gold,
      );
    }
    if (request == 'rejected' || status == 'rejected') {
      return const _ProfileBadge(
        label: 'Rejected',
        tone: _ProfileBadgeTone.red,
      );
    }
    return const _ProfileBadge(
      label: 'Not Yet Verified',
      tone: _ProfileBadgeTone.gold,
    );
  }

  List<Widget> _feedbackTab() {
    // Finished jobs whose worker the household hasn't rated, including
    // those an automatic 3.5 stands in for: that can still be replaced.
    final waiting = widget.jobs
        .where(
          (job) =>
              _normalizedJobStatus(job.status) == 'completed' && job.canReview,
        )
        .toList();
    // Only what the household wrote: the automatic 3.5 for a job it didn't
    // rate in time isn't a review it submitted.
    final written =
        widget.givenReviews.where((review) => !review.isAutomatic).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [
      const SizedBox(height: 8),
      Semantics(
        header: true,
        child: Text(
          'Feedback & Rating',
          style: gawagoHeading(
            fontSize: 19.2,
            height: 1.2,
            fontWeight: FontWeight.w800,
          ).copyWith(letterSpacing: -0.192),
        ),
      ),
      const SizedBox(height: 13.6),
      if (waiting.isNotEmpty) ...[
        _ProfileCard(
          title: 'Waiting for your rating',
          headerInset: false,
          child: _ReviewItemList(
            children: [
              for (final job in waiting)
                _WaitingRatingItem(
                  job: job,
                  review: widget.givenReviews
                      .where((review) => review.jobId == job.id)
                      .firstOrNull,
                  onRate: () => _rate(job),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
      ],
      _ReviewsPanel(
        title: 'Feedback from Workers',
        reviews: widget.receivedReviews,
        emptyMessage: 'No worker feedback yet.',
      ),
      const SizedBox(height: 16),
      _ReviewsPanel(
        title: 'Reviews You Submitted',
        reviews: written,
        given: true,
        emptyMessage: 'No submitted reviews yet.',
      ),
    ];
  }
}

/// A web .profile-card: a header over a rule, then the body. With
/// [headerInset] the header's rule stops at the card's padding (the summary
/// and edit cards); without it the rule runs edge to edge (feedback and
/// password cards).
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.title,
    required this.child,
    this.headerInset = true,
    this.action,
  });

  final String title;
  final Widget child;
  final bool headerInset;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final header = Container(
      padding: headerInset
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12.8)
          : const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: GawaGoColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: headerInset ? FontWeight.w700 : FontWeight.w800,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: headerInset ? 16 : 0),
            child: header,
          ),
          SizedBox(height: headerInset ? 16 : 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.letter,
    required this.localPhotoPath,
    required this.photoUrl,
  });

  final String letter;
  final String? localPhotoPath;
  final String photoUrl;

  @override
  Widget build(BuildContext context) {
    ImageProvider? image;
    if (localPhotoPath != null) {
      image = kIsWeb
          ? NetworkImage(localPhotoPath!)
          : FileImage(File(localPhotoPath!));
    } else if (photoUrl.isNotEmpty) {
      image = NetworkImage(photoUrl);
    }
    return Container(
      width: 84,
      height: 84,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GawaGoColors.input,
        shape: BoxShape.circle,
        border: Border.all(color: GawaGoColors.line, width: 2),
        image: image == null
            ? null
            : DecorationImage(image: image, fit: BoxFit.cover),
      ),
      child: image == null
          ? Text(
              letter,
              style: const TextStyle(
                fontSize: 32,
                height: 1,
                fontWeight: FontWeight.w700,
                color: GawaGoColors.inkMuted,
              ),
            )
          : null,
    );
  }
}

enum _ProfileBadgeTone { leaf, gold, red }

/// The web's rounded badges under the name: green, or gold while not yet
/// verified, or red when rejected.
class _ProfileBadge extends StatelessWidget {
  const _ProfileBadge({required this.label, required this.tone});

  final String label;
  final _ProfileBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final (ink, fill, line) = switch (tone) {
      _ProfileBadgeTone.leaf => (
        GawaGoColors.leafText,
        GawaGoColors.leafTint,
        const Color(0x739EBF5E),
      ),
      _ProfileBadgeTone.gold => (
        const Color(0xFF7A5412),
        const Color(0x29D6AA48),
        const Color(0x73C49234),
      ),
      _ProfileBadgeTone.red => (
        const Color(0xFF9B2F22),
        const Color(0x1A9B2F22),
        const Color(0x739B2F22),
      ),
    };
    return Container(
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
    );
  }
}

/// "Account Type: Household" and the like under the badges.
class _ProfileFact extends StatelessWidget {
  const _ProfileFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value.trim().isEmpty ? 'Not set' : value),
          ],
        ),
        style: const TextStyle(
          fontSize: 14,
          height: 1.5,
          color: GawaGoColors.ink,
        ),
      ),
    );
  }
}

class _ProfileFormLabel extends StatelessWidget {
  const _ProfileFormLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: _jobFormText(
        14,
        weight: FontWeight.w700,
        family: GawaGoColors.fontHeading,
      ),
    );
  }
}

/// A label over its box, with an error or help line under it.
class _ProfileFormField extends StatelessWidget {
  const _ProfileFormField({
    super.key,
    required this.label,
    required this.child,
    this.error,
    this.help,
  });

  final String label;
  final Widget child;
  final String? error;
  final String? help;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ProfileFormLabel(label),
        const SizedBox(height: 4),
        child,
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error!,
              style: _jobFormText(14, color: _jobFormErrorInk),
            ),
          )
        else if (help != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              help!,
              style: _jobFormText(14, color: GawaGoColors.inkMuted),
            ),
          ),
      ],
    );
  }
}

/// The box around a profile input: beige with a solid line while editing,
/// and only a faint dashed outline while locked, as on the web.
class _ProfileBoxFrame extends StatelessWidget {
  const _ProfileBoxFrame({
    required this.locked,
    required this.child,
    this.width,
    this.height = 38,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  final bool locked;
  final Widget child;
  final double? width;
  final double height;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: width,
      height: height,
      padding: padding,
      alignment: Alignment.centerLeft,
      decoration: locked
          ? null
          : BoxDecoration(
              color: GawaGoColors.input,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: GawaGoColors.inputBorder),
            ),
      child: child,
    );
    if (!locked) return box;
    return CustomPaint(
      foregroundPainter: const _DashedBoxPainter(
        color: Color(0x1F1F2A19),
        radius: 10,
        strokeWidth: 1,
        dash: 3,
        gap: 3,
      ),
      child: box,
    );
  }
}

class _ProfileInputBox extends StatelessWidget {
  const _ProfileInputBox({
    required this.controller,
    required this.locked,
    this.hint,
    this.keyboardType,
    this.maxLength,
    this.obscureText = false,
    this.editable = true,
    this.onChanged,
  });

  final TextEditingController controller;
  final bool locked;

  /// False for a field that can never change here (the username).
  final bool editable;
  final String? hint;
  final TextInputType? keyboardType;
  final int? maxLength;
  final bool obscureText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return _ProfileBoxFrame(
      locked: locked,
      child: TextField(
        controller: controller,
        enabled: !locked && editable,
        keyboardType: keyboardType,
        maxLength: maxLength,
        obscureText: obscureText,
        onChanged: onChanged,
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

/// The web's file input: "Choose File | No file chosen" in a 44 px box.
class _ProfileFileBox extends StatelessWidget {
  const _ProfileFileBox({
    required this.locked,
    required this.filename,
    required this.onChoose,
  });

  final bool locked;
  final String filename;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      // Its own node, or the label merges into the panel around it.
      container: true,
      button: true,
      enabled: !locked,
      label: 'Profile Photo, Choose File, $filename',
      // excludeSemantics drops the InkWell's action too, so it is given here.
      onTap: locked ? null : onChoose,
      excludeSemantics: true,
      child: _ProfileBoxFrame(
        locked: locked,
        height: 44,
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(9),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: locked ? null : onChoose,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    // The browser's lighter file button while editing.
                    color: locked ? null : GawaGoColors.surface,
                    border: const Border(
                      right: BorderSide(color: GawaGoColors.inputBorder),
                    ),
                  ),
                  child: Text('Choose File', style: _jobFormText(16)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _jobFormText(16),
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

/// The inner list of a feedback card: the web's padded grid of rounded
/// .review-item boxes, 8 px apart.
class _ReviewItemList extends StatelessWidget {
  const _ReviewItemList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // The web's p-3: 16 px inside the card's own padding.
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _ReviewItemBox extends StatelessWidget {
  const _ReviewItemBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13.6),
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

const _reviewNameStyle = TextStyle(
  fontSize: 16,
  height: 1.5,
  fontWeight: FontWeight.w600,
  color: GawaGoColors.ink,
);

const _reviewSmallStyle = TextStyle(
  fontSize: 14,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

/// A finished job whose worker the household hasn't rated yet.
class _WaitingRatingItem extends StatelessWidget {
  const _WaitingRatingItem({
    required this.job,
    required this.review,
    required this.onRate,
  });

  final HouseholdJob job;
  final GawaGoReview? review;
  final VoidCallback onRate;

  @override
  Widget build(BuildContext context) {
    final worker = _workerToReview(job);
    final name = worker == null
        ? 'Your worker'
        : (worker.workerName.isNotEmpty
              ? worker.workerName
              : worker.workerUsername);
    return _ReviewItemBox(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: _reviewNameStyle),
                const SizedBox(height: 4),
                Text(job.title, style: _reviewSmallStyle),
                const SizedBox(height: 4),
                Text(
                  review?.isAutomatic ?? false
                      ? 'An automatic 3.5 stands in because the job wasn’t '
                            'rated in time. Your rating replaces it.'
                      : 'Not rated yet.',
                  style: _reviewSmallStyle,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: worker == null ? null : onRate,
            style: _jobButtonStyle(
              filled: true,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 31),
              fontSize: 14,
            ),
            child: const Text('Rate now'),
          ),
        ],
      ),
    );
  }
}

class _ReviewsPanel extends StatelessWidget {
  const _ReviewsPanel({
    required this.title,
    required this.reviews,
    required this.emptyMessage,
    this.given = false,
  });

  final String title;

  /// Every one, newest first; the card shows the latest two, View All the
  /// rest.
  final List<GawaGoReview> reviews;
  final String emptyMessage;

  /// Reviews the household wrote, named by the worker and the job.
  final bool given;

  void _showAll(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: GawaGoColors.workspace,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          // The list adds its own 16 px at the sides and bottom.
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                title,
                style: gawagoHeading(
                  fontSize: 19.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _ReviewItemList(
              children: reviews.isEmpty
                  ? [_emptyItem()]
                  : [
                      for (final review in reviews)
                        _ReviewPreviewCard(review, given: given),
                    ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyItem() => _ReviewItemBox(
    child: Text(
      emptyMessage,
      style: const TextStyle(
        fontSize: 16,
        height: 1.5,
        color: GawaGoColors.inkMuted,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final latest = reviews.take(2).toList();
    return _ProfileCard(
      title: title,
      headerInset: false,
      action: OutlinedButton(
        onPressed: () => _showAll(context),
        style: OutlinedButton.styleFrom(
          foregroundColor: GawaGoColors.leafDeep,
          side: const BorderSide(color: GawaGoColors.lineStrong),
          minimumSize: const Size(0, 33.2),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontFamily: GawaGoColors.fontBody,
            fontSize: 12.8,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: const Text('View All'),
      ),
      child: _ReviewItemList(
        children: latest.isEmpty
            ? [_emptyItem()]
            : [
                for (final review in latest)
                  _ReviewPreviewCard(review, given: given),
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
        ? (review.targetName.isNotEmpty ? review.targetName : 'Worker')
        : (review.authorName.isNotEmpty ? review.authorName : 'Masked Worker');
    final score = review.rating == null
        ? 'Feedback'
        : '${review.rating!.toStringAsFixed(1)}/5';
    return _ReviewItemBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: _reviewNameStyle),
                // Which job: a worker hired twice had two reviews that
                // couldn't be told apart.
                if (given && review.jobTitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'For ${review.jobTitle}',
                    style: _reviewSmallStyle.copyWith(
                      fontWeight: FontWeight.w600,
                      color: GawaGoColors.ink,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  review.feedback.trim().isEmpty
                      ? 'No comment provided.'
                      : review.feedback,
                  style: _reviewSmallStyle,
                ),
                const SizedBox(height: 4),
                Text(
                  formatJobDate(review.createdAt, fallback: review.displayDate),
                  style: _reviewSmallStyle,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            score,
            style: const TextStyle(
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: GawaGoColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rate the worker of a finished job, then offer the skill ratings; true
/// once a review was sent.
Future<bool> _rateJobWorker(
  BuildContext context,
  HouseholdRepository repository,
  HouseholdJob job,
) async {
  final worker = _workerToReview(job);
  if (worker == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No worker is assigned to this job yet.')),
    );
    return false;
  }
  final submitted = await showRateReviewDialog(
    context: context,
    workerName: worker.workerName,
    workerInitial: _initial(worker.workerName),
    workerVerified: worker.workerVerificationStatus.toLowerCase() == 'verified',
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
          worker,
          rating: rating,
          feedback: feedback,
          qualityOfWork: qualityOfWork,
          punctuality: punctuality,
          communication: communication,
          professionalism: professionalism,
        ),
  );
  if (!submitted) return false;
  if (context.mounted) {
    await _offerSkillRatings(context, repository, job, worker);
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Review submitted.')));
  }
  return true;
}

class _Verification extends StatefulWidget {
  const _Verification({
    required this.repository,
    required this.onSubmitted,
    required this.onCancel,
  });

  final HouseholdRepository repository;
  final VoidCallback onSubmitted;

  /// The form's Cancel: back to the Dashboard, as on the web.
  final VoidCallback onCancel;

  @override
  State<_Verification> createState() => _VerificationState();
}

typedef _VerificationData = (HouseholdProfile, List<VerificationRequest>);

/// Get Verified, as the website shows it at phone width: "You're verified"
/// with the sent documents, "Verification Under Review" while an admin
/// looks, or the form to send documents (with the reason if the last ones
/// were rejected).
class _VerificationState extends State<_Verification> {
  String? _primary;
  String? _secondary;
  String? _idType;
  final _idOtherName = TextEditingController();
  final _idNumber = TextEditingController();
  final _notes = TextEditingController();
  bool _submitting = false;
  late Future<_VerificationData> _future = _load();

  Future<_VerificationData> _load() async {
    final values = await Future.wait([
      widget.repository.getProfile(),
      widget.repository.getVerificationRequests(),
    ]);
    return (
      values[0] as HouseholdProfile,
      values[1] as List<VerificationRequest>,
    );
  }

  @override
  void dispose() {
    _idOtherName.dispose();
    _idNumber.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<String?> _pick() async {
    const group = XTypeGroup(
      label: 'Verification documents',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'pdf'],
    );
    return (await openFile(acceptedTypeGroups: [group]))?.path;
  }

  void _say(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_idType == null) {
      _say('Choose which government ID you are uploading.');
      return;
    }
    if (_idType == 'other' && _idOtherName.text.trim().isEmpty) {
      _say('Name the government ID you are uploading.');
      return;
    }
    // Same bounds as the backend: 4 to 30 letters and digits once dashes
    // and spaces are dropped.
    final idNumberLength = _idNumber.text
        .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
        .length;
    if (idNumberLength < 4 || idNumberLength > 30) {
      _say('Enter the ID number exactly as it is printed on your ID.');
      return;
    }
    if (_primary == null || _secondary == null) {
      _say('Choose both required documents.');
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
      if (!mounted) return;
      setState(() => _future = _load());
      _say(rejectedNote ?? 'Verification submitted for review.');
    } catch (error) {
      if (mounted) _say(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_VerificationData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            onRetry: () => setState(() => _future = _load()),
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final (profile, requests) = snapshot.data!;
        final latest = requests.isEmpty ? null : requests.first;
        final latestStatus = latest?.status.trim().toLowerCase() ?? '';
        // The account's own status decides, as on the web: an account
        // verified with no request on file was shown the upload form.
        final verified =
            profile.verificationStatus.trim().toLowerCase() == 'verified' ||
            latestStatus == 'approved' ||
            latestStatus == 'verified';
        final pending = !verified && latestStatus == 'pending';
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 32, 12, 96),
          // The web's 12 px page padding plus the card's 20 px margin.
          children: [
            if (verified)
              _approvedCard(latest)
            else if (pending)
              _pendingCard(latest!)
            else
              _formCard(latestStatus == 'rejected' ? latest : null),
          ],
        );
      },
    );
  }

  Widget _approvedCard(VerificationRequest? latest) {
    final approvedOn = latest?.approvedOnSentence.trim() ?? '';
    // "Approved on Oct 20, 2026." -> "Oct 20, 2026"
    final approvedDate = approvedOn.isEmpty
        ? ''
        : approvedOn.replaceFirst('Approved on ', '').replaceAll('.', '');
    final note = latest?.reviewNote.trim() ?? '';
    return _VerificationCard(
      title: 'Verification',
      child: Padding(
        padding: const EdgeInsets.all(25.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationHeading("You're verified"),
                  const SizedBox(height: 5.6),
                  Text(
                    '${approvedOn.isEmpty ? '' : '$approvedOn '}'
                    "Your documents were approved. There's nothing else you "
                    'need to do.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Primary ID',
              value: latest?.primaryName.trim().isNotEmpty ?? false
                  ? latest!.primaryName
                  : 'Primary ID',
              buttonLabel: 'Primary ID',
              url: latest?.primaryUrl ?? '',
              fileType: latest?.primaryFileType ?? '',
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Supporting Document',
              value: latest?.secondaryName.trim().isNotEmpty ?? false
                  ? latest!.secondaryName
                  : 'Supporting document',
              buttonLabel: 'Supporting Document',
              url: latest?.secondaryUrl ?? '',
              fileType: latest?.secondaryFileType ?? '',
            ),
            const SizedBox(height: 20),
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationLabel('Admin Note'),
                  const SizedBox(height: 4),
                  Text(
                    note.isNotEmpty
                        ? note
                        : (approvedDate.isEmpty
                              ? 'Approved by the admin team.'
                              : 'Approved by the admin team on '
                                    '$approvedDate.'),
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pendingCard(VerificationRequest latest) {
    final submitted = _longDateTime(latest.submittedAt);
    return _VerificationCard(
      title: 'Verification Under Review',
      child: Padding(
        padding: const EdgeInsets.all(25.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VerificationBox(
              pending: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.8,
                      vertical: 6.72,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFF7DF), Color(0xFFFFE8A8)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFF6D36B)),
                    ),
                    child: const Text(
                      'Under Review',
                      style: TextStyle(
                        fontSize: 12.48,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.25,
                        color: Color(0xFF8A5C00),
                      ),
                    ),
                  ),
                  const SizedBox(height: 13.6),
                  const _VerificationHeading(
                    'Your documents have been submitted',
                  ),
                  const SizedBox(height: 5.6),
                  const Text(
                    'The verification form is locked while an admin reviews '
                    'your documents. You will receive a notification after a '
                    'decision is made.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Primary ID',
              value: latest.primaryName.trim().isEmpty
                  ? 'Primary ID submitted'
                  : latest.primaryName,
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Supporting Document',
              value: latest.secondaryName.trim().isEmpty
                  ? 'Supporting document submitted'
                  : latest.secondaryName,
            ),
            const SizedBox(height: 20),
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationLabel('Submission Status'),
                  const SizedBox(height: 4),
                  Text(
                    'Submitted ${submitted.isEmpty ? 'for admin review' : submitted}. '
                    'You can submit new documents only if this request is '
                    'rejected.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formCard(VerificationRequest? rejected) {
    final reason = rejected?.reviewNote.trim() ?? '';
    return _VerificationCard(
      title: 'Submit Verification Documents',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rejected != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3DF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFECD2A2)),
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: 'Your last submission was rejected.',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text:
                            ' ${reason.isEmpty ? '' : 'Reason: “$reason” '}'
                            'Fix this and submit again; an admin will review '
                            'it.',
                      ),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF7A5216),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            _VerificationBox(
              padding: 12,
              child: const Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Why get verified?',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text:
                          ' Verification helps workers trust that job postings '
                          'come from a reviewed household account.',
                    ),
                  ],
                ),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const _VerificationFormLabel(
              'Which government ID are you uploading?',
            ),
            const SizedBox(height: 8),
            _JobSelectBox(
              value: _idType == null
                  ? null
                  : gawagoGovernmentIdTypes
                        .firstWhere((option) => option.value == _idType)
                        .label,
              hint: '---Select ID Type---',
              items: [
                for (final option in gawagoGovernmentIdTypes) option.label,
              ],
              onChanged: (label) => setState(
                () => _idType = gawagoGovernmentIdTypes
                    .firstWhere((option) => option.label == label)
                    .value,
              ),
            ),
            if (_idType == 'other') ...[
              const SizedBox(height: 8),
              const _VerificationFormLabel('Name the ID'),
              const SizedBox(height: 8),
              _JobTextBox(
                controller: _idOtherName,
                hint: 'e.g. PRC Professional ID',
                maxLength: 255,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('ID number'),
            const SizedBox(height: 8),
            KeyedSubtree(
              key: const Key('verification-id-number'),
              child: _JobTextBox(
                controller: _idNumber,
                hint: 'e.g. N01-23-456789',
                maxLength: 64,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Type it exactly as printed on the ID. Only admins see it.',
              style: _verificationHelpStyle,
            ),
            const SizedBox(height: 16),
            const _VerificationFormLabel('Primary ID Document'),
            const SizedBox(height: 8),
            _VerificationFileBox(
              path: _primary,
              label: 'Primary ID Document',
              onPick: () async {
                final value = await _pick();
                if (value != null) setState(() => _primary = value);
              },
            ),
            const SizedBox(height: 4),
            const Text(
              'Upload a clear photo or scan of the ID you chose above.',
              style: _verificationHelpStyle,
            ),
            if (_primary != null) ...[
              const SizedBox(height: 4),
              Text(
                'Selected: ${_fileName(_primary!)}',
                style: _verificationHelpStyle,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('Supporting Document'),
            const SizedBox(height: 8),
            _VerificationFileBox(
              path: _secondary,
              label: 'Supporting Document',
              onPick: () async {
                final value = await _pick();
                if (value != null) setState(() => _secondary = value);
              },
            ),
            const SizedBox(height: 4),
            const Text(
              'Accepted: Barangay clearance, NBI clearance, certificate of '
              'employment, etc.',
              style: _verificationHelpStyle,
            ),
            if (_secondary != null) ...[
              const SizedBox(height: 4),
              Text(
                'Selected: ${_fileName(_secondary!)}',
                style: _verificationHelpStyle,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('Additional Notes (Optional)'),
            const SizedBox(height: 8),
            _JobTextBox(
              controller: _notes,
              lines: 3,
              hint: 'Add any notes about your submitted documents...',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  style: _jobButtonStyle(
                    filled: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 38),
                    fontSize: 16,
                  ),
                  child: Text(
                    _submitting ? 'Submitting...' : 'Submit Documents',
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _submitting ? null : widget.onCancel,
                  style: _jobButtonStyle(
                    filled: false,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 38),
                    fontSize: 16,
                  ),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _fileName(String path) => path.split(RegExp(r'[/\\]')).last;

/// "December 2, 2026 at 10:27 PM", as the web writes a submission time.
String _longDateTime(String value) {
  final date = parseBackendDateTime(value.trim())?.toLocal();
  if (date == null) return '';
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

const _verificationValueStyle = TextStyle(
  fontSize: 14.08,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

const _verificationHelpStyle = TextStyle(
  fontSize: 14,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

/// The web's .verification-card: a titled card over a rule.
class _VerificationCard extends StatelessWidget {
  const _VerificationCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14.4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.32,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// A pale rounded box inside the card (banner, document, note); gold while
/// the request waits for review.
class _VerificationBox extends StatelessWidget {
  const _VerificationBox({
    required this.child,
    this.pending = false,
    this.padding = 20,
  });

  final Widget child;
  final bool pending;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: pending ? const Color(0x1FD6AA48) : const Color(0x80F1E7CC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pending ? const Color(0x73C49234) : GawaGoColors.line,
        ),
      ),
      child: child,
    );
  }
}

class _VerificationHeading extends StatelessWidget {
  const _VerificationHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: gawagoHeading(
          fontSize: 18.4,
          height: 1.2,
          fontWeight: FontWeight.w800,
        ).copyWith(letterSpacing: -0.184),
      ),
    );
  }
}

class _VerificationLabel extends StatelessWidget {
  const _VerificationLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: GawaGoColors.fontHeading,
        fontSize: 14.4,
        height: 1.5,
        fontWeight: FontWeight.w800,
        color: GawaGoColors.ink,
      ),
    );
  }
}

class _VerificationFormLabel extends StatelessWidget {
  const _VerificationFormLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: _jobFormText(
        16,
        weight: FontWeight.w700,
        family: GawaGoColors.fontHeading,
      ),
    );
  }
}

/// One sent document: its name, and on the verified page a small
/// "View ..." link (dimmed when there is no file to open).
class _VerificationDocumentBox extends StatelessWidget {
  const _VerificationDocumentBox({
    required this.label,
    required this.value,
    this.buttonLabel,
    this.url = '',
    this.fileType = '',
  });

  final String label;
  final String value;
  final String? buttonLabel;
  final String url;
  final String fileType;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        content: SizedBox(
          width: double.maxFinite,
          child: fileType == 'image'
              ? AuthenticatedImage(
                  url: url,
                  fit: BoxFit.contain,
                  unavailableLabel: 'Photo no longer available',
                )
              : CertificateFileNote(isPdf: fileType == 'pdf'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canOpen = url.isNotEmpty;
    return _VerificationBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _VerificationLabel(label),
          const SizedBox(height: 4),
          Text(value, style: _verificationValueStyle),
          if (buttonLabel != null) ...[
            const SizedBox(height: 12),
            Opacity(
              opacity: canOpen ? 1 : 0.75,
              child: InkWell(
                onTap: canOpen ? () => _open(context) : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The web's small card outline before the link.
                    Container(
                      width: 13.6,
                      height: 10.4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        border: const Border.fromBorderSide(
                          BorderSide(color: GawaGoColors.leafText, width: 2),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5.6),
                    Text(
                      canOpen ? 'View $buttonLabel' : buttonLabel!,
                      style: const TextStyle(
                        fontSize: 13.12,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                        color: GawaGoColors.leafText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The web's file input: "Choose File | No file chosen" in a 38 px box.
class _VerificationFileBox extends StatelessWidget {
  const _VerificationFileBox({
    required this.path,
    required this.label,
    required this.onPick,
  });

  final String? path;
  final String label;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final name = path == null ? 'No file chosen' : _fileName(path!);
    return Semantics(
      // Its own node, or the label merges into the panel around it.
      container: true,
      button: true,
      label: '$label, Choose File, $name',
      // excludeSemantics drops the InkWell's action too, so it is given here.
      onTap: onPick,
      excludeSemantics: true,
      child: Material(
        color: GawaGoColors.input,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: GawaGoColors.inputBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: SizedBox(
            height: 38,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: GawaGoColors.surface,
                    border: Border(
                      right: BorderSide(color: GawaGoColors.inputBorder),
                    ),
                  ),
                  child: Text('Choose File', style: _jobFormText(16)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _jobFormText(16),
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

/// The household Notifications page, laid out as the website's
/// .household-notifications-container at phone width: the title with its
/// unread count, then one panel holding the date filter, "Mark all as read"
/// and the notifications under Today, Yesterday and Earlier.
class _Notifications extends StatefulWidget {
  const _Notifications({
    required this.repository,
    required this.onOpenPage,
    required this.onOpenProfileFeedback,
    required this.onNotificationsChanged,
  });

  final HouseholdRepository repository;

  /// Where a tapped notification leads, as on the web
  /// (openHouseholdNotification): Dashboard, Get Verified or My Complaints.
  final ValueChanged<_Page> onOpenPage;

  /// A review from a worker: My Profile's Feedback & Reviews tab.
  final VoidCallback onOpenProfileFeedback;
  final VoidCallback onNotificationsChanged;

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  late Future<List<WorkerNotification>> _future = widget.repository
      .getNotifications();
  DateTime? _selectedDate;
  bool _markingAllRead = false;
  int? _deletingId;

  void _reload() {
    setState(() {
      _future = widget.repository.getNotifications();
    });
    widget.onNotificationsChanged();
  }

  /// The web's openHouseholdNotification: mark it read, then go where it
  /// is about.
  Future<void> _open(WorkerNotification item) async {
    if (!item.isRead) {
      try {
        await widget.repository.markNotificationRead(item.id);
      } catch (_) {
        // Still go there; it just stays unread.
      }
    }
    if (!mounted) return;
    _reload();
    final type = item.type.trim().toLowerCase();
    if (item.actionType == 'complaint') {
      widget.onOpenPage(_Page.myReports);
    } else if (type == 'verification') {
      widget.onOpenPage(_Page.verification);
    } else if (type == 'review') {
      widget.onOpenProfileFeedback();
    } else if ((item.jobId ?? item.targetJobId) != null) {
      // Applications, hires, reminders: the job's card is on the Dashboard.
      widget.onOpenPage(_Page.dashboard);
    }
  }

  Future<void> _markRead(WorkerNotification item) async {
    try {
      await widget.repository.markNotificationRead(item.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
      }
      return;
    }
    if (mounted) _reload();
  }

  Future<void> _delete(WorkerNotification item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this notification?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: GawaGoColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingId = item.id);
    try {
      await widget.repository.deleteNotification(item.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApiException
                  ? friendlyApiError(error)
                  : 'Unable to delete notification.',
            ),
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _deletingId = null);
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
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    try {
      await widget.repository.markAllNotificationsRead();
      _reload();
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
        final unread = notifications.where((item) => !item.isRead).length;
        final selected = _selectedDate;
        final visible = selected == null
            ? notifications
            : notifications.where((item) {
                final date = item.createdDate?.toLocal();
                return date != null &&
                    date.year == selected.year &&
                    date.month == selected.month &&
                    date.day == selected.day;
              }).toList();
        return ListView(
          // The web's 12 px page padding at phone width; the bottom leaves
          // room for the chat button.
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            _NotificationsTitle(unread: unread),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: GawaGoColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: GawaGoColors.line),
                boxShadow: const [
                  BoxShadow(
                    color: GawaGoColors.line,
                    blurRadius: 16.5,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _NotificationDateFilter(
                    date: selected,
                    onChoose: _chooseDate,
                    onClear: () => setState(() => _selectedDate = null),
                  ),
                  const SizedBox(height: 10),
                  _NotificationOutlineButton(
                    label: 'Mark all as read',
                    onPressed: unread == 0 || _markingAllRead
                        ? null
                        : _markAllRead,
                  ),
                  const SizedBox(height: 20),
                  if (visible.isEmpty)
                    _NotificationEmptyCard(
                      message: selected == null
                          ? 'There are no applications or updates for this '
                                'household account yet.'
                          : 'No household notifications match the selected '
                                'date.',
                    ),
                  for (final (index, item) in visible.indexed) ...[
                    if (index == 0 ||
                        notificationDayGroup(item.createdDate) !=
                            notificationDayGroup(
                              visible[index - 1].createdDate,
                            )) ...[
                      if (index > 0) const SizedBox(height: 16),
                      _NotificationGroupHeading(
                        notificationDayGroup(item.createdDate),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _HouseholdNotificationItem(
                      item: item,
                      busy: _deletingId == item.id,
                      onOpen: () => _open(item),
                      onMarkRead: () => _markRead(item),
                      onDelete: () => _delete(item),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "Notifications" with the green unread count, like the web's
/// .household-notifications-title and its .nav-count-badge.
class _NotificationsTitle extends StatelessWidget {
  const _NotificationsTitle({required this.unread});

  final int unread;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Flexible(
            child: Text(
              'Notifications',
              style: gawagoHeading(
                fontSize: 24.8,
                height: 1.15,
              ).copyWith(letterSpacing: -0.248),
            ),
          ),
          if (unread > 0) ...[
            // The h1's 12 px gap plus the badge's own 8 px margin.
            const SizedBox(width: 20),
            Container(
              constraints: const BoxConstraints(minWidth: 21.6),
              height: 21.6,
              padding: const EdgeInsets.symmetric(horizontal: 5.6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: GawaGoColors.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$unread',
                semanticsLabel: '$unread unread',
                style: const TextStyle(
                  fontFamily: GawaGoColors.fontHeading,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: GawaGoColors.onPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The web's .household-notifications-filter: a centred "Filter Date"
/// label over a date box, and a small Clear button once a date is set.
class _NotificationDateFilter extends StatelessWidget {
  const _NotificationDateFilter({
    required this.date,
    required this.onChoose,
    required this.onClear,
  });

  final DateTime? date;
  final VoidCallback onChoose;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final value = date;
    final text = value == null
        ? 'mm/dd/yyyy'
        : '${value.month.toString().padLeft(2, '0')}/'
              '${value.day.toString().padLeft(2, '0')}/${value.year}';
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Filter Date',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: GawaGoColors.inkMuted,
            ),
          ),
          const SizedBox(height: 10),
          Semantics(
            // Its own node, or the label merges into the panel around it.
            container: true,
            button: true,
            label: value == null
                ? 'Filter Date, no date chosen'
                : 'Filter Date, $text',
            // excludeSemantics drops the InkWell's action too.
            onTap: onChoose,
            excludeSemantics: true,
            child: Material(
              color: GawaGoColors.input,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: GawaGoColors.inputBorder),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onChoose,
                child: SizedBox(
                  height: 42,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            text,
                            style: const TextStyle(
                              fontSize: 16,
                              color: GawaGoColors.ink,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.calendar_today,
                          size: 17,
                          color: GawaGoColors.ink,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (value != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: onClear,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 31),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  foregroundColor: GawaGoColors.ink,
                  side: const BorderSide(color: GawaGoColors.lineStrong),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: GawaGoColors.fontBody,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Clear'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The web's full-width outline "Mark all as read" button.
class _NotificationOutlineButton extends StatelessWidget {
  const _NotificationOutlineButton({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(46.8)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20),
        ),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? GawaGoColors.ink.withValues(alpha: 0.65)
              : GawaGoColors.ink,
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: GawaGoColors.lineStrong),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: GawaGoColors.fontBody,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      child: Text(label),
    );
  }
}

/// TODAY / YESTERDAY / EARLIER over the web's notification groups.
class _NotificationGroupHeading extends StatelessWidget {
  const _NotificationGroupHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        header: true,
        child: Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontFamily: GawaGoColors.fontHeading,
            fontSize: 12.48,
            height: 1.2,
            leadingDistribution: TextLeadingDistribution.even,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: GawaGoColors.textFaint,
          ),
        ),
      ),
    );
  }
}

const _notificationTitleStyle = TextStyle(
  fontFamily: GawaGoColors.fontHeading,
  fontSize: 16,
  height: 1.2,
  fontWeight: FontWeight.w500,
  letterSpacing: -0.16,
  color: GawaGoColors.ink,
);

const _notificationMessageStyle = TextStyle(
  fontSize: 16,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

/// The card shape the web gives .household-notification-item: a 4 px left
/// edge (green while unread), square on the left and rounded on the right.
class _NotificationCardFrame extends StatelessWidget {
  const _NotificationCardFrame({required this.unread, required this.child});

  final bool unread;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.horizontal(right: Radius.circular(14));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: unread
            ? const [
                BoxShadow(
                  color: GawaGoColors.line,
                  blurRadius: 16.5,
                  offset: Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: unread ? GawaGoColors.surface : GawaGoColors.surfaceMuted,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 4,
                  color: unread ? GawaGoColors.primary : Colors.transparent,
                ),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _HouseholdNotificationItem extends StatelessWidget {
  const _HouseholdNotificationItem({
    required this.item,
    required this.busy,
    required this.onOpen,
    required this.onMarkRead,
    required this.onDelete,
  });

  final WorkerNotification item;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onMarkRead;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final unread = !item.isRead;
    final time = notificationListTime(
      item.createdDate,
      fallback: item.displayDate,
    );
    return _NotificationCardFrame(
      unread: unread,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15.2, 16, 15.2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          if (unread) ...[
                            const _NotificationNewPill(),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              time,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: GawaGoColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(item.title, style: _notificationTitleStyle),
                    const SizedBox(height: 4),
                    Text(item.message, style: _notificationMessageStyle),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              _NotificationMenuButton(
                title: item.title,
                showMarkRead: unread,
                enabled: !busy,
                onMarkRead: onMarkRead,
                onDelete: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The web's small green "New" tag (.worker-notification-new).
class _NotificationNewPill extends StatelessWidget {
  const _NotificationNewPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: GawaGoColors.primary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'New',
        style: TextStyle(
          fontSize: 11.52,
          height: 1.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.23,
          color: GawaGoColors.onPrimary,
        ),
      ),
    );
  }
}

/// The 40 px round ⋮ button and its small white menu: "Mark as read" while
/// unread, and a red "Delete".
class _NotificationMenuButton extends StatelessWidget {
  const _NotificationMenuButton({
    required this.title,
    required this.showMarkRead,
    required this.enabled,
    required this.onMarkRead,
    required this.onDelete,
  });

  final String title;
  final bool showMarkRead;
  final bool enabled;
  final VoidCallback onMarkRead;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    const itemStyle = TextStyle(
      fontFamily: GawaGoColors.fontBody,
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: GawaGoColors.ink,
    );
    return PopupMenuButton<String>(
      tooltip: 'Actions for $title',
      enabled: enabled,
      padding: EdgeInsets.zero,
      offset: const Offset(0, 45.6),
      color: Colors.white,
      elevation: 6,
      shadowColor: const Color(0x2E10251A),
      menuPadding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 150, maxWidth: 150),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: GawaGoColors.border),
      ),
      popUpAnimationStyle: AnimationStyle.noAnimation,
      onSelected: (value) => value == 'read' ? onMarkRead() : onDelete(),
      itemBuilder: (_) => [
        if (showMarkRead)
          const PopupMenuItem(
            value: 'read',
            height: 45.6,
            padding: EdgeInsets.symmetric(horizontal: 13.6),
            child: Text('Mark as read', style: itemStyle),
          ),
        PopupMenuItem(
          value: 'delete',
          height: 45.6,
          padding: const EdgeInsets.symmetric(horizontal: 13.6),
          child: Text(
            'Delete',
            style: itemStyle.copyWith(color: const Color(0xFFB42318)),
          ),
        ),
      ],
      child: const SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: Icon(Icons.more_vert, size: 26, color: GawaGoColors.ink),
        ),
      ),
    );
  }
}

/// "No notifications found" in the web's read-card style.
class _NotificationEmptyCard extends StatelessWidget {
  const _NotificationEmptyCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return _NotificationCardFrame(
      unread: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15.2, 16, 15.2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'No notifications found',
              style: _notificationTitleStyle,
            ),
            const SizedBox(height: 4),
            Text(message, style: _notificationMessageStyle),
          ],
        ),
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
  if (status == 'hire_requested') return 'Request sent';
  if (status == 'withdrawn') return 'Withdrew from this job';
  if (status == 'rejected' || status == 'closed') return 'Not available';
  if (worker.verificationStatus.trim().toLowerCase() != 'verified') {
    return 'Not verified yet';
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

  /// 'ai' (skill fit and distance) or 'smart' (the rule order), like the
  /// website's "AI match / Smart Matching" switch.
  String _rank = 'ai';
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
      widget.repository.getRecommendedWorkers(widget.job.id, rank: _rank);

  void _setRank(String rank) {
    if (rank == _rank) return;
    setState(() {
      _rank = rank;
      _skillFilter = 'All';
      _future = _load();
    });
  }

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
            // Workers who already applied or were invited are in the job's
            // applicants, so they are left out here, as on the website; one
            // who withdrew or was turned away stays, labelled as such.
            final matched = snapshot.data!;
            final workers = matched.where((worker) {
              if (_sentWorkerIds.contains(worker.id)) return true;
              final status = _applicationForWorker(
                widget.job,
                worker,
              )?.status.trim().toLowerCase();
              return status == null ||
                  status == 'withdrawn' ||
                  status == 'rejected' ||
                  status == 'closed';
            }).toList();
            final applicantCount = matched.length - workers.length;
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
              expand: false,
              semanticsLabel: 'Matched worker view',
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
                            ? 'Request sent'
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
                  smart: _rank == 'smart',
                  onRankChanged: _setRank,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Best matches first. Open a profile to compare rates, '
                  'ratings and experience before you decide.',
                  style: TextStyle(
                    color: GawaGoColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 10),
                viewToggle,
                const SizedBox(height: 14),
                if (visible.isEmpty)
                  _DashedEmptyBox(
                    // A job with no radius can't be blamed on distance, and a
                    // list emptied by applicants isn't an empty match.
                    message: workers.isNotEmpty
                        ? 'No matched worker lists $_skillFilter yet. Pick another '
                              'category to see the rest.'
                        : applicantCount > 0
                        ? 'Every worker who fits this job has already applied or '
                              "been invited ($applicantCount). You'll find them "
                              'under View Applicants.'
                        : widget.job.geographicBoundary == 'unlimited'
                        ? 'No workers matched this job yet. Workers need '
                              'a listed skill that fits it.'
                        : 'No workers matched this job yet. Workers need '
                              'listed skills, a saved location, and must '
                              "fall inside the job's search radius.",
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
                        // Smart Matching computes no AI score or breakdown.
                        showScore: _rank == 'ai',
                        ratingLabel: worker.ratingLabel,
                        ratingCount: worker.ratingCount,
                        distanceLabel: worker.distanceLabel,
                        completedJobs: worker.completedJobs,
                        rateLabel: _shortRate(worker.displayRate),
                        skills: worker.skills,
                        bio: worker.bio,
                        breakdown: _rank == 'ai'
                            ? AiMatchBreakdown(
                                skillContribution: worker.skillContribution,
                                proximityContribution:
                                    worker.proximityContribution,
                                skillSimilarity: worker.skillSimilarity,
                                distanceKm: worker.distanceKm,
                                exactSkillMatch: worker.exactSkillMatch,
                              )
                            : null,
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
                if (visible.isEmpty && workers.isEmpty && applicantCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: OutlinedButton(
                      onPressed: () => widget.onOpenJob(widget.job.id),
                      child: const Text('View Applicants'),
                    ),
                  ),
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

/// "PHP 650.00 / Per Day" -> "PHP 650.00/day", so the rate still fits the pill
/// that sits over a match card's photo.
String _shortRate(String rate) {
  final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(rate);
  if (match == null) return rate;
  final amount = double.tryParse(match.group(1)!);
  if (amount == null) return rate;
  // Two decimals, as the website's rate pill ("PHP 450.00/day").
  final whole = amount.toStringAsFixed(2);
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
    required this.smart,
    required this.onRankChanged,
  });

  final String jobTitle;
  final List<String> skillOptions;
  final String selected;
  final ValueChanged<String> onSelect;

  /// Smart Matching (the rule order) instead of the AI score.
  final bool smart;
  final ValueChanged<String> onRankChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          smart ? 'SMART MATCHED WORKERS' : 'AI MATCHED WORKERS',
          style: const TextStyle(
            color: GawaGoColors.leafDeep,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
          ),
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
        Text(
          smart
              ? 'Ranked by Smart Matching: matching skill first, then verified '
                    'workers, then road distance, then rating and rate.'
              : 'Ranked by skill fit (70%) and travel distance (30%).',
          style: const TextStyle(color: GawaGoColors.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        ListMapViewToggle(
          mapView: smart,
          firstLabel: 'AI match',
          secondLabel: 'Smart Matching',
          expand: false,
          semanticsLabel: 'How matches are ranked',
          onChanged: (value) => onRankChanged(value ? 'smart' : 'ai'),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: GawaGoColors.leafTint,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: const [
              CircleAvatar(radius: 3, backgroundColor: GawaGoColors.primary),
              SizedBox(width: 6),
              Text(
                'Live matches',
                style: TextStyle(
                  color: GawaGoColors.leafDeep,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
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
