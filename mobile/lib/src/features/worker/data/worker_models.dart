import '../../../shared/models/completion_proof.dart';
import '../../../shared/models/counter_offer.dart';

class WorkerProfile {
  const WorkerProfile({
    required this.userId,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.phone,
    required this.bio,
    required this.skills,
    required this.hourlyRate,
    required this.dailyRate,
    required this.yearsExperience,
    required this.locationLabel,
    required this.latitude,
    required this.longitude,
    required this.profilePhotoUrl,
    required this.verificationStatus,
    this.verificationRequestStatus = '',
    required this.displayRating,
    required this.ratingCount,
    this.completedJobs = 0,
    this.verificationStage = '',
    required this.reputationTier,
    required this.ratingTrend,
    required this.availabilityWindows,
  });

  /// The auth user id -- needed to query this worker's own job history,
  /// which the jobs endpoint filters by user id rather than username.
  final int userId;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String phone;
  final String bio;
  final List<String> skills;
  final double? hourlyRate;
  final double? dailyRate;
  final int yearsExperience;
  final String locationLabel;
  final double? latitude;
  final double? longitude;
  final String profilePhotoUrl;
  final String verificationStatus;

  /// Status of the latest submitted verification request ('' when none),
  /// so "Under Review" means an ID was actually submitted -- new profiles
  /// default to verification_status "pending" regardless.
  final String verificationRequestStatus;
  final String displayRating;

  /// How many households have rated this worker.
  final int ratingCount;

  /// Jobs the worker finished, rated or not -- the "Jobs Done" figure, which
  /// used to be [ratingCount] and so missed unrated jobs.
  final int completedJobs;

  /// The backend's verification stage: verified, pending_review, rejected
  /// or not_submitted ('' from an older backend).
  final String verificationStage;

  /// Verification wording from [verificationStage] (AGENTS.md: screens show
  /// verification_stage), as on the web; "pending" alone can't tell "under
  /// review" from "nothing sent".
  String get verificationLabel => switch (verificationStage) {
    'verified' => 'Verified',
    'pending_review' => 'Under Review',
    'rejected' => 'Rejected',
    'not_submitted' => 'Not submitted',
    _ => '',
  };

  /// Earned standing: new | established | trusted | elite.
  final String reputationTier;

  /// Direction of recent ratings: improving | declining | neutral.
  final String ratingTrend;
  final List<AvailabilityWindow> availabilityWindows;

  /// Badge text for the current tier, matching the web labels.
  String get reputationLabel => switch (reputationTier) {
    'elite' => '⭐ Elite',
    'trusted' => '✓ Trusted',
    'established' => '◆ Established',
    _ => '◇ New',
  };

  /// Trend badge text, or empty when the trend is neutral (nothing to show).
  String get ratingTrendLabel => switch (ratingTrend) {
    'improving' => '📈 Improving',
    'declining' => '📉 Declining',
    _ => '',
  };

  String get fullName {
    final name = '$firstName $lastName'.trim();
    return name.isEmpty ? username : name;
  }

  factory WorkerProfile.fromJson(Map<String, dynamic> json) {
    final user = _map(json['user']);
    final profile = _map(json['profile']);
    return WorkerProfile(
      userId: _integer(profile['user_id'] ?? user['id']),
      username: _text(user['username']),
      email: _text(user['email']),
      firstName: _text(user['first_name']),
      lastName: _text(user['last_name']),
      phone: _text(profile['phone']),
      bio: _text(profile['bio']),
      skills: _strings(profile['skills']),
      hourlyRate: _number(profile['hourly_rate']),
      dailyRate: _number(profile['daily_rate']),
      yearsExperience: _integer(profile['years_experience']),
      locationLabel: _text(profile['location_label']),
      latitude: _number(profile['latitude']),
      longitude: _number(profile['longitude']),
      profilePhotoUrl: _text(profile['profile_photo_url']),
      verificationStatus: _text(profile['verification_status'], 'unverified'),
      verificationRequestStatus: profile['verification_request'] is Map
          ? _text((profile['verification_request'] as Map)['status'])
          : '',
      displayRating: _text(profile['display_rating'], 'No ratings yet'),
      ratingCount: _integer(profile['rating_count']),
      completedJobs: _integer(profile['completed_jobs']),
      verificationStage: _text(profile['verification_stage']),
      reputationTier: _text(profile['reputation_tier'], 'new'),
      ratingTrend: _text(profile['rating_trend'], 'neutral'),
      availabilityWindows: _list(
        profile['availability_windows'],
      ).map((item) => AvailabilityWindow.fromJson(_map(item))).toList(),
    );
  }
}

