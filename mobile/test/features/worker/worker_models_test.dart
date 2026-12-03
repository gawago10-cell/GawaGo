import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/features/worker/data/worker_models.dart';

void main() {
  test('parses backend worker profile and weekly availability', () {
    final profile = WorkerProfile.fromJson({
      'user': {
        'username': 'worker1',
        'email': 'worker@example.com',
        'first_name': 'John',
        'last_name': 'Israel',
      },
      'profile': {
        'phone': '09123456789',
        'skills': ['Cooking'],
        'hourly_rate': '120.00',
        'daily_rate': '800.00',
        'years_experience': 2,
        'location_label': 'Wakas, Tayabas City',
        'latitude': '14.0253000',
        'longitude': '121.5929000',
        'verification_status': 'verified',
        'display_rating': 'No ratings yet',
        'availability_windows': [
          {
            'date': '2026-09-21',
            'start_time': '09:00:00',
            'end_time': '15:00:00',
          },
        ],
      },
    });

    expect(profile.fullName, 'John Israel');
    expect(profile.hourlyRate, 120);
    expect(profile.verificationStatus, 'verified');
    expect(profile.availabilityWindows.single.date, '2026-09-21');
  });

  test('parses backend job action flags and application', () {
    final job = WorkerJob.fromJson({
      'id': 9,
      'title': 'Laundry',
      'household_username': 'household1',
      'household_name': 'Household One',
      'household_verification_status': 'verified',
      'hired_count': 1,
      'workers_needed': 2,
      'required_skill': 'Laundry',
      'service_rate': '500.00',
      'status': 'open',
      'route_distance_km': 2.45,
      'route_points': [
        [14.02, 121.59],
        [14.03, 121.60],
      ],
      'images': [
        {'id': 3, 'image_url': 'http://localhost:8000/media/jobs/laundry.jpg'},
      ],
      'can_apply': false,
      'can_accept_hire_request': true,
      'can_request_completion': false,
      'can_review': false,
      'current_worker_application': {
        'id': 12,
        'job_id': 9,
        'job_title': 'Laundry',
        'status': 'hire_requested',
      },
    });

    expect(job.householdVerificationStatus, 'verified');
    expect(job.hiredCount, 1);
    expect(job.workerSlots, 2);
    expect(job.distanceKm, 2.45);
    expect(job.canAcceptHireRequest, isTrue);
    expect(job.application?.status, 'hire_requested');
    expect(job.routePoints.length, 2);
    expect(job.images.single.url, contains('laundry.jpg'));
  });

  test('parses notification action metadata and resolves its job target', () {
    final notification = WorkerNotification.fromJson({
      'id': 7,
      'title': 'Hire request',
      'message': 'A household wants to hire you.',
      'notification_type': 'hiring',
      'actor_username': 'household1',
      'related_application_id': 12,
      'action_type': 'hire_request',
      'action_url': '/worker/jobs/9',
      'requires_action': true,
      'is_read': false,
      'created_at': '2026-06-10T09:30:00+08:00',
    });

    expect(notification.targetJobId, 9);
    expect(notification.applicationId, 12);
    expect(notification.actorUsername, 'household1');
    expect(notification.actionType, 'hire_request');
    expect(notification.requiresAction, isTrue);
    expect(notification.displayDate, contains('Jun 10, 2026'));
  });

  test('parses masked household feedback without exposing worker identity', () {
    final review = GawaGoReview.fromJson({
      'id': 4,
      'author_username': '',
      'author_name': 'j*** i*****',
      'target_username': 'household1',
      'target_name': 'Household One',
      'job': 9,
      'job_title': 'Laundry',
      'rating': '4.5',
      'feedback': 'Fair household.',
      'created_at': '2026-06-10T09:30:00+08:00',
    });

    expect(review.authorUsername, isEmpty);
    expect(review.authorName, 'j*** i*****');
    expect(review.rating, 4.5);
    expect(review.displayDate, 'Jun 10, 2026');
  });

  test('a completed job parses the skill ratings the worker received', () {
    final job = WorkerJob.fromJson({
      'id': 9,
      'title': 'House Cleaning',
      'status': 'completed',
      'skill_ratings': [
        {'skill_name': 'House Cleaning', 'rating': '5.0'},
        {'skill_name': 'Laundry', 'rating': 4},
      ],
    });

    expect(job.skillRatings.map((rating) => rating.skillName), [
      'House Cleaning',
      'Laundry',
    ]);
    expect(job.skillRatings.first.rating, 5.0);
    expect(job.skillRatings.last.rating, 4.0);
  });

  test('Jobs Done counts finished jobs and verification reads the stage', () {
    final profile = WorkerProfile.fromJson({
      'user': {'username': 'worker2'},
      'profile': {
        'rating_count': 1,
        'completed_jobs': 2,
        'verification_status': 'pending',
        'verification_stage': 'not_submitted',
      },
    });

    expect(profile.completedJobs, 2);
    expect(profile.ratingCount, 1);
    expect(profile.verificationLabel, 'Not submitted');
  });

  test('an application says whether the household invited the worker', () {
    final invited = WorkerApplication.fromJson({
      'id': 1,
      'job_id': 2,
      'status': 'hired',
      'invited': true,
    });
    final applied = WorkerApplication.fromJson({
      'id': 3,
      'job_id': 4,
      'status': 'pending',
    });

    expect(invited.invited, isTrue);
    expect(applied.invited, isFalse);
  });

  test('a review says whether it was the automatic rating', () {
    final automatic = GawaGoReview.fromJson({
      'id': 1,
      'rating': '3.5',
      'is_automatic': true,
    });
    final chosen = GawaGoReview.fromJson({'id': 2, 'rating': '5'});

    expect(automatic.isAutomatic, isTrue);
    expect(chosen.isAutomatic, isFalse);
  });

  test('recommended jobs carry the backend reason when the list is empty', () {
    final empty = RecommendedJobs.fromJson({
      'results': [],
      'empty_reason': 'already_applied',
      'empty_message': ' You have already applied. ',
    });
    expect(empty.jobs, isEmpty);
    expect(empty.emptyMessage, 'You have already applied.');

    // An older backend sends no reason: the screen keeps its own text.
    final older = RecommendedJobs.fromJson({'results': []});
    expect(older.emptyMessage, '');

    final ranked = RecommendedJobs.fromJson({
      'results': [
        {
          'job': {'id': 7, 'title': 'Childcare', 'required_skill': 'Childcare'},
          'ai_score': 0.75,
          'skill_similarity': 1.0,
          'distance_km': 4.6,
          'skill_contribution': 0.7,
          'proximity_contribution': 0.05,
          'exact_skill_match': true,
        },
      ],
      'empty_reason': '',
      'empty_message': '',
    });
    expect(ranked.jobs.single.job.id, 7);
    expect(ranked.jobs.single.matchPercent, 75);
    expect(ranked.emptyMessage, '');
  });
}
