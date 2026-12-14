import csv
import mimetypes

from django.db.models import Q
from django.http import FileResponse, HttpResponse
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import UserProfile
from apps.accounts.services import SuspensionValidationError, apply_account_suspension, parse_blocked_flag
from apps.complaints.models import Complaint, ComplaintEvidence, ComplaintWarning
from apps.complaints.serializers import (
    ComplaintAdminSerializer,
    ComplaintSerializer,
    FileableJobSerializer,
)
from apps.common.audit import log_admin_action
from apps.common.models import AdminActionLog
from apps.common.pagination import paginated_response
from apps.common.sanitize import sanitize_text
from apps.common.support import support_sentence
from apps.common.permissions import IsPlatformSuperAdmin, is_platform_superadmin
from apps.common.uploads import UploadRejected, validate_image_upload, validate_video_upload
from apps.complaints.eligibility import HIRED_STATUSES, complaint_block_reason
from apps.jobs.models import JobApplication, JobPosting, JobStatusEvent
from apps.notifications.models import Notification
from apps.notifications.services import create_notification, notify_admins

MAX_EVIDENCE_IMAGES = 5
MAX_EVIDENCE_VIDEOS = 1

# Submitted -> Under Review -> Resolved/Closed (AGENTS.md II.D), forward
# only. Any transition used to be accepted, so a resolved report could be
# pushed back to submitted and a closed one reopened, re-notifying the filer
# that their report had "been updated" each time. A report is also never
# settled without first being marked Under Review, so the filer always sees
# it was looked at before it was decided.
ALLOWED_COMPLAINT_TRANSITIONS = {
    Complaint.STATUS_SUBMITTED: {Complaint.STATUS_UNDER_REVIEW},
    Complaint.STATUS_UNDER_REVIEW: {Complaint.STATUS_RESOLVED, Complaint.STATUS_CLOSED},
    Complaint.STATUS_RESOLVED: {Complaint.STATUS_CLOSED},
    Complaint.STATUS_CLOSED: set(),
}


def collect_evidence_files(request, have_photos=0, have_videos=0):
    """Validate the evidence uploaded with a request: photos under
    "evidence" and at most one video under "video". Returns
    ``([(file, kind), ...], None)`` or ``(None, error_response)``. The counts
    already stored are passed in when adding to a complaint."""
    photos = request.FILES.getlist("evidence")
    videos = request.FILES.getlist("video")
    if have_photos + len(photos) > MAX_EVIDENCE_IMAGES:
        return None, Response(
            {"detail": f"A complaint can hold at most {MAX_EVIDENCE_IMAGES} photos."},
            status=status.HTTP_400_BAD_REQUEST,
        )
    if have_videos + len(videos) > MAX_EVIDENCE_VIDEOS:
        return None, Response(
            {"detail": "A complaint can hold one video at most."}, status=status.HTTP_400_BAD_REQUEST
        )
    files = []
    try:
        for photo in photos:
            validate_image_upload(photo)
            files.append((photo, ComplaintEvidence.KIND_PHOTO))
        for video in videos:
            validate_video_upload(video)
            files.append((video, ComplaintEvidence.KIND_VIDEO))
    except UploadRejected as rejected:
        return None, Response({"detail": str(rejected)}, status=status.HTTP_400_BAD_REQUEST)
    return files, None


