import json
import re
from decimal import Decimal
from pathlib import Path

from django.contrib.auth.models import User
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.urls import reverse
from django.utils import timezone
from rest_framework import serializers

from apps.common.barangays import barangay_from_location_label
from apps.common.fields import RoundedCoordinateField
from apps.common.sanitize import sanitize_text
from apps.common.skills import is_other_placeholder
from apps.common.tayabas_boundary import is_inside_tayabas
from apps.common.uploads import (
    DOCUMENT_EXTENSIONS,
    MAX_DOCUMENT_BYTES as MAX_DOCUMENT_UPLOAD_BYTES,
    UploadRejected,
    stored_file_type,
    validate_document_upload,
    validate_image_upload,
)
from apps.accounts.banned import EMAIL_BLOCKED_MESSAGE, PHONE_BLOCKED_MESSAGE, banned_match
from apps.accounts.models import (
    BannedCredential,
    PasswordResetRequest,
    SignupVerificationRequest,
    UserProfile,
    WorkerAvailability,
    WorkerPortfolio,
    WorkerSkill,
    WorkerCertification,
    WorkerPortfolioItem,
    SkillRating,
)
from apps.common.serializers import VerificationRequestSerializer


# Both clients already limit the picker to these types, but that is
# client-side only -- apps.common.uploads enforces the real rules (contents,
# not just the extension) for every upload path.
ALLOWED_DOCUMENT_EXTENSIONS = DOCUMENT_EXTENSIONS
MAX_DOCUMENT_BYTES = MAX_DOCUMENT_UPLOAD_BYTES


# The platform serves one city (AGENTS.md V). Locations used to be checked
# against a box padded well past the city, which also took in Lucena,
# Lucban, Sariaya and Pagbilao; the check is now the city's own boundary, the
# same outline the web map draws (apps.common.tayabas_boundary). Coordinates
# from another town -- or the 0,0 and 999,999 a malformed client sends -- are
# refused.


def validate_tayabas_coordinates(attrs):
    latitude = attrs.get("latitude")
    longitude = attrs.get("longitude")
    if (latitude is None) != (longitude is None):
        raise serializers.ValidationError(
            {"location": "Latitude and longitude must be provided together."}
        )
    if latitude is None or longitude is None:
        return attrs
    if not is_inside_tayabas(latitude, longitude):
        raise serializers.ValidationError(
            {"location": "Pick a location inside Tayabas City and its barangays."}
        )
    return attrs


MAX_WORKER_SKILLS = 3
# WorkerSkill.skill_name's column size; every profile skill gets a WorkerSkill row.
SKILL_NAME_MAX_LENGTH = 120

# Sanity limits for what a worker says about themselves (mobile worker audit,
# 2026-11-23): 200 years of experience and PHP 99,999,999 a day were saved.
# A rate of 0 or blank means "not given"; one that is given pays at least
# PHP 1, like a job.
MAX_YEARS_EXPERIENCE = 60
RATE_LIMITS = {
    "hourly_rate": (Decimal("1"), Decimal("10000")),
    "daily_rate": (Decimal("1"), Decimal("100000")),
}


def years_experience_field():
    return serializers.IntegerField(
        required=False,
        min_value=0,
        max_value=MAX_YEARS_EXPERIENCE,
        error_messages={
            "min_value": "Years of experience can't be negative.",
            "max_value": f"Enter {MAX_YEARS_EXPERIENCE} years or fewer.",
            "invalid": "Enter years of experience as a whole number.",
        },
    )


def rate_field():
    return serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        required=False,
        allow_null=True,
        min_value=Decimal("0.00"),
        error_messages={
            "min_value": "A rate can't be negative.",
            "invalid": "Enter the rate as a number.",
            "max_digits": "Enter a smaller rate.",
            "max_whole_digits": "Enter a smaller rate.",
            "max_decimal_places": "Use at most 2 decimal places.",
        },
    )


def validate_rate_limits(attrs):
    errors = {}
    for field, (low, high) in RATE_LIMITS.items():
        value = attrs.get(field)
        if value is None or Decimal(str(value)) == 0:
            continue
        value = Decimal(str(value))
        if value < low:
            errors[field] = f"Enter at least PHP {low:,.0f}, or leave it blank."
        elif value > high:
            errors[field] = f"Enter PHP {high:,.0f} or less."
    if errors:
        raise serializers.ValidationError(errors)


