part of 'worker_home_screen.dart';

// The worker's Notifications page, laid out as the website's
// "worker-notifications" view at phone width (AppViews.jsx; main.css
// .worker-notifications-*, .worker-notification-*, .worker-hire-request-*).
// Measured at 390 px on 2026-12-03.

/// The "4 unread" line and the TODAY / YESTERDAY / EARLIER headings.
const _wnFaint = Color(0xFF6B6656);

/// The detail boxes: rgba(255, 255, 255, 0.72) inside a soft green line.
const _wnDetailFill = Color(0xB8FFFFFF);
const _wnDetailLine = Color(0xB3A5D6B0);

/// The popups (.worker-hire-request-modal).
const _wnModalFill = Color(0xFFFFFDF8);
const _wnModalLine = Color(0xFFD8CDBB);
const _wnModalRule = Color(0xFFE4DACB);
const _wnModalBarrier = Color(0x6B10251A);
const _wnPreviewInk = Color(0xFF10251A);

/// Reject Request: the theme's danger ink in a 40% line.
const _wnRejectLine = Color(0x66B5573E);

/// The worker's unverified warning (Bootstrap alert-warning, themed).
const _wnWarnInk = Color(0xFF7A5200);
const _wnWarnFill = Color(0xFFFFF8E1);
const _wnWarnLine = Color(0x387A5200);

/// Pending hire requests whose stand-in card (no notification behind it)
/// the worker deleted; the web keeps these in localStorage.
final Set<int> _dismissedHireRequests = {};

/// Text with CSS's line box: the leading split evenly above and below.
TextStyle _wnText(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = GawaGoColors.ink,
  double height = 1.5,
  String family = GawaGoColors.fontBody,
  double letterSpacing = 0,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  leadingDistribution: TextLeadingDistribution.even,
  letterSpacing: letterSpacing,
);

/// The time line over a card's title (.small.text-muted).
final _wnTimeStyle = _wnText(14, color: GawaGoColors.inkMuted, height: 1.45);

/// A notification's message under its title.
final _wnMessageStyle = _wnText(16, color: GawaGoColors.inkMuted, height: 1.45);

/// A waiting hire request: its notification (if any) and the application
/// the household's request is on, the web's workerHireRequestCards entry.
class _HireRequestEntry {
  const _HireRequestEntry({
    required this.applicationId,
    this.notification,
    this.application,
    this.jobId,
  });

  final int applicationId;
  final WorkerNotification? notification;

  /// The application, while the request still waits for the worker.
  final WorkerApplication? application;
  final int? jobId;

  bool get unread => notification != null && !notification!.isRead;

  DateTime? get date =>
      notification?.createdDate ??
      DateTime.tryParse(application?.appliedAt ?? '')?.toLocal();

  String get household {
    final app = application;
    if (app == null) return 'Household';
    if (app.householdName.trim().isNotEmpty) return app.householdName;
    if (app.householdUsername.trim().isNotEmpty) return app.householdUsername;
    return 'Household';
  }

  String get jobTitle {
    final app = application;
    if (app == null) return '';
    return app.jobTitle.trim().isNotEmpty ? app.jobTitle : app.jobType;
  }

  String get jobType {
    final type = application?.jobType.trim() ?? '';
    return type.isEmpty ? 'Service' : type;
  }

  String get schedule {
    final app = application;
    if (app == null) return 'Not set';
    if (app.jobStartDate.trim().isNotEmpty) {
      return formatJobDate(app.jobStartDate);
    }
    final type = _workerApplicationScheduleType(app);
    return type.isEmpty ? 'Not set' : type;
  }

  String get location => _jobCardLocation(application?.locationLabel ?? '');

  String get distance {
    final app = application;
    if (app == null) return 'Road distance unavailable';
    if (app.distanceLabel.isNotEmpty) return app.distanceLabel;
    return app.distanceKm != null
        ? _distanceLabel(app.distanceKm)
        : 'Road distance unavailable';
  }

