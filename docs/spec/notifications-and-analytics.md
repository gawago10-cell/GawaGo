# Notifications and Analytics (spec III, IV)

Part of the GawaGo spec; [AGENTS.md](../../AGENTS.md) has the rules most changes need and the section index.

## III. Communication and Notification System

### A. Notification and Alerts
- In-system notifications, each mirrored by an automated email, cover: job application submitted, application hired, application rejected, job completion, rating/review submitted, verification status change, review reminders, account activity, and admin alerts.
- The mirrored emails go out in the background once the change is saved (`transaction.on_commit` + `enqueue`), the same way admin alerts and match alerts do, so a household cancelling a job with many applicants isn't kept waiting and no email goes out for an action that rolled back (second scan, 2026-11-01).
- Admin alerts tell administrators that something is waiting in a review queue: every active admin is alerted when a verification request or a certificate is submitted, and only superadmins are alerted when a report is filed (the alert names no one, keeping the report confidential). Admin dashboards have no notification inbox, so admins receive these through the mirrored email; the queues themselves show what is pending.
- A separate, email-less notification alerts a worker when a newly posted job scores above the Smart Matching threshold (see I.C), so a strong match reaches the worker without them having to check manually.
- Notifications carry read/unread state and, where relevant, an action link back to the job, hire request, or review that triggered them. They name people by display name, not login username (fourth scan, 2026-11-01). An update on a complaint names its job and opens My Complaints, where its resolution is (`action_type` `complaint`), and an administrator who acted on a worker's or household's account or documents is not named to them (`actor` and `actor_username` are empty; mobile worker audit, 2026-11-23).
- A household is told when a worker withdraws an application or backs out of a hire (with the worker's reason), and is reminded once, the day after a hired job's last day, to mark it done or cancel it (fourth scan, 2026-11-01).
- **Text messages (SMS), added 2026-11-29.** When the backend has `SMSGATE_USERNAME` and `SMSGATE_PASSWORD`, messages also go by text through [SMS Gate](https://sms-gate.app): an Android phone running the SMS Gate app in Cloud Server mode sends them from its own SIM (`apps/common/sms.py`). SMS is an extra channel next to email, never the only one, so a gateway phone that is off never blocks anything (the one exception is a sign-up or reset code the person chose to receive by text, which always offers email as the alternative). What is texted:
  - the sign-up code and the password-reset code, **only when the person picks "Text message"** as where the code goes. These two are the exception to "never the only channel": a code is sent through exactly one channel, email or text, as chosen, and never to both. The options are the account's own email and mobile number, shown masked; the text option is hidden when SMS is off or the account has no number, and a failed send says so and offers the other channel. A reset can be started from an email, a username or a mobile number, and "Forgot your password?" on the login screen takes whatever was already typed there (web and app) and looks it up at once, so the person goes straight to "Which account?" or "Send the code to" without typing it again; if it matches more than one account (a Worker and a Household on one email, or accounts sharing a number) the person picks "Which account?" first, and only that account is sent a code. A lookup that matches nothing gets the same neutral answer as one that does. A code lasts 5 minutes (shown as a live "Expires in 5:00"), allows 5 wrong tries, and a new one waits 30 seconds ("Resend in 0:30") and replaces the old. A right code earns a reset token that alone can set the password for that one account, and the other account on the email is left alone and told so on screen. While an email is shared by a Worker and a Household account, a sign-up code can be texted only to the number the other account already has, so a stranger can't confirm an account on someone else's email with their own phone (any other number gets the email option only);
  - notifications of type application, accepted, hiring, rejection, completion and verification, plus account notices that opt in: suspension, restore, password changed, contact details changed;
  - a **text blast** a superadmin writes by hand (Admin Management > Text Messages), to the Workers and Households they pick or filter, with `{name}` filled in per person. Demo, suspended, staff and number-less accounts are left out and one number gets one text. It is queued and sent one text at a time in the background, each recipient is tracked (queued, sent, failed), failed ones can be retried, and every blast and retry is written to the Audit Log. Web only; the app has no Text Messages screen;
  - never job-match alerts, reviews, review reminders, complaint updates or admin alerts (admins stay email-only).

  Demo accounts (emails starting `gawago10+demo`, whatever follows: `demo.`, `demo50.`) are never texted, since their made-up numbers could belong to real people. The superadmin's Admin Management > Text Messages screen is the Text blast; its test-text card was removed on 2026-12-05 once texting was confirmed working. The Text blast list shows every Worker and Household account, and the ones that can't be texted (demo, suspended, no usable mobile number, or a number already listed for someone else) are greyed out with the reason and can't be ticked.

  The sign-up and password-reset screens (web and mobile) no longer guess whether texts are on: the backend lists the text option for an account only when SMS is set up and the account has a mobile number, and after sending, `sent_to` (masked) says where the code went (2026-12-05). The public `GET /api/common/sms-status/`, which answers only `{"enabled": true|false}`, stays for other screens.

## IV. Employment Analytics and Monitoring

### A. Dashboard and Reports
- The admin dashboard shows "Jobs Posted vs. Workers Hired (Monthly)" for the last six months: jobs posted, workers hired, jobs completed and jobs cancelled per month (`enhancedAnalytics.monthlyHiring`, panel feedback 2026-12-07).
- Employment activity dashboard with real-time counts of:
  - Total job postings
  - Active applications
  - Completed services
  - Cancelled requests
  - Ongoing matches
- Hiring performance metrics:
  - Hiring success rate (share of applications resulting in a hire)
  - Job match rate (share of jobs successfully matched)
  - Hired worker count and repeat-hire count
  - Application volume trend over time and monthly job posting volume, each charted
  - Job distribution by service type, charted
- Verification and trust metrics:
  - Verified users
  - Pending verifications
  - Reputation score distribution
- Geographic service distribution:
  - A barangay heat map with three measures: job demand, completed services, and complaints (the job's barangay, or the reported person's when the complaint names no job). Complaint counts reach a superadmin's dashboard only. Worker availability and pending verifications were dropped from it on 2026-11-05: the Verification Queue already shows what is waiting
  - One line chart of job requests against available workers in the 10 barangays with the most demand (`geographicAnalytics.demandVsSupply`), so a barangay short of workers shows where the job line runs above the worker line
- Service rate transparency summary:
  - Disclosed rates by job category, averaged separately for day, hourly and fixed rates and counted under catalog service names (a day rate and an hourly rate can't share an average; fourth scan, 2026-11-01)
  - Service rate trends (the average day rate offered on new per-day job posts each month; a month with no posts has no rate and is left as a gap, not plotted as PHP 0); named for service rates rather than "pricing", since workers are not products (panel review, 2026-10-31)
  - Purpose: support fair pricing and protect both workers and households from underpricing or overpricing
- Every chart and summary carries a one-line description under its title saying what it shows, on web and mobile.

### B. Admin Reports

- Separate from the admin dashboard above, administrators can pull a date-bounded, platform-wide activity report (accounts, employment, verification, and reputation totals), exportable as CSV. Its breakdowns by service type, barangay, month, and reputation tier were dropped on 2026-12-03; the dashboard's charts cover demand by service and barangay. This is admin-only — households and workers do not have an activity-report screen; `GET /api/reports/me/` exists on the backend but nothing in either client calls it.
- The completed-job value is estimated per job from its agreed rate: a day rate times its working days times the workers who did it, a fixed rate times those workers. Hourly jobs are counted (`completedHourlyJobs`) but not valued, since hours aren't recorded (fourth scan, 2026-11-01). GawaGo does not process payments, so these represent agreed rates for work that reached `Completed`, not a payment ledger.
- Dashboard versus reports: the dashboard answers "what is happening right now" with live counts and hiring performance; reports answer "what happened over this period" for one role, and are exportable. Metrics that are point-in-time counts belong on the dashboard, not the analytics charts.