def viewer_may_see_credential_review(request, worker_id):
    """Admin review notes and the reviewing admin's identity belong to staff
    and to the credential's owner."""
    user = getattr(request, "user", None)
    if user is None or not user.is_authenticated:
        return False
    return user.is_staff or user.id == worker_id


PHONE_FORMAT_MESSAGE = "Enter a Philippine mobile number, like 0912 345 6789."


def clean_mobile_number(value):
    """A Philippine mobile number stored the way sign-up stores it: the ten
    digits after +63 or 0 ("9123456789"). Spaces, dashes, a leading 0 or
    +63 are accepted; anything else is refused. Blank stays blank."""
    raw = (value or "").strip()
    if not raw:
        return ""
    digits = re.sub(r"\D", "", raw)
    if len(digits) == 12 and digits.startswith("63"):
        digits = digits[2:]
    elif len(digits) == 11 and digits.startswith("0"):
        digits = digits[1:]
    if not re.fullmatch(r"9\d{9}", digits):
        raise serializers.ValidationError(PHONE_FORMAT_MESSAGE)
    return digits


def validate_worker_profile_requirements(attrs, *, role, profile=None):
    attrs = validate_tayabas_coordinates(attrs)
    if role != UserProfile.ROLE_WORKER:
        return attrs

    skills = attrs.get("skills")
    if skills is None and profile is None:
        # Registration: a worker with no skills can never be matched, and the
        # check below only ran when the field was sent, so leaving it out
        # created exactly that worker.
        raise serializers.ValidationError({"skills": "List at least one skill."})
    if skills is not None:
        # "Cooking", "cooking" and "COOKING" are one skill, and a worker with
        # none cannot be matched to anything, so an empty list is not a valid
        # saved state.
        # Same notion of "one skill" as the portfolio sync (skill_key):
        # case and repeated spaces don't make a different skill.
        # "Other" is the clients' choice for typing a skill outside the
        # catalog, not a skill: saved as one, it took a slot and lowered the
        # worker's match score on every job.
        deduplicated = []
        seen = set()
        for skill in skills:
            name = " ".join(str(skill).split())
            if not name or is_other_placeholder(name) or name.casefold() in seen:
                continue
            seen.add(name.casefold())
            deduplicated.append(name)
        if not deduplicated:
            raise serializers.ValidationError({"skills": "List at least one skill."})
        if len(deduplicated) > MAX_WORKER_SKILLS:
            raise serializers.ValidationError(
                {"skills": f"Workers can list at most {MAX_WORKER_SKILLS} skills."}
            )
        attrs["skills"] = deduplicated

    validate_rate_limits(attrs)
    hourly_rate = attrs.get("hourly_rate", getattr(profile, "hourly_rate", None))
    daily_rate = attrs.get("daily_rate", getattr(profile, "daily_rate", None))
    if not any(
        rate is not None and Decimal(str(rate)) > 0
        for rate in (hourly_rate, daily_rate)
    ):
        raise serializers.ValidationError(
            {"service_rate": "Workers must provide a positive hourly or daily service rate."}
        )

    latitude = attrs.get("latitude", getattr(profile, "latitude", None))
    longitude = attrs.get("longitude", getattr(profile, "longitude", None))
    location_label = attrs.get(
        "location_label",
        getattr(profile, "location_label", ""),
    )
    if latitude is None or longitude is None or not str(location_label or "").strip():
        raise serializers.ValidationError(
            {"location": "Workers must provide a location and exact map coordinates."}
        )

    validate_tayabas_coordinates(
        {
            "latitude": latitude,
            "longitude": longitude,
        }
    )
    return attrs