class AvailabilityWindow {
  const AvailabilityWindow({
    required this.date,
    required this.startTime,
    required this.endTime,
  });

  final String date;
  final String startTime;
  final String endTime;

  factory AvailabilityWindow.fromJson(Map<String, dynamic> json) {
    return AvailabilityWindow(
      date: _text(json['date']),
      startTime: _text(json['start_time']),
      endTime: _text(json['end_time']),
    );
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    'start_time': startTime,
    'end_time': endTime,
    'is_available': true,
  };
}

class WorkerJob {
  const WorkerJob({
    required this.id,
    required this.title,
    required this.householdUsername,
    required this.householdName,
    required this.householdVerificationStatus,
    required this.jobType,
    required this.requiredSkill,
    required this.schedule,
    required this.scheduleType,
    required this.jobStartDate,
    required this.jobEndDate,
    required this.estimatedWorkingDays,
    this.startTime = '',
    this.endTime = '',
    this.requirements = '',
    required this.description,
    required this.locationLabel,
    required this.serviceRate,
    this.rateTypeLabel = 'Per Day',
    required this.workerSlots,
    required this.hiredCount,
    required this.status,
    this.statusLabel = '',
    required this.distanceKm,
    this.distanceLabel = '',
    required this.latitude,
    required this.longitude,
    this.approximateLatitude,
    this.approximateLongitude,
    required this.routePoints,
    required this.images,
    required this.canApply,
    this.applyBlockedReason = '',
    this.applyBlockedTitle = '',
    this.complaintRespondentIds = const [],
    required this.canAcceptHireRequest,
    required this.canRequestCompletion,
    required this.canReview,
    required this.application,
    this.skillRatings = const [],
    this.householdRating,
    this.completedAt = '',
  });

  final int id;
  final String title;
  final String householdUsername;
  final String householdName;

  /// The poster's verification standing, badged on the job card.
  final String householdVerificationStatus;
  final String jobType;
  final String requiredSkill;
  final String schedule;
  final String scheduleType;
  final String jobStartDate;
  final String jobEndDate;
  final int? estimatedWorkingDays;

  /// "HH:MM" hours of the job and what it requires of a worker.
  final String startTime;
  final String endTime;
  final String requirements;
  final String description;
  final String locationLabel;
  final double serviceRate;

  /// What serviceRate is per: "Per Day", "Per Hour" or "Fixed Rate".
  final String rateTypeLabel;
  final int workerSlots;
  final int hiredCount;
  final String status;

  /// The backend's own wording for `status` (it owns status labels).
  final String statusLabel;
  final double? distanceKm;

  /// The backend's own distance wording ("Within 1 km"), so the phrasing
  /// matches web and the other backend-driven distance text instead of each
  /// client formatting the raw kilometres differently.
  final String distanceLabel;
  final double? latitude;
  final double? longitude;

  /// The job site snapped to a ~1 km grid: where to pin the job on the Find
  /// Jobs map without revealing the household's address.
  final double? approximateLatitude;
  final double? approximateLongitude;
  final List<RoutePoint> routePoints;
  final List<JobImage> images;
  final bool canApply;

  /// Who a complaint about this job could name now (backend
  /// `complaint_respondent_ids`): the household, once this worker was hired
  /// and the job has started; empty otherwise, and then "File a Complaint"
  /// is hidden.
  final List<int> complaintRespondentIds;

  /// The backend's reason this worker can't apply right now (on a full-time
  /// job until that household marks it done, or already hired on these
  /// days); empty when nothing blocks them.
  final String applyBlockedReason;

  /// The short lead the backend puts before [applyBlockedReason]
  /// ("Already hired on these days.").
  final String applyBlockedTitle;
  final bool canAcceptHireRequest;
  final bool canRequestCompletion;
  final bool canReview;
  final WorkerApplication? application;
  final List<JobSkillRating> skillRatings;

  /// The household's own rating of this worker for the job (employment
  /// history only); the history shows it as the job's overall.
  final JobHouseholdRating? householdRating;
  final String completedAt;

  /// Whether Find Jobs lists it: the worker can apply, another job of theirs
  /// holds them from it (the card says why), or they applied and are still
  /// waiting (the card says "Applied").
  bool get listedInFindJobs =>
      canApply ||
      applyBlockedReason.isNotEmpty ||
      application?.status == 'pending';