class ComplaintCreateView(APIView):
    """POST /api/complaints/create/

    Every report must be tied to a job the filer actually has a stake in --
    the job's household, or a worker who applied to it, at ANY job status
    (not just completed). That keeps every report traceable to a specific
    job/worker/household pair rather than an unverifiable free-floating
    accusation, while still letting a live concern be reported before the
    job finishes.

    The respondent is derived here, never accepted from the request body:
    a household names which of the job's applicants the report is about,
    and a worker's report always targets that job's household.
    """

    permission_classes = [IsAuthenticated]
    parser_classes = [JSONParser, MultiPartParser, FormParser]

    def post(self, request):
        job_id = request.data.get("job")
        if not job_id:
            return Response(
                {"detail": "A job is required to file a complaint."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        job = JobPosting.objects.filter(pk=job_id).first() if str(job_id).isdigit() else None
        if not job:
            return Response(
                {"detail": "Job posting not found."}, status=status.HTTP_404_NOT_FOUND
            )

        user = request.user
        if job.household_id == user.id:
            respondent_id = request.data.get("respondent")
            if not respondent_id:
                return Response(
                    {"detail": "Select the worker this complaint is about."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            try:
                respondent_id = int(respondent_id)
            except (TypeError, ValueError):
                return Response(
                    {"detail": "Select the worker this complaint is about."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            if not JobApplication.objects.filter(job=job, worker_id=respondent_id).exists():
                return Response(
                    {"detail": "That worker has no application on this job."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
        elif JobApplication.objects.filter(job=job, worker=user).exists():
            respondent_id = job.household_id
        else:
            return Response(
                {"detail": "You can only file a complaint about a job you posted or applied to."},
                status=status.HTTP_403_FORBIDDEN,
            )

        # No complaint before the job: the worker must have been hired and the
        # job started (panel feedback, 2026-12-07).
        blocked = complaint_block_reason(job, respondent_id if job.household_id == user.id else user.id)
        if blocked:
            return Response({"detail": blocked}, status=status.HTTP_400_BAD_REQUEST)

        # The same report filed again (three identical ones in a test) only
        # repeated the superadmin alert; one stays open until it's decided.
        still_open = (
            Complaint.objects.filter(
                complainant=user,
                job=job,
                respondent_id=respondent_id,
                status__in=[Complaint.STATUS_SUBMITTED, Complaint.STATUS_UNDER_REVIEW],
            )
            .order_by("created_at")
            .first()
        )
        if still_open:
            filed = timezone.localtime(still_open.created_at)
            return Response(
                {
                    "detail": (
                        f"You already filed a complaint about this job (CMP-{still_open.id:03d}) on "
                        f"{filed:%b} {filed.day}, {filed.year}. It's still being reviewed, and you'll be "
                        "notified when it's updated."
                    ),
                    "open_complaint_id": still_open.id,
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        evidence_files, refused = collect_evidence_files(request)
        if refused:
            return refused

        serializer = ComplaintSerializer(
            data={
                "job": job.id,
                "complaint_type": request.data.get("complaint_type"),
                "other_type": request.data.get("other_type") or "",
                "description": request.data.get("description"),
            },
            context={
                "allowed_types": Complaint.HOUSEHOLD_TYPES
                if job.household_id == user.id
                else Complaint.WORKER_TYPES
            },
        )
        serializer.is_valid(raise_exception=True)
        complaint = serializer.save(complainant=user, respondent_id=respondent_id)
        for index, (upload, kind) in enumerate(evidence_files):
            ComplaintEvidence.objects.create(complaint=complaint, image=upload, kind=kind, order=index)
        # No names in the alert: the report stays confidential, and only the
        # superadmins who can open the queue are told it exists.
        notify_admins(
            title="New complaint to review",
            message=(
                "A new complaint was filed. "
                if complaint.complaint_type == Complaint.TYPE_OTHER
                else f"A new {complaint.get_complaint_type_display().lower()} complaint was filed. "
            )
            + "Review it in Complaints.",
            superadmins_only=True,
        )
        return Response(
            ComplaintSerializer(complaint, context={"request": request}).data,
            status=status.HTTP_201_CREATED,
        )


def filed_by(user):
    """The only complaints a household/worker may see: ones they filed.

    A report stays confidential from the person it names -- they must not be
    able to tell it exists, so every non-admin read goes through this and a
    respondent gets exactly what an unrelated user gets (nothing / 404)."""
    return Complaint.objects.select_related("complainant", "respondent", "job").prefetch_related(
        "evidence"
    ).filter(complainant=user)


class ComplaintListView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        queryset = filed_by(request.user)
        status_filter = request.query_params.get("status")
        if status_filter:
            queryset = queryset.filter(status=status_filter)
        return paginated_response(request, queryset, ComplaintSerializer, context={"request": request})


class ComplaintDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, pk):
        complaint = get_object_or_404(filed_by(request.user), pk=pk)
        return Response(ComplaintSerializer(complaint, context={"request": request}).data)


class ComplaintAddEvidenceView(APIView):
    """POST /api/complaints/<pk>/add-evidence/ (multipart: evidence photos,
    one video) -- the person who filed a complaint adds proof while it is still
    Submitted or Under Review. Admins are told by email only, and the person
    named is told nothing (AGENTS.md II.D)."""

    permission_classes = [IsAuthenticated]
    parser_classes = [MultiPartParser, FormParser]

    def post(self, request, pk):
        complaint = get_object_or_404(filed_by(request.user), pk=pk)
        if complaint.status not in (Complaint.STATUS_SUBMITTED, Complaint.STATUS_UNDER_REVIEW):
            return Response(
                {"detail": "This complaint has been decided, so proof can't be added to it."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        existing = list(complaint.evidence.values_list("kind", flat=True))
        files, refused = collect_evidence_files(
            request,
            have_photos=existing.count(ComplaintEvidence.KIND_PHOTO),
            have_videos=existing.count(ComplaintEvidence.KIND_VIDEO),
        )
        if refused:
            return refused
        if not files:
            return Response(
                {"detail": "Choose a photo or a video to add."}, status=status.HTTP_400_BAD_REQUEST
            )
        start = len(existing)
        for index, (upload, kind) in enumerate(files):
            ComplaintEvidence.objects.create(complaint=complaint, image=upload, kind=kind, order=start + index)
        notify_admins(
            title="Complaint updated with new proof",
            message="A complainant added proof to a complaint. Review it in Complaints.",
            superadmins_only=True,
        )
        complaint = get_object_or_404(filed_by(request.user), pk=pk)
        return Response(ComplaintSerializer(complaint, context={"request": request}).data)


class ComplaintEvidenceView(APIView):
    """GET /api/complaints/<pk>/evidence/<evidence_id>/ -- streams one
    evidence photo to the complainant or a superadmin (the only roles that
    can see the complaint itself). Everyone else, including the respondent,
    gets a 404 so the response does not confirm the report exists."""

    permission_classes = [IsAuthenticated]

    def get(self, request, pk, evidence_id):
        complaints = Complaint.objects.all() if is_platform_superadmin(request.user) else filed_by(request.user)
        evidence = get_object_or_404(
            ComplaintEvidence.objects.filter(complaint__in=complaints), pk=evidence_id, complaint_id=pk
        )
        try:
            file = evidence.image.open("rb")
        except FileNotFoundError:
            return Response(
                {"detail": "This evidence photo is no longer stored on the server, so it can't be opened."},
                status=status.HTTP_404_NOT_FOUND,
            )
        content_type = mimetypes.guess_type(evidence.image.name)[0] or "application/octet-stream"
        response = FileResponse(file, content_type=content_type)
        response["Content-Disposition"] = "inline"
        response["X-Content-Type-Options"] = "nosniff"
        response["Cache-Control"] = "private, no-store"
        return response


class ComplaintListAdminView(APIView):
    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request):
        queryset = Complaint.objects.select_related(
            "complainant__profile", "respondent__profile", "job"
        ).prefetch_related("warnings").all()

        status_filter = request.query_params.get("status")
        if status_filter:
            queryset = queryset.filter(status=status_filter)

        complaint_type_filter = request.query_params.get("type")
        if complaint_type_filter:
            queryset = queryset.filter(complaint_type=complaint_type_filter)

        # `export`, not `format`, for the same reason as apps.reports.views.
        if request.query_params.get("export") == "csv":
            return _complaints_csv_response(queryset.order_by("-created_at", "-id"))
        return paginated_response(request, queryset, ComplaintAdminSerializer, context={"request": request})


def _csv_cell(value):
    """Plain text for a spreadsheet: a description starting with = + - or @
    would otherwise run as a formula when the file is opened."""
    text = "" if value is None else str(value)
    return f"'{text}" if text[:1] in ("=", "+", "-", "@") else text


def _party_name(user, username):
    if user is not None:
        return user.get_full_name().strip() or user.username
    return username or ""


def _party_role(user):
    profile = getattr(user, "profile", None) if user is not None else None
    return profile.get_role_display() if profile else ""


def _complaints_csv_response(complaints):
    """Every complaint matching the queue's filter, for superadmins to keep
    on record. Staff notes stay out: they are internal to the review."""
    response = HttpResponse(content_type="text/csv")
    filename = f"gawago-complaints-{timezone.localdate():%Y-%m-%d}.csv"
    response["Content-Disposition"] = f'attachment; filename="{filename}"'
    writer = csv.writer(response)
    writer.writerow(
        [
            "Complaint ID",
            "Type",
            "Status",
            "Complainant",
            "Complainant role",
            "Respondent",
            "Respondent role",
            "Job",
            "Description",
            "Resolution",
            "Filed",
            "Last updated",
        ]
    )
    for complaint in complaints:
        job = complaint.job
        writer.writerow(
            [
                _csv_cell(value)
                for value in (
                    f"CMP-{complaint.id:03d}",
                    complaint.type_label,
                    complaint.get_status_display(),
                    _party_name(complaint.complainant, complaint.complainant_username),
                    _party_role(complaint.complainant),
                    _party_name(complaint.respondent, complaint.respondent_username),
                    _party_role(complaint.respondent),
                    f"JOB-{job.id:03d} {job.title}" if job else "",
                    complaint.description,
                    complaint.resolution or "",
                    timezone.localtime(complaint.created_at).strftime("%Y-%m-%d %H:%M"),
                    timezone.localtime(complaint.updated_at).strftime("%Y-%m-%d %H:%M"),
                )
            ]
        )
    return response


class ComplaintUpdateAdminView(APIView):
    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def patch(self, request, pk):
        complaint = get_object_or_404(Complaint, pk=pk)

        new_status = request.data.get("status")
        if new_status is not None:
            valid_statuses = {choice for choice, _label in Complaint.STATUS_CHOICES}
            if new_status not in valid_statuses:
                return Response(
                    {"detail": f"Invalid status. Choose one of: {', '.join(sorted(valid_statuses))}."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            allowed = ALLOWED_COMPLAINT_TRANSITIONS.get(complaint.status, set())
            if new_status != complaint.status and new_status not in allowed:
                return Response(
                    {
                        "detail": (
                            f"A complaint cannot move from {complaint.get_status_display()} to "
                            f"{dict(Complaint.STATUS_CHOICES)[new_status]}."
                        )
                    },
                    status=status.HTTP_400_BAD_REQUEST,
                )
            status_changed = new_status != complaint.status
            # Closing a report is the filer's answer, so it has to say
            # something: this used to accept a resolution of None.
            if status_changed and new_status in {Complaint.STATUS_RESOLVED, Complaint.STATUS_CLOSED}:
                resolution = request.data.get("resolution", complaint.resolution)
                if not str(resolution or "").strip():
                    return Response(
                        {"resolution": "Add a resolution note the filer can read."},
                        status=status.HTTP_400_BAD_REQUEST,
                    )
            complaint.status = new_status
        else:
            status_changed = False

        if "resolution" in request.data:
            resolution = str(request.data["resolution"] or "").strip()
            # The filer reads this as the answer to their complaint, so once
            # it is Resolved or Closed it can be reworded but not emptied
            # (flow audit, 2026-11-04).
            if not resolution and complaint.status in {Complaint.STATUS_RESOLVED, Complaint.STATUS_CLOSED}:
                return Response(
                    {"resolution": "Add a resolution note the filer can read."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            complaint.resolution = resolution

        if "admin_notes" in request.data:
            complaint.admin_notes = request.data["admin_notes"]

        complaint.save()

        # Tell the filer their report moved, but not the respondent -- the
        # complaint stays confidential until admin resolves it, so the
        # person it was filed about is never notified a report exists.
        if status_changed and complaint.complainant_id:
            create_notification(
                recipient=complaint.complainant,
                notification_type=Notification.TYPE_ACCOUNT_ACTIVITY,
                title="Your complaint has been updated",
                # Named by its job: "Your other complaint" read the type
                # "Other" as a word (mobile worker audit, 2026-11-23).
                message=(
                    f"Your complaint{f' about {complaint.job.title}' if complaint.job else ''} "
                    f"is now {complaint.get_status_display()}."
                    + (
                        " Open My Complaints to read the resolution."
                        if complaint.resolution and complaint.status in (Complaint.STATUS_RESOLVED, Complaint.STATUS_CLOSED)
                        else ""
                    )
                ),
                action_type=Notification.ACTION_COMPLAINT,
                action_url="/my-complaints",
            )
        if status_changed:
            log_admin_action(
                request.user,
                AdminActionLog.ACTION_COMPLAINT_STATUS_CHANGED,
                target_label=f"Complaint #{complaint.id} ({complaint.type_label})",
                target_type="complaint",
                target_id=complaint.id,
                detail=f"-> {complaint.get_status_display()}",
            )

        return Response(ComplaintAdminSerializer(complaint, context={"request": request}).data)


class ComplaintRespondentBlockAdminView(APIView):
    """POST /api/complaints/admin/<pk>/block/ -- suspend (timed or permanent)
    or restore the account a report was filed against, straight from the
    review queue. Works the same regardless of whether the respondent is a
    worker or a household -- the view only ever looks at complaint.respondent.

    Sets UserProfile.is_blocked rather than User.is_active on purpose: a block
    carries a reason and an optional end date shown to the user, which
    is_active can't. A block takes effect on the next request because
    JWTAuthentication checks it per-request, not just at login.

    Body:
      blocked (bool, default True) -- False restores the account.
      reason (str) -- shown to the user, only stored when blocking.
      duration_days (int, optional) -- 3 or 7 for a timed suspension that
        lifts itself automatically; omitted/null means a permanent block.
    """

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def post(self, request, pk):
        complaint = get_object_or_404(Complaint, pk=pk)
        if not complaint.respondent_id:
            return Response(
                {"detail": "This complaint has no respondent to block."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if complaint.respondent.is_staff or complaint.respondent.is_superuser:
            return Response(
                {"detail": "Admin accounts cannot be blocked from the complaints queue."},
                status=status.HTTP_403_FORBIDDEN,
            )

        profile = UserProfile.objects.filter(user=complaint.respondent).first()
        if not profile:
            return Response(
                {"detail": "That account has no profile to block."},
                status=status.HTTP_404_NOT_FOUND,
            )

        blocked = parse_blocked_flag(request.data.get("blocked", True))
        reason = request.data.get("reason", "")
        try:
            apply_account_suspension(
                profile,
                blocked=blocked,
                reason=reason,
                duration_days=request.data.get("duration_days"),
            )
        except SuspensionValidationError as error:
            return Response({"detail": str(error)}, status=status.HTTP_400_BAD_REQUEST)

        log_admin_action(
            request.user,
            AdminActionLog.ACTION_USER_SUSPENDED if blocked else AdminActionLog.ACTION_USER_RESTORED,
            target_label=complaint.respondent.username,
            target_type="user",
            target_id=complaint.respondent_id,
            detail=f"{reason} (from complaint #{complaint.id})" if blocked else f"from complaint #{complaint.id}",
        )

        return Response(ComplaintAdminSerializer(complaint, context={"request": request}).data)


MAX_WARNING_LENGTH = 500


class ComplaintRespondentWarnAdminView(APIView):
    """POST /api/complaints/admin/<pk>/warn/ -- send the person a complaint
    names a formal warning, a step short of a suspension.

    Body: message (str, required, up to 500 characters) -- what the person is
    told. They get that wording and nothing else: the notification never says
    a complaint exists or who filed it (AGENTS.md II.D), so the superadmin
    must not write the complainant into it either -- the screen says so.
    """

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def post(self, request, pk):
        complaint = get_object_or_404(Complaint, pk=pk)
        if not complaint.respondent_id:
            return Response(
                {"detail": "This complaint has no respondent to warn."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if complaint.respondent.is_staff or complaint.respondent.is_superuser:
            return Response(
                {"detail": "Admin accounts cannot be warned from the complaints queue."},
                status=status.HTTP_403_FORBIDDEN,
            )
        message = " ".join(sanitize_text(str(request.data.get("message") or "")).split())
        if not message:
            return Response(
                {"detail": "Write the warning the person will read."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if len(message) > MAX_WARNING_LENGTH:
            return Response(
                {"detail": f"Keep the warning under {MAX_WARNING_LENGTH} characters."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        issuer = request.user
        ComplaintWarning.objects.create(
            complaint=complaint,
            issued_by=issuer,
            issued_by_name=issuer.get_full_name().strip() or issuer.username,
            message=message,
        )
        create_notification(
            recipient=complaint.respondent,
            notification_type=Notification.TYPE_ACCOUNT_ACTIVITY,
            title="Warning from GawaGo",
            message=f"A GawaGo administrator has sent you a warning: {message}" + support_sentence(),
        )
        log_admin_action(
            request.user,
            AdminActionLog.ACTION_COMPLAINT_RESPONDENT_WARNED,
            target_label=complaint.respondent.username,
            target_type="user",
            target_id=complaint.respondent_id,
            detail=f"{message} (from complaint #{complaint.id})",
        )
        return Response(
            ComplaintAdminSerializer(complaint, context={"request": request}).data,
            status=status.HTTP_201_CREATED,
        )


class FileableJobListView(APIView):
    """GET /api/complaints/fileable-jobs/ -- the jobs the caller can file a
    complaint about, for the picker on My Complaints: a household's own jobs
    that someone applied to (each with those applicants), a worker's jobs
    they applied to (each with the job's household). The same rule the create
    endpoint enforces, so a job listed here is always accepted there."""

    permission_classes = [IsAuthenticated]

    def get(self, request):
        user = request.user
        profile = UserProfile.objects.filter(user=user).first()
        started = Q(job_start_date__isnull=True) | Q(job_start_date__lte=timezone.localdate())
        # Only jobs where a worker was hired and the work has started (panel
        # feedback, 2026-12-07); the same rule the create endpoint enforces.
        hired_event = Q(
            status_events__entity=JobStatusEvent.ENTITY_APPLICATION,
            status_events__to_status=JobApplication.STATUS_HIRED,
        )
        if profile is not None and profile.role == UserProfile.ROLE_HOUSEHOLD:
            queryset = (
                JobPosting.objects.filter(household=user)
                .filter(Q(applications__status__in=HIRED_STATUSES) | hired_event)
                .filter(started)
                .select_related("household")
                .prefetch_related("applications__worker")
                .distinct()
                .order_by("-created_at", "-id")
            )
        else:
            queryset = (
                JobPosting.objects.filter(
                    Q(applications__worker=user, applications__status__in=HIRED_STATUSES)
                    | Q(
                        status_events__application__worker=user,
                        status_events__entity=JobStatusEvent.ENTITY_APPLICATION,
                        status_events__to_status=JobApplication.STATUS_HIRED,
                    )
                )
                .filter(started)
                .select_related("household")
                .prefetch_related("applications")
                .distinct()
                .order_by("-created_at", "-id")
            )
        return paginated_response(request, queryset, FileableJobSerializer, context={"request": request})