class FlexibleStringListField(serializers.ListField):
    child = serializers.CharField()

    def get_value(self, dictionary):
        value = super().get_value(dictionary)
        # Multipart and form-encoded bodies arrive as a one-item list holding
        # the whole serialized list, so unwrap it here or the string parsing
        # in to_internal_value never runs and the list is stored as one
        # mangled string.
        if (
            isinstance(value, list)
            and len(value) == 1
            and isinstance(value[0], str)
            and self._looks_serialized(value[0])
        ):
            return value[0]
        return value

    @staticmethod
    def _looks_serialized(raw):
        text = raw.strip()
        return (text.startswith("[") and text.endswith("]")) or "," in text

    def to_internal_value(self, data):
        if isinstance(data, str):
            data = self._parse_text(data)
        return super().to_internal_value(data)

    @staticmethod
    def _parse_text(raw):
        text = raw.strip()
        try:
            parsed = json.loads(text)
        except json.JSONDecodeError:
            parsed = None
        if isinstance(parsed, list):
            return [str(item).strip() for item in parsed if str(item).strip()]
        if isinstance(parsed, str):
            return [parsed.strip()] if parsed.strip() else []
        if text.startswith("[") and text.endswith("]"):
            text = text[1:-1]
        return [item.strip() for item in text.split(",") if item.strip()]


class UserProfileSerializer(serializers.ModelSerializer):
    user_id = serializers.IntegerField(source="user.id", read_only=True)
    username = serializers.CharField(source="user.username", read_only=True)
    email = serializers.EmailField(source="user.email", read_only=True)
    full_name = serializers.SerializerMethodField()
    user_type = serializers.CharField(source="role", read_only=True)
    verification_request = serializers.SerializerMethodField()
    verification_stage = serializers.SerializerMethodField()
    profile_photo_url = serializers.SerializerMethodField()
    availability_windows = serializers.SerializerMethodField()
    # Jobs the worker finished, for "Jobs Done": rating_count counted only
    # the jobs a household had rated.
    completed_jobs = serializers.SerializerMethodField()
    date_joined = serializers.DateTimeField(source="user.date_joined", read_only=True)
    # Account-suspension state -- admin-only (see PublicUserProfileSerializer,
    # which strips these), surfaced for the User Management screen.
    is_blocked = serializers.SerializerMethodField()
    blocked_until = serializers.DateTimeField(read_only=True)
    blocked_reason = serializers.CharField(read_only=True)
    # Lets User Management exclude admin/superadmin accounts from the
    # household/worker directory -- an admin's own UserProfile.role is
    # usually just "worker" by default, so role alone can't tell them apart.
    is_staff = serializers.BooleanField(source="user.is_staff", read_only=True)
    # The web client restores a signed-in session from this endpoint on page
    # load, and a superadmin has to come back as a superadmin: role alone
    # cannot tell the two admin levels apart.
    is_superuser = serializers.BooleanField(source="user.is_superuser", read_only=True)

    class Meta:
        model = UserProfile
        fields = [
            "id",
            "user_id",
            "username",
            "email",
            "full_name",
            "user_type",
            "role",
            "phone",
            "bio",
            "years_experience",
            "skills",
            "hourly_rate",
            "daily_rate",
            "verification_status",
            "location_label",
            "latitude",
            "longitude",
            "profile_photo",
            "profile_photo_url",
            "average_rating",
            "rating_count",
            "display_rating",
            "reputation_tier",
            "rating_trend",
            "verification_request",
            "verification_stage",
            "availability_windows",
            "completed_jobs",
            "date_joined",
            "is_blocked",
            "blocked_until",
            "blocked_reason",
            "is_staff",
            "is_superuser",
        ]

    def get_is_blocked(self, obj):
        # refresh_block_status() lazily lifts an expired timed suspension, so
        # this reads the account's real current state rather than a possibly
        # stale flag.
        return obj.refresh_block_status()
        read_only_fields = ["display_rating"]

    def get_full_name(self, obj):
        return obj.user.get_full_name().strip() or obj.user.username

    def get_verification_stage(self, obj):
        return obj.verification_stage

    def get_verification_request(self, obj):
        request_obj = obj.user.verification_requests.order_by("-submitted_at").first()
        if not request_obj:
            return None
        return VerificationRequestSerializer(request_obj, context=self.context).data

    def get_profile_photo_url(self, obj):
        if not obj.profile_photo:
            return ""
        request = self.context.get("request")
        url = obj.profile_photo.url
        return request.build_absolute_uri(url) if request else url

    def get_completed_jobs(self, obj):
        if obj.role != UserProfile.ROLE_WORKER:
            return 0
        from apps.jobs.models import JobApplication

        return JobApplication.objects.filter(worker_id=obj.user_id, status=JobApplication.STATUS_COMPLETED).count()

    def get_availability_windows(self, obj):
        if obj.role != UserProfile.ROLE_WORKER:
            return []
        windows = obj.user.availability_windows.filter(is_available=True).order_by("date", "start_time")
        return WorkerAvailabilitySerializer(windows, many=True).data