  factory WorkerJob.fromJson(Map<String, dynamic> json) {
    final application = json['current_worker_application'];
    return WorkerJob(
      id: _integer(json['id']),
      title: _text(json['title']),
      householdUsername: _text(json['household_username']),
      householdName: _text(json['household_name']),
      householdVerificationStatus: _text(json['household_verification_status']),
      jobType: _text(json['job_type']),
      requiredSkill: _text(json['required_skill']),
      schedule: _text(json['schedule']),
      scheduleType: _text(json['schedule_type'] ?? ''),
      jobStartDate: _text(json['job_start_date'] ?? ''),
      jobEndDate: _text(json['job_end_date'] ?? ''),
      estimatedWorkingDays: _optionalInteger(json['estimated_working_days']),
      startTime: _text(json['start_time'] ?? ''),
      endTime: _text(json['end_time'] ?? ''),
      requirements: _text(json['requirements'] ?? ''),
      description: _text(json['description']),
      locationLabel: _text(json['location_label']),
      serviceRate: _number(json['service_rate']) ?? 0,
      rateTypeLabel: _text(
        json['rate_type_label'] ?? json['job_rate_type_label'],
        'Per Day',
      ),
      workerSlots: _integer(json['workers_needed'] ?? json['worker_slots']),
      hiredCount: _integer(json['hired_count']),
      status: _text(json['status']),
      statusLabel: _text(json['status_label'] ?? ''),
      distanceKm: _number(json['route_distance_km']),
      distanceLabel: _text(json['distance_label'] ?? ''),
      latitude: _number(json['latitude']),
      longitude: _number(json['longitude']),
      approximateLatitude: _number(json['approximate_latitude']),
      approximateLongitude: _number(json['approximate_longitude']),
      routePoints: _list(
        json['route_points'],
      ).map(RoutePoint.fromJson).whereType<RoutePoint>().toList(),
      images: _list(
        json['images'],
      ).map((item) => JobImage.fromJson(_map(item))).toList(),
      canApply: json['can_apply'] == true,
      applyBlockedReason: _text(json['apply_blocked_reason'] ?? ''),
      applyBlockedTitle: _text(json['apply_blocked_title'] ?? ''),
      complaintRespondentIds: [
        for (final id in _list(json['complaint_respondent_ids']))
          ?int.tryParse('$id'),
      ],
      canAcceptHireRequest: json['can_accept_hire_request'] == true,
      canRequestCompletion: json['can_request_completion'] == true,
      canReview: json['can_review'] == true,
      application: application is Map<String, dynamic>
          ? WorkerApplication.fromJson(application)
          : null,
      skillRatings: JobSkillRating.listFromJson(json['skill_ratings']),
      householdRating: JobHouseholdRating.fromJson(json['household_rating']),
      completedAt: _text(json['completed_at'] ?? ''),
    );
  }
}

/// The overall rating a household gave a worker for one completed job, with
/// the metric ratings when the household gave them; only sent on a worker's
/// employment-history list (`/jobs/?worker=<id>`). isDefault marks the
/// automatic 3.5 given when the household never rated.
class JobHouseholdRating {
  const JobHouseholdRating({
    required this.rating,
    required this.isDefault,
    required this.metrics,
  });

  final double rating;
  final bool isDefault;
  final List<MapEntry<String, double>> metrics;

  static JobHouseholdRating? fromJson(dynamic value) {
    if (value is! Map) return null;
    final rating = _number(value['rating']);
    if (rating == null) return null;
    return JobHouseholdRating(
      rating: rating,
      isDefault: value['is_default'] == true,
      metrics: _list(value['metrics'])
          .map(_map)
          .map(
            (item) =>
                MapEntry(_text(item['label']), _number(item['value']) ?? 0),
          )
          .where((entry) => entry.key.isNotEmpty)
          .toList(),
    );
  }
}

/// One skill rating a worker received on a completed job; only sent on a
/// worker's employment-history list (`/jobs/?worker=<id>`).
class JobSkillRating {
  const JobSkillRating({required this.skillName, required this.rating});

  final String skillName;
  final double rating;

  static List<JobSkillRating> listFromJson(dynamic value) => _list(value)
      .map(_map)
      .map(
        (item) => JobSkillRating(
          skillName: _text(item['skill_name']),
          rating: _number(item['rating']) ?? 0,
        ),
      )
      .where((rating) => rating.skillName.isNotEmpty)
      .toList();
}

/// GET /matching/recommended-jobs/: the ranked jobs, and when there are none,
/// the backend's reason (already applied, no skill fit, out of range...).
class RecommendedJobs {
  const RecommendedJobs({required this.jobs, this.emptyMessage = ''});