  String get rate {
    final app = application;
    if (app == null) return 'Not set';
    return formatJobRate(app.serviceRate, app.rateTypeLabel);
  }

  String get description => application?.jobDescription.trim() ?? '';
}

/// Where a tapped notification leads, with the popup's button label.
typedef _WnDestination = ({String label, VoidCallback open});

class _WorkerNotifications extends StatefulWidget {
  const _WorkerNotifications({
    required this.repository,
    required this.verificationStatus,
    required this.onOpenJob,
    required this.onOpenReviews,
    required this.onOpenMyJobs,
    required this.onOpenMyReports,
    required this.onOpenVerification,
    required this.onHireDecided,
    required this.onNotificationsChanged,
  });

  final WorkerRepository repository;

  /// The account's verification_status; null until it has loaded.
  final String? verificationStatus;
  final ValueChanged<int> onOpenJob;

  /// A review notice: the household's feedback on this worker.
  final VoidCallback onOpenReviews;

  /// "Job marked done": the household is rated from My Jobs.
  final VoidCallback onOpenMyJobs;

  /// A complaint update: My Complaints shows its status and resolution.
  final VoidCallback onOpenMyReports;
  final VoidCallback onOpenVerification;

  /// After accepting or rejecting a hire request: the web moves on to My
  /// Applications.
  final VoidCallback onHireDecided;
  final VoidCallback onNotificationsChanged;

  @override
  State<_WorkerNotifications> createState() => _WorkerNotificationsState();
}

typedef _WorkerNotificationData = (
  List<WorkerNotification>,
  List<WorkerApplication>,
);

class _WorkerNotificationsState extends State<_WorkerNotifications> {
  late Future<_WorkerNotificationData> _future = _load();
  bool _markingAllRead = false;

  /// The card whose Delete is on its way (its notification or application
  /// id), so its menu can't be used twice.
  int? _deletingId;

  Future<_WorkerNotificationData> _load() async {
    final notifications = widget.repository.getNotifications();
    // The hire request cards take their job details from the applications;
    // without them the cards still show, with the web's fallbacks.
    final applications = widget.repository.getApplications().catchError(
      (Object _) => <WorkerApplication>[],
    );
    return (await notifications, await applications);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
    widget.onNotificationsChanged();
  }

