"""Counter offers (panel feedback, 2026-12-07): a worker proposes a different
rate and/or start date on their application or an invitation, and the
household accepts or declines.

Accepting records the agreed terms on the application (``agreed_rate``,
``agreed_start_date``); it never edits the job, so other applicants still see
the posted terms, and it never hires anyone: the household still hires (or the
worker still accepts the hire request) as before. Only the worker counters,
and one offer is open at a time -- a new one replaces the last.
"""

from decimal import Decimal, InvalidOperation

from django.db import transaction
from django.utils import timezone

from apps.common.sanitize import sanitize_text
from apps.jobs.models import CounterOffer, JobApplication, JobPosting
from apps.jobs.services import get_user_display_name, job_has_lapsed
from apps.notifications.models import Notification
from apps.notifications.services import create_notification

MAX_MESSAGE_LENGTH = 300
MAX_RATE = Decimal("9999999.99")
OPEN_APPLICATION_STATUSES = (JobApplication.STATUS_PENDING, JobApplication.STATUS_HIRE_REQUESTED)


class CounterOfferError(Exception):
    """Carries the sentence the person is shown."""


def pending_counter_offer(application):
    return application.counter_offers.filter(status=CounterOffer.STATUS_PENDING).first()


def can_counter_offer(application) -> bool:
    job = application.job
    return bool(
        application.status in OPEN_APPLICATION_STATUSES
        and job.status == JobPosting.STATUS_OPEN
        and not job_has_lapsed(job)
    )


def _money(value):
    return f"PHP {value:,.2f}"


def _describe(offer, job):
    parts = []
    if offer.proposed_rate is not None:
        parts.append(f"{_money(offer.proposed_rate)} {job.get_rate_type_display().lower()}")
    if offer.proposed_start_date is not None:
        parts.append(f"starting {offer.proposed_start_date:%B} {offer.proposed_start_date.day}, {offer.proposed_start_date.year}")
    return " and ".join(parts)


def propose_counter_offer(application, worker, rate=None, start_date=None, message=""):
    """The worker proposes different terms. Raises ``PermissionError`` for
    anyone but the application's worker and ``CounterOfferError`` with the
    reason otherwise."""
    if application.worker_id != worker.id:
        raise PermissionError("Only the worker on this application can propose different terms.")
    job = application.job
    if not can_counter_offer(application):
        raise CounterOfferError("Different terms can only be proposed while the job is open and you haven't been hired.")
    parsed_rate = None
    if rate not in (None, ""):
        try:
            parsed_rate = Decimal(str(rate)).quantize(Decimal("0.01"))
        except (InvalidOperation, ValueError):
            raise CounterOfferError("Enter the rate as a number.")
        if parsed_rate < 1:
            raise CounterOfferError("Enter a rate of at least PHP 1.00.")
        if parsed_rate > MAX_RATE:
            raise CounterOfferError("That rate is too high.")
        if parsed_rate == job.service_rate:
            parsed_rate = None
    if start_date == job.job_start_date:
        start_date = None
    if start_date is not None:
        if start_date < timezone.localdate():
            raise CounterOfferError("Choose today or a later start date.")
        if job.job_end_date and start_date > job.job_end_date:
            raise CounterOfferError(
                f"The job ends on {job.job_end_date:%B} {job.job_end_date.day}, so it can't start after that."
            )
    if parsed_rate is None and start_date is None:
        raise CounterOfferError("Propose a different rate or start date from the job's.")
    message = sanitize_text((message or "").strip())
    if len(message) > MAX_MESSAGE_LENGTH:
        raise CounterOfferError(f"Keep the message to {MAX_MESSAGE_LENGTH} characters or fewer.")

    with transaction.atomic():
        application.counter_offers.filter(status=CounterOffer.STATUS_PENDING).update(
            status=CounterOffer.STATUS_WITHDRAWN, decided_at=timezone.now()
        )
        offer = CounterOffer.objects.create(
            application=application, proposed_rate=parsed_rate, proposed_start_date=start_date, message=message
        )
    create_notification(
        recipient=job.household,
        notification_type=Notification.TYPE_APPLICATION,
        title="Counter offer received",
        message=(
            f"{get_user_display_name(worker)} proposed {_describe(offer, job)} for {job.title}"
            + (f': "{message}"' if message else "")
            + ". Accept or decline it."
        ),
        actor=worker,
        related_job_id=job.id,
        related_application_id=application.id,
        action_type=Notification.ACTION_JOB_DETAIL,
        action_url=f"/household/jobs/{job.id}",
        requires_action=True,
    )
    return offer


def decide_counter_offer(offer, household, decision):
    """The job's household accepts or declines the pending offer."""
    application = offer.application
    job = application.job
    if job.household_id != household.id:
        raise PermissionError("Only the household that posted this job can answer a counter offer.")
    if decision not in ("accept", "decline"):
        raise CounterOfferError("Choose accept or decline.")
    with transaction.atomic():
        locked = CounterOffer.objects.select_for_update().get(pk=offer.pk)
        if locked.status != CounterOffer.STATUS_PENDING:
            raise CounterOfferError("This counter offer was already answered or withdrawn.")
        if application.status not in OPEN_APPLICATION_STATUSES:
            raise CounterOfferError("This application is no longer open, so the offer can't be answered.")
        locked.status = CounterOffer.STATUS_ACCEPTED if decision == "accept" else CounterOffer.STATUS_DECLINED
        locked.decided_at = timezone.now()
        locked.save(update_fields=["status", "decided_at"])
        if decision == "accept":
            if locked.proposed_rate is not None:
                application.agreed_rate = locked.proposed_rate
            if locked.proposed_start_date is not None:
                application.agreed_start_date = locked.proposed_start_date
            application.save(update_fields=["agreed_rate", "agreed_start_date", "updated_at"])
    accepted = decision == "accept"
    create_notification(
        recipient=application.worker,
        notification_type=Notification.TYPE_ACCEPTED if accepted else Notification.TYPE_REJECTION,
        title="Counter offer accepted" if accepted else "Counter offer declined",
        message=(
            f"{get_user_display_name(household)} accepted {_describe(locked, job)} for {job.title}."
            + (" They still need to hire you." if application.status == JobApplication.STATUS_PENDING else "")
            if accepted
            else f"{get_user_display_name(household)} declined your proposed terms for {job.title}. "
            "The job's original terms still stand."
        ),
        actor=household,
        related_job_id=job.id,
        related_application_id=application.id,
        action_type=Notification.ACTION_JOB_DETAIL,
        action_url=f"/worker/jobs/{job.id}",
    )
    locked.refresh_from_db()
    return locked