class WorkerAvailabilitySerializer(serializers.ModelSerializer):
    class Meta:
        model = WorkerAvailability
        fields = ["id", "date", "start_time", "end_time", "is_available"]
        read_only_fields = ["id"]

    def validate(self, attrs):
        start_time = attrs.get("start_time") or getattr(self.instance, "start_time", None)
        end_time = attrs.get("end_time") or getattr(self.instance, "end_time", None)
        if start_time and end_time and start_time == end_time:
            raise serializers.ValidationError({"end_time": "End time must be different from start time."})
        return attrs


class WorkerAvailabilityBulkSerializer(serializers.Serializer):
    availability_windows = WorkerAvailabilitySerializer(many=True)




class PublicUserProfileSerializer(UserProfileSerializer):
    class Meta(UserProfileSerializer.Meta):
        fields = [
            field
            for field in UserProfileSerializer.Meta.fields
            if field not in {
                "email",
                "phone",
                "verification_request",
                "latitude",
                "longitude",
                "availability_windows",
                "is_blocked",
                "blocked_until",
                "blocked_reason",
                "is_staff",
                "is_superuser",
            }
        ]

    def to_representation(self, instance):
        """A profile's label is a home address: a household's street, or a
        worker's pin written out as "coordinates lat, lng". Any signed-in
        member could list every one of them through accounts/profiles/, even
        for a worker who never applied to them (full audit, 2026-11-16; Browse
        Workers audit, 2026-12-03), so other members get the barangay only.
        The street a worker needs comes with the job itself; the owner and
        staff still see the full label."""
        data = super().to_representation(instance)
        request = self.context.get("request")
        viewer = getattr(request, "user", None)
        viewer_id = getattr(viewer, "id", None)
        viewer_is_staff = bool(getattr(viewer, "is_staff", False) or getattr(viewer, "is_superuser", False))
        if viewer_id != instance.user_id and not viewer_is_staff:
            data["location_label"] = barangay_from_location_label(instance.location_label)
        return data


class RegisterSerializer(serializers.Serializer):
    username = serializers.CharField(max_length=150)
    email = serializers.EmailField()
    password = serializers.CharField(min_length=8, write_only=True)
    first_name = serializers.CharField(max_length=150, required=False, allow_blank=True)
    last_name = serializers.CharField(max_length=150, required=False, allow_blank=True)
    role = serializers.ChoiceField(choices=UserProfile.ROLE_CHOICES, default=UserProfile.ROLE_WORKER)
    phone = serializers.CharField(max_length=30, required=False, allow_blank=True)
    bio = serializers.CharField(required=False, allow_blank=True)
    years_experience = years_experience_field()
    skills = FlexibleStringListField(child=serializers.CharField(max_length=SKILL_NAME_MAX_LENGTH), required=False)
    hourly_rate = rate_field()
    daily_rate = rate_field()
    location_label = serializers.CharField(required=False, allow_blank=True, max_length=255)
    latitude = RoundedCoordinateField(max_digits=10, decimal_places=7, required=False, allow_null=True)
    longitude = RoundedCoordinateField(max_digits=10, decimal_places=7, required=False, allow_null=True)

    def validate_password(self, value):
        try:
            validate_password(value)
        except DjangoValidationError as exc:
            raise serializers.ValidationError(list(exc.messages))
        return value


    def validate(self, attrs):
        return validate_worker_profile_requirements(
            attrs,
            role=attrs.get("role", UserProfile.ROLE_WORKER),
        )


