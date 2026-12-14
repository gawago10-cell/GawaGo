class AdminDashboardMetrics {
  const AdminDashboardMetrics({
    required this.openJobs,
    required this.verifiedWorkers,
    required this.completedJobs,
    required this.cancelledJobs,
    required this.activeApplications,
    required this.totalAccounts,
    required this.averageRating,
    required this.pendingVerifications,
    required this.ongoingMatches,
    required this.barangayDemand,
    required this.workerAvailability,
    required this.averageRates,
    required this.ratingDistribution,
    this.totalJobPostings = 0,
    this.verifiedUsers = 0,
    this.hiringSuccessRate = 0,
    this.jobMatchRate = 0,
    this.hiredWorkers = 0,
    this.applicationTrend = const [],
    this.monthlyJobPostings = const [],
    this.serviceDistribution = const [],
    this.pricingTrends = const [],
    this.newComplaints = 0,
    this.monthlyHiring = const [],
    this.totalUsers = 0,
    this.totalWorkers = 0,
    this.households = 0,
    this.rejectedVerifications = 0,
    this.averageWorkerRatingLabel = 'No ratings yet',
    this.hirePercentage = 0,
  });

  // The website's overview panels (SuperAdminDashboardView.jsx): accounts by
  // role, rejected ID checks, the rating as the server words it ("4.38" or
  // "No ratings yet"), and the hired workers' share of all workers.
  final int totalUsers;
  final int totalWorkers;
  final int households;
  final int rejectedVerifications;
  final String averageWorkerRatingLabel;
  final double hirePercentage;

  /// Open job postings (the same count as the web dashboard's Open Jobs).
  final int openJobs;
  final int verifiedWorkers;
  final int completedJobs;
  final int cancelledJobs;
  final int activeApplications;

  /// Household and worker accounts (admins are not counted).
  final int totalAccounts;
  final double? averageRating;

  /// Accounts with an ID actually waiting in the review queue.
  final int pendingVerifications;
  final int ongoingMatches;
  final List<AdminAnalyticsItem> barangayDemand;
  final List<AdminAnalyticsItem> workerAvailability;
  final List<AdminAnalyticsItem> averageRates;
  final List<AdminAnalyticsItem> ratingDistribution;

  // Hiring performance and trends (AGENTS.md IV.A), from enhancedAnalytics.
  final int totalJobPostings;
  final int verifiedUsers;
  final double hiringSuccessRate;
  final double jobMatchRate;
  final int hiredWorkers;
  final List<AdminAnalyticsItem> applicationTrend;
  final List<AdminAnalyticsItem> monthlyJobPostings;
  final List<AdminAnalyticsItem> serviceDistribution;
  final List<AdminAnalyticsItem> pricingTrends;

  /// Complaints nobody has opened yet (superadmins only; 0 otherwise).
  final int newComplaints;

  /// Jobs posted, workers hired, jobs completed and cancelled for each of the
  /// last six months.
  final List<AdminMonthlyHiring> monthlyHiring;

  factory AdminDashboardMetrics.fromJson(Map<String, dynamic> json) {
    final analytics = _map(json['analytics']);
    final geographic = _map(analytics['geographicAnalytics']);
    final rates = _map(analytics['rateTransparency']);
    final summary = _map(analytics['summary']);
    final enhanced = _map(analytics['enhancedAnalytics']);
    final hiring = _map(enhanced['workerHiringStats']);
    return AdminDashboardMetrics(
      openJobs: _integer(summary['activeJobs'] ?? json['open_jobs']),
      verifiedWorkers: _integer(json['verified_workers']),
      completedJobs: _integer(json['completed_jobs']),
      cancelledJobs: _integer(json['cancelled_jobs']),
      activeApplications: _integer(json['active_applications']),
      totalAccounts: _integer(json['total_accounts']),
      averageRating: _number(json['avg_rating']),
      pendingVerifications: _integer(summary['pendingVerifications']),
      newComplaints: _integer(summary['newComplaints']),
      ongoingMatches: _integer(summary['ongoingMatches']),
      barangayDemand: _items(geographic['barangayDemand']),
      workerAvailability: _items(geographic['workerAvailability']),
      averageRates: _items(rates['averageRatesByCategory']),
      // Five star buckets always come back; only buckets with ratings say
      // anything, and an all-zero list should read as "no ratings yet".
      ratingDistribution: _items(
        analytics['ratingDistribution'],
      ).where((item) => item.value > 0).toList(),
      totalJobPostings: _integer(summary['totalJobPostings']),
      verifiedUsers: _integer(summary['verifiedUsers']),
      hiringSuccessRate: _number(enhanced['hiringSuccessRate']) ?? 0,
      jobMatchRate: _number(enhanced['jobMatchRate']) ?? 0,
      hiredWorkers: _integer(hiring['hiredWorkers']),
      applicationTrend: _items(enhanced['applicationTrends']),
      monthlyJobPostings: _items(analytics['monthlyJobRequests']),
      // Every service, in the server's order, as the website's chart shows
      // them (a service with no jobs yet reads 0); empty only when no job has
      // been posted at all. The app used to drop the zeros and show 8 rows,
      // which hid Carpentry, Painting and Aircon Repair (2026-12-13 sweep).
      serviceDistribution: _withAnyJobs(_items(analytics['serviceAnalytics'])),
      pricingTrends: _items(rates['pricingTrends']),
      monthlyHiring: _list(
        enhanced['monthlyHiring'],
      ).map((row) => AdminMonthlyHiring.fromJson(_map(row))).toList(),
      totalUsers: _integer(summary['totalUsers']),
      totalWorkers: _integer(summary['totalWorkers']),
      households: _integer(summary['households']),
      rejectedVerifications: _integer(summary['rejectedVerifications']),
      averageWorkerRatingLabel: _text(
        summary['averageWorkerRating'],
        'No ratings yet',
      ),
      hirePercentage: _number(hiring['hirePercentage']) ?? 0,
    );
  }
}

