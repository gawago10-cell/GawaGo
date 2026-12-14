from django.urls import reverse
from rest_framework import serializers

from apps.accounts.banned import latest_id_number
from apps.common.sanitize import sanitize_text
from apps.complaints.eligibility import worker_was_hired
from apps.complaints.models import Complaint, ComplaintEvidence, ComplaintWarning
from apps.common.barangays import barangay_from_location_label
from apps.jobs.privacy import masked_location_label


class ComplaintEvidenceSerializer(serializers.ModelSerializer):
    image_url = serializers.SerializerMethodField()

    class Meta:
        model = ComplaintEvidence
        fields = ["id", "image_url", "kind", "uploaded_at", "order"]

    def get_image_url(self, obj):
        # Points at the permission-checked view, not the file itself: clients
        # must fetch it with their bearer token.
        if not obj.image:
            return ""
        request = self.context.get("request")
        url = reverse("complaint-evidence", args=[obj.complaint_id, obj.id])
        return request.build_absolute_uri(url) if request else url


class ComplaintWarningSerializer(serializers.ModelSerializer):
    class Meta:
        model = ComplaintWarning
        fields = ["id", "message", "issued_by_name", "created_at"]
        read_only_fields = fields


def _party_detail(user):
    """Everything the admin review UI shows about one side of a report.
    Only used by ComplaintAdminSerializer -- phone/email are exposed to
    admins reviewing a report, never to the other party via the regular
    household/worker ComplaintSerializer.
    """
    if not user:
        return None
    profile = getattr(user, "profile", None)
    display_name = " ".join(part for part in [user.first_name, user.last_name] if part).strip()
    id_number, id_type_label = latest_id_number(user)
    return {
        "username": user.username,
        "display_name": display_name or user.username,
        "role": getattr(profile, "role", ""),
        "average_rating": profile.average_rating if profile else None,
        "rating_count": profile.rating_count if profile else 0,
        "location_label": profile.location_label if profile else "",
        "member_since": user.date_joined.date().isoformat() if user.date_joined else None,
        "phone": profile.phone if profile else "",
        "email": user.email,
        # What a permanent block would also bar from a new account
        # (AGENTS.md II.D), shown in the Block Permanently dialog.
        "id_number": id_number,
        "id_type_label": id_type_label,
    }


class ComplaintSerializer(serializers.ModelSerializer):
    """What the complainant sees about their own report. Never used for the
    respondent (who must not learn a report exists) and never carries the
    internal admin_notes -- see ComplaintAdminSerializer for those."""

    complainant_username = serializers.CharField(source="complainant_label", read_only=True)
    respondent_username = serializers.CharField(source="respondent_label", read_only=True)
    # The person's name, as the rest of the app shows people; the filer saw
    # only a username. Nothing else about them (contact, ID) is added here.
    respondent_name = serializers.SerializerMethodField()
    job_service_type = serializers.CharField(source="job.job_type", read_only=True, allow_null=True)
    job_status = serializers.CharField(source="job.status", read_only=True, allow_null=True)
    job_title = serializers.SerializerMethodField()
    evidence = ComplaintEvidenceSerializer(many=True, read_only=True)
    # The wording clients show ("Other: Noise at night"), so the three of them
    # never word a type themselves.
    complaint_type_label = serializers.CharField(source="type_label", read_only=True)

    class Meta:
        model = Complaint
        fields = [
            "id",
            "complainant",
            "complainant_username",
            "respondent",
            "respondent_username",
            "respondent_name",
            "job",
            "job_title",
            "job_service_type",
            "job_status",
            "complaint_type",
            "complaint_type_label",
            "other_type",
            "description",
            "evidence",
            "status",
            "resolution",
            "created_at",
            "updated_at",
        ]
        # complainant and respondent are derived by the view from the job's
        # real household/applicant relationship, never taken from the
        # request body -- a filer must not be able to name an unrelated
        # respondent or impersonate another complainant.
        read_only_fields = [
            "id",
            "complainant",
            "complainant_username",
            "respondent",
            "respondent_username",
            "respondent_name",
            "job_title",
            "job_service_type",
            "job_status",
            "complaint_type_label",
            "evidence",
            "status",
            "resolution",
            "created_at",
            "updated_at",
        ]

    def validate_description(self, value):
        return sanitize_text(value)

    def validate_other_type(self, value):
        return sanitize_text(value or "")

    def validate_complaint_type(self, value):
        # The create view passes the types this filer may use (a household's
        # differ from a worker's); without them any known type is accepted.
        allowed = self.context.get("allowed_types")
        if allowed is not None and value not in allowed:
            raise serializers.ValidationError("Choose one of the complaint types listed for you.")
        return value

    def validate(self, attrs):
        attrs = super().validate(attrs)
        if "complaint_type" not in attrs:
            return attrs
        if attrs["complaint_type"] == Complaint.TYPE_OTHER:
            if not (attrs.get("other_type") or "").strip():
                raise serializers.ValidationError({"other_type": "Tell us what kind of complaint this is."})
        else:
            # A custom name only goes with "Other".
            attrs["other_type"] = ""
        return attrs

    def get_respondent_name(self, obj):
        if obj.respondent is None:
            return obj.respondent_label
        return obj.respondent.get_full_name().strip() or obj.respondent.username

    def get_job_title(self, obj):
        if obj.job:
            # Barangay, not the street: a report is filed by people who may
            # never have been hired for this job. The barangay alone, as the
            # other screens show it; the city and province added nothing.
            barangay = barangay_from_location_label(obj.job.location_label)
            return f"{obj.job.title} at {barangay}" if barangay else obj.job.title
        return None


