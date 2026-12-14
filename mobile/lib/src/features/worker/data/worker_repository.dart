import '../../../core/api/gawago_api.dart';
import '../../../core/config/api_config.dart';
import '../../../core/storage/session_storage.dart';
import 'worker_models.dart';

class WorkerRepository {
  const WorkerRepository();

  Future<WorkerProfile> getProfile() async {
    return WorkerProfile.fromJson(await GawaGoApi.get('/accounts/me/'));
  }

  Future<WorkerProfile> updateProfile(
    Map<String, dynamic> values, {
    String? profilePhotoPath,
  }) async {
    final response = profilePhotoPath == null
        ? await GawaGoApi.patch('/accounts/me/', body: values)
        : await GawaGoApi.multipartPatch(
            '/accounts/me/',
            fields: GawaGoApi.multipartFields(values),
            files: {'profile_photo': profilePhotoPath},
          );
    // An email change hands back a fresh token (it signs out other devices
    // and this one's old token); without it the next request signed out.
    await SessionStorage.adoptToken(response['access']);
    return WorkerProfile.fromJson(response);
  }

  /// Find Jobs: every job still in the market (open, or under way with
  /// openings left) that the worker can apply to, is held from, or already
  /// applied to -- the same list the web shows.
  Future<List<WorkerJob>> getJobs({String? skill, String? location}) async {
    final query = <String, String>{'accepting': 'true'};
    if (skill != null && skill.isNotEmpty) query['job_type'] = skill;
    if (location != null && location.isNotEmpty) query['location'] = location;
    final uri = Uri(path: '/jobs/', queryParameters: query);
    final data = await GawaGoApi.getList(uri.toString());
    return data
        .map((item) => WorkerJob.fromJson(item))
        .where((job) => job.listedInFindJobs)
        .toList();
  }

  Future<WorkerJob> getJob(int id) async {
    return WorkerJob.fromJson(await GawaGoApi.get('/jobs/$id/'));
  }

  /// Open jobs ranked for this worker by the content-based AI recommender,
  /// each carrying the skill-vs-proximity explainability breakdown.
  Future<RecommendedJobs> getRecommendedJobs() async {
    // One unpaginated ranked list, plus the reason when it is empty.
    final data = await GawaGoApi.get(
      '/matching/recommended-jobs/',
      timeout: ApiConfig.matchingTimeout,
    );
    return RecommendedJobs.fromJson(data);
  }

  Future<void> apply(int jobId, String note) async {
    await GawaGoApi.post('/jobs/$jobId/apply/', body: {'note': note});
  }

  Future<List<WorkerApplication>> getApplications() async {
    final data = await GawaGoApi.getList('/jobs/applications/');
    return data.map((item) => WorkerApplication.fromJson(item)).toList();
  }

  /// Takes back a pending application, or backs out of a hire before the
  /// job starts (the backend requires a reason then).
  Future<void> withdraw(int applicationId, {String reason = ''}) async {
    await GawaGoApi.post(
      '/jobs/applications/$applicationId/withdraw/',
      body: {'reason': reason},
    );
  }

  /// Proposes a different rate and/or start date on an application or
  /// invitation; the household accepts or declines.
  Future<void> proposeCounterOffer(
    int applicationId, {
    String rate = '',
    String startDate = '',
    String message = '',
  }) async {
    await GawaGoApi.post(
      '/jobs/applications/$applicationId/counter-offer/',
      body: {
        'rate': rate.isEmpty ? null : rate,
        'start_date': startDate.isEmpty ? null : startDate,
        'message': message,
      },
    );
  }

  /// The worker says the work is finished, with an optional note, up to five
  /// photos and one short video. The household still marks the job done.
  Future<void> confirmWorkFinished(
    int applicationId, {
    String note = '',
    List<String> photoPaths = const [],
    String? videoPath,
  }) async {
    await GawaGoApi.multipartPostParts(
      '/jobs/applications/$applicationId/confirm-completion/',
      fields: {'note': note},
      files: [
        for (final path in photoPaths) ('photos', path),
        if (videoPath != null) ('video', videoPath),
      ],
    );
  }

  Future<void> decideHireRequest(int applicationId, String decision) async {
    await GawaGoApi.patch(
      '/jobs/applications/$applicationId/decision/',
      body: {'decision': decision},
    );
  }

  /// The four optional metrics mirror the web review form; each is 1-5 and
  /// the backend averages whichever are supplied into the overall rating.
  Future<void> reviewHousehold(
    WorkerJob job, {
    required double rating,
    required String feedback,
    int? qualityOfWork,
    int? punctuality,
    int? communication,
    int? professionalism,
  }) => rateHousehold(
    householdUsername: job.householdUsername,
    jobId: job.id,
    jobTitle: job.title,
    rating: rating,
    feedback: feedback,
    qualityOfWork: qualityOfWork,
    punctuality: punctuality,
    communication: communication,
    professionalism: professionalism,
  );