/// One month of "jobs posted vs. workers hired".
class AdminMonthlyHiring {
  const AdminMonthlyHiring({
    required this.month,
    required this.posted,
    required this.hired,
    required this.completed,
    required this.cancelled,
  });

  final String month;
  final int posted;
  final int hired;
  final int completed;
  final int cancelled;

  factory AdminMonthlyHiring.fromJson(Map<String, dynamic> json) =>
      AdminMonthlyHiring(
        month: (json['month'] ?? '').toString(),
        posted: _integer(json['posted']),
        hired: _integer(json['hired']),
        completed: _integer(json['completed']),
        cancelled: _integer(json['cancelled']),
      );
}

class AdminAnalyticsItem {
  const AdminAnalyticsItem({
    required this.label,
    required this.value,
    required this.unit,
    this.noData = false,
    this.valueLabel = '',
  });

  final String label;
  final double value;
  final String unit;

  /// The backend's own wording for the value, e.g. "PHP 950.00 / day" on a
  /// rate row, so a day rate and an hourly rate never read alike.
  final String valueLabel;

  /// A rate row for a month with no posts: there is no rate to show.
  final bool noData;

  /// Reads every row shape the dashboard sends: barangay counts, rate rows
  /// (`skill`/`averageRate`), rating buckets (`stars`/`count`), monthly rows
  /// (`month`/`requests` or `applications`) and service rows
  /// (`service`/`requests`).
  factory AdminAnalyticsItem.fromJson(Map<String, dynamic> json) {
    final label = _text(
      json['barangay'] ??
          json['skill'] ??
          json['service'] ??
          json['stars'] ??
          json['month'] ??
          json['serviceType'] ??
          json['job_type'] ??
          json['rating'] ??
          json['label'],
      'Unspecified',
    );
    final dynamic rawValue =
        json['jobs'] ??
        json['workers'] ??
        json['averageRate'] ??
        json['requests'] ??
        json['applications'] ??
        json['count'] ??
        json['value'];
    final unit = json.containsKey('averageRate') ? 'PHP' : '';
    return AdminAnalyticsItem(
      label: label,
      value: _number(rawValue) ?? 0,
      unit: unit,
      noData: json.containsKey('averageRate') && json['averageRate'] == null,
      valueLabel: _text(json['averageRateLabel'], ''),
    );
  }
}

class AdminVerificationRequest {
  const AdminVerificationRequest({
    required this.id,
    required this.status,
    required this.accountRole,
    required this.username,
    required this.name,
    required this.email,
    required this.phone,
    required this.location,
    required this.skills,
    required this.primaryDocument,
    required this.secondaryDocument,
    required this.primaryDocumentPath,
    required this.secondaryDocumentPath,
    required this.notes,
    required this.submittedAt,
    required this.reviewNote,
    this.primaryIdNumber = '',
    this.bannedIdMatch = '',
    this.bannedNameMatch = '',
    this.primaryDocumentType = '',
    this.secondaryDocumentType = '',
  });

  final int id;
  final String status;
  final String accountRole;
  final String username;
  final String name;
  final String email;
  final String phone;
  final String location;
  final List<String> skills;
  final String primaryDocument;
  final String secondaryDocument;

  /// Authenticated API paths for the two uploaded files. The documents sit
  /// behind IsAuthenticated, so they are fetched with the bearer token
  /// rather than handed straight to Image.network.
  final String primaryDocumentPath;
  final String secondaryDocumentPath;

  /// "image", "pdf" or "file" for each upload ('' when the server didn't
  /// say). The app can only show images.
  final String primaryDocumentType;
  final String secondaryDocumentType;

