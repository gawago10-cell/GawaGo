import secrets

from django.conf import settings
from django.contrib.auth.models import User
from django.core.mail import send_mail
from django.db.models import F
from django.utils import timezone

from apps.accounts.banned import sync_banned_credentials
from apps.accounts.models import PasswordResetRequest, SignupVerificationRequest, UserProfile, WorkerSkill
from apps.common.support import readable_date, support_sentence
from apps.notifications.models import Notification
from apps.notifications.services import create_notification


# A worker's skills live in two places that must agree: UserProfile.skills
# (at most 3, what Smart Matching and AI recommendations read) and one
# WorkerSkill row per skill (proficiency and household ratings, shown on the
# portfolio). The profile list is the source of truth for which skills are
# listed. Rows are never deleted to keep the two in step, so a skill's
# rating history survives being unlisted and comes back if it is re-added.
def skill_key(name) -> str:
    return " ".join(str(name or "").split()).casefold()


def ensure_portfolio_skills(user, skills) -> None:
    """Give every skill on the profile list a portfolio entry. Entries made
    here carry no proficiency, since the worker never stated one."""
    have = {skill_key(name) for name in WorkerSkill.objects.filter(worker=user).values_list("skill_name", flat=True)}
    for name in skills or []:
        key = skill_key(name)
        if key and key not in have:
            WorkerSkill.objects.create(worker=user, skill_name=" ".join(str(name).split()), proficiency="")
            have.add(key)


def listed_portfolio_skills(user):
    """The portfolio entries for skills currently on the worker's profile."""
    profile = getattr(user, "profile", None)
    listed = {skill_key(name) for name in (getattr(profile, "skills", None) or [])}
    return [skill for skill in user.portfolio_skills.all() if skill_key(skill.skill_name) in listed]


# A code lives 5 minutes, whoever it goes to and however it is sent. Fixed
# here rather than read from settings: an old environment value of 10 would
# quietly keep codes alive twice as long as the screens say.
OTP_TTL_MINUTES = 5
RESET_TOKEN_TTL_MINUTES = OTP_TTL_MINUTES
SIGNUP_TOKEN_TTL_MINUTES = OTP_TTL_MINUTES
# Wrong tries a code survives, and how long a person waits before asking
# for the next one (AGENTS.md III.A).
MAX_RESET_ATTEMPTS = 5
MAX_SIGNUP_CODE_ATTEMPTS = 5
OTP_RESEND_COOLDOWN_SECONDS = 30

# --- one email, up to two accounts ------------------------------------------
#
# An email may belong to one Worker and one Household account (2026-12-05).
# Two of the same role is refused, and so is an email an admin account holds
# (admins have no role, and must never share an address). The database backs
# the role rule up with UserProfile's accounts_profile_one_email_per_role.

ROLE_LABELS = {UserProfile.ROLE_WORKER: "Worker", UserProfile.ROLE_HOUSEHOLD: "Household"}
EMAIL_TAKEN_MESSAGE = "An account already uses this email."


def email_roles(email) -> tuple[set, bool]:
    """(the roles accounts with this email already hold, whether an account
    that holds none -- an admin -- has it)."""
    roles = set()
    has_other = False
    if not str(email or "").strip():
        return roles, has_other
    for user in User.objects.filter(email__iexact=str(email).strip()).select_related("profile"):
        role = getattr(getattr(user, "profile", None), "role", "")
        if user.is_staff or role not in ROLE_LABELS:
            has_other = True
        else:
            roles.add(role)
    return roles, has_other


def email_signup_status(email) -> dict:
    """What signing up with this email allows: the roles still free, and the
    sentence to show when some are taken. An admin's email, and any other
    account that has no role, gets the plain "already used" wording, so the
    form can't be used to tell who the admins are."""
    roles, has_other = email_roles(email)
    if has_other:
        return {"taken": [], "available": [], "message": EMAIL_TAKEN_MESSAGE}
    available = [role for role in (UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD) if role not in roles]
    if not roles:
        message = ""
    elif not available:
        message = "This email already has a Worker and a Household account."
    else:
        have = ROLE_LABELS[next(iter(roles))]
        free = ROLE_LABELS[available[0]]
        message = f"This email already has a {have} account. You can still create 1 {free} account."
    return {"taken": sorted(roles), "available": available, "message": message}


def email_signup_problem(email, role) -> str:
    """Why `role` can't be created with this email, or "" when it can."""
    status = email_signup_status(email)
    return "" if role in status["available"] else status["message"]


# 3 or 7 days lifts itself automatically; omitted/None means a permanent block.
SUSPENSION_DURATION_DAYS_CHOICES = {3, 7}


class SuspensionValidationError(ValueError):
    """Raised when the requested suspend/restore parameters are invalid."""


def parse_blocked_flag(value) -> bool:
    """A form/JSON "blocked" value as a bool: "false", "0" and "no" mean a
    restore. Callers that log the action must use this too, or a restore
    sent as text is recorded as a suspension."""
    if isinstance(value, str):
        return value.strip().lower() not in {"false", "0", "no"}
    return bool(value)


