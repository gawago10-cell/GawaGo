"""Text blasts: a superadmin texts many accounts at once (Admin Management >
Text Messages).

Who can be texted, whatever the client sends: an active, non-suspended
Worker or Household account whose number is a real Philippine mobile number
and that isn't a demo account (`phone_for_user`). One text per number: accounts
that share a number are one recipient. The recipients are re-derived on the
server every time, never taken from the ids a client sent.

Nothing is sent inside the request. `create_blast` records the blast and one
row per recipient; `send_sms_blast` is a background task that texts the queued
rows one at a time with a pause between them (settings.SMS_BLAST_DELAY_SECONDS)
and hands the rest to a new task every SMS_BLAST_CHUNK_SIZE texts. Each row is
claimed with a conditional update before it is sent, so a task that runs twice
(django-q re-delivers one it thinks died) can't text anyone twice.
"""

import logging
import time
from datetime import timedelta

from django.conf import settings
from django.contrib.auth.models import User
from django.db import transaction
from django.db.models import Count, Q
from django.utils import timezone

from apps.accounts.models import UserProfile
from apps.common.audit import log_admin_action
from apps.common.background import enqueue
from apps.common.models import AdminActionLog, SmsBlast, SmsBlastRecipient
from apps.common.sms import MAX_TEXT_LENGTH, SMSError, is_demo_account, phone_for_user, phone_to_e164, send_sms

logger = logging.getLogger(__name__)

# Characters in one SMS; the screen counts against this and says how many
# texts a longer message becomes. MAX_TEXT_LENGTH (sms.py) is the hard cap.
SEGMENT_LENGTH = 160
# A row still "sending" after this long was cut off mid-send (the worker
# died): it is shown as failed, so a retry is offered. It may have gone out.
SENDING_STALE_AFTER = timedelta(minutes=10)
INTERRUPTED_NOTE = "Interrupted before the gateway answered. It may have been sent; check before retrying."

NAME_PLACEHOLDER = "{name}"


class BlastError(Exception):
    """A refusal the view turns into a 400."""


def format_phone(e164: str) -> str:
    """+639947276312 -> "0994 727 6312"."""
    digits = "0" + e164[3:] if e164.startswith("+63") else e164
    return f"{digits[:4]} {digits[4:7]} {digits[7:]}" if len(digits) == 11 else digits


def display_name(user: User) -> str:
    return user.get_full_name().strip() or user.username


def first_name(user: User) -> str:
    return (user.first_name or "").strip() or user.username


def render_text(template: str, user: User) -> str:
    return " ".join(str(template).replace(NAME_PLACEHOLDER, first_name(user)).split())


# --- who can be texted --------------------------------------------------------


def _profiles(role="", verified=None):
    """Active Worker and Household accounts matching the role and
    verification chips. Suspended ones are still here; candidates() drops them."""
    profiles = UserProfile.objects.filter(
        user__is_active=True,
        user__is_staff=False,
        role__in=[UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD],
    )
    if role in (UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD):
        profiles = profiles.filter(role=role)
    if verified is True:
        profiles = profiles.filter(verification_status="verified")
    elif verified is False:
        profiles = profiles.exclude(verification_status="verified")
    return profiles


def candidates(*, role="", verified=None, query="", ids=None) -> list[dict]:
    """Everyone a blast could text that matches the filters, one entry per
    number (the lowest account id keeps it), oldest account first."""
    profiles = _profiles(role, verified).not_suspended()
    if ids is not None:
        profiles = profiles.filter(user_id__in=ids)

    needle = str(query or "").strip().lower()
    digits = "".join(ch for ch in needle if ch.isdigit())
    seen = set()
    found = []
    for profile in profiles.select_related("user").order_by("user_id"):
        user = profile.user
        phone = phone_for_user(user)
        if not phone or phone in seen:
            continue
        name = display_name(user)
        if needle:
            by_name = needle in name.lower() or needle in user.username.lower()
            # Typed as 0917... or 917...: both are inside "0" + the ten digits.
            by_number = bool(digits) and digits in "0" + phone[3:]
            if not (by_name or by_number):
                continue
        seen.add(phone)
        found.append(
            {
                "id": user.pk,
                "user": user,
                "name": name,
                "first_name": first_name(user),
                "username": user.username,
                "role": profile.role,
                "verified": profile.verification_status == "verified",
                "phone": phone,
                "phone_display": format_phone(phone),
            }
        )
    return found