class AdminAccountSerializer(serializers.Serializer):
    """One staff account as the superadmin Admin Management table shows it."""

    id = serializers.IntegerField(read_only=True)
    username = serializers.CharField(read_only=True)
    email = serializers.EmailField(read_only=True)
    full_name = serializers.SerializerMethodField()
    is_active = serializers.BooleanField(read_only=True)
    is_superuser = serializers.BooleanField(read_only=True)
    date_joined = serializers.DateTimeField(read_only=True)
    last_login = serializers.DateTimeField(read_only=True)
    role_label = serializers.SerializerMethodField()

    def get_full_name(self, obj):
        return obj.get_full_name() or obj.username

    def get_role_label(self, obj):
        return "Full System Control" if obj.is_superuser else "Admin"


class AdminAccountCreateSerializer(serializers.Serializer):
    username = serializers.CharField(max_length=150)
    email = serializers.EmailField()
    password = serializers.CharField(min_length=8, write_only=True)
    first_name = serializers.CharField(max_length=150, required=False, allow_blank=True)
    last_name = serializers.CharField(max_length=150, required=False, allow_blank=True)

    def validate_username(self, value):
        username = value.strip()
        if not username:
            raise serializers.ValidationError("Username is required.")
        if User.objects.filter(username__iexact=username).exists():
            raise serializers.ValidationError("That username is already taken.")
        return username

    def validate_email(self, value):
        email = value.strip().lower()
        if User.objects.filter(email__iexact=email).exists():
            raise serializers.ValidationError("That email is already in use.")
        return email

    def validate_password(self, value):
        try:
            validate_password(value)
        except DjangoValidationError as exc:
            raise serializers.ValidationError(list(exc.messages))
        return value


class LoginSerializer(serializers.Serializer):
    username = serializers.CharField()
    password = serializers.CharField()
    # Only used when the name is an email shared by a Worker and a Household
    # account and the person has said which one they mean.
    role = serializers.ChoiceField(choices=UserProfile.ROLE_CHOICES, required=False, allow_blank=True)


class ProfileUpdateSerializer(serializers.Serializer):
    # Explicit max_length: a plain Serializer doesn't inherit column widths,
    # so an oversized value would reach the database and 500.
    first_name = serializers.CharField(required=False, allow_blank=True, max_length=150)
    last_name = serializers.CharField(required=False, allow_blank=True, max_length=150)
    email = serializers.EmailField(required=False)
    phone = serializers.CharField(max_length=30, required=False, allow_blank=True)
    bio = serializers.CharField(required=False, allow_blank=True)
    years_experience = years_experience_field()
    skills = FlexibleStringListField(child=serializers.CharField(max_length=SKILL_NAME_MAX_LENGTH), required=False)
    hourly_rate = rate_field()
    daily_rate = rate_field()
    location_label = serializers.CharField(required=False, allow_blank=True, max_length=255)
    latitude = RoundedCoordinateField(max_digits=10, decimal_places=7, required=False, allow_null=True)
    longitude = RoundedCoordinateField(max_digits=10, decimal_places=7, required=False, allow_null=True)
    profile_photo = serializers.FileField(required=False, allow_null=True)
    # Email changes are re-auth-gated below: a hijacked access token (valid
    # up to an hour, see common/authentication.py) must not be able to turn
    # itself into a permanent takeover by silently moving the account to an
    # attacker-controlled email, since password resets are then mailed there.
    current_password = serializers.CharField(required=False, write_only=True)

    def validate_profile_photo(self, value):
        if value is None:
            return value
        try:
            return validate_image_upload(value)
        except UploadRejected as rejected:
            raise serializers.ValidationError(str(rejected)) from rejected

    def validate_bio(self, value):
        return sanitize_text(value)

    def validate_email(self, value):
        # Moving an account onto an address another account already uses is
        # refused, whatever that account's role. A Worker/Household pair can
        # only be made at sign-up, where the new account has to prove it owns
        # the address by email; letting an existing account change onto
        # someone else's email would skip that proof.
        email = value.strip().lower()
        profile = self.context.get("profile")
        user = getattr(profile, "user", None)
        if user is not None and email == (user.email or "").strip().lower():
            # Not a change: a form that sends the unchanged email back must
            # still save, even if the address was blocked after sign-up.
            return email
        others = User.objects.filter(email__iexact=email)
        if profile is not None:
            others = others.exclude(pk=profile.user_id)
        if others.exists():
            raise serializers.ValidationError("Email already exists.")
        # A permanently blocked account's email can't move to another
        # account either (AGENTS.md II.D).
        if banned_match(BannedCredential.KIND_EMAIL, email, exclude_user=user):
            raise serializers.ValidationError(EMAIL_BLOCKED_MESSAGE)
        return email

    def validate_phone(self, value):
        value = clean_mobile_number(value)
        profile = self.context.get("profile")
        if banned_match(BannedCredential.KIND_PHONE, value, exclude_user=getattr(profile, "user", None)):
            raise serializers.ValidationError(PHONE_BLOCKED_MESSAGE)
        return value


    def validate(self, attrs):
        user = self.context.get("user")
        new_email = attrs.get("email")
        if new_email and user is not None and new_email != (user.email or "").strip().lower():
            if not attrs.get("current_password") or not user.check_password(attrs["current_password"]):
                raise serializers.ValidationError(
                    {"current_password": "Enter your current password to change your email."}
                )
        profile = self.context.get("profile")
        return validate_worker_profile_requirements(
            attrs,
            role=getattr(profile, "role", None),
            profile=profile,
        )