class ComplaintAdminSerializer(ComplaintSerializer):
    """Adds internal admin_notes and the account detail the admin review
    queue shows for each party. Only used by the superadmin-only views in
    views.py -- never for household/worker-facing responses.

    Whether the reported account is currently suspended lives here rather
    than on the filer's own view: the status flow tells a filer how their
    report is progressing, not what action was taken against the person.
    """

    job_name = serializers.SerializerMethodField()
    job_barangay = serializers.SerializerMethodField()
    complainant_detail = serializers.SerializerMethodField()
    respondent_detail = serializers.SerializerMethodField()
    respondent_is_blocked = serializers.SerializerMethodField()
    respondent_blocked_until = serializers.SerializerMethodField()
    warnings = ComplaintWarningSerializer(many=True, read_only=True)
    respondent_warning_count = serializers.SerializerMethodField()

    class Meta(ComplaintSerializer.Meta):
        fields = ComplaintSerializer.Meta.fields + [
            "warnings",
            "respondent_warning_count",
            "admin_notes",
            "job_name",
            "job_barangay",
            "complainant_detail",
            "respondent_detail",
            "respondent_is_blocked",
            "respondent_blocked_until",
        ]
        read_only_fields = ComplaintSerializer.Meta.read_only_fields + [
            "warnings",
            "respondent_warning_count",
            "admin_notes",
            "job_name",
            "job_barangay",
            "complainant_detail",
            "respondent_detail",
            "respondent_is_blocked",
            "respondent_blocked_until",
        ]

    def get_respondent_warning_count(self, obj):
        """Every warning this person has been sent, across all complaints."""
        if not obj.respondent_id:
            return 0
        return ComplaintWarning.objects.filter(complaint__respondent_id=obj.respondent_id).count()

    def get_respondent_is_blocked(self, obj):
        profile = getattr(obj.respondent, "profile", None)
        if profile is None:
            return False
        return profile.refresh_block_status()

    def get_respondent_blocked_until(self, obj):
        profile = getattr(obj.respondent, "profile", None)
        if profile is None or not profile.refresh_block_status() or not profile.blocked_until:
            return None
        return profile.blocked_until.isoformat()

    def get_job_name(self, obj):
        return obj.job.title if obj.job else None

    def get_job_barangay(self, obj):
        return obj.job.location_label if obj.job else ""

    def get_complainant_detail(self, obj):
        return _party_detail(obj.complainant)

    def get_respondent_detail(self, obj):
        return _party_detail(obj.respondent)


def _person(user):
    return {
        "id": user.id,
        "username": user.username,
        "name": user.get_full_name().strip() or user.username,
    }


class FileableJobSerializer(serializers.Serializer):
    """One row of the "which job is this about?" picker on My Complaints: the
    job, its stage in the app's own words, and who a complaint about it could
    name (a household's applicants, or a worker's job household)."""

    job = serializers.IntegerField(source="id", read_only=True)
    title = serializers.CharField(read_only=True)
    job_type = serializers.CharField(read_only=True)
    location_label = serializers.SerializerMethodField()
    job_start_date = serializers.DateField(read_only=True)
    job_end_date = serializers.DateField(read_only=True)
    status = serializers.SerializerMethodField()
    status_label = serializers.SerializerMethodField()
    people = serializers.SerializerMethodField()

    def _user(self):
        return self.context["request"].user

    def _own_application(self, obj):
        user = self._user()
        return next((a for a in obj.applications.all() if a.worker_id == user.id), None)

    def _stage(self, obj):
        from apps.jobs.statuses import get_application_stage, get_job_stage

        application = None if obj.household_id == self._user().id else self._own_application(obj)
        if application is not None:
            return get_application_stage(application.status, obj.status, obj, application)
        return get_job_stage(obj.status, obj)

    def get_location_label(self, obj):
        # The barangay only, as the complaint screens show it.
        return barangay_from_location_label(obj.location_label) or ""

    def get_status(self, obj):
        return self._stage(obj)

    def get_status_label(self, obj):
        from apps.jobs.statuses import get_stage_label

        return get_stage_label(self._stage(obj), viewer_is_worker=obj.household_id != self._user().id)

    def get_people(self, obj):
        if obj.household_id != self._user().id:
            return [_person(obj.household)]
        # Only workers who were hired: a complaint can't name a plain applicant.
        seen, people = set(), []
        for application in obj.applications.all():
            if application.worker_id in seen or not worker_was_hired(obj, application.worker_id):
                continue
            seen.add(application.worker_id)
            people.append(_person(application.worker))
        return people

