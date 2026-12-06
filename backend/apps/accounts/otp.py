"""One-time codes for confirming a new account and for resetting a password
(AGENTS.md III.A).

One request is one account, one code and one channel. The person types an
email, username or mobile number only to be *found*; nothing is sent until
they have picked one account (when a number is shared by several) and one
way to receive the code (email or text message). From then on the account is
carried by a signed `account_ref`, never by an email address or phone number:
those can be shared, so a code addressed by them could reach, or reset, the
wrong account.

The API never returns a whole email address or phone number, only the masks
made here.
"""

import logging
import math

from django.contrib.auth.models import User
from django.core import signing
from django.db import transaction
from django.db.models import F, Q
from django.utils import timezone

from apps.accounts.models import PasswordResetRequest, SignupVerificationRequest
from apps.accounts.services import (
    MAX_SIGNUP_CODE_ATTEMPTS,
    OTP_RESEND_COOLDOWN_SECONDS,
    OTP_TTL_MINUTES,
    accounts_for_phone,
    generate_reset_token,
    generate_signup_token,
    send_password_reset_email,
    send_signup_verification_email,
)
from apps.common.permissions import is_platform_admin, is_platform_superadmin
from apps.common.sms import (
    mask_email,
    mask_phone_local,
    phone_for_user,
    phone_to_e164,
    send_sms,
    sms_enabled,
)
from apps.common.support import support_sentence

logger = logging.getLogger(__name__)

PURPOSE_RESET = "reset"
PURPOSE_SIGNUP = "signup"
CHANNEL_EMAIL = "email"
CHANNEL_SMS = "sms"
CHANNELS = (CHANNEL_EMAIL, CHANNEL_SMS)

ACCOUNT_REF_SALT = "gawago.otp.account"
# How long a picked account stays usable without starting over. The code
# itself dies after OTP_TTL_MINUTES whatever this says.
ACCOUNT_REF_MAX_AGE_SECONDS = 60 * 60

CHANNEL_LABELS = {CHANNEL_EMAIL: "Email", CHANNEL_SMS: "Text message"}


class OtpError(Exception):
    """A refusal the view turns into a JSON error. `code` lets a client tell
    kinds apart; `extra` rides along (e.g. retry_after)."""

    def __init__(self, detail, *, code="", status=400, extra=None):
        super().__init__(detail)
        self.detail = detail
        self.code = code
        self.status = status
        self.extra = extra or {}

    def payload(self) -> dict:
        body = {"detail": self.detail}
        if self.code:
            body["code"] = self.code
        body.update(self.extra)
        return body


# --- finding the account -----------------------------------------------------


def find_accounts(identifier) -> list[User]:
    """Every account an email, username or mobile number could mean, nothing
    sent. An email or username names one account exactly. A mobile number can
    name several, since numbers aren't unique, and so can a username that
    happens to be spelled like someone's number or email, which is why those
    are all listed rather than the first taken."""
    ident = str(identifier or "").strip()
    if not ident:
        return []
    found = {user.pk: user for user in User.objects.filter(Q(username__iexact=ident) | Q(email__iexact=ident))}
    if phone_to_e164(ident):
        for user in accounts_for_phone(ident):
            found.setdefault(user.pk, user)
    return sorted(found.values(), key=lambda user: user.pk)


def find_pending_signup_accounts(identifier) -> list[User]:
    """The accounts still waiting for their sign-up code that an email or
    username names. An email can now name two (a Worker and a Household
    account signing up together), so this is a list and the person picks.
    Only accounts the sign-up flow itself marked as waiting qualify: another
    inactive account, say a deactivated admin's, must never be switched on by
    a code."""
    ident = str(identifier or "").strip()
    if not ident:
        return []
    waiting = User.objects.filter(is_active=False, verification_request__verified_at__isnull=True)
    found = {user.pk: user for user in waiting.filter(username__iexact=ident)}
    if "@" in ident:
        for user in waiting.filter(email__iexact=ident):
            found.setdefault(user.pk, user)
    return sorted(found.values(), key=lambda user: user.pk)


# --- signed account references -----------------------------------------------


def make_account_ref(user: User, purpose: str) -> str:
    return signing.dumps({"u": user.pk, "p": purpose}, salt=ACCOUNT_REF_SALT)