class AccountLookupSerializer(serializers.Serializer):
    """Whatever the person typed to say which account: its email, its
    username or its mobile number. Looking it up sends nothing."""

    identifier = serializers.CharField(max_length=254)


class SendCodeSerializer(serializers.Serializer):
    """One account (the signed reference from a lookup) and the one way to
    send its code. The channel is required: nothing is sent "to be safe" on
    both."""

    account_ref = serializers.CharField(max_length=500)
    channel = serializers.ChoiceField(choices=["email", "sms"])


class VerifyResetTokenSerializer(serializers.Serializer):
    account_ref = serializers.CharField(max_length=500)
    token = serializers.CharField(min_length=6, max_length=12)


class ResetPasswordSerializer(serializers.Serializer):
    """The reset token a verified code earned, and the new password. Without
    a verified code there is no token, so there is nothing to reset with."""

    reset_token = serializers.CharField(max_length=500)
    new_password = serializers.CharField(min_length=8)


class ChangePasswordSerializer(serializers.Serializer):
    current_password = serializers.CharField()
    new_password = serializers.CharField(min_length=8)


class VerifySignupSerializer(serializers.Serializer):
    account_ref = serializers.CharField(max_length=500)
    token = serializers.CharField(min_length=6, max_length=12)
    # Clients that show the Terms & Agreements after the code send true: the
    # code is then checked but the account waits for AcceptTermsView. Older
    # clients leave it out and the code confirms the account as before.
    terms_step = serializers.BooleanField(required=False, default=False)


class AcceptTermsSerializer(serializers.Serializer):
    terms_token = serializers.CharField(max_length=1000)
    terms_version = serializers.CharField(max_length=20)


class PasswordResetRequestSerializer(serializers.ModelSerializer):
    class Meta:
        model = PasswordResetRequest
        fields = ["id", "email", "created_at", "expires_at", "used_at", "attempts"]


class SignupVerificationRequestSerializer(serializers.ModelSerializer):
    class Meta:
        model = SignupVerificationRequest
        fields = ["id", "email", "created_at", "expires_at", "verified_at"]


class WorkerSkillSerializer(serializers.ModelSerializer):
    class Meta:
        model = WorkerSkill
        fields = ["id", "skill_name", "proficiency", "average_rating", "rating_count", "created_at"]
        read_only_fields = ["id", "average_rating", "rating_count", "created_at"]

    def validate_skill_name(self, value):
        # Same rule as the profile skill list: "Other" stands for a typed
        # skill and is never a skill itself.
        if is_other_placeholder(value):
            raise serializers.ValidationError("Type the skill's name instead of \"Other\".")
        return value