  void _say(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _markRead(WorkerNotification item) async {
    if (item.isRead) return;
    try {
      await widget.repository.markNotificationRead(item.id);
    } catch (_) {
      // Still open it; it just stays unread.
    }
  }

  /// The web's workerNotificationDestination; null opens the details.
  _WnDestination? _destinationFor(WorkerNotification item) {
    final type = item.type.trim().toLowerCase();
    if (type == 'review') {
      return (label: 'See the review', open: widget.onOpenReviews);
    }
    if (type == 'completion' && item.actionType == 'review') {
      return (label: 'Go to My Jobs', open: widget.onOpenMyJobs);
    }
    if (type == 'verification') {
      return (label: 'Go to Verification', open: widget.onOpenVerification);
    }
    if (item.actionType == 'complaint') {
      return (label: 'Go to My Complaints', open: widget.onOpenMyReports);
    }
    if (type == 'account_activity') return null;
    final jobId = item.jobId;
    if (jobId != null) {
      return (label: 'View job', open: () => widget.onOpenJob(jobId));
    }
    return null;
  }

  /// A tapped card: straight to where it leads, or its details.
  Future<void> _open(WorkerNotification item) async {
    final destination = _destinationFor(item);
    if (destination == null) return _preview(item);
    await _markRead(item);
    if (!mounted) return;
    _reload();
    destination.open();
  }

  Future<void> _preview(WorkerNotification item) async {
    await _markRead(item);
    if (!mounted) return;
    _reload();
    final destination = _destinationFor(item);
    final go = await showDialog<bool>(
      context: context,
      barrierColor: _wnModalBarrier,
      builder: (dialogContext) => _WnModal(
        time: notificationTimeWithDay(
          item.createdDate,
          fallback: item.displayDate,
        ),
        title: item.title.isEmpty ? 'Notification' : item.title,
        onClose: () => Navigator.pop(dialogContext),
        children: [
          Text(
            item.message,
            style: _wnText(16, color: _wnPreviewInk, height: 1.6),
          ),
          if (destination != null)
            _WnActions(
              children: [
                _WnButton(
                  label: destination.label,
                  onPressed: () => Navigator.pop(dialogContext, true),
                ),
              ],
            ),
        ],
      ),
    );
    if (go == true && mounted) destination?.open();
  }

  Future<void> _delete({
    required int busyId,
    WorkerNotification? notification,
    int? dismissApplicationId,
  }) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete this notification?',
      confirmLabel: 'Delete',
      danger: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deletingId = busyId);
    try {
      if (notification != null) {
        await widget.repository.deleteNotification(notification.id);
      }
      if (dismissApplicationId != null) {
        _dismissedHireRequests.add(dismissApplicationId);
      }
    } catch (error) {
      if (mounted) {
        _say(
          error is ApiException
              ? friendlyApiError(error)
              : 'Unable to delete notification.',
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
    _reload();
  }

  Future<void> _markAllRead() async {
    if (_markingAllRead) return;
    setState(() => _markingAllRead = true);
    try {
      await widget.repository.markAllNotificationsRead();
      _reload();
    } catch (error) {
      if (mounted) _say(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _markingAllRead = false);
    }
  }

  Future<void> _openHireRequest(_HireRequestEntry entry) async {
    final note = entry.notification;
    if (note != null && !note.isRead) {
      await _markRead(note);
      if (!mounted) return;
      _reload();
    }
    final jobId = entry.jobId;
    // Only the job carries its reference images.
    final images = jobId == null
        ? Future.value(const <JobImage>[])
        : widget.repository
              .getJob(jobId)
              .then((job) => job.images)
              .catchError((Object _) => const <JobImage>[]);
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      barrierColor: _wnModalBarrier,
      builder: (dialogContext) =>
          _HireRequestDialog(entry: entry, images: images),
    );
    if (!mounted || choice == null) return;
    if (choice == 'details') {
      if (jobId != null) widget.onOpenJob(jobId);
      return;
    }
    try {
      await widget.repository.decideHireRequest(entry.applicationId, choice);
      if (!mounted) return;
      _say(
        choice == 'accept'
            ? 'Hire request accepted.'
            : 'Hire request rejected.',
      );
      widget.onHireDecided();
    } catch (error) {
      if (!mounted) return;
      _say(friendlyApiError(error));
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_WorkerNotificationData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(error: snapshot.error, onRetry: _reload);
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final (notifications, applications) = snapshot.data!;
        final unread = notifications.where((item) => !item.isRead).length;
        final pending = applications
            .where((item) => item.canAcceptHireRequest)
            .toList();
        final requests = _hireRequests(notifications, pending);
        final general = _sortedNewestFirst(
          notifications
              .where(
                (item) =>
                    item.type != 'hiring' || !_hasRequestCard(item, pending),
              )
              .toList(),
        );
        final unverified =
            widget.verificationStatus != null &&
            widget.verificationStatus!.trim().toLowerCase() != 'verified';
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 104),
          children: [
            _WnHeader(
              unread: unread,
              onMarkAllRead: unread == 0 || _markingAllRead
                  ? null
                  : _markAllRead,
            ),
            // The header's 18 px padding and 18 px margin.
            const SizedBox(height: 36),
            if (unverified) const _WnUnverifiedNote(),
            for (final (index, entry) in requests.indexed) ...[
              if (index > 0) const SizedBox(height: 10),
              _HireRequestCard(
                entry: entry,
                busy: _deletingId == entry.applicationId,
                onOpen: () => _openHireRequest(entry),
                onDelete: () => _delete(
                  busyId: entry.applicationId,
                  notification: entry.notification,
                  dismissApplicationId: entry.notification == null
                      ? entry.applicationId
                      : null,
                ),
              ),
            ],
            for (final (index, item) in general.indexed) ...[
              if (index == 0 ||
                  notificationDayGroup(item.createdDate) !=
                      notificationDayGroup(general[index - 1].createdDate)) ...[
                if (index > 0 || requests.isNotEmpty)
                  const SizedBox(height: 10),
                _WnGroupHeading(notificationDayGroup(item.createdDate)),
              ],
              const SizedBox(height: 10),
              _WorkerNotificationItem(
                item: item,
                time: notificationListTime(
                  item.createdDate,
                  fallback: item.displayDate,
                ),
                busy: _deletingId == item.id,
                onOpen: () => _open(item),
                onDetails: () => _preview(item),
                onDelete: () => _delete(busyId: item.id, notification: item),
              ),
            ],
            if (requests.isEmpty && general.isEmpty) const _WnEmptyCard(),
          ],
        );
      },
    );
  }

  /// The web's workerHireRequestCards: one card per waiting hire request
  /// notification, or, when none is left, per application still waiting.
  List<_HireRequestEntry> _hireRequests(
    List<WorkerNotification> notifications,
    List<WorkerApplication> pending,
  ) {
    final notes = notifications
        .where(
          (item) =>
              item.actionType == 'hire_request' &&
              item.requiresAction &&
              item.applicationId != null,
        )
        .toList();
    if (notes.isEmpty) {
      return [
        for (final application in pending)
          if (!_dismissedHireRequests.contains(application.id))
            _HireRequestEntry(
              applicationId: application.id,
              application: application,
              jobId: application.jobId,
            ),
      ];
    }
    return [
      for (final note in notes)
        () {
          WorkerApplication? match;
          for (final application in pending) {
            if (application.id == note.applicationId ||
                (note.jobId != null && application.jobId == note.jobId)) {
              match = application;
              break;
            }
          }
          return _HireRequestEntry(
            applicationId: note.applicationId!,
            notification: note,
            application: match,
            jobId: note.jobId ?? match?.jobId,
          );
        }(),
    ];
  }

  /// A hiring notice the request card already shows (the web's
  /// hiringNotificationHasRequestCard).
  bool _hasRequestCard(
    WorkerNotification item,
    List<WorkerApplication> pending,
  ) {
    if (item.actionType == 'hire_request' &&
        item.requiresAction &&
        item.applicationId != null) {
      return true;
    }
    if (item.type != 'hiring') return false;
    final message = item.message.toLowerCase();
    return pending.any((application) {
      final title = application.jobTitle.trim().toLowerCase();
      final type = application.jobType.trim().toLowerCase();
      return (title.isNotEmpty && message.contains(title)) ||
          (type.isNotEmpty && message.contains(type));
    });
  }

  /// Newest first; a notification without a time goes last. Ties keep the
  /// server's order.
  List<WorkerNotification> _sortedNewestFirst(List<WorkerNotification> items) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final first = a.$2.createdDate;
        final second = b.$2.createdDate;
        if (first != second) {
          if (first == null) return 1;
          if (second == null) return -1;
          final byTime = second.compareTo(first);
          if (byTime != 0) return byTime;
        }
        return a.$1.compareTo(b.$1);
      });
    return [for (final (_, item) in indexed) item];
  }
}

