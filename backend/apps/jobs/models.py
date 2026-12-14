import uuid
from pathlib import Path

from django.conf import settings
from django.db import models
from django.utils import timezone

from apps.complaints.storage import PrivateMediaStorage


def job_image_path(instance, filename):
    # Random name: the original filename is guessable and the public /media/
    # URL otherwise serves it back verbatim forever.
    dated_path = timezone.now().strftime("jobs/%Y/%m/%d")
    return f"{dated_path}/{uuid.uuid4().hex}{Path(filename).suffix.lower()}"


class JobPosting(models.Model):
    STATUS_OPEN = "open"
    STATUS_ASSIGNED = "assigned"
    STATUS_COMPLETION_REQUESTED = "completion_requested"
    STATUS_COMPLETED = "completed"
    STATUS_CANCELLED = "cancelled"
    STATUS_CHOICES = [
        (STATUS_OPEN, "Open"),
        (STATUS_ASSIGNED, "Assigned"),
        (STATUS_COMPLETION_REQUESTED, "Completion Requested"),
        (STATUS_COMPLETED, "Completed"),
        (STATUS_CANCELLED, "Cancelled"),
    ]

    DISTANCE_CHOICES = [
        ('1km', '1 Kilometer'),
        ('2km', '2 Kilometers'),
        ('5km', '5 Kilometers'),
        ('10km', '10 Kilometers'),
        ('unlimited', 'Unlimited'),
    ]

    household = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="job_postings")
    title = models.CharField(max_length=255)
    job_type = models.CharField(max_length=120)
    required_skill = models.CharField(max_length=120)
    schedule = models.CharField(max_length=255)
    schedule_type = models.CharField(max_length=80, blank=True, default="")
    description = models.TextField(blank=True, default="")
    location_label = models.CharField(max_length=255)
    latitude = models.DecimalField(max_digits=10, decimal_places=7)
    longitude = models.DecimalField(max_digits=10, decimal_places=7)
    service_rate = models.DecimalField(max_digits=10, decimal_places=2)
    # What service_rate is per. Both clients always asked for it, but it had
    # nowhere to be stored, so every rate displayed as "per day".
    RATE_PER_DAY = "per_day"
    RATE_PER_HOUR = "per_hour"
    RATE_FIXED = "fixed"
    RATE_TYPE_CHOICES = [
        (RATE_PER_DAY, "Per Day"),
        (RATE_PER_HOUR, "Per Hour"),
        (RATE_FIXED, "Fixed Rate"),
    ]
    rate_type = models.CharField(max_length=20, choices=RATE_TYPE_CHOICES, default=RATE_PER_DAY)
    worker_slots = models.PositiveIntegerField(default=1)
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default=STATUS_OPEN)

    job_start_date = models.DateField(null=True, blank=True)
    job_end_date = models.DateField(null=True, blank=True)
    estimated_working_days = models.IntegerField(null=True, blank=True)
    # Time of day the work runs (panel feedback, 2026-12-07: "date AND time").
    # Optional; both or neither.
    start_time = models.TimeField(null=True, blank=True)
    end_time = models.TimeField(null=True, blank=True)
    # What a worker needs to do this job (panel feedback, 2026-12-07).
    requirements = models.TextField(blank=True, default="")
    max_distance_km = models.FloatField(default=1.0)
    geographic_boundary = models.CharField(max_length=20, choices=DISTANCE_CHOICES, default='1km')

    created_at = models.DateTimeField(auto_now_add=True)
    completed_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return self.title


class JobImage(models.Model):
    job = models.ForeignKey(JobPosting, on_delete=models.CASCADE, related_name="images")
    image = models.ImageField(upload_to=job_image_path)
    uploaded_at = models.DateTimeField(auto_now_add=True)
    order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["order", "uploaded_at"]

    def __str__(self) -> str:
        return f"Image for {self.job.title}"