  factory RecommendedJobs.fromJson(Map<String, dynamic> json) {
    final results = json['results'];
    final message = json['empty_message'];
    return RecommendedJobs(
      jobs: results is List
          ? [
              for (final item in results)
                if (item is Map<String, dynamic>) RecommendedJob.fromJson(item),
            ]
          : const [],
      emptyMessage: message is String ? message.trim() : '',
    );
  }

  final List<RecommendedJob> jobs;
  final String emptyMessage;
}

/// One Smart Matching-ranked job from GET /matching/recommended-jobs/ -- the worker-side
/// mirror of the household's RecommendedWorker, scored by the same engine.
class RecommendedJob {
  const RecommendedJob({
    required this.job,
    required this.aiScore,
    required this.skillSimilarity,
    required this.distanceKm,
    required this.skillContribution,
    required this.proximityContribution,
    this.certificateContribution = 0,
    this.historyContribution = 0,
    this.certificateMatch = 'none',
    this.historyJobs = 0,
    this.ratingContribution = 0,
    this.rateContribution = 0,
    this.ratingValue = 0,
    this.ratingIsDefault = false,
    this.rateMatch = 'unknown',
    required this.exactSkillMatch,
  });

  final WorkerJob job;

  /// Smart Matching score in [0, 1], with the six weighted terms that sum to
  /// it (skill fit, distance, rating, rate fit, certificates, employment history).
  final double aiScore;
  final double skillSimilarity;
  final double? distanceKm;
  final double skillContribution;
  final double proximityContribution;
  final double certificateContribution;
  final double historyContribution;

  /// 'relevant' (an approved certificate names the job's skill), 'other' (an
  /// approved certificate for something else) or 'none'.
  final String certificateMatch;

  /// Jobs the worker has completed in this job's skill.
  final int historyJobs;

  /// The worker's rating and how their rate fits the job's pay: two more
  /// weighted terms of [aiScore]. [ratingValue] is out of 5 and
  /// [ratingIsDefault] says the worker is unrated, so half credit (2.5 of 5) was counted.
  /// [rateMatch] is 'within', 'above' or 'unknown'.
  final double ratingContribution;
  final double rateContribution;
  final double ratingValue;
  final bool ratingIsDefault;
  final String rateMatch;
  final bool exactSkillMatch;

  int get matchPercent => (aiScore * 100).round();

  factory RecommendedJob.fromJson(Map<String, dynamic> json) {
    return RecommendedJob(
      job: WorkerJob.fromJson(_map(json['job'])),
      aiScore: _number(json['ai_score']) ?? 0,
      skillSimilarity: _number(json['skill_similarity']) ?? 0,
      distanceKm: _number(json['distance_km']),
      skillContribution: _number(json['skill_contribution']) ?? 0,
      proximityContribution: _number(json['proximity_contribution']) ?? 0,
      certificateContribution: _number(json['certificate_contribution']) ?? 0,
      historyContribution: _number(json['history_contribution']) ?? 0,
      certificateMatch: _text(json['certificate_match']).isEmpty
          ? 'none'
          : _text(json['certificate_match']),
      historyJobs: _integer(json['history_jobs']),
      ratingContribution: _number(json['rating_contribution']) ?? 0,
      rateContribution: _number(json['rate_contribution']) ?? 0,
      ratingValue: _number(json['rating_value']) ?? 0,
      ratingIsDefault: json['rating_is_default'] == true,
      rateMatch: _text(json['rate_match']).isEmpty
          ? 'unknown'
          : _text(json['rate_match']),
      exactSkillMatch: json['exact_skill_match'] == true,
    );
  }
}

class JobImage {
  const JobImage({required this.id, required this.url});

  final int id;
  final String url;

  factory JobImage.fromJson(Map<String, dynamic> json) {
    return JobImage(
      id: _integer(json['id']),
      url: _text(json['image_url'] ?? json['image']),
    );
  }
}

class GawaGoReview {
  const GawaGoReview({
    required this.id,
    required this.authorUsername,
    required this.authorName,
    required this.targetUsername,
    required this.targetName,
    required this.jobId,
    required this.jobTitle,
    required this.rating,
    required this.feedback,
    required this.createdAt,
    this.qualityOfWork,
    this.punctuality,
    this.communication,
    this.professionalism,
    this.isAutomatic = false,
  });

  final int id;
  final String authorUsername;
  final String authorName;
  final String targetUsername;
  final String targetName;
  final int? jobId;
  final String jobTitle;
  final double? rating;
  final String feedback;
  final String createdAt;

  /// Optional 1-5 breakdown behind the overall rating. Null when the
  /// reviewer only gave an overall score.
  final int? qualityOfWork;
  final int? punctuality;
  final int? communication;
  final int? professionalism;

  /// The automatic 3.5 given when the household didn't rate in time.
  final bool isAutomatic;