/// "Notifications", the unread line and the full-width "Mark all as read".
class _WnHeader extends StatelessWidget {
  const _WnHeader({required this.unread, required this.onMarkAllRead});

  final int unread;
  final VoidCallback? onMarkAllRead;

  @override
  Widget build(BuildContext context) {
    final enabled = onMarkAllRead != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Notifications',
            style: _wnText(
              24.8,
              weight: FontWeight.w700,
              height: 1.2,
              family: GawaGoColors.fontHeading,
              letterSpacing: -0.248,
            ),
          ),
        ),
        Text(
          unread > 0 ? '$unread unread' : "You're all caught up.",
          style: _wnText(15.2, color: _wnFaint),
        ),
        const SizedBox(height: 10),
        // Bootstrap fades a disabled button as a whole, line and shadow too.
        Opacity(
          opacity: enabled ? 1 : 0.65,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x141F48DD),
                  blurRadius: 18.2,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: OutlinedButton(
              onPressed: onMarkAllRead,
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: const WidgetStatePropertyAll(
                  GawaGoColors.workspace,
                ),
                foregroundColor: const WidgetStatePropertyAll(GawaGoColors.ink),
                side: const WidgetStatePropertyAll(
                  BorderSide(color: GawaGoColors.lineStrong),
                ),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                textStyle: WidgetStatePropertyAll(
                  _wnText(16, weight: FontWeight.w700),
                ),
              ),
              child: const Text('Mark all as read'),
            ),
          ),
        ),
      ],
    );
  }
}

