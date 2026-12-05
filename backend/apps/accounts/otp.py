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


def find_pending_signup_account(identifier) -> User | None:
    """The account still waiting for its sign-up code that an email or
    username names. Only accounts the sign-up flow itself marked as waiting
    qualify: another inactive account, say a deactivated admin's, must never
    be switched on by a code."""
    ident = str(identifier or "").strip()
    if not ident:
        return None
    waiting = User.objects.filter(is_active=False, verification_request__verified_at__isnull=True)
    user = waiting.filter(email__iexact=ident).first() if "@" in ident else None
    return user or waiting.filter(username__iexact=ident).first()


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


def channel_options(user: User) -> list[dict]:
    """The ways this account can be sent a code, masked: its own email, and
    its own mobile number when texting works. An option the account has
    nothing for is left out."""
    options = []
    email = (user.email or "").strip()
    if email:
        options.append({"channel": CHANNEL_EMAIL, "label": CHANNEL_LABELS[CHANNEL_EMAIL], "masked": mask_email(email)})
    if sms_enabled():
        phone = phone_for_user(user)
        if phone:
            options.append({"channel": CHANNEL_SMS, "label": CHANNEL_LABELS[CHANNEL_SMS], "masked": mask_phone_local(phone)})
    return options


def account_summary(user: User, purpose: str) -> dict:
    """One account as a "Choose your account" row and the way-to-send cards."""
    options = channel_options(user)
    masked_email = mask_email(user.email)
    phone = phone_for_user(user) or phone_to_e164(getattr(getattr(user, "profile", None), "phone", ""))
    masked_phone = mask_phone_local(phone) if phone else ""
    label = role_label(user)
    hint = masked_email or masked_phone
    return {
        "account_ref": make_account_ref(user, purpose),
        "role": getattr(getattr(user, "profile", None), "role", ""),
        "label": label,
        "title": f"{label} - {hint}" if hint else label,
        "masked_email": masked_email,
        "masked_phone": masked_phone,
        "options": options,
    }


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
    options = channel_options(user)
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
