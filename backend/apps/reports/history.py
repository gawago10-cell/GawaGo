"""A person's own job history as a downloadable record (panel feedback,
2026-12-07): a worker's history of the jobs they were hired for, and an
employer's record of the jobs they posted and who they hired. CSV for
spreadsheets, PDF for a printable copy.

It reads what the app already records; GawaGo does not process payments, so
the "Rate" column is the job's agreed rate, not money received.
"""

import io

from django.utils import timezone

from apps.accounts.models import UserProfile
from apps.common.skills import canonical_skill_label
from apps.jobs.models import JobApplication, JobPosting
from apps.jobs.statuses import get_job_stage, get_stage_label
from apps.reports.services import _csv_safe
from apps.reviews.models import Review

WORKER_COLUMNS = ["Job", "Household", "Skill", "Start date", "End date", "Status", "Rate", "Rating received"]
HOUSEHOLD_COLUMNS = ["Job", "Worker hired", "Skill", "Start date", "End date", "Status", "Rate", "Rating given"]


def _rate_text(job):
    return f"PHP {job.service_rate:,.2f} {job.get_rate_type_display().lower()}"


def _date_text(value):
    return value.isoformat() if value else ""


def _person(user):
    return user.get_full_name() or user.username


def _rating_text(review):
    return f"{review.rating:g} / 5" if review is not None else ""


def build_history(user, start=None, end=None):
    """The signed-in user's own record, newest first. ``start``/``end`` are
    optional bounds on the job's start date."""
    profile = getattr(user, "profile", None)
    is_household = bool(profile and profile.role == UserProfile.ROLE_HOUSEHOLD)
    rows = []
    if is_household:
        jobs = JobPosting.objects.filter(household=user).prefetch_related("applications__worker")
        for job in jobs:
            if start and job.job_start_date and job.job_start_date < start:
                continue
            if end and job.job_start_date and job.job_start_date > end:
                continue
            hired = [
                app
                for app in job.applications.all()
                if app.status in (JobApplication.STATUS_HIRED, JobApplication.STATUS_COMPLETED)
            ]
            workers = ", ".join(_person(app.worker) for app in hired) or "Nobody hired"
            given = Review.objects.filter(job=job, author=user, is_system_generated=False).first()
            rows.append(
                (
                    job.job_start_date or job.created_at.date(),
                    [
                        job.title,
                        workers,
                        canonical_skill_label(job.required_skill or job.job_type) or "",
                        _date_text(job.job_start_date),
                        _date_text(job.job_end_date),
                        get_stage_label(get_job_stage(job.status, job=job)),
                        _rate_text(job),
                        _rating_text(given),
                    ],
                )
            )
        title = "Employer record"
        columns = HOUSEHOLD_COLUMNS
        scope = "household"
    else:
        applications = JobApplication.objects.filter(
            worker=user,
            status__in=[JobApplication.STATUS_HIRED, JobApplication.STATUS_COMPLETED],
        ).select_related("job", "job__household")
        for application in applications:
            job = application.job
            if start and job.job_start_date and job.job_start_date < start:
                continue
            if end and job.job_start_date and job.job_start_date > end:
                continue
            received = Review.objects.filter(job=job, target=user, is_system_generated=False).first()
            rows.append(
                (
                    job.job_start_date or application.applied_at.date(),
                    [
                        job.title,
                        _person(job.household),
                        canonical_skill_label(job.required_skill or job.job_type) or "",
                        _date_text(job.job_start_date),
                        _date_text(job.job_end_date),
                        get_stage_label(get_job_stage(job.status, job=job)),
                        _rate_text(job),
                        _rating_text(received),
                    ],
                )
            )
        title = "Job history"
        columns = WORKER_COLUMNS
        scope = "worker"
    rows.sort(key=lambda item: item[0], reverse=True)
    return {
        "scope": scope,
        "title": title,
        "owner": _person(user),
        "generated_on": timezone.localdate().isoformat(),
        "start": _date_text(start),
        "end": _date_text(end),
        "columns": columns,
        "rows": [row for _date, row in rows],
    }


def history_to_csv_rows(record):
    rows = [[record["title"], record["owner"]], ["Generated on", record["generated_on"]]]
    if record["start"] or record["end"]:
        rows.append(["Jobs starting", f"{record['start'] or 'the beginning'} to {record['end'] or 'today'}"])
    rows.append([])
    rows.append(list(record["columns"]))
    rows.extend(list(row) for row in record["rows"])
    return [[_csv_safe(cell) for cell in row] for row in rows]


def _latin1(text):
    """The PDF's built-in fonts hold Latin-1 only; anything else becomes ?."""
    return str(text).encode("latin-1", "replace").decode("latin-1")


def history_to_pdf(record):
    """A printable PDF of the record, as bytes."""
    from fpdf import FPDF

    pdf = FPDF(orientation="L", unit="mm", format="A4")
    pdf.set_auto_page_break(auto=True, margin=15)
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.cell(0, 9, _latin1(f"GawaGo - {record['title']}"), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "", 10)
    pdf.cell(0, 6, _latin1(f"{record['owner']}  |  Generated {record['generated_on']}"), new_x="LMARGIN", new_y="NEXT")
    if record["start"] or record["end"]:
        pdf.cell(
            0,
            6,
            _latin1(f"Jobs starting {record['start'] or 'from the beginning'} to {record['end'] or 'today'}"),
            new_x="LMARGIN",
            new_y="NEXT",
        )
    pdf.cell(
        0,
        6,
        "Rates are the agreed job rates. GawaGo does not process payments.",
        new_x="LMARGIN",
        new_y="NEXT",
    )
    pdf.ln(3)

    widths = [55, 45, 30, 24, 24, 28, 40, 26]
    pdf.set_font("Helvetica", "B", 9)
    pdf.set_fill_color(230, 238, 224)
    for width, column in zip(widths, record["columns"]):
        pdf.cell(width, 8, _latin1(column), border=1, fill=True)
    pdf.ln()
    pdf.set_font("Helvetica", "", 8.5)
    if not record["rows"]:
        pdf.cell(sum(widths), 8, "No jobs yet.", border=1)
        pdf.ln()
    for row in record["rows"]:
        for width, cell in zip(widths, row):
            text = _latin1(cell)
            # One line per cell: trim to what fits instead of overflowing.
            while text and pdf.get_string_width(text) > width - 2:
                text = text[:-1]
            pdf.cell(width, 7, text, border=1)
        pdf.ln()
    output = io.BytesIO()
    pdf.output(output)
    return output.getvalue()
