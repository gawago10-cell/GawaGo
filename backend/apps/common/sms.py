"""Text messages (SMS) through SMS Gate, https://sms-gate.app.

An Android phone running the SMS Gate app in Cloud Server mode sends each
message from its own SIM; this module asks it to over HTTPS:

    POST https://api.sms-gate.app/3rdparty/v1/messages   (HTTP Basic auth)
    {"textMessage": {"text": "..."}, "phoneNumbers": ["+639171234567"]}

SMS is on only when SMSGATE_USERNAME and SMSGATE_PASSWORD are set. For
notifications it is an extra channel next to email, never the only one: a
phone that is off or out of load must not stop anyone hearing about a hire,
so every notification caller treats a failed text as "the email still went".
The exception is a sign-up or password-reset code: the person picks email or
text, the code goes through that one channel only (apps/accounts/otp.py), and
a failed text is reported so they can pick email instead.

Who gets texted (AGENTS.md III.A): the sign-up and password-reset codes when
the person chose text, and the notifications in SMS_NOTIFICATION_TYPES plus a
few account notices that opt in (suspension, restore, password or contact
change). Never job-match alerts, reviews, reminders to review, or admin
alerts (admins: email only).

Demo accounts (emails starting gawago10+demo) are never texted: their phone
numbers are made up, and a made-up 09xx number can belong to a real person.
"""

import base64
import json
import logging
from urllib import error, request

from django.conf import settings

logger = logging.getLogger(__name__)

# Every demo alias of the project inbox, whatever follows "demo": the seeded
# set uses "gawago10+demo.<username>@gmail.com", while the batch imported on
# 2026-12-04 uses "gawago10+demo50.<username>@gmail.com". With the dot in the
# prefix the second batch missed the guard, and their made-up 0917 000 00xx
# numbers would have been texted for real (2026-12-04).
DEMO_EMAIL_PREFIX = "gawago10+demo"
# One SMS is 160 characters; a few joined parts are fine, an essay is not.
MAX_TEXT_LENGTH = 300
# How this backend introduces itself to the gateway. See send_sms.
USER_AGENT = "GawaGo/1.0"


class SMSError(Exception):
    """The gateway refused the message or couldn't be reached."""


def sms_enabled() -> bool:
    return bool(getattr(settings, "SMSGATE_USERNAME", "") and getattr(settings, "SMSGATE_PASSWORD", ""))


def phone_to_e164(phone) -> str:
    """A Philippine mobile number as +639XXXXXXXXX, or "" when it isn't one.
    Profiles store the ten digits after +63 ("9171234567"); older rows may
    carry a 0, +63 or spaces."""
    from apps.accounts.banned import normalize_phone

    digits = normalize_phone(phone)  # 09XXXXXXXXX for a valid mobile number
    if len(digits) == 11 and digits.startswith("09"):
        return "+63" + digits[1:]
    return ""


def mask_phone(e164: str) -> str:
    """+639171234567 -> "+63 9•• ••• 4567", for "we texted it to ..." lines."""
    if not e164 or len(e164) < 8:
        return ""
    return f"+63 {e164[3]}•• ••• {e164[-4:]}"


def mask_phone_local(e164: str) -> str:
    """+639991234561 -> "0999****1": the form people write their own number
    in, with only the network prefix and the last digit left. The API never
    sends a whole number (AGENTS.md III.A)."""
    digits = "0" + e164[3:] if str(e164 or "").startswith("+63") else ""
    if len(digits) != 11:
        return ""
    return f"{digits[:4]}****{digits[-1]}"


def mask_email(email: str) -> str:
    """"johnjose@gmail.com" -> "jo***@gmail.com". The domain stays so people
    can tell their addresses apart; a short name shows one letter, not two,
    so the mask never gives most of it away."""
    local, _, domain = str(email or "").strip().rpartition("@")
    if not local or not domain:
        return ""
    shown = 1 if len(local) <= 3 else 2
    return f"{local[:shown]}***@{domain}"


def is_demo_account(user) -> bool:
    return str(getattr(user, "email", "") or "").lower().startswith(DEMO_EMAIL_PREFIX)


def phone_for_user(user) -> str:
    """The number to text this account at, or "" when it must not be texted."""
    if user is None or is_demo_account(user):
        return ""
    profile = getattr(user, "profile", None)
    return phone_to_e164(getattr(profile, "phone", "")) if profile else ""


def _fit(text: str) -> str:
    text = " ".join(str(text or "").split())
    return text if len(text) <= MAX_TEXT_LENGTH else text[: MAX_TEXT_LENGTH - 1].rstrip() + "…"


def send_sms(phone: str, text: str) -> str:
    """Send one text now. Returns the gateway's message id; raises SMSError.
    `phone` must already be +63..., e.g. from phone_to_e164()."""
    if not sms_enabled():
        raise SMSError("SMS is not set up (SMSGATE_USERNAME / SMSGATE_PASSWORD).")
    if not phone:
        raise SMSError("No valid mobile number.")
    body = json.dumps({"textMessage": {"text": _fit(text)}, "phoneNumbers": [phone]}).encode("utf-8")
    credentials = f"{settings.SMSGATE_USERNAME}:{settings.SMSGATE_PASSWORD}".encode("utf-8")
    req = request.Request(
        settings.SMSGATE_URL,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Authorization": "Basic " + base64.b64encode(credentials).decode("ascii"),
            # Without this urllib introduces itself as "Python-urllib/3.x",
            # which Cloudflare in front of api.sms-gate.app refuses with
            # "Error 1010: Access denied" -- every text failed with a 403
            # until the name was set (2026-12-04). It names the app only:
            # no account, deployment or personal detail goes to the gateway.
            "User-Agent": USER_AGENT,
        },
    )
    try:
        with request.urlopen(req, timeout=getattr(settings, "SMSGATE_TIMEOUT", 10)) as response:
            raw = response.read()
    except error.HTTPError as exc:
        detail = ""
        try:
            detail = exc.read().decode("utf-8", "replace")[:200]
        except Exception:
            pass
        if exc.code == 401:
            raise SMSError("The SMS gateway refused the username or password.") from exc
        raise SMSError(f"The SMS gateway answered {exc.code}. {detail}".strip()) from exc
    except (error.URLError, TimeoutError, OSError) as exc:
        raise SMSError(f"The SMS gateway couldn't be reached ({exc}).") from exc
    try:
        return str(json.loads(raw or b"{}").get("id", ""))
    except (ValueError, AttributeError):
        return ""


def text_user(user, text: str) -> str:
    """Text an account if SMS is on and it has a usable number. Returns the
    masked number it went to, or "" -- never raises."""
    if not sms_enabled():
        return ""
    phone = phone_for_user(user)
    if not phone:
        return ""
    try:
        send_sms(phone, text)
    except SMSError:
        logger.warning("SMS to user %s failed", getattr(user, "pk", None), exc_info=True)
        return ""
    return mask_phone(phone)


def send_notification_texts(notification_ids) -> None:
    """Background task: text the recipients of already-saved notifications."""
    from apps.notifications.models import Notification

    for notification in Notification.objects.select_related("recipient__profile").filter(id__in=notification_ids):
        text_user(notification.recipient, f"GawaGo: {notification.title}. {notification.message}")
