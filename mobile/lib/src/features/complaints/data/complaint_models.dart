import '../../../shared/utils/display_formatters.dart';

/// Mirrors the Complaint envelope from backend/apps/complaints/serializers.py.
///
/// "Report an Issue" -- an incident filed against a specific job's other
/// party (household reports a worker, or vice versa), reviewed by admin.
/// Distinct from the activity report: this tracks one case, not a summary.
class ComplaintReport {
  const ComplaintReport({
    required this.id,
    required this.complainantUsername,
    required this.respondentUsername,
    required this.jobId,
    required this.jobTitle,
    required this.complaintType,
    required this.description,
    required this.status,
    required this.resolution,
    required this.createdAt,
    this.respondentName = '',
    this.complaintTypeLabel = '',
    this.otherType = '',
    this.updatedAt = '',
    this.evidenceUrls = const [],
    this.evidenceVideoCount = 0,
    this.evidenceVideoUrls = const [],
    this.respondentIsBlocked = false,
    this.respondentBlockedUntil,
    this.complainantDetail,
    this.respondentDetail,
    this.jobName = '',
    this.jobLocation = '',
    this.adminNotes = '',
    this.warnings = const [],
    this.respondentWarningCount = 0,
  });

  final int id;

  /// Superadmin-only staff notes; the filer never sees these.
  final String adminNotes;

  /// Warnings a superadmin sent the person named (admin queue only), and how
  /// many that person has been sent across every complaint.
  final List<ComplaintWarning> warnings;
  final int respondentWarningCount;
  final String complainantUsername;
  final String respondentUsername;
  final int? jobId;
  final String jobTitle;

  /// Admin-only (`ComplaintAdminSerializer`): the job's own title and its
  /// full location label, where `jobTitle` carries only a masked barangay.
  final String jobName;
  final String jobLocation;

  /// What the admin queue labels the job with: the full name and location
  /// when the admin fields are present, otherwise the filer-facing title.
  String get adminJobLabel {
    if (jobName.isEmpty) return jobTitle;
    return jobLocation.isEmpty ? jobName : '$jobName · $jobLocation';
  }

  final String complaintType;

  /// The type as the backend words it ("Other: Noise at night" when the filer
  /// named one); empty from an older server, where [typeLabel] falls back.
  final String complaintTypeLabel;

  /// What the filer called it when they chose "Other".
  final String otherType;

  /// What the screens show for the type.
  String get typeLabel => complaintTypeLabel.isNotEmpty
      ? complaintTypeLabel
      : complaintTypeLabels[complaintType] ?? complaintType;

  final String description;
  final String status;
  final String resolution;
  final String createdAt;
  final String updatedAt;

  /// The respondent's name, as the rest of the app shows people.
  final String respondentName;

  /// Admin-only account context (`ComplaintAdminSerializer`'s
  /// complainant_detail/respondent_detail) -- null on the household/worker
  /// facing endpoints, which never receive these fields.
  final ComplaintPartyDetail? complainantDetail;
  final ComplaintPartyDetail? respondentDetail;

  /// Photos the filer attached so admin can see what happened.
  final List<String> evidenceUrls;

  /// Videos attached as evidence, and their addresses: they play in the
  /// app as on the website (behind the same sign-in).
  final int evidenceVideoCount;
  final List<String> evidenceVideoUrls;

  /// Whether the reported account is currently suspended.
  final bool respondentIsBlocked;

  /// When a timed suspension lifts. Null while blocked means the block is
  /// permanent; null while not blocked just means there's no suspension.
  final DateTime? respondentBlockedUntil;

  /// Human-readable state for the admin queue's account-action row.
  String get suspensionLabel {
    if (!respondentIsBlocked) return '';
    final until = respondentBlockedUntil;
    if (until == null) return 'Account blocked (permanent)';
    // "Nov 25, 2026", as the app writes dates (mobile admin audit,
    // 2026-11-22).
    return 'Suspended until ${formatJobDate(until.toIso8601String())}';
  }

  factory ComplaintReport.fromJson(Map<String, dynamic> json) {
    return ComplaintReport(
      id: _integer(json['id']),
      complainantUsername: _text(json['complainant_username']),
      respondentUsername: _text(json['respondent_username']),
      jobId: json['job'] == null ? null : _integer(json['job']),
      jobTitle: _text(json['job_title']),
      complaintType: _text(json['complaint_type']),
      complaintTypeLabel: _text(json['complaint_type_label']),
      otherType: _text(json['other_type']),
      description: _text(json['description']),
      status: _text(json['status'], 'submitted'),
      resolution: _text(json['resolution']),
      createdAt: _text(json['created_at']),
      updatedAt: _text(json['updated_at']),
      respondentName: _text(json['respondent_name']),
      evidenceUrls: (json['evidence'] as List<dynamic>? ?? const [])
          .where((item) => (item as Map<String, dynamic>)['kind'] != 'video')
          .map((item) => _text((item as Map<String, dynamic>)['image_url']))
          .where((url) => url.isNotEmpty)
          .toList(),
      evidenceVideoCount: (json['evidence'] as List<dynamic>? ?? const [])
          .where((item) => (item as Map<String, dynamic>)['kind'] == 'video')
          .length,
      evidenceVideoUrls: (json['evidence'] as List<dynamic>? ?? const [])
          .where((item) => (item as Map<String, dynamic>)['kind'] == 'video')
          .map((item) => _text((item as Map<String, dynamic>)['image_url']))
          .where((url) => url.isNotEmpty)
          .toList(),
      respondentIsBlocked: json['respondent_is_blocked'] == true,
      respondentBlockedUntil: DateTime.tryParse(
        _text(json['respondent_blocked_until']),
      ),
      complainantDetail: ComplaintPartyDetail.fromJson(
        json['complainant_detail'] as Map<String, dynamic>?,
      ),
      respondentDetail: ComplaintPartyDetail.fromJson(
        json['respondent_detail'] as Map<String, dynamic>?,
      ),
      jobName: _text(json['job_name']),
      jobLocation: _text(json['job_barangay']),
      adminNotes: _text(json['admin_notes']),
      warnings: (json['warnings'] as List<dynamic>? ?? const [])
          .map(
            (item) => ComplaintWarning.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
      respondentWarningCount: _integer(json['respondent_warning_count']),
    );
  }
}

/// A warning a superadmin sent the person a complaint names.
class ComplaintWarning {
  const ComplaintWarning({
    required this.id,
    required this.message,
    required this.issuedByName,
    required this.createdAt,
  });