# Why a listed account can't be ticked. The list shows everyone so nobody
# seems to be missing; only candidates() is ever texted.
BLOCKED_SUSPENDED = "suspended"
BLOCKED_DEMO = "demo"
BLOCKED_NO_NUMBER = "no_number"
BLOCKED_SAME_NUMBER = "same_number"


def _matches(needle, digits, name, user, phone) -> bool:
    if not needle:
        return True
    by_name = needle in name.lower() or needle in user.username.lower()
    # Typed as 0917... or 917...: both are inside "0" + the ten digits.
    by_number = bool(digits) and bool(phone) and digits in "0" + phone[3:]
    return by_name or by_number


def people_list(*, role="", verified=None, query="") -> list[dict]:
    """What the Text blast screen lists: everyone who can be texted first, then
    the accounts that can't be, each with `blocked` (a code) and
    `blocked_label` saying why: suspended, a demo account (never texted), no
    usable mobile number, or a number already listed for someone else. The
    textable entries are exactly candidates() for the same filters."""
    profiles = _profiles(role, verified)
    textable_ids = set(profiles.not_suspended().values_list("user_id", flat=True))
    needle = str(query or "").strip().lower()
    digits = "".join(ch for ch in needle if ch.isdigit())

    owner = {}  # number -> name of the account that keeps it
    ready, blocked = [], []
    for profile in profiles.select_related("user").order_by("user_id"):
        user = profile.user
        name = display_name(user)
        number = phone_to_e164(getattr(profile, "phone", ""))
        if not _matches(needle, digits, name, user, number):
            continue
        entry = {
            "id": user.pk,
            "user": user,
            "name": name,
            "first_name": first_name(user),
            "username": user.username,
            "role": profile.role,
            "verified": profile.verification_status == "verified",
            "phone": number,
            "phone_display": "" if is_demo_account(user) else format_phone(number) if number else "",
            "blocked": "",
            "blocked_label": "",
        }
        reason = ""
        if user.pk not in textable_ids:
            reason, label = BLOCKED_SUSPENDED, "Suspended"
        elif is_demo_account(user):
            reason, label = BLOCKED_DEMO, "Demo account, never texted"
        elif not number:
            reason, label = BLOCKED_NO_NUMBER, "No mobile number"
        elif number in owner:
            reason, label = BLOCKED_SAME_NUMBER, f"Same number as {owner[number]}"
        else:
            owner[number] = name
        if reason:
            entry["blocked"], entry["blocked_label"] = reason, label
            blocked.append(entry)
        else:
            ready.append(entry)
    return ready + blocked


# --- making a blast -------------------------------------------------------------


def validate_message(message) -> str:
    text = str(message or "").strip()
    if not text:
        raise BlastError("Type the message to send.")
    return text


def create_blast(actor, message, recipients: list[dict]) -> SmsBlast:
    """Record a blast and queue its texts. `recipients` are entries from
    candidates(), already filtered by the caller."""
    message = validate_message(message)
    if not recipients:
        raise BlastError("Choose at least one person who can be texted.")
    limit = int(getattr(settings, "SMS_BLAST_MAX_RECIPIENTS", 500))
    if len(recipients) > limit:
        raise BlastError(f"A blast can text up to {limit} people. Narrow the list and send again.")

    rows = []
    too_long = []
    for entry in recipients:
        text = render_text(message, entry["user"])
        if len(text) > MAX_TEXT_LENGTH:
            too_long.append(entry["name"])
        rows.append((entry, text))
    if too_long:
        raise BlastError(
            f"The message is longer than {MAX_TEXT_LENGTH} characters once {NAME_PLACEHOLDER} is filled in "
            f"(for example for {too_long[0]}). Shorten it."
        )

    with transaction.atomic():
        blast = SmsBlast.objects.create(
            created_by=actor, created_by_username=getattr(actor, "username", ""), message=message
        )
        SmsBlastRecipient.objects.bulk_create(
            [
                SmsBlastRecipient(
                    blast=blast, user=entry["user"], name=entry["name"], role=entry["role"], phone=entry["phone"], text=text
                )
                for entry, text in rows
            ]
        )
        log_admin_action(
            actor,
            AdminActionLog.ACTION_SMS_BLAST_SENT,
            target_label=f"{len(rows)} recipient{'s' if len(rows) != 1 else ''}",
            target_type="sms_blast",
            target_id=blast.pk,
            detail=f"Sent to {len(rows)} recipient{'s' if len(rows) != 1 else ''}. Message: {message}",
        )
        transaction.on_commit(lambda: enqueue(send_sms_blast, blast.pk))
    return blast