def load_account(account_ref, purpose: str) -> User:
    """The one account a reference was made for. A reference made for the
    other purpose, altered, or older than an hour is refused."""
    try:
        data = signing.loads(str(account_ref or ""), salt=ACCOUNT_REF_SALT, max_age=ACCOUNT_REF_MAX_AGE_SECONDS)
        if data.get("p") != purpose:
            raise signing.BadSignature("wrong purpose")
        return User.objects.get(pk=data["u"])
    except (signing.BadSignature, KeyError, TypeError, User.DoesNotExist):
        raise OtpError("This page timed out. Start again.", code="account_expired") from None


# --- what a person is shown --------------------------------------------------


def role_label(user: User) -> str:
    if is_platform_superadmin(user):
        return "Super admin"
    if is_platform_admin(user):
        return "Admin"
    profile = getattr(user, "profile", None)
    role = getattr(profile, "role", "")
    return {"household": "Household", "worker": "Worker"}.get(role, "Account")


def email_is_shared(user: User) -> bool:
    """Whether another account uses this account's email: the other half of a
    Worker/Household pair."""
    email = (user.email or "").strip()
    return bool(email) and User.objects.filter(email__iexact=email).exclude(pk=user.pk).exists()


def shares_number_with_every_other_account_on_email(user: User) -> bool:
    """True when each other account on this account's email has this account's
    mobile number: the same person's Worker and Household accounts. An account
    with no number, or a sibling with a different or no number (an admin's
    account has none), is not that."""
    mine = phone_for_user(user)
    if not mine:
        return False
    email = (user.email or "").strip()
    others = User.objects.filter(email__iexact=email).exclude(pk=user.pk).select_related("profile")
    return all(phone_to_e164(getattr(getattr(other, "profile", None), "phone", "")) == mine for other in others)


def sms_allowed_for_signup(user: User) -> bool:
    """Whether a sign-up code may be texted to this account's number.

    A new account that shares its email with another can be texted only when
    its number is the one the other account already has (2026-12-05). Otherwise
    anyone could open a second account on a stranger's address and confirm it
    with their own phone, and the stranger would then get that account's
    notices. With the same number, the code can only reach the person who
    already holds the other account."""
    return not email_is_shared(user) or shares_number_with_every_other_account_on_email(user)


def channel_options(user: User, purpose: str = PURPOSE_RESET) -> list[dict]:
    """The ways this account can be sent a code, masked: its own email, and
    its own mobile number when texting works. An option the account has
    nothing for is left out.

    A new account that shares its email with another can confirm by text only
    with the number the other account already has (sms_allowed_for_signup);
    otherwise by email."""
    options = []
    email = (user.email or "").strip()
    if email:
        options.append({"channel": CHANNEL_EMAIL, "label": CHANNEL_LABELS[CHANNEL_EMAIL], "masked": mask_email(email)})
    if sms_enabled() and (purpose != PURPOSE_SIGNUP or sms_allowed_for_signup(user)):
        phone = phone_for_user(user)
        if phone:
            options.append({"channel": CHANNEL_SMS, "label": CHANNEL_LABELS[CHANNEL_SMS], "masked": mask_phone_local(phone)})
    return options


def account_summary(user: User, purpose: str) -> dict:
    """One account as a "Which account?" card and its way-to-send cards:
    display name, @username and role, never a whole email or number."""
    options = channel_options(user, purpose)
    masked_email = mask_email(user.email)
    phone = phone_for_user(user) or phone_to_e164(getattr(getattr(user, "profile", None), "phone", ""))
    masked_phone = mask_phone_local(phone) if phone else ""
    label = role_label(user)
    hint = masked_email or masked_phone
    return {
        "account_ref": make_account_ref(user, purpose),
        "role": getattr(getattr(user, "profile", None), "role", ""),
        "label": label,
        "display_name": user.get_full_name() or user.username,
        "username": user.username,
        "title": f"{label} - {hint}" if hint else label,
        "masked_email": masked_email,
        "masked_phone": masked_phone,
        "options": options,
    }


def lookup_heading(identifier, users: list[User]) -> str:
    """The line over the "Which account?" cards: what the person typed, masked,
    and how many accounts use it."""
    ident = str(identifier or "").strip()
    count = len(users)
    if "@" in ident:
        what = mask_email(ident)
    elif phone_to_e164(ident):
        what = mask_phone_local(phone_to_e164(ident))
    else:
        what = ""
    if count > 1 and what:
        return f"{count} accounts use {what}. Pick the one you want to reset."
    if count > 1:
        return f"{count} accounts match. Pick the one you want to reset."
    return ""


