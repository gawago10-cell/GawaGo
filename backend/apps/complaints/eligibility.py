"""When a complaint about a job can be filed (panel feedback, 2026-12-07:
"shouldn't be able to complain before the job").

A complaint needs a real working relationship: the worker was hired for the
job, and the job has started. Before that there is nothing to complain about
yet, and a pending applicant could otherwise report a household they had never
worked for. A worker who was hired and then backed out, or whose job was
cancelled, can still be named, since the hire did happen.
"""

from django.utils import timezone

from apps.jobs.models import JobApplication, JobStatusEvent

HIRED_STATUSES = (JobApplication.STATUS_HIRED, JobApplication.STATUS_COMPLETED)


def worker_was_hired(job, worker_id):
    """True when this worker is, or ever was, hired for the job."""
    if JobApplication.objects.filter(job=job, worker_id=worker_id, status__in=HIRED_STATUSES).exists():
        return True
    return JobStatusEvent.objects.filter(
        job=job,
        application__worker_id=worker_id,
        entity=JobStatusEvent.ENTITY_APPLICATION,
        to_status=JobApplication.STATUS_HIRED,
    ).exists()


def job_has_started(job, today=None):
    today = today or timezone.localdate()
    return not job.job_start_date or job.job_start_date <= today


def complaint_block_reason(job, worker_id, today=None):
    """"" when a complaint about this job and worker may be filed, otherwise
    the sentence the filer is shown."""
    if not worker_was_hired(job, worker_id):
        return "A complaint can only be filed about a worker who was hired for the job."
    if not job_has_started(job, today):
        start = job.job_start_date
        return (
            f"This job starts on {start:%b} {start.day}, {start.year}. "
            "A complaint can be filed once the job has started."
        )
    return ""