class WorkerCertificationSerializer(serializers.ModelSerializer):
    # certificate_file lives in private storage (no public .url), so the
    # model field itself is write-only for uploads; certificate_file_url
    # below is the only read representation, pointing at the
    # permission-checked serving view.
    certificate_file = serializers.FileField(write_only=True, required=False)
    certificate_file_url = serializers.SerializerMethodField()
    certificate_file_type = serializers.SerializerMethodField()
    verified_by_username = serializers.CharField(source="verified_by.username", read_only=True, allow_null=True)
    # The admin review queue lists certificates across all workers, so it
    # needs to say whose each one is -- and enough about them (name,
    # location, tenure) to render the review card without a second request.
    worker_username = serializers.CharField(source="worker.username", read_only=True)
    worker_name = serializers.SerializerMethodField()
    worker_location_label = serializers.CharField(source="worker.profile.location_label", read_only=True, default="")
    worker_member_since = serializers.DateTimeField(source="worker.date_joined", read_only=True)
    certificate_type_label = serializers.CharField(source="get_certificate_type_display", read_only=True)

    class Meta:
        model = WorkerCertification
        fields = [
            "id", "worker_username", "worker_name", "worker_location_label", "worker_member_since",
            "certificate_type", "certificate_type_label", "certificate_name", "issuer", "issue_date", "expiry_date",
            "certificate_file", "certificate_file_url", "certificate_file_type", "is_verified", "verification_status",
            "verified_by", "verified_by_username", "verification_notes", "verified_at", "created_at"
        ]
        read_only_fields = ["id", "worker_username", "worker_name", "worker_location_label", "worker_member_since",
                           "certificate_type_label", "is_verified", "verification_status", "verified_by",
                           "verified_by_username", "verification_notes", "verified_at", "created_at"]

    # Who reviewed a credential and what they wrote about it is for the admin
    # queue and the worker themselves, never for whoever is reading the
    # public portfolio.
    REVIEWER_FIELDS = ("verified_by", "verified_by_username", "verification_notes", "verified_at")

    def to_representation(self, instance):
        data = super().to_representation(instance)
        if not viewer_may_see_credential_review(self.context.get("request"), instance.worker_id):
            for field in self.REVIEWER_FIELDS:
                data.pop(field, None)
        return data

    def validate_certificate_file(self, value):
        # Anything other than a real image or PDF (an .html file, say) would
        # otherwise be stored and served back as a live page.
        if value is None:
            return value
        try:
            return validate_document_upload(value)
        except UploadRejected as rejected:
            raise serializers.ValidationError(str(rejected)) from rejected

    def validate(self, attrs):
        # A credential is only as good as the document behind it: one sent
        # with a name and no file could be approved and shown as "Verified"
        # with nothing seen (third scan, 2026-11-01).
        if self.instance is None and not attrs.get("certificate_file"):
            raise serializers.ValidationError(
                {"certificate_file": "Attach a photo or PDF of the certificate so an admin can check it."}
            )
        # A certificate issued in the future, or expiring before it was
        # issued, was accepted (full audit, 2026-11-16).
        issue_date = attrs.get("issue_date", getattr(self.instance, "issue_date", None))
        expiry_date = attrs.get("expiry_date", getattr(self.instance, "expiry_date", None))
        if issue_date and issue_date > timezone.localdate():
            raise serializers.ValidationError({"issue_date": "The issue date can't be in the future."})
        if issue_date and expiry_date and expiry_date < issue_date:
            raise serializers.ValidationError({"expiry_date": "The expiry date can't be before the issue date."})
        return attrs

    def validate_certificate_name(self, value):
        return sanitize_text(value)

    def validate_issuer(self, value):
        return sanitize_text(value)

    def get_worker_name(self, obj):
        return obj.worker.get_full_name().strip() or obj.worker.username

    def get_certificate_file_type(self, obj):
        """"image" or "pdf" (or "" with no file). The file URL is the
        permission-checked serving view, which has no extension, so clients
        can't tell from the URL whether to show a thumbnail."""
        return stored_file_type(obj.certificate_file)

    def get_certificate_file_url(self, obj):
        if not obj.certificate_file:
            return None
        # certificate_file lives in private storage (no public .url), so this
        # always points at the permission-checked serving view (F16).
        path = f"/api/accounts/portfolio/certifications/{obj.id}/file/"
        request = self.context.get("request")
        return request.build_absolute_uri(path) if request else path