def other_accounts_note(user: User) -> str:
    """After a reset: which sibling accounts it left alone, "Your Household
    account was not changed.", or "" when the account shares nothing."""
    ids = {u.pk for u in User.objects.filter(email__iexact=(user.email or "").strip()).exclude(pk=user.pk)} if (user.email or "").strip() else set()
    phone = phone_to_e164(getattr(getattr(user, "profile", None), "phone", ""))
    if phone:
        ids |= {u.pk for u in accounts_for_phone(phone) if u.pk != user.pk}
    others = list(User.objects.filter(pk__in=ids).select_related("profile").order_by("pk"))
    if not others:
        return ""
    mine = role_label(user)
    labels = []
    for other in others:
        label = role_label(other)
        labels.append(f"other {label}" if label == mine else label)
    labels = list(dict.fromkeys(labels))
    if len(labels) == 1:
        return f"Your {labels[0]} account was not changed."
    return f"Your {' and '.join(labels)} accounts were not changed."


# --- sending ---------------------------------------------------------------


def _latest_sent_at(user: User, purpose: str):
    if purpose == PURPOSE_RESET:
        row = PasswordResetRequest.objects.filter(user=user).order_by("-created_at").first()
        return row.created_at if row else None
    row = SignupVerificationRequest.objects.filter(user=user).first()
    return row.sent_at if row else None


def cooldown_remaining(user: User, purpose: str) -> int:
    """Whole seconds before another code may be asked for. It counts from the
    last code sent to this account for this purpose, on either channel, so
    switching channel is no way round the wait."""
    sent_at = _latest_sent_at(user, purpose)
    if sent_at is None:
        return 0
    elapsed = (timezone.now() - sent_at).total_seconds()
    return max(0, math.ceil(OTP_RESEND_COOLDOWN_SECONDS - elapsed))


def _deliver(user: User, purpose: str, channel: str, token: str) -> None:
    if channel == CHANNEL_EMAIL:
        if purpose == PURPOSE_RESET:
            send_password_reset_email(user, token)
        else:
            send_signup_verification_email(user, token)
        return
    phone = phone_for_user(user)
    if not phone:
        raise RuntimeError("This account has no number to text.")
    if purpose == PURPOSE_RESET:
        text = (
            f"Your GawaGo password reset code is {token}. It expires in {OTP_TTL_MINUTES} minutes. "
            "If you didn't ask for it, ignore this message."
        )
    else:
        text = (
            f"Your GawaGo sign-up code is {token}. It expires in {OTP_TTL_MINUTES} minutes. "
            "Don't share it with anyone."
        )
    send_sms(phone, text)


def _other_way(options: list[dict], channel: str) -> str:
    """" Try email instead." when the account has another way to get a code."""
    others = [option["channel"] for option in options if option["channel"] != channel]
    if not others:
        return ""
    return " Try a text message instead." if others[0] == CHANNEL_SMS else " Try email instead."


def send_code(user: User, purpose: str, channel: str) -> dict:
    """Send one fresh code to this account through `channel` only, and
    return what to tell the person. Older codes of the account for this
    purpose stop working the moment the new one is out. Nothing changes if
    the send fails: an old code still works and no wait is started, so a
    dead channel never costs the person their other one."""
    options = channel_options(user, purpose)
    chosen = next((option for option in options if option["channel"] == channel), None)
    if chosen is None:
        raise OtpError("That way of getting a code isn't available for this account.", code="channel_unavailable")

    wait = cooldown_remaining(user, purpose)
    if wait:
        raise OtpError(
            f"Please wait {wait} second{'s' if wait != 1 else ''} before asking for another code.",
            code="cooldown",
            extra={"retry_after": wait},
        )

    token = generate_reset_token() if purpose == PURPOSE_RESET else generate_signup_token()
    try:
        _deliver(user, purpose, channel, token)
    except Exception:
        # Any backend failure (SMTP refusal, Brevo rejecting the key, a
        # gateway phone with no SIM) is the same to the person: the code did
        # not go out. The reason is logged, never shown.
        logger.exception("%s code by %s to user %s could not be sent.", purpose, channel, user.pk)
        where = "text message" if channel == CHANNEL_SMS else "email"
        raise OtpError(
            f"We couldn't send the code by {where} right now.{_other_way(options, channel)}"
            + support_sentence("If it keeps failing, email"),
            code="send_failed",
            status=503,
        ) from None

    with transaction.atomic():
        if purpose == PURPOSE_RESET:
            # One live code per account: any earlier one dies here.
            PasswordResetRequest.objects.filter(user=user, used_at__isnull=True).delete()
            PasswordResetRequest.create_request(user, token, ttl_minutes=OTP_TTL_MINUTES, channel=channel)
        else:
            SignupVerificationRequest.create_request(user, token, ttl_minutes=OTP_TTL_MINUTES, channel=channel)

    masked = chosen["masked"]
    verb = "texted" if channel == CHANNEL_SMS else "emailed"
    return {
        "detail": f"We {verb} a 6-digit code to {masked}.",
        "channel": channel,
        "sent_to": masked,
        "resend_in": OTP_RESEND_COOLDOWN_SECONDS,
        "expires_in": OTP_TTL_MINUTES * 60,
        "options": options,
    }