  final int id;
  final String message;
  final String issuedByName;
  final String createdAt;

  factory ComplaintWarning.fromJson(Map<String, dynamic> json) {
    return ComplaintWarning(
      id: _integer(json['id']),
      message: _text(json['message']),
      issuedByName: _text(json['issued_by_name']),
      createdAt: _text(json['created_at']),
    );
  }
}

/// One job the signed-in household or worker can file a complaint about
/// (`GET /complaints/fileable-jobs/`), with who the complaint could name.
class FileableJob {
  const FileableJob({
    required this.id,
    required this.title,
    required this.locationLabel,
    required this.statusLabel,
    required this.people,
  });

  final int id;
  final String title;
  final String locationLabel;
  final String statusLabel;

  /// A household's applicants for the job, or the job's household for a
  /// worker (always one).
  final List<FileablePerson> people;

  /// "Cook for a party · Calumpang · Completed", as the web's picker words it.
  String get label => [
    title,
    locationLabel,
    statusLabel,
  ].where((part) => part.isNotEmpty).join(' · ');

  factory FileableJob.fromJson(Map<String, dynamic> json) {
    return FileableJob(
      id: _integer(json['job']),
      title: _text(json['title']),
      locationLabel: _text(json['location_label']),
      statusLabel: _text(json['status_label']),
      people: (json['people'] as List<dynamic>? ?? const [])
          .map((item) => FileablePerson.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class FileablePerson {
  const FileablePerson({
    required this.id,
    required this.username,
    required this.name,
  });

  final int id;
  final String username;
  final String name;

  factory FileablePerson.fromJson(Map<String, dynamic> json) {
    final username = _text(json['username']);
    final name = _text(json['name']);
    return FileablePerson(
      id: _integer(json['id']),
      username: username,
      name: name.isEmpty ? username : name,
    );
  }
}

/// Mirrors `_party_detail()` in backend/apps/complaints/serializers.py --
/// only present when the admin queue's `ComplaintAdminSerializer` is used.
class ComplaintPartyDetail {
  const ComplaintPartyDetail({
    required this.displayName,
    required this.role,
    required this.averageRating,
    required this.ratingCount,
    required this.locationLabel,
    required this.memberSince,
    required this.phone,
    required this.email,
    this.idNumber = '',
    this.idTypeLabel = '',
  });

  final String displayName;
  final String role;
  final double? averageRating;
  final int ratingCount;
  final String locationLabel;
  final String memberSince;
  final String phone;
  final String email;

  /// The latest government ID number the account sent for verification,
  /// shown in the Block Permanently dialog because a permanent block bars
  /// it from a new account (AGENTS.md II.D).
  final String idNumber;
  final String idTypeLabel;

  static ComplaintPartyDetail? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final rating = json['average_rating'];
    return ComplaintPartyDetail(
      displayName: _text(json['display_name']),
      role: _text(json['role']),
      averageRating: rating == null ? null : double.tryParse(rating.toString()),
      ratingCount: _integer(json['rating_count']),
      locationLabel: _text(json['location_label']),
      memberSince: _text(json['member_since']),
      phone: _text(json['phone']),
      email: _text(json['email']),
      idNumber: _text(json['id_number']),
      idTypeLabel: _text(json['id_type_label']),
    );
  }
}

const complaintTypeLabels = {
  'payment_issue': 'Payment Issue',
  'quality_of_work': 'Quality of Work',
  'no_show': 'No Show',
  'safety_concern': 'Safety Concern',
  'behavior': 'Inappropriate Behavior',
  'property_damage': 'Damage or Theft',
  'job_misrepresented': 'Job Not as Described',
  'unsafe_conditions': 'Unsafe Working Conditions',
  'other': 'Other',
};

/// What each side can complain about, in the order the picker lists them (the
/// backend refuses a type that isn't on its side's list): a household reports
/// a worker, a worker reports a household.
const householdComplaintTypes = [
  'quality_of_work',
  'no_show',
  'safety_concern',
  'behavior',
  'property_damage',
  'other',
];
const workerComplaintTypes = [
  'payment_issue',
  'job_misrepresented',
  'unsafe_conditions',
  'behavior',
  'other',
];

/// The longest name a filer can give "Other" (the backend's limit).
const otherComplaintTypeMaxLength = 60;

const complaintStatusLabels = {
  'submitted': 'Submitted',
  'under_review': 'Under Review',
  'resolved': 'Resolved',
  'closed': 'Closed',
};

String _text(dynamic value, [String fallback = '']) =>
    value?.toString() ?? fallback;

int _integer(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