def _validated_portfolio_image(value):
    if value is None:
        return value
    try:
        return validate_image_upload(value)
    except UploadRejected as rejected:
        raise serializers.ValidationError(str(rejected)) from rejected


class WorkerPortfolioItemSerializer(serializers.ModelSerializer):
    image_url = serializers.SerializerMethodField()
    before_image_url = serializers.SerializerMethodField()
    after_image_url = serializers.SerializerMethodField()

    class Meta:
        model = WorkerPortfolioItem
        fields = ["id", "title", "description", "image", "image_url",
                  "before_image", "before_image_url", "after_image", "after_image_url", "created_at"]
        read_only_fields = ["id", "created_at"]

    def validate_image(self, value):
        return _validated_portfolio_image(value)

    def validate_before_image(self, value):
        return _validated_portfolio_image(value)

    def validate_after_image(self, value):
        return _validated_portfolio_image(value)

    def validate_title(self, value):
        return sanitize_text(value)

    def validate_description(self, value):
        return sanitize_text(value)

    def get_image_url(self, obj):
        if not obj.image:
            return None
        request = self.context.get("request")
        url = obj.image.url
        return request.build_absolute_uri(url) if request else url

    def get_before_image_url(self, obj):
        if not obj.before_image:
            return None
        request = self.context.get("request")
        url = obj.before_image.url
        return request.build_absolute_uri(url) if request else url

    def get_after_image_url(self, obj):
        if not obj.after_image:
            return None
        request = self.context.get("request")
        url = obj.after_image.url
        return request.build_absolute_uri(url) if request else url


class SkillRatingSerializer(serializers.ModelSerializer):
    skill = serializers.PrimaryKeyRelatedField(queryset=WorkerSkill.objects.all(), required=False)
    # Ratings feed WorkerSkill.average_rating, so an out-of-range value would
    # skew a worker's displayed score. Matches ReviewCreateSerializer's 1-5.
    rating = serializers.DecimalField(max_digits=2, decimal_places=1, min_value=1, max_value=5)
    # Lets a household rate a skill the worker performed but never added to
    # their portfolio (e.g. hired as a plumber, also fixed a light fixture).
    # The view resolves this into a real WorkerSkill, creating one if needed.
    skill_name = serializers.CharField(write_only=True, required=False, max_length=120)

    class Meta:
        model = SkillRating
        fields = ["id", "job", "worker", "skill", "skill_name", "rating", "feedback", "created_at"]
        # job comes from the URL and worker from the rated skill, so neither
        # is accepted from the request body -- a household must not be able
        # to attribute a rating to an unrelated job or worker.
        read_only_fields = ["id", "job", "worker", "created_at"]

    def validate(self, attrs):
        if not attrs.get("skill") and not (attrs.get("skill_name") or "").strip():
            raise serializers.ValidationError({"skill": "Provide an existing skill id or a skill_name."})
        return attrs


class WorkerPortfolioSerializer(serializers.ModelSerializer):
    years_experience = years_experience_field()
    skills = serializers.SerializerMethodField()
    certifications = serializers.SerializerMethodField()

    def get_skills(self, obj):
        from apps.accounts.services import listed_portfolio_skills

        return WorkerSkillSerializer(listed_portfolio_skills(obj.worker), many=True).data
    portfolio_items = WorkerPortfolioItemSerializer(source="worker.portfolio_items", many=True, read_only=True)

    def get_certifications(self, obj):
        certifications = obj.worker.portfolio_certifications.all()
        if not viewer_may_see_credential_review(self.context.get("request"), obj.worker_id):
            # A pending credential is an unverified claim and a rejected one
            # was turned down, so neither belongs on a public portfolio.
            certifications = certifications.filter(
                verification_status=WorkerCertification.STATUS_APPROVED
            )
        return WorkerCertificationSerializer(certifications, many=True, context=self.context).data

    class Meta:
        model = WorkerPortfolio
        fields = ["id", "bio", "years_experience", "skills", "certifications",
                  "portfolio_items", "created_at", "updated_at"]
        read_only_fields = ["id", "created_at", "updated_at"]
