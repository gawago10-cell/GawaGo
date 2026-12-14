import 'dart:typed_data';

import '../../../core/api/gawago_api.dart';
import 'complaint_models.dart';

class ComplaintRepository {
  const ComplaintRepository();

  /// Reports the caller filed. Reports naming the caller are never returned.
  Future<List<ComplaintReport>> getMyComplaints() async {
    final data = await GawaGoApi.getList('/complaints/');
    return data.map((item) => ComplaintReport.fromJson(item)).toList();
  }

  /// Evidence photos sit behind a permission-checked route, so they are
  /// fetched as bytes with the bearer token (Image.network can't send it).
  /// [imageUrl] is the absolute `image_url` the API returns.
  Future<Uint8List> getEvidenceBytes(String imageUrl) {
    final apiIndex = imageUrl.indexOf('/api/');
    final path = apiIndex == -1 ? imageUrl : imageUrl.substring(apiIndex + 4);
    return GawaGoApi.getBytes(path);
  }

  /// [respondentId] is required when the caller is a household (they pick
  /// which of the job's applicants the report is about); a worker's report
  /// always targets that job's household, derived server-side.
  Future<ComplaintReport> create({
    required int jobId,
    int? respondentId,
    required String complaintType,
    String otherType = '',
    required String description,
    List<String> evidencePaths = const [],
    String? videoPath,
  }) async {
    // Photos or a video force multipart; without them keep the plain JSON body.
    if (evidencePaths.isNotEmpty || videoPath != null) {
      final response = await GawaGoApi.multipartPostParts(
        '/complaints/create/',
        fields: {
          'job': '$jobId',
          if (respondentId != null) 'respondent': '$respondentId',
          'complaint_type': complaintType,
          'other_type': otherType,
          'description': description,
        },
        files: [
          for (final path in evidencePaths) ('evidence', path),
          if (videoPath != null) ('video', videoPath),
        ],
      );
      return ComplaintReport.fromJson(response);
    }

    final response = await GawaGoApi.post(
      '/complaints/create/',
      body: {
        'job': jobId,
        'respondent': ?respondentId,
        'complaint_type': complaintType,
        'other_type': otherType,
        'description': description,
      },
    );
    return ComplaintReport.fromJson(response);
  }

  /// The person who filed a complaint adds photos or a video while it is
  /// still being reviewed.
  Future<ComplaintReport> addEvidence(
    int complaintId, {
    List<String> photoPaths = const [],
    String? videoPath,
  }) async {
    final response = await GawaGoApi.multipartPostParts(
      '/complaints/$complaintId/add-evidence/',
      fields: const {},
      files: [
        for (final path in photoPaths) ('evidence', path),
        if (videoPath != null) ('video', videoPath),
      ],
    );
    return ComplaintReport.fromJson(response);
  }

  /// Suspend or restore the account a report was filed against (admin only).
  /// [durationDays] of 3 or 7 makes it a timed suspension that lifts itself;
  /// null means a permanent block.
  Future<ComplaintReport> setRespondentBlocked(
    int complaintId, {
    required bool blocked,
    String reason = '',
    int? durationDays,
  }) async {
    final response = await GawaGoApi.post(
      '/complaints/admin/$complaintId/block/',
      body: {
        'blocked': blocked,
        'reason': reason,
        'duration_days': durationDays,
      },
    );
    return ComplaintReport.fromJson(response);
  }

  /// Sends the person a complaint names a warning (superadmin only). They are
  /// told the wording and nothing about a complaint.
  Future<ComplaintReport> warnRespondent(
    int complaintId, {
    required String message,
  }) async {
    final response = await GawaGoApi.post(
      '/complaints/admin/$complaintId/warn/',
      body: {'message': message},
    );
    return ComplaintReport.fromJson(response);
  }

  /// The jobs the caller can file a complaint about, each with who it could
  /// name; the backend applies the same rule as creating one.
  Future<List<FileableJob>> getFileableJobs() async {
    final data = await GawaGoApi.getList('/complaints/fileable-jobs/');
    return data
        .map((item) => FileableJob.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<ComplaintReport>> getAdminComplaints({
    String? status,
    String? type,
  }) async {
    final params = <String>[
      if (status != null && status.isNotEmpty) 'status=$status',
      if (type != null && type.isNotEmpty) 'type=$type',
    ];
    final query = params.isEmpty ? '' : '?${params.join('&')}';
    final data = await GawaGoApi.getList('/complaints/admin/$query');
    return data.map((item) => ComplaintReport.fromJson(item)).toList();
  }

  /// The admin list as the website's Export CSV downloads it, for the same
  /// status filter.
  Future<Uint8List> downloadAdminComplaintsCsv({String? status}) {
    final params = [
      'export=csv',
      if (status != null && status.isNotEmpty) 'status=$status',
    ];
    return GawaGoApi.getBytes('/complaints/admin/?${params.join('&')}');
  }

  Future<ComplaintReport> updateAdmin(
    int id, {
    String? status,
    String? resolution,
    String? adminNotes,
  }) async {
    final response = await GawaGoApi.patch(
      '/complaints/admin/$id/',
      body: {
        'status': ?status,
        'resolution': ?resolution,
        'admin_notes': ?adminNotes,
      },
    );
    return ComplaintReport.fromJson(response);
  }
}