  /// The same review from a My Jobs card, which holds the application rather
  /// than the job.
  Future<void> rateHousehold({
    required String householdUsername,
    required int jobId,
    required String jobTitle,
    required double rating,
    required String feedback,
    int? qualityOfWork,
    int? punctuality,
    int? communication,
    int? professionalism,
  }) async {
    await GawaGoApi.post(
      '/reviews/',
      body: {
        'target_username': householdUsername,
        'job_id': jobId,
        'job_title': jobTitle,
        'rating': rating,
        'feedback': feedback,
        'quality_of_work': ?qualityOfWork,
        'punctuality': ?punctuality,
        'communication': ?communication,
        'professionalism': ?professionalism,
      },
    );
  }

  Future<List<GawaGoReview>> getReceivedReviews() async {
    final data = await GawaGoApi.getList('/reviews/');
    return data.map((item) => GawaGoReview.fromJson(item)).toList();
  }

  Future<List<GawaGoReview>> getGivenReviews() async {
    final profile = await getProfile();
    final data = await GawaGoApi.getList(
      '/reviews/?author_username=${Uri.encodeQueryComponent(profile.username)}',
    );
    return data.map((item) => GawaGoReview.fromJson(item)).toList();
  }

  Future<List<GawaGoReview>> getHouseholdReviews(String username) async {
    final data = await GawaGoApi.getList(
      '/reviews/?target_username=${Uri.encodeQueryComponent(username)}',
    );
    return data.map((item) => GawaGoReview.fromJson(item)).toList();
  }

  Future<void> saveAvailabilityWindows(List<AvailabilityWindow> windows) async {
    await GawaGoApi.put(
      '/accounts/me/availability/',
      body: {
        'availability_windows': windows.map((item) => item.toJson()).toList(),
      },
    );
  }

  /// The unread badge number only, so polling for it doesn't download every
  /// page of notifications.
  Future<int> getUnreadNotificationCount() async {
    final data = await GawaGoApi.get('/notifications/unread-count/');
    final value = data['unread'];
    return value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  }

  Future<List<WorkerNotification>> getNotifications() async {
    final data = await GawaGoApi.getList('/notifications/');
    return data.map((item) => WorkerNotification.fromJson(item)).toList();
  }

  Future<void> markNotificationRead(int id) async {
    await GawaGoApi.patch('/notifications/$id/read/', body: {});
  }

  /// Every notification of this account read, in one request.
  Future<void> markAllNotificationsRead() async {
    await GawaGoApi.post('/notifications/read-all/', body: {});
  }

  Future<void> deleteNotification(int id) async {
    await GawaGoApi.delete('/notifications/$id/');
  }

  Future<List<VerificationRequest>> getVerificationRequests() async {
    final data = await GawaGoApi.getList('/common/verification-requests/');
    return data.map((item) => VerificationRequest.fromJson(item)).toList();
  }

  // ---- Portfolio: rated skills, certificates and before/after samples ----
  // All of these hang off /accounts/me/portfolio/, which the web profile
  // page already drives; mobile reads and writes the same records.

  Future<WorkerPortfolio> getPortfolio() async {
    return WorkerPortfolio.fromJson(
      await GawaGoApi.get('/accounts/me/portfolio/'),
    );
  }

  Future<void> addPortfolioSkill({
    required String skillName,
    required String proficiency,
  }) async {
    await GawaGoApi.post(
      '/accounts/me/portfolio/skills/',
      body: {'skill_name': skillName, 'proficiency': proficiency},
    );
  }

  Future<void> deletePortfolioSkill(int skillId) async {
    await GawaGoApi.delete('/accounts/me/portfolio/skills/$skillId/');
  }

  /// Sets one listed skill's level, or clears it with '' (the web's
  /// "Level not set").
  Future<void> updatePortfolioSkill(int skillId, String proficiency) async {
    await GawaGoApi.patch(
      '/accounts/me/portfolio/skills/$skillId/',
      body: {'proficiency': proficiency},
    );
  }

  /// Replaces the skills matching reads, as the web's Your Skills dialog
  /// does. The portfolio follows: a dropped skill leaves it, and the server
  /// keeps its level and ratings for when it is added back.
  Future<WorkerProfile> saveSkills(List<String> skills) async {
    return WorkerProfile.fromJson(
      await GawaGoApi.patch('/accounts/me/', body: {'skills': skills}),
    );
  }