/// The web's warning while the worker isn't verified.
class _WnUnverifiedNote extends StatelessWidget {
  const _WnUnverifiedNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _wnWarnFill,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _wnWarnLine),
      ),
      child: Text(
        'Your account is not verified yet. Please complete verification to '
        'become eligible for hiring and priority matching.',
        style: _wnText(16, color: _wnWarnInk),
      ),
    );
  }
}

/// TODAY / YESTERDAY / EARLIER, 10 px lower than the cards' own gap.
class _WnGroupHeading extends StatelessWidget {
  const _WnGroupHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        header: true,
        child: Text(
          label.toUpperCase(),
          style: _wnText(
            12.48,
            weight: FontWeight.w700,
            color: _wnFaint,
            height: 1.2,
            family: GawaGoColors.fontHeading,
            letterSpacing: -0.1248,
          ),
        ),
      ),
    );
  }
}

class _WorkerNotificationItem extends StatelessWidget {
  const _WorkerNotificationItem({
    required this.item,
    required this.time,
    required this.busy,
    required this.onOpen,
    required this.onDetails,
    required this.onDelete,
  });

  final WorkerNotification item;
  final String time;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDetails;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final unread = !item.isRead;
    return NotificationCardFrame(
      unread: unread,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (unread) ...[
                          const NotificationNewPill(),
                          const SizedBox(width: 8),
                        ],
                        Flexible(child: Text(time, style: _wnTimeStyle)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(item.title, style: notificationTitleStyle),
                    const SizedBox(height: 4),
                    Text(item.message, style: _wnMessageStyle),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              NotificationMenuButton(
                tooltip: 'Actions for ${item.title}',
                enabled: !busy,
                firstLabel: 'View details',
                onFirst: onDetails,
                onDelete: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A waiting hire request at the top of the list: the request, "Needs your
/// response", and the job's facts.
class _HireRequestCard extends StatelessWidget {
  const _HireRequestCard({
    required this.entry,
    required this.busy,
    required this.onOpen,
    required this.onDelete,
  });

  final _HireRequestEntry entry;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final message = entry.notification?.message.trim() ?? '';
    final description = entry.description;
    return NotificationCardFrame(
      unread: entry.unread,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(notificationTimeWithDay(entry.date), style: _wnTimeStyle),
              const SizedBox(height: 4),
              const Text('Hire request', style: notificationTitleStyle),
              const SizedBox(height: 4),
              message.isNotEmpty
                  ? Text(message, style: _wnMessageStyle)
                  : _HireRequestSentence(entry: entry, style: _wnMessageStyle),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _WnNeedsResponseBadge(),
                  const SizedBox(width: 8),
                  NotificationMenuButton(
                    tooltip: 'Actions for hire request',
                    enabled: !busy,
                    firstLabel: 'View details',
                    onFirst: onOpen,
                    onDelete: onDelete,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _WnDetails(
                facts: [
                  ('Job type', entry.jobType),
                  ('Schedule', entry.schedule),
                  ('Location', entry.location),
                  ('Distance', entry.distance),
                  ('Rate', entry.rate),
                  ('Household', entry.household),
                ],
              ),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 14),
                _WnDescription(text: description),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "Marga Santos wants to hire you for **Weekend house cleaning**." when
/// the request has no message of its own.
class _HireRequestSentence extends StatelessWidget {
  const _HireRequestSentence({required this.entry, required this.style});

  final _HireRequestEntry entry;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final name = entry.application?.householdName.trim() ?? '';
    final household = name.isEmpty ? 'A household' : name;
    final job = entry.jobTitle.trim();
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$household wants to hire you for '),
          TextSpan(
            text: job.isEmpty ? 'this job' : job,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const TextSpan(text: '.'),
        ],
      ),
      style: style,
    );
  }
}

/// The web's badge-warning "Needs your response".
class _WnNeedsResponseBadge extends StatelessWidget {
  const _WnNeedsResponseBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 6.72),
      decoration: BoxDecoration(
        color: const Color(0x29D6AA48),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x73C49234)),
      ),
      child: Text(
        'Needs your response',
        style: _wnText(
          12,
          weight: FontWeight.w700,
          color: const Color(0xFF7A5412),
          height: 1,
          letterSpacing: 0.12,
        ),
      ),
    );
  }
}