# --- the token that follows a verified reset code ----------------------------

RESET_TOKEN_SALT = "gawago.otp.reset-token"
# Long enough to type a new password, short enough that a verified code can't
# sit around. Past this the person starts again.
RESET_TOKEN_MAX_AGE_SECONDS = 10 * 60


def make_reset_token(user: User, reset_request: PasswordResetRequest) -> str:
    """Proof that this account's reset code was entered correctly just now.
    It names the account and the one code row, and is worth nothing once that
    row is used or replaced."""
    return signing.dumps({"u": user.pk, "r": reset_request.pk}, salt=RESET_TOKEN_SALT)


def load_reset_token(token) -> tuple[User, PasswordResetRequest]:
    """The account and live code row a reset token was made for; OtpError if
    it is forged, too old, spent, or the code was replaced by a newer one."""
    try:
        data = signing.loads(str(token or ""), salt=RESET_TOKEN_SALT, max_age=RESET_TOKEN_MAX_AGE_SECONDS)
        reset_request = PasswordResetRequest.objects.select_related("user").get(
            pk=data["r"], user_id=data["u"], used_at__isnull=True
        )
    except (signing.BadSignature, KeyError, TypeError, PasswordResetRequest.DoesNotExist):
        raise OtpError("This page timed out. Ask for a new code.", code="reset_expired") from None
    return reset_request.user, reset_request


# --- checking a sign-up code ---------------------------------------------------


def verify_signup_code(user: User, token: str) -> SignupVerificationRequest:
    """The pending sign-up request of this account if `token` is its live
    code; raises OtpError otherwise. Wrong tries are counted on the code
    itself, and a new code starts the count again."""
    row = SignupVerificationRequest.objects.filter(user=user, verified_at__isnull=True).first()
    if row is None:
        raise OtpError("Invalid or expired verification code.", code="invalid_code")
    if row.sent_at is None:
        raise OtpError("No code has been sent yet. Choose where to send it first.", code="not_sent")
    if row.attempts >= MAX_SIGNUP_CODE_ATTEMPTS:
        raise OtpError("Too many wrong codes. Ask for a new code and use the newest one.", code="too_many_attempts")
    if not row.verify_token(str(token or "").strip()):
        SignupVerificationRequest.objects.filter(pk=row.pk).update(attempts=F("attempts") + 1)
        raise OtpError("Invalid or expired verification code.", code="invalid_code")
    return row


# --- accepting the terms after the code ---------------------------------------

TERMS_TOKEN_SALT = "gawago.otp.terms"
TERMS_TOKEN_MAX_AGE_SECONDS = 15 * 60


def make_terms_token(user: User, signup_request: SignupVerificationRequest, version: str) -> str:
    """Proof that this account's sign-up code was entered correctly just now.
    It names the account, the one code row and the terms version shown, so it
    is worth nothing once the account is confirmed or the code is replaced."""
    return signing.dumps({"u": user.pk, "r": signup_request.pk, "v": version}, salt=TERMS_TOKEN_SALT)


def load_terms_token(token) -> tuple[User, SignupVerificationRequest, str]:
    """The account, its still-unconfirmed code row and the terms version a
    token was made for; OtpError if it is forged, too old, spent, or the code
    was replaced by a newer one."""
    try:
        data = signing.loads(str(token or ""), salt=TERMS_TOKEN_SALT, max_age=TERMS_TOKEN_MAX_AGE_SECONDS)
        signup_request = SignupVerificationRequest.objects.select_related("user").get(
            pk=data["r"], user_id=data["u"], verified_at__isnull=True
        )
        version = str(data["v"])
    except (signing.BadSignature, KeyError, TypeError, SignupVerificationRequest.DoesNotExist):
        raise OtpError("This page timed out. Enter your code again.", code="terms_expired") from None
    return signup_request.user, signup_request, version