  Future<void> addCertification({
    required String certificateName,
    required String certificateType,
    String issuer = '',
    String issueDate = '',
    String expiryDate = '',
    String? filePath,
  }) async {
    final fields = {
      'certificate_name': certificateName,
      'certificate_type': certificateType,
      'issuer': issuer,
      if (issueDate.isNotEmpty) 'issue_date': issueDate,
      if (expiryDate.isNotEmpty) 'expiry_date': expiryDate,
    };
    if (filePath == null) {
      await GawaGoApi.post(
        '/accounts/me/portfolio/certifications/',
        body: fields,
      );
      return;
    }
    await GawaGoApi.multipartPost(
      '/accounts/me/portfolio/certifications/',
      fields: fields,
      files: {'certificate_file': filePath},
    );
  }

  /// Changes a certificate's details, and its file when [filePath] is given.
  /// A reviewed certificate whose details change goes back for review.
  Future<void> updateCertification(
    int certificationId, {
    required String certificateName,
    required String certificateType,
    String issuer = '',
    String issueDate = '',
    String expiryDate = '',
    String? filePath,
  }) async {
    final path = '/accounts/me/portfolio/certifications/$certificationId/';
    final fields = {
      'certificate_name': certificateName,
      'certificate_type': certificateType,
      'issuer': issuer,
      if (issueDate.isNotEmpty) 'issue_date': issueDate,
      if (expiryDate.isNotEmpty) 'expiry_date': expiryDate,
    };
    if (filePath == null) {
      await GawaGoApi.patch(path, body: fields);
      return;
    }
    await GawaGoApi.multipartPatch(
      path,
      fields: fields,
      files: {'certificate_file': filePath},
    );
  }

  Future<void> deleteCertification(int certificationId) async {
    await GawaGoApi.delete(
      '/accounts/me/portfolio/certifications/$certificationId/',
    );
  }

  /// `image` is required server-side and `before_image` is not, so the
  /// before photo is sent as both -- the same thing the web form does.
  Future<void> addWorkSample({
    required String title,
    required String description,
    required String beforePath,
    required String afterPath,
  }) async {
    await GawaGoApi.multipartPost(
      '/accounts/me/portfolio/items/',
      fields: {'title': title, 'description': description},
      files: {
        'image': beforePath,
        'before_image': beforePath,
        'after_image': afterPath,
      },
    );
  }

  /// Photos are optional on an edit: leaving both out renames the sample
  /// without re-uploading anything. A null [description] keeps the saved one.
  Future<void> updateWorkSample(
    int itemId, {
    required String title,
    String? description,
    String? beforePath,
    String? afterPath,
  }) async {
    final fields = {'title': title, 'description': ?description};
    final files = <String, String>{
      if (beforePath != null) ...{
        'image': beforePath,
        'before_image': beforePath,
      },
      'after_image': ?afterPath,
    };
    if (files.isEmpty) {
      await GawaGoApi.patch(
        '/accounts/me/portfolio/items/$itemId/',
        body: fields,
      );
      return;
    }
    await GawaGoApi.multipartPatch(
      '/accounts/me/portfolio/items/$itemId/',
      fields: fields,
      files: files,
    );
  }

  Future<void> deleteWorkSample(int itemId) async {
    await GawaGoApi.delete('/accounts/me/portfolio/items/$itemId/');
  }

  /// Every job this worker finished, newest first -- the "Employment
  /// History" section. Filtered by user id because that is what the jobs
  /// endpoint's `worker` parameter takes.
  Future<List<WorkerJob>> getEmploymentHistory(int workerUserId) async {
    final uri = Uri(
      path: '/jobs/',
      queryParameters: {'worker': '$workerUserId', 'status': 'completed'},
    );
    final data = await GawaGoApi.getList(uri.toString());
    return data.map((item) => WorkerJob.fromJson(item)).toList();
  }

  /// Sends the ID for review. Returns the backend's note when the request
  /// was rejected on arrival -- its ID number belongs to a permanently
  /// blocked account (AGENTS.md II.D) -- and null when it is waiting for an
  /// admin.
  Future<String?> submitVerification({
    required String primaryPath,
    required String secondaryPath,
    required String primaryIdType,
    required String primaryIdNumber,
    String primaryIdOtherName = '',
    String notes = '',
  }) async {
    final data = await GawaGoApi.multipartPost(
      '/common/verification-requests/',
      fields: {
        'primary_id_type': primaryIdType,
        // The backend labels the request from the chosen type; it only reads
        // this when the type is "other".
        if (primaryIdType == 'other') 'primary_id_name': primaryIdOtherName,
        'primary_id_number': primaryIdNumber,
        'secondary_doc_name': secondaryPath.split(RegExp(r'[/\\]')).last,
        'notes': notes,
      },
      files: {
        'primary_id_file': primaryPath,
        'secondary_doc_file': secondaryPath,
      },
    );
    final request = data['verification_request'];
    if (request is Map && request['status'] == 'rejected') {
      final note = (request['review_note'] ?? '').toString().trim();
      return note.isEmpty ? "We couldn't verify this ID." : note;
    }
    return null;
  }
}