/// One fact in its own pale box: a small label over the value.
class _WnFactBox extends StatelessWidget {
  const _WnFactBox({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _wnDetailFill,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _wnDetailLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_WnFactLabel(label), const SizedBox(height: 4), child],
      ),
    );
  }
}

class _WnFactLabel extends StatelessWidget {
  const _WnFactLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: _wnText(12, weight: FontWeight.w700, color: GawaGoColors.inkMuted),
    );
  }
}

/// The job's facts, one box each, 10 px apart.
class _WnDetails extends StatelessWidget {
  const _WnDetails({required this.facts});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, (label, value)) in facts.indexed) ...[
          if (index > 0) const SizedBox(height: 10),
          _WnFactBox(
            label: label,
            child: Text(
              value,
              style: _wnText(
                14,
                weight: FontWeight.w700,
                height: 1.35,
                family: GawaGoColors.fontHeading,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WnDescription extends StatelessWidget {
  const _WnDescription({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return _WnFactBox(
      label: 'Description',
      child: Text(text, style: _wnMessageStyle),
    );
  }
}

/// The web's small (btn-sm) buttons in the popups: outline, red outline for
/// Reject, or leaf green.
class _WnButton extends StatelessWidget {
  const _WnButton({
    required this.label,
    required this.onPressed,
    this.danger = false,
    this.filled = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool danger;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final foreground = filled
        ? GawaGoColors.onPrimary
        : danger
        ? GawaGoColors.danger
        : GawaGoColors.ink;
    final line = filled
        ? GawaGoColors.primary
        : danger
        ? _wnRejectLine
        : GawaGoColors.lineStrong;
    return OutlinedButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 31)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        ),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: WidgetStatePropertyAll(
          filled ? GawaGoColors.primary : Colors.transparent,
        ),
        foregroundColor: WidgetStatePropertyAll(foreground),
        overlayColor: WidgetStatePropertyAll(
          foreground.withValues(alpha: 0.08),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: line)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        textStyle: WidgetStatePropertyAll(_wnText(14, weight: FontWeight.w700)),
      ),
      child: Text(label),
    );
  }
}

/// A popup's buttons, at the right and wrapping, 4 px under the content.
class _WnActions extends StatelessWidget {
  const _WnActions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: children,
      ),
    );
  }
}

/// The web's .worker-hire-request-modal: the time, a large title and Close
/// over a rule, then [children] 16 px apart. [lead] sits under the title.
class _WnModal extends StatelessWidget {
  const _WnModal({
    required this.time,
    required this.title,
    required this.onClose,
    required this.children,
    this.lead,
  });

