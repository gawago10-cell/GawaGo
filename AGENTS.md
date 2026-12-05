# GawaGo

A responsive web app (React + Bootstrap 5) and a Flutter mobile app on one Django + PostgreSQL backend. It connects households in Tayabas City with domestic helpers and skilled workers: post a job, match, apply or invite, hire, complete, review, report.

## Rules most changes need

- **The backend decides; clients render.** Business logic lives in backend services so web and mobile behave the same. Application and job status words come from `apps/jobs/statuses.py` (`status_stage`/`status_label`); clients never word statuses themselves.
- **One matched-workers list, advisory.** The AI score is `0.7 × TF-IDF skill similarity + 0.3 × 1/(1 + km)`, the similarity being the best of the worker's skills against the job's, and runs both ways (jobs for a worker, workers for a job). The household's list (`?rank=ai`) carries Smart Matching's rules with that score in place of their road-distance step: matching skill first, then verified workers, then the AI score, then rating and rate. Skill ranks workers but never removes one: every worker inside the radius is listed ("All" lists every worker the job can reach), those whose skill doesn't fit last, marked "Different skill" and coloured yellow instead of green. The map's Match and Non-match toggles show or hide those pins; the list still shows everyone in range. Smart Matching's plain rule order (skill, verification, road distance, rating, rate) is still what ranks a job's applicants. A job's search radius (1, 2, 5, 10 km or unlimited; default 1 km) is a hard boundary for both, and is chosen on the matched-workers map, not in the Edit Job form. The household always makes the final choice.
- **Trust gates.** Approving a `common/verification-requests/` entry sets `profile.verification_status`, which gates posting, applying and hiring. Only the household marks a job done (`can_mark_done`), never before its start date, and reviews need a completed job. A household can't post a new job while a hired job of theirs is past its last day and not marked done, or a finished job's worker is unrated; the automatic 3.5 doesn't count (`posting_block`, `GET jobs/posting-status/`). A worker hired on a job can't apply, be invited or be hired for another job on any of its days, or for any job at all once a Full-Time job has started; every hold ends 3 days after the job's last day even if nobody marks it done (`worker_hold` in `apps/jobs/services.py`). The household can cancel a job until it is done (with a reason once someone is hired), and a worker can withdraw a pending application or back out of a hire, with a reason, before the job's first day. A job whose last day has passed takes no new applicants or hires (`job_has_lapsed`), and a job pays at least PHP 1. Every account starts with `verification_status` "pending"; screens show `verification_stage` (verified, pending_review, rejected, not_submitted) to tell sent documents from none. With metric ratings, the overall rating is their average. Workers list 1 to 3 skills from the shared catalog (`apps/common/skills.py`); `Other` opens a text box and is never saved as a skill.
- **Tayabas City only.** Every location is checked against the city boundary polygon (`apps/common/tayabas_boundary.py`, mirrored in `frontend/src/data/tayabasCityBoundary.js`). Workers and job sites need a map pin or GPS fix; nothing falls back to the town centre. Signed-out visitors see only a ~1 km approximate job pin, and a household's phone and email stay hidden until that worker is hired (`apps/jobs/privacy.py`).
- **Complaints are confidential.** Screens call them complaints (the code's `complaints` app); the admin "Reports" tab is the separate activity report. Only superadmins review complaints and suspend accounts. The person named is never notified. Status moves forward only: Submitted, Under Review, then Resolved or Closed, with a resolution the filer can read, which can't be emptied afterwards. A superadmin can send the person named a warning (wording only, never a word of the complaint) before suspending them. A suspension needs a reason; it closes the account's applications and invitations still waiting on a decision, and tells the other side of each hire that the job may not go ahead, never why (`release_suspended_account`). A permanent block records the account's email, phone, ID numbers and full name (`apps/accounts/banned.py`): a new signup or profile can't use the email or phone, a verification with the ID number is rejected on arrival, and a namesake is only flagged for the superadmin; the person is never told it is a ban.
- **Notifications.** Every notification except the job-match alert is mirrored by email; admins get their alerts by email only. With SMS Gate set up, the key notifications are also texted, never as the only channel and never to demo accounts (`apps/common/sms.py`, III.A). Sign-up and password-reset codes are the one exception: one request is one account and one code, sent only through the channel the person picks (their own email or their own number, shown masked), found by account and never by shared email or phone (`apps/accounts/otp.py`).
- **Lists.** Collection endpoints return 20 per page; clients follow `next`. The two matching endpoints return one unpaginated ranked list.
- **Reference data has one copy per layer** (66 barangays, the skill catalog, the city boundary). `apps/common/test_reference_data.py` fails when the web or mobile copy drifts from the backend's.
- **Background work runs after commit.** The job-match notification pass is queued with `transaction.on_commit` through `apps.common.background.enqueue()`, never inside the request.

## Stack and direction

- Frontend: HTML5, JavaScript (React), CSS with Bootstrap 5. Mobile: Flutter. Backend: Python Django. Database: PostgreSQL.
- One shared Django backend serves both clients; API endpoints and authentication are designed for web and mobile alike.

## Spec index

Code comments cite sections as "AGENTS.md II.D". Each section now lives in its own file:

| Section | Topic | File |
| --- | --- | --- |
| I.A | Job posting, application and job statuses | [docs/spec/jobs-and-matching.md](docs/spec/jobs-and-matching.md) |
| I.B | Smart Matching and the distance indicator | [docs/spec/jobs-and-matching.md](docs/spec/jobs-and-matching.md) |
| I.C | AI job recommendations (pull, push, household view, explainability) | [docs/spec/jobs-and-matching.md](docs/spec/jobs-and-matching.md) |
| II.A | Reviews, metric ratings, tiers, default 3.5 rating | [docs/spec/trust-and-reputation.md](docs/spec/trust-and-reputation.md) |
| II.B | Price transparency | [docs/spec/trust-and-reputation.md](docs/spec/trust-and-reputation.md) |
| II.C | Worker portfolio, certificates, identity verification | [docs/spec/trust-and-reputation.md](docs/spec/trust-and-reputation.md) |
| II.D | Reports and suspensions | [docs/spec/trust-and-reputation.md](docs/spec/trust-and-reputation.md) |
| III.A | Notifications and admin alerts | [docs/spec/notifications-and-analytics.md](docs/spec/notifications-and-analytics.md) |
| IV.A | Admin dashboard metrics | [docs/spec/notifications-and-analytics.md](docs/spec/notifications-and-analytics.md) |
| IV.B | Admin activity reports and CSV | [docs/spec/notifications-and-analytics.md](docs/spec/notifications-and-analytics.md) |
| V | Scope: worker types, skill catalog, Tayabas area, matching approach | [docs/spec/scope-and-terms.md](docs/spec/scope-and-terms.md) |
| Terms | Definition of terms | [docs/spec/scope-and-terms.md](docs/spec/scope-and-terms.md) |
| Implementation notes | Verification flow, pagination, location visibility and capture, reference data, background tasks | [docs/implementation-notes.md](docs/implementation-notes.md) |