class JobApplication(models.Model):
    STATUS_PENDING = "pending"
    STATUS_HIRE_REQUESTED = "hire_requested"
    STATUS_HIRED = "hired"
    STATUS_REJECTED = "rejected"
    STATUS_CLOSED = "closed"
    STATUS_COMPLETED = "completed"
    # The worker took back their application, or backed out of a hire before
    # the job started (fourth scan, 2026-11-01).
    STATUS_WITHDRAWN = "withdrawn"
    STATUS_CHOICES = [
        (STATUS_PENDING, "Pending"),
        (STATUS_HIRE_REQUESTED, "Hire Requested"),
        (STATUS_HIRED, "Hired"),
        (STATUS_REJECTED, "Rejected"),
        (STATUS_CLOSED, "Closed"),
        (STATUS_COMPLETED, "Completed"),
        (STATUS_WITHDRAWN, "Withdrawn"),
    ]

    job = models.ForeignKey(JobPosting, on_delete=models.CASCADE, related_name="applications")
    worker = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="job_applications")
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default=STATUS_PENDING)
    applied_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    note = models.TextField(blank=True, default="")
    # The worker's side of the two confirmations (panel feedback, 2026-12-07):
    # they say the work is finished, with an optional note and photo/video
    # proof. The household's side is marking the job done, which stays the
    # only thing that completes it.
    worker_confirmed_at = models.DateTimeField(null=True, blank=True)
    completion_note = models.CharField(max_length=500, blank=True, default="")
    # Terms the household accepted from the worker's counter offer (panel
    # feedback, 2026-12-07). Null means the job's own rate and dates stand.
    agreed_rate = models.DecimalField(max_digits=10, decimal_places=2, null=True, blank=True)
    agreed_start_date = models.DateField(null=True, blank=True)

    class Meta:
        unique_together = ("job", "worker")
        ordering = ["-applied_at"]

    def __str__(self) -> str:
        return f"{self.worker.username} -> {self.job.title}"


class JobStatusEvent(models.Model):
    ENTITY_JOB = "job"
    ENTITY_APPLICATION = "application"
    ENTITY_CHOICES = [
        (ENTITY_JOB, "Job"),
        (ENTITY_APPLICATION, "Application"),
    ]

    job = models.ForeignKey(JobPosting, on_delete=models.CASCADE, related_name="status_events")
    application = models.ForeignKey(
        JobApplication,
        on_delete=models.CASCADE,
        related_name="status_events",
        null=True,
        blank=True,
    )
    entity = models.CharField(max_length=20, choices=ENTITY_CHOICES)
    from_status = models.CharField(max_length=20, blank=True, default="")
    to_status = models.CharField(max_length=20)
    # Null when a transition is not attributable to a signed-in user, such as
    # the scheduled task that closes out unreviewed jobs.
    actor = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        related_name="job_status_events",
        null=True,
        blank=True,
    )
    note = models.CharField(max_length=255, blank=True, default="")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at", "id"]
        indexes = [
            models.Index(fields=["job", "created_at"]),
        ]

    def __str__(self) -> str:
        return f"{self.entity} {self.from_status or '-'} -> {self.to_status}"


def completion_proof_path(instance, filename):
    # Random name, like every private upload: the original filename can
    # identify the person who took it.
    return f"completion_proof/{instance.application_id}/{uuid.uuid4().hex}{Path(filename).suffix.lower()}"


class CompletionProof(models.Model):
    """A photo or short video a worker attached to say the work is finished.
    Stored privately and served only to the job's household, that worker and
    staff, through a permission-checked view (never from /media/)."""

    KIND_PHOTO = "photo"
    KIND_VIDEO = "video"
    KIND_CHOICES = [(KIND_PHOTO, "Photo"), (KIND_VIDEO, "Video")]

    application = models.ForeignKey(JobApplication, on_delete=models.CASCADE, related_name="completion_proofs")
    file = models.FileField(upload_to=completion_proof_path, storage=PrivateMediaStorage())
    kind = models.CharField(max_length=10, choices=KIND_CHOICES)
    uploaded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["uploaded_at", "id"]

    def __str__(self) -> str:
        return f"{self.kind} for application #{self.application_id}"


class CounterOffer(models.Model):
    """A worker's proposal of a different rate and/or start date on an
    application or an invitation, in the job's own rate unit. The household
    accepts or declines it; accepting records the agreed terms on the
    application without touching the job, so other applicants are unaffected
    (panel feedback, 2026-12-07)."""

    STATUS_PENDING = "pending"
    STATUS_ACCEPTED = "accepted"
    STATUS_DECLINED = "declined"
    STATUS_WITHDRAWN = "withdrawn"
    STATUS_CHOICES = [
        (STATUS_PENDING, "Pending"),
        (STATUS_ACCEPTED, "Accepted"),
        (STATUS_DECLINED, "Declined"),
        (STATUS_WITHDRAWN, "Withdrawn"),
    ]

    application = models.ForeignKey(JobApplication, on_delete=models.CASCADE, related_name="counter_offers")
    proposed_rate = models.DecimalField(max_digits=10, decimal_places=2, null=True, blank=True)
    proposed_start_date = models.DateField(null=True, blank=True)
    message = models.CharField(max_length=300, blank=True, default="")
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_PENDING)
    created_at = models.DateTimeField(auto_now_add=True)
    decided_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["-created_at", "-id"]

    def __str__(self) -> str:
        return f"Counter offer on application #{self.application_id} ({self.status})"