def fail_stale_sending(blast: SmsBlast) -> int:
    """Rows stuck in "sending" past SENDING_STALE_AFTER become failed."""
    return SmsBlastRecipient.objects.filter(
        blast=blast, status=SmsBlastRecipient.STATUS_SENDING, updated_at__lt=timezone.now() - SENDING_STALE_AFTER
    ).update(status=SmsBlastRecipient.STATUS_FAILED, error=INTERRUPTED_NOTE)


def retry_failed(actor, blast: SmsBlast) -> int:
    """Queue every failed text of this blast again. Returns how many."""
    fail_stale_sending(blast)
    with transaction.atomic():
        count = SmsBlastRecipient.objects.filter(blast=blast, status=SmsBlastRecipient.STATUS_FAILED).update(
            status=SmsBlastRecipient.STATUS_QUEUED, error=""
        )
        if not count:
            raise BlastError("There are no failed texts to retry.")
        log_admin_action(
            actor,
            AdminActionLog.ACTION_SMS_BLAST_RETRIED,
            target_label=f"{count} text{'s' if count != 1 else ''}",
            target_type="sms_blast",
            target_id=blast.pk,
            detail=f"Retried {count} failed text{'s' if count != 1 else ''}. Message: {blast.message}",
        )
        transaction.on_commit(lambda: enqueue(send_sms_blast, blast.pk))
    return count


# --- sending --------------------------------------------------------------------


def send_sms_blast(blast_id) -> None:
    """Background task: text the queued recipients of one blast, one at a
    time. Plain ids only (see apps.common.background)."""
    chunk = max(1, int(getattr(settings, "SMS_BLAST_CHUNK_SIZE", 25)))
    delay = max(0.0, float(getattr(settings, "SMS_BLAST_DELAY_SECONDS", 2)))
    queued = SmsBlastRecipient.objects.filter(blast_id=blast_id, status=SmsBlastRecipient.STATUS_QUEUED)

    sent_this_run = 0
    for row_id in list(queued.order_by("id").values_list("id", flat=True)[:chunk]):
        # Claim the row; if another run got it first, leave it alone.
        claimed = SmsBlastRecipient.objects.filter(pk=row_id, status=SmsBlastRecipient.STATUS_QUEUED).update(
            status=SmsBlastRecipient.STATUS_SENDING
        )
        if not claimed:
            continue
        row = SmsBlastRecipient.objects.get(pk=row_id)
        try:
            send_sms(row.phone, row.text)
        except SMSError as exc:
            # The gateway's reason can name the phone's state ("no load"); the
            # superadmin who asked for the blast is the one who reads it.
            row.status, row.error = SmsBlastRecipient.STATUS_FAILED, str(exc)[:250]
            logger.warning("Text blast %s: text to recipient %s failed: %s", blast_id, row.pk, exc)
        except Exception as exc:  # never let one bad row stop the rest
            row.status, row.error = SmsBlastRecipient.STATUS_FAILED, f"Unexpected error: {exc}"[:250]
            logger.exception("Text blast %s: text to recipient %s failed", blast_id, row.pk)
        else:
            row.status, row.error, row.sent_at = SmsBlastRecipient.STATUS_SENT, "", timezone.now()
        row.save(update_fields=["status", "error", "sent_at", "updated_at"])
        sent_this_run += 1
        if delay:
            time.sleep(delay)

    # More left: a new task takes them, so this one stays short.
    if sent_this_run and queued.exists():
        enqueue(send_sms_blast, blast_id)


# --- reading --------------------------------------------------------------------


def blast_counts(blast_queryset):
    """The queryset annotated with total/sent/failed/pending counts, newest
    first (an aggregate query ignores the model's default ordering, so it is
    said again here)."""
    return blast_queryset.order_by("-created_at", "-id").annotate(
        total=Count("recipients"),
        sent=Count("recipients", filter=Q(recipients__status=SmsBlastRecipient.STATUS_SENT)),
        failed=Count("recipients", filter=Q(recipients__status=SmsBlastRecipient.STATUS_FAILED)),
        pending=Count(
            "recipients",
            filter=Q(recipients__status__in=[SmsBlastRecipient.STATUS_QUEUED, SmsBlastRecipient.STATUS_SENDING]),
        ),
    )