  /// The supplied metrics as label/value pairs, for rendering a breakdown.
  List<(String, int)> get metricBreakdown => [
    if (qualityOfWork != null) ('Quality of Work', qualityOfWork!),
    if (punctuality != null) ('Punctuality', punctuality!),
    if (communication != null) ('Communication', communication!),
    if (professionalism != null) ('Professionalism', professionalism!),
  ];

  factory GawaGoReview.fromJson(Map<String, dynamic> json) {
    return GawaGoReview(
      id: _integer(json['id']),
      authorUsername: _text(json['author_username']),
      authorName: _text(json['author_name'], 'Masked Worker'),
      targetUsername: _text(json['target_username']),
      targetName: _text(json['target_name']),
      jobId: json['job'] == null ? null : _integer(json['job']),
      jobTitle: _text(json['job_title']),
      // `overall_rating` is the score that counts: the average of the four
      // metrics when they were given (AGENTS.md II.A), otherwise the star
      // rating. `rating` alone is just the star picker's value.
      rating: _number(json['overall_rating']) ?? _number(json['rating']),
      feedback: _text(json['feedback']),
      createdAt: _text(json['created_at']),
      qualityOfWork: _optionalInteger(json['quality_of_work']),
      punctuality: _optionalInteger(json['punctuality']),
      communication: _optionalInteger(json['communication']),
      professionalism: _optionalInteger(json['professionalism']),
      isAutomatic: json['is_automatic'] == true,
    );
  }

  String get displayDate {
    final value = createdDate;
    if (value == null) return createdAt;
    return '${_month(value.month)} ${value.day}, ${value.year}';
  }

  DateTime? get createdDate => parseBackendDateTime(createdAt);
}

class RoutePoint {
  const RoutePoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  static RoutePoint? fromJson(dynamic value) {
    if (value is List && value.length >= 2) {
      final first = _number(value[0]);
      final second = _number(value[1]);
      if (first == null || second == null) return null;
      // Backend route geometry is serialized as [latitude, longitude].
      return RoutePoint(first, second);
    }
    if (value is Map<String, dynamic>) {
      final latitude = _number(value['latitude'] ?? value['lat']);
      final longitude = _number(value['longitude'] ?? value['lng']);
      if (latitude != null && longitude != null) {
        return RoutePoint(latitude, longitude);
      }
    }
    return null;
  }
}

class WorkerApplication {
  const WorkerApplication({
    required this.id,
    required this.jobId,
    required this.jobTitle,
    required this.jobType,
    required this.jobStatus,
    required this.jobSchedule,
    required this.jobScheduleType,
    required this.jobStartDate,
    required this.jobEndDate,
    this.jobEstimatedWorkingDays,
    this.jobStartTime = '',
    this.jobEndTime = '',
    this.jobRequirements = '',
    required this.jobDescription,
    required this.householdUsername,
    required this.householdName,
    required this.householdPhone,
    required this.householdEmail,
    required this.locationLabel,
    required this.serviceRate,
    this.rateTypeLabel = 'Per Day',
    required this.distanceKm,
    this.distanceLabel = '',
    required this.canAcceptHireRequest,
    required this.canRequestCompletion,
    required this.canReview,
    this.canWithdraw = false,
    this.canBackOut = false,
    this.canConfirmCompletion = false,
    this.canCounterOffer = false,
    this.counterOffer,
    this.workerConfirmedAt = '',
    this.completionNote = '',
    this.completionProofs = const [],
    required this.status,
    required this.statusStage,
    required this.statusLabel,
    required this.note,
    required this.appliedAt,
    this.invited = false,
    this.holdFreeFrom = '',
    this.jobCompletedAt = '',
  });

  final int id;
  final int jobId;
  final String jobTitle;
  final String jobType;
  final String jobStatus;
  final String jobSchedule;
  final String jobScheduleType;
  final String jobStartDate;
  final String jobEndDate;
  final int? jobEstimatedWorkingDays;
  final String jobStartTime;
  final String jobEndTime;
  final String jobRequirements;
  final String jobDescription;
  final String householdUsername;
  final String householdName;

  /// Empty until this worker is hired for the job -- the serializer only
  /// releases the household's contact details at that point.
  final String householdPhone;
  final String householdEmail;
  final String locationLabel;
  final double serviceRate;

  /// What serviceRate is per: "Per Day", "Per Hour" or "Fixed Rate".
  final String rateTypeLabel;
  final double? distanceKm;
  final String distanceLabel;
  final bool canAcceptHireRequest;
  final bool canRequestCompletion;
  final bool canReview;