  final String time;
  final String title;
  final VoidCallback onClose;
  final Widget? lead;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _wnModalFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _wnModalLine),
            boxShadow: const [
              BoxShadow(
                color: Color(0x3D10251A),
                blurRadius: 59.8,
                offset: Offset(0, 24),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.only(bottom: 14),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: _wnModalRule)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (time.isNotEmpty) ...[
                                Text(
                                  time,
                                  style: _wnText(
                                    14,
                                    color: GawaGoColors.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  // The web asks for 900, but Space Grotesk
                                  // goes up to Bold, which the browser draws;
                                  // 900 here would be thickened further.
                                  style: _wnText(
                                    22,
                                    weight: FontWeight.w700,
                                    height: 1.2,
                                    family: GawaGoColors.fontHeading,
                                    letterSpacing: -0.22,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ?lead,
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        _WnButton(label: 'Close', onPressed: onClose),
                      ],
                    ),
                  ),
                  for (final child in children) ...[
                    const SizedBox(height: 16),
                    child,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Hire request details": the job's facts, its reference images, and the
/// answer while the request still waits. Pops 'details', 'accept' or
/// 'reject'.
class _HireRequestDialog extends StatelessWidget {
  const _HireRequestDialog({required this.entry, required this.images});

  final _HireRequestEntry entry;
  final Future<List<JobImage>> images;

  @override
  Widget build(BuildContext context) {
    final description = entry.description;
    // Answerable only while the application still waits for the worker.
    final open = entry.application?.canAcceptHireRequest ?? false;
    return _WnModal(
      time: formatLongDateTime(entry.date),
      title: 'Hire request details',
      onClose: () => Navigator.pop(context),
      lead: _HireRequestSentence(entry: entry, style: _wnText(16)),
      children: [
        _WnDetails(
          facts: [
            (
              'Job title',
              entry.jobTitle.isEmpty ? 'Job request' : entry.jobTitle,
            ),
            ('Job type', entry.jobType),
            ('Schedule', entry.schedule),
            ('Location', entry.location),
            ('Distance', entry.distance),
            ('Rate', entry.rate),
            ('Household', entry.household),
          ],
        ),
        if (description.isNotEmpty) _WnDescription(text: description),
        _WnFactBox(
          label: 'Reference images',
          child: FutureBuilder<List<JobImage>>(
            future: images,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const _WnFactLabel('Loading...');
              }
              final list = snapshot.data ?? const <JobImage>[];
              if (list.isEmpty) return const _WnFactLabel('None');
              return _WnImageStrip(images: list);
            },
          ),
        ),
        _WnActions(
          children: [
            _WnButton(
              label: 'View Details',
              onPressed: () => Navigator.pop(context, 'details'),
            ),
            if (open) ...[
              _WnButton(
                label: 'Reject Request',
                danger: true,
                onPressed: () async {
                  final confirmed = await showAppConfirmDialog(
                    context,
                    title: 'Reject this hire request?',
                    message:
                        "The household is told you declined. This can't be "
                        'undone.',
                    confirmLabel: 'Reject request',
                    danger: true,
                  );
                  if (confirmed && context.mounted) {
                    Navigator.pop(context, 'reject');
                  }
                },
              ),
              _WnButton(
                label: 'Accept Request',
                filled: true,
                onPressed: () => Navigator.pop(context, 'accept'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Up to four 64 px thumbnails and "+N" for the rest (.worker-job-image-strip).
class _WnImageStrip extends StatelessWidget {
  const _WnImageStrip({required this.images});

  final List<JobImage> images;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, image) in images.take(4).indexed)
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xD1ADC5FF)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.network(
              image.url,
              fit: BoxFit.contain,
              semanticLabel: 'Reference ${index + 1}',
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        if (images.length > 4)
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0x1F9EBF5E),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: GawaGoColors.leafLine, width: 1.5),
            ),
            child: Text(
              '+${images.length - 4}',
              style: _wnText(
                16,
                weight: FontWeight.w800,
                color: GawaGoColors.leafDeep,
              ),
            ),
          ),
      ],
    );
  }
}

/// "No notifications yet" in the read card's colours.
class _WnEmptyCard extends StatelessWidget {
  const _WnEmptyCard();

  @override
  Widget build(BuildContext context) {
    return NotificationCardFrame(
      unread: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No notifications yet',
              style: notificationTitleStyle.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Hire requests and job updates will appear here.',
              style: _wnMessageStyle,
            ),
          ],
        ),
      ),
    );
  }
}
