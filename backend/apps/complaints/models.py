import uuid
from pathlib import Path

from django.conf import settings
from django.db import models

from apps.complaints.storage import PrivateMediaStorage
from apps.jobs.models import JobPosting


class Complaint(models.Model):
    STATUS_SUBMITTED = "submitted"
    STATUS_UNDER_REVIEW = "under_review"
    STATUS_RESOLVED = "resolved"
    STATUS_CLOSED = "closed"
    STATUS_CHOICES = [
        (STATUS_SUBMITTED, "Submitted"),
        (STATUS_UNDER_REVIEW, "Under Review"),
        (STATUS_RESOLVED, "Resolved"),
        (STATUS_CLOSED, "Closed"),
    ]

    TYPE_PAYMENT_ISSUE = "payment_issue"
    TYPE_QUALITY_OF_WORK = "quality_of_work"
    TYPE_NO_SHOW = "no_show"
    TYPE_SAFETY_CONCERN = "safety_concern"
    TYPE_BEHAVIOR = "behavior"
    TYPE_PROPERTY_DAMAGE = "property_damage"
    TYPE_JOB_MISREPRESENTED = "job_misrepresented"
    TYPE_UNSAFE_CONDITIONS = "unsafe_conditions"
    TYPE_OTHER = "other"
    TYPE_CHOICES = [
        (TYPE_PAYMENT_ISSUE, "Payment Issue"),
        (TYPE_QUALITY_OF_WORK, "Quality of Work"),
        (TYPE_NO_SHOW, "No Show"),
        (TYPE_SAFETY_CONCERN, "Safety Concern"),
        (TYPE_BEHAVIOR, "Inappropriate Behavior"),
        (TYPE_PROPERTY_DAMAGE, "Damage or Theft"),
        (TYPE_JOB_MISREPRESENTED, "Job Not as Described"),
        (TYPE_UNSAFE_CONDITIONS, "Unsafe Working Conditions"),
        (TYPE_OTHER, "Other"),
    ]

    # A household reports a worker and a worker reports a household, so each
    # side picks from the kinds of complaint that can actually happen to
    # them -- a household has no "Payment Issue" about the person it pays,
    # and a worker has no "No Show" about the household. Both can say
    # "Other" and name the kind themselves (other_type).
    HOUSEHOLD_TYPES = [
        TYPE_QUALITY_OF_WORK,
        TYPE_NO_SHOW,
        TYPE_SAFETY_CONCERN,
        TYPE_BEHAVIOR,
        TYPE_PROPERTY_DAMAGE,
        TYPE_OTHER,
    ]
    WORKER_TYPES = [
        TYPE_PAYMENT_ISSUE,
        TYPE_JOB_MISREPRESENTED,
        TYPE_UNSAFE_CONDITIONS,
        TYPE_BEHAVIOR,
        TYPE_OTHER,
    ]
    OTHER_TYPE_MAX_LENGTH = 60

    # SET_NULL for the same reason the job link below is: deleting an account
    # must never erase a report, least of all one filed against that account.
    # Both usernames are snapshotted so a report stays attributable afterwards.
    complainant = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        related_name="complaints_filed",
        null=True,
        blank=True,
    )
    complainant_username = models.CharField(max_length=150, blank=True, default="")
    respondent = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        related_name="complaints_against",
        null=True,
        blank=True,
    )
    respondent_username = models.CharField(max_length=150, blank=True, default="")
    # SET_NULL: deleting a job must never erase a report filed about it.
    job = models.ForeignKey(JobPosting, on_delete=models.SET_NULL, related_name="complaints", null=True, blank=True)
    complaint_type = models.CharField(max_length=50, choices=TYPE_CHOICES)
    # What the filer called it when they chose "Other"; empty otherwise.
    other_type = models.CharField(max_length=OTHER_TYPE_MAX_LENGTH, blank=True, default="")
    description = models.TextField()
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default=STATUS_SUBMITTED)
    resolution = models.TextField(blank=True, null=True)
    admin_notes = models.TextField(blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-created_at"]

    def save(self, *args, **kwargs):
        snapshots = []
        if self.complainant_id and not self.complainant_username:
            self.complainant_username = self.complainant.username
            snapshots.append("complainant_username")
        if self.respondent_id and not self.respondent_username:
            self.respondent_username = self.respondent.username
            snapshots.append("respondent_username")
        update_fields = kwargs.get("update_fields")
        if update_fields is not None and snapshots:
            kwargs["update_fields"] = list(update_fields) + snapshots
        super().save(*args, **kwargs)

    @property
    def type_label(self) -> str:
        """The type as people read it: "Other: Noise at night" when the filer
        named one, else the fixed name."""
        if self.complaint_type == self.TYPE_OTHER and self.other_type:
            return f"Other: {self.other_type}"
        return self.get_complaint_type_display()

    @property
    def complainant_label(self) -> str:
        if self.complainant_id:
            return self.complainant.username
        return self.complainant_username or "Deleted account"

    @property
    def respondent_label(self) -> str:
        if self.respondent_id:
            return self.respondent.username
        return self.respondent_username or "Deleted account"

    def __str__(self) -> str:
        return f"Complaint #{self.id}: {self.get_complaint_type_display()} by {self.complainant_label}"


def complaint_evidence_path(instance, filename):
    # Random name: the original filename (often IMG_1234.jpg) is guessable and
    # can itself identify the person who took the photo.
    return f"complaint_evidence/{instance.complaint_id}/{uuid.uuid4().hex}{Path(filename).suffix.lower()}"


class ComplaintEvidence(models.Model):
    """A photo or short video attached to a report so an admin can see what
    happened rather than judging from the description alone. Stored privately
    and served only by ComplaintEvidenceView, never from /media/. The file
    field is still called ``image`` from when only photos were accepted; a
    video (panel feedback, 2026-12-07) has ``kind`` "video"."""

    KIND_PHOTO = "photo"
    KIND_VIDEO = "video"
    KIND_CHOICES = [(KIND_PHOTO, "Photo"), (KIND_VIDEO, "Video")]

    complaint = models.ForeignKey(Complaint, on_delete=models.CASCADE, related_name="evidence")
    image = models.FileField(upload_to=complaint_evidence_path, storage=PrivateMediaStorage())
    kind = models.CharField(max_length=10, choices=KIND_CHOICES, default=KIND_PHOTO)
    uploaded_at = models.DateTimeField(auto_now_add=True)
    order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["order", "uploaded_at"]

    def __str__(self) -> str:
        return f"Evidence for complaint #{self.complaint_id}"


class ComplaintWarning(models.Model):
    """A formal warning a superadmin sends the person a complaint names, short
    of a suspension. The respondent is told the warning's wording only -- never
    that a complaint exists or who filed it (AGENTS.md II.D) -- so the text is
    what the superadmin chose to say, and the link back to the complaint is
    for staff alone."""

    complaint = models.ForeignKey(Complaint, on_delete=models.CASCADE, related_name="warnings")
    issued_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name="+"
    )
    issued_by_name = models.CharField(max_length=150, blank=True, default="")
    message = models.TextField(max_length=500)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at", "id"]

    def __str__(self) -> str:
        return f"Warning on complaint #{self.complaint_id}"