  /// The worker can take this application back (it's still pending).
  final bool canWithdraw;

  /// The worker can give this hire up, with a reason, until the first day.
  final bool canBackOut;

  /// The hired worker can say the work is finished (adding proof again is
  /// allowed until the household marks the job done).
  final bool canConfirmCompletion;

  /// The worker can propose a different rate / start date (still pending or
  /// invited on an open job), and the offer they last made, if any.
  final bool canCounterOffer;
  final CounterOffer? counterOffer;

  /// When the worker said the work was finished ('' until then), with their
  /// note and proof. The household still marks the job done.
  final String workerConfirmedAt;
  final String completionNote;
  final List<CompletionProof> completionProofs;
  final String status;

  /// Canonical stage/label from apps/jobs/statuses.py -- combines this
  /// application's own status with its job's status the same way for every
  /// client, so web and mobile can never show different words for the same
  /// record (e.g. a completed job no longer reading "Hired" here).
  final String statusStage;
  final String statusLabel;
  final String note;
  final String appliedAt;

  /// The household invited this worker rather than the worker applying.
  final bool invited;

  /// Full-time job past its last day: when the worker is free of it even if
  /// the household never marks it done ('' otherwise).
  final String holdFreeFrom;

  /// When the household marked the job done ('' until then): My Jobs reads
  /// "Completed Nov 14, 2026", as the web does.
  final String jobCompletedAt;

  factory WorkerApplication.fromJson(Map<String, dynamic> json) {
    return WorkerApplication(
      id: _integer(json['id']),
      jobId: _integer(json['job_id']),
      jobTitle: _text(json['job_title']),
      jobType: _text(json['job_type']),
      jobStatus: _text(json['job_status']),
      jobSchedule: _text(json['job_schedule']),
      jobScheduleType: _text(json['job_schedule_type']),
      jobStartDate: _text(json['job_start_date'] ?? ''),
      jobEndDate: _text(json['job_end_date'] ?? ''),
      jobEstimatedWorkingDays: _optionalInteger(
        json['job_estimated_working_days'],
      ),
      jobStartTime: _text(json['job_start_time'] ?? ''),
      jobEndTime: _text(json['job_end_time'] ?? ''),
      jobRequirements: _text(json['job_requirements'] ?? ''),
      jobDescription: _text(json['job_description']),
      householdUsername: _text(json['household_username']),
      householdName: _text(json['household_name']),
      householdPhone: _text(json['household_phone']),
      householdEmail: _text(json['household_email']),
      locationLabel: _text(json['location_label']),
      serviceRate: _number(json['service_rate']) ?? 0,
      rateTypeLabel: _text(
        json['rate_type_label'] ?? json['job_rate_type_label'],
        'Per Day',
      ),
      distanceKm: _number(json['route_distance_km']),
      distanceLabel: _text(json['distance_label'] ?? ''),
      canAcceptHireRequest: json['can_accept_hire_request'] == true,
      canRequestCompletion: json['can_request_completion'] == true,
      canReview: json['can_review'] == true,
      canWithdraw: json['can_withdraw'] == true,
      canBackOut: json['can_back_out'] == true,
      canConfirmCompletion: json['can_confirm_completion'] == true,
      canCounterOffer: json['can_counter_offer'] == true,
      counterOffer: CounterOffer.fromJson(json['counter_offer']),
      workerConfirmedAt: _text(json['worker_confirmed_at']),
      completionNote: _text(json['completion_note']),
      completionProofs: CompletionProof.listFrom(json['completion_proofs']),
      status: _text(json['status']),
      statusStage: _text(json['status_stage']),
      statusLabel: _text(json['status_label']),
      note: _text(json['note']),
      appliedAt: _text(json['applied_at']),
      invited: json['invited'] == true,
      holdFreeFrom: _text(json['hold_free_from']),
      jobCompletedAt: _text(json['job_completed_at']),
    );
  }
}

class WorkerNotification {
  const WorkerNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.isRead,
    required this.requiresAction,
    required this.jobId,
    required this.applicationId,
    required this.actionType,
    required this.actionUrl,
    required this.actorUsername,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String message;
  final String type;
  final bool isRead;
  final bool requiresAction;
  final int? jobId;
  final int? applicationId;
  final String actionType;
  final String actionUrl;
  final String actorUsername;
  final String createdAt;