def apply_account_suspension(profile: UserProfile, *, blocked=True, reason="", duration_days=None) -> None:
    """Suspend (timed or permanent) or restore an account, and notify the
    user. Shared by the complaint-review "block this respondent" action and
    the User Management "suspend this account" action so both stay in sync
    instead of drifting apart.

    Sets UserProfile.is_blocked rather than User.is_active on purpose: a
    block carries a reason and an optional end date shown to the user, which
    is_active can't. A block takes effect on the next
    request because JWTAuthentication checks it per-request, not just at
    login.

    Raises SuspensionValidationError if duration_days isn't 3, 7, or omitted,
    or if a suspension is given no reason.
    """
    blocked = parse_blocked_flag(blocked)

    # Restoring an account that was never suspended used to send an "Account
    # restored" notification and email anyway -- one test account collected
    # three of them.
    was_blocked = profile.refresh_block_status()
    if not blocked and not was_blocked:
        return

    # AGENTS.md II.D: the suspended user is told the superadmin's reason. A
    # blank prompt used to go through, and the email then said "No reason
    # was recorded".
    reason = " ".join(str(reason or "").split())
    if blocked and not reason:
        raise SuspensionValidationError("Give a reason for the suspension; the user will see it.")

    blocked_until = None
    if blocked and duration_days not in (None, "", "null"):
        try:
            # A float like 3.5 used to be silently truncated to 3 days.
            numeric = float(duration_days)
        except (TypeError, ValueError):
            raise SuspensionValidationError("duration_days must be an integer.")
        if numeric != int(numeric):
            raise SuspensionValidationError("duration_days must be a whole number of days.")
        duration_days = int(numeric)
        if duration_days not in SUSPENSION_DURATION_DAYS_CHOICES:
            raise SuspensionValidationError("duration_days must be one of: 3, 7.")
        blocked_until = timezone.now() + timezone.timedelta(days=duration_days)

    profile.is_blocked = blocked
    profile.blocked_at = timezone.now() if blocked else None
    profile.blocked_reason = reason if blocked else ""
    profile.blocked_until = blocked_until
    profile.save(update_fields=["is_blocked", "blocked_at", "blocked_reason", "blocked_until"])
    # A permanent block keeps the person from coming back under a new
    # account; a timed suspension or a restore lifts that again.
    sync_banned_credentials(profile)
    if blocked and not was_blocked:
        # Imported here because jobs imports accounts.
        from apps.jobs.services import release_suspended_account

        release_suspended_account(profile.user)

    if blocked:
        title = f"Account suspended for {duration_days} days" if blocked_until else "Account blocked"
        message = f"Your account has been {'suspended' if blocked_until else 'blocked'} by an administrator."
        if blocked_until:
            message += f" It will be restored automatically on {readable_date(blocked_until)}."
        # Say plainly that no reason was recorded rather than leaving the
        # notice looking truncated.
        if profile.blocked_reason:
            message += f" Reason: {profile.blocked_reason}"
        else:
            message += " No reason was recorded."
        message += support_sentence()
    else:
        title = "Account restored"
        message = "Your account has been restored. You can sign in again."

    create_notification(
        recipient=profile.user,
        notification_type=Notification.TYPE_ACCOUNT_ACTIVITY,
        title=title,
        message=message,
        send_sms=True,
    )


def generate_reset_token() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def generate_signup_token() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


def create_password_reset_request(user: User, channel: str = "email") -> tuple[PasswordResetRequest, str]:
    token = generate_reset_token()
    reset_request = PasswordResetRequest.create_request(
        user, token, ttl_minutes=RESET_TOKEN_TTL_MINUTES, channel=channel
    )
    return reset_request, token


def create_signup_verification_request(user: User, channel: str = "email") -> tuple[SignupVerificationRequest, str]:
    token = generate_signup_token()
    signup_request = SignupVerificationRequest.create_request(
        user, token, ttl_minutes=SIGNUP_TOKEN_TTL_MINUTES, channel=channel
    )
    return signup_request, token


def send_password_reset_email(user: User, token: str) -> None:
    subject = "GawaGo password reset code"
    message = (
        f"Hello {user.get_username()},\n\n"
        f"Your GawaGo password reset code is: {token}\n\n"
        f"This code expires in {RESET_TOKEN_TTL_MINUTES} minutes.\n"
        "If you did not request this, you can ignore this email."
    )
    send_mail(subject, message, getattr(settings, "DEFAULT_FROM_EMAIL", None), [user.email], fail_silently=False)


def send_signup_verification_email(user: User, token: str) -> None:
    subject = "GawaGo account verification code"
    message = (
        f"Hello {user.get_username()},\n\n"
        f"Your GawaGo account verification code is: {token}\n\n"
        f"This code expires in {SIGNUP_TOKEN_TTL_MINUTES} minutes.\n"
        "Enter this code before logging in to activate your account."
    )
    send_mail(subject, message, getattr(settings, "DEFAULT_FROM_EMAIL", None), [user.email], fail_silently=False)


def accounts_for_phone(phone) -> list[User]:
    """Active accounts whose profile number is this Philippine mobile number,
    in any stored spelling. Numbers aren't unique, so this can be several."""
    from apps.common.sms import phone_to_e164

    wanted = phone_to_e164(phone)
    if not wanted:
        return []
    candidates = UserProfile.objects.select_related("user").filter(
        phone__contains=wanted[-4:], user__is_active=True
    )
    return [profile.user for profile in candidates if phone_to_e164(profile.phone) == wanted]


def validate_latest_reset_request(user: User, token: str) -> PasswordResetRequest | None:
    """The live reset code of this one account, if `token` is it. Found by the
    account, never by an email address or a phone number: those can be
    shared, and a code must only ever reset the account it was issued for."""
    reset_request = PasswordResetRequest.objects.filter(user=user).order_by("-created_at").first()
    if not reset_request:
        return None
    if reset_request.is_expired or reset_request.is_used:
        return None
    # A 6-digit code must not survive enough guesses to be brute-forced; the
    # user requests a fresh code after this.
    if reset_request.attempts >= MAX_RESET_ATTEMPTS:
        return None
    if not reset_request.verify_token(token):
        PasswordResetRequest.objects.filter(pk=reset_request.pk).update(attempts=F("attempts") + 1)
        return None
    return reset_request