  /// A document the app can't open, so the decision belongs on the website
  /// (mobile admin audit, 2026-11-22).
  bool get hasDocumentAppCantOpen => [
    primaryDocumentType,
    secondaryDocumentType,
  ].any((type) => type.isNotEmpty && type != 'image');
  final String notes;
  final String submittedAt;
  final String reviewNote;
  final String primaryIdNumber;

  /// The permanently blocked account this request's ID number belongs to
  /// (the request was rejected on arrival), or ''. AGENTS.md II.D.
  final String bannedIdMatch;

  /// A permanently blocked account with the applicant's full name, or ''.
  /// Only a warning: two people can share a name.
  final String bannedNameMatch;

  factory AdminVerificationRequest.fromJson(Map<String, dynamic> json) {
    return AdminVerificationRequest(
      id: _integer(json['id']),
      status: _text(json['status']),
      accountRole: _text(json['account_role']),
      username: _text(json['worker_username']),
      name: _text(json['worker_name']),
      email: _text(json['worker_email']),
      phone: _text(json['worker_phone']),
      location: _text(json['worker_location_label']),
      skills: _list(
        json['worker_skills'],
      ).map((item) => item.toString()).toList(),
      primaryDocument: _text(json['primary_id_name']),
      secondaryDocument: _text(json['secondary_doc_name']),
      primaryDocumentPath:
          'common/verification-requests/${_integer(json['id'])}/documents/primary/',
      secondaryDocumentPath:
          'common/verification-requests/${_integer(json['id'])}/documents/secondary/',
      notes: _text(json['notes']),
      submittedAt: _text(json['submitted_at']),
      reviewNote: _text(json['review_note']),
      primaryIdNumber: _text(json['primary_id_number']),
      primaryDocumentType: _text(json['primary_id_file_type']),
      secondaryDocumentType: _text(json['secondary_doc_file_type']),
      bannedIdMatch: _text(
        json['ban_check'] is Map ? json['ban_check']['id_number_match'] : null,
      ),
      bannedNameMatch: _text(
        json['ban_check'] is Map ? json['ban_check']['name_match'] : null,
      ),
    );
  }
}

/// One worker credential in the admin review queue
/// (GET /accounts/admin/certificates/).
class AdminCertificate {
  const AdminCertificate({
    required this.id,
    required this.workerUsername,
    required this.workerName,
    required this.workerLocation,
    required this.typeLabel,
    required this.name,
    required this.issuer,
    required this.issueDate,
    required this.expiryDate,
    required this.fileUrl,
    required this.fileType,
    required this.status,
    required this.notes,
    required this.submittedAt,
    this.verifiedAt = '',
    this.workerMemberSince = '',
  });

  /// When the worker joined: the website's "Member since Dec 2026".
  final String workerMemberSince;

  /// When it was approved or rejected ('' while pending): the website's
  /// "Approved Today" counts approvals made today.
  final String verifiedAt;

  final int id;
  final String workerUsername;
  final String workerName;
  final String workerLocation;
  final String typeLabel;
  final String name;
  final String issuer;
  final String issueDate;
  final String expiryDate;
  final String fileUrl;

  /// "image", "pdf" or "file".
  final String fileType;

  /// "pending", "approved" or "rejected".
  final String status;
  final String notes;
  final String submittedAt;

  String get statusLabel => switch (status) {
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    _ => 'Pending Review',
  };

  factory AdminCertificate.fromJson(Map<String, dynamic> json) {
    return AdminCertificate(
      id: _integer(json['id']),
      workerUsername: _text(json['worker_username']),
      workerName: _text(json['worker_name'] ?? json['worker_username']),
      workerLocation: _text(json['worker_location_label']),
      typeLabel: _text(json['certificate_type_label']),
      name: _text(json['certificate_name']),
      issuer: _text(json['issuer']),
      issueDate: _text(json['issue_date'] ?? ''),
      expiryDate: _text(json['expiry_date'] ?? ''),
      fileUrl: _text(json['certificate_file_url'] ?? ''),
      fileType: _text(json['certificate_file_type'] ?? ''),
      status: _text(json['verification_status'], 'pending'),
      notes: _text(json['verification_notes']),
      submittedAt: _text(json['created_at']),
      verifiedAt: _text(json['verified_at']),
      workerMemberSince: _text(json['worker_member_since']),
    );
  }
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map<String, dynamic> ? value : <String, dynamic>{};

List<dynamic> _list(dynamic value) => value is List ? value : const [];

List<AdminAnalyticsItem> _withAnyJobs(List<AdminAnalyticsItem> items) =>
    items.any((item) => item.value > 0) ? items : const [];

List<AdminAnalyticsItem> _items(dynamic value) => _list(
  value,
).whereType<Map<String, dynamic>>().map(AdminAnalyticsItem.fromJson).toList();

String _text(dynamic value, [String fallback = '']) =>
    value?.toString() ?? fallback;

double? _number(dynamic value) => value == null
    ? null
    : value is num
    ? value.toDouble()
    : double.tryParse(value.toString());

int _integer(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