  int? get targetJobId {
    if (jobId != null) return jobId;
    final match = RegExp(r'/jobs/(\d+)').firstMatch(actionUrl);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  bool get hasDetails => targetJobId != null || message.isNotEmpty;

  DateTime? get createdDate => parseBackendDateTime(createdAt);

  String get displayDate {
    final value = createdDate;
    if (value == null) return createdAt;
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    final period = value.hour >= 12 ? 'PM' : 'AM';
    return '${_month(value.month)} ${value.day}, ${value.year} '
        '$hour:$minute $period';
  }

  factory WorkerNotification.fromJson(Map<String, dynamic> json) {
    return WorkerNotification(
      id: _integer(json['id']),
      title: _text(json['title']),
      message: _text(json['message']),
      type: _text(json['notification_type']),
      isRead: json['is_read'] == true,
      requiresAction: json['requires_action'] == true,
      jobId: json['related_job_id'] == null
          ? null
          : _integer(json['related_job_id']),
      applicationId: json['related_application_id'] == null
          ? null
          : _integer(json['related_application_id']),
      actionType: _text(json['action_type']),
      actionUrl: _text(json['action_url']),
      actorUsername: _text(json['actor_username']),
      createdAt: _text(json['created_at']),
    );
  }
}

DateTime? parseBackendDateTime(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  final hasTimezone = RegExp(
    r'(z|[+-]\d{2}:?\d{2})$',
    caseSensitive: false,
  ).hasMatch(trimmed);
  final normalized = hasTimezone ? trimmed : '${trimmed}Z';
  return DateTime.tryParse(normalized)?.toLocal();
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
][value];

class VerificationRequest {
  const VerificationRequest({
    required this.id,
    required this.status,
    required this.primaryName,
    required this.secondaryName,
    required this.submittedAt,
    required this.reviewNote,
    this.reviewedAt = '',
    this.primaryUrl = '',
    this.secondaryUrl = '',
    this.primaryFileType = '',
    this.secondaryFileType = '',
  });

  final int id;
  final String status;
  final String primaryName;
  final String secondaryName;
  final String submittedAt;
  final String reviewNote;

  /// When the admin approved (or rejected) it; empty while pending.
  final String reviewedAt;

  /// The sent files, served only to their owner and admins; "" if none.
  final String primaryUrl;
  final String secondaryUrl;

  /// "image", "pdf", "file" or "": whether the app can show the file.
  final String primaryFileType;
  final String secondaryFileType;

  /// "Approved on Oct 20, 2026. " for the verified screen, or "".
  String get approvedOnSentence {
    final date = parseBackendDateTime(reviewedAt);
    return date == null
        ? ''
        : 'Approved on ${_month(date.month)} ${date.day}, ${date.year}. ';
  }

  factory VerificationRequest.fromJson(Map<String, dynamic> json) {
    return VerificationRequest(
      id: _integer(json['id']),
      status: _text(json['status']),
      primaryName: _text(json['primary_id_name']),
      secondaryName: _text(json['secondary_doc_name']),
      submittedAt: _text(json['submitted_at']),
      reviewNote: _text(json['review_note']),
      reviewedAt: _text(json['reviewed_at']),
      primaryUrl: _text(json['primary_id_preview']),
      secondaryUrl: _text(json['secondary_doc_preview']),
      primaryFileType: _text(json['primary_id_file_type']),
      secondaryFileType: _text(json['secondary_doc_file_type']),
    );
  }
}

/// A worker's public portfolio: the rated skills, certificates and
/// before/after work samples that the web profile page shows under
/// "Skills & Expertise", "Certifications" and "Work Samples".
class WorkerPortfolio {
  const WorkerPortfolio({
    required this.skills,
    required this.certifications,
    required this.workSamples,
  });

  final List<PortfolioSkill> skills;
  final List<WorkerCertificate> certifications;
  final List<WorkSample> workSamples;

  static const empty = WorkerPortfolio(
    skills: [],
    certifications: [],
    workSamples: [],
  );

  factory WorkerPortfolio.fromJson(Map<String, dynamic> json) {
    return WorkerPortfolio(
      skills: _list(
        json['skills'],
      ).map((item) => PortfolioSkill.fromJson(_map(item))).toList(),
      certifications: _list(
        json['certifications'],
      ).map((item) => WorkerCertificate.fromJson(_map(item))).toList(),
      workSamples: _list(
        json['portfolio_items'],
      ).map((item) => WorkSample.fromJson(_map(item))).toList(),
    );
  }
}

/// One declared skill with its household-rated average. Distinct from the
/// plain skill names on the profile: those drive matching, these carry a
/// proficiency the worker sets and a rating only households can move.
class PortfolioSkill {
  const PortfolioSkill({
    required this.id,
    required this.skillName,
    required this.proficiency,
    required this.averageRating,
    required this.ratingCount,
  });

  final int id;
  final String skillName;
  final String proficiency;
  final double? averageRating;
  final int ratingCount;

  static const proficiencyOptions = ['beginner', 'intermediate', 'expert'];

  /// Empty when the worker never stated one (the entry came from their
  /// profile skill list rather than the portfolio's Add Skill).
  String get proficiencyLabel => switch (proficiency) {
    'expert' => 'Expert',
    'intermediate' => 'Intermediate',
    'beginner' => 'Beginner',
    _ => '',
  };

  factory PortfolioSkill.fromJson(Map<String, dynamic> json) {
    return PortfolioSkill(
      id: _integer(json['id']),
      skillName: _text(json['skill_name']),
      proficiency: _text(json['proficiency'], 'beginner'),
      averageRating: _number(json['average_rating']),
      ratingCount: _integer(json['rating_count']),
    );
  }
}

/// A certificate the worker uploaded. Admins verify these, so the worker
/// only ever sets the descriptive fields and the file.
class WorkerCertificate {
  const WorkerCertificate({
    required this.id,
    required this.certificateType,
    required this.certificateTypeLabel,
    required this.certificateName,
    required this.issuer,
    required this.issueDate,
    required this.expiryDate,
    required this.fileUrl,
    required this.isVerified,
    required this.verificationStatus,
    this.fileType = '',
    this.verificationNotes = '',
  });

  final int id;
  final String certificateType;
  final String certificateTypeLabel;
  final String certificateName;
  final String issuer;
  final String issueDate;
  final String expiryDate;
  final String fileUrl;
  final bool isVerified;
  final String verificationStatus;

  /// "image", "pdf" or "file" (backend `certificate_file_type`). The file URL
  /// is an authenticated API route with no extension, so the type can't be
  /// read off the URL.
  final String fileType;

  /// The admin's reason when it was rejected (only the owner gets it).
  final String verificationNotes;

  /// Server-side choices, paired with the labels the admin queue shows.
  static const typeOptions = <String, String>{
    'tesda': 'TESDA Certificate',
    'license': 'Professional License',
    'credential': 'Professional Credential',
    'certification': 'Professional Certification',
    'other': 'Other',
  };

  /// Certificates can be PDFs, which no Image widget can render.
  bool get isImage => fileType == 'image';

  bool get isPdf => fileType == 'pdf';

  factory WorkerCertificate.fromJson(Map<String, dynamic> json) {
    return WorkerCertificate(
      id: _integer(json['id']),
      certificateType: _text(json['certificate_type'], 'certification'),
      certificateTypeLabel: _text(json['certificate_type_label']),
      certificateName: _text(json['certificate_name']),
      issuer: _text(json['issuer']),
      issueDate: _text(json['issue_date'] ?? ''),
      expiryDate: _text(json['expiry_date'] ?? ''),
      fileUrl: _text(json['certificate_file_url'] ?? ''),
      isVerified: json['is_verified'] == true,
      verificationStatus: _text(json['verification_status'], 'pending'),
      fileType: _text(json['certificate_file_type'] ?? ''),
      verificationNotes: _text(json['verification_notes'] ?? ''),
    );
  }
}

/// A before/after pair showing off one finished job.
class WorkSample {
  const WorkSample({
    required this.id,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.beforeImageUrl,
    required this.afterImageUrl,
  });

  final int id;
  final String title;
  final String description;
  final String imageUrl;
  final String beforeImageUrl;
  final String afterImageUrl;

  /// `image` is the only required upload server-side; before/after are
  /// optional, so fall back to it when a sample was saved without them.
  String get beforeOrFallback =>
      beforeImageUrl.isNotEmpty ? beforeImageUrl : imageUrl;

  factory WorkSample.fromJson(Map<String, dynamic> json) {
    return WorkSample(
      id: _integer(json['id']),
      title: _text(json['title']),
      description: _text(json['description']),
      imageUrl: _text(json['image_url'] ?? ''),
      beforeImageUrl: _text(json['before_image_url'] ?? ''),
      afterImageUrl: _text(json['after_image_url'] ?? ''),
    );
  }
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map<String, dynamic> ? value : <String, dynamic>{};
List<dynamic> _list(dynamic value) => value is List ? value : const [];
String _text(dynamic value, [String fallback = '']) =>
    value?.toString() ?? fallback;
double? _number(dynamic value) => value == null
    ? null
    : value is num
    ? value.toDouble()
    : double.tryParse(value.toString());
int _integer(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
int? _optionalInteger(dynamic value) =>
    value == null ? null : int.tryParse(value.toString());
List<String> _strings(dynamic value) =>
    _list(value).map((item) => item.toString()).toList();
