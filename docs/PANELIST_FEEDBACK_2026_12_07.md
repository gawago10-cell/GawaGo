# Panelist Feedback, 2026-12-07 (Adviser: Ms. Borja)

Group: Dela Cruz, Coedy · Felonia, Margarette · Israel, John Joseph

Source: handwritten notes from the panel, transcribed. Status was checked against the code on 2026-12-13.

Legend: ✅ **DONE** built and tested · ❌ **PARTIAL** some of it exists · ❌ **TODO** not built · ❌ **PAPER** concerns the written document, not the code (for the team to revise).

## Summary

| Status | Count |
| --- | --- |
| ✅ DONE | 18 (R4 was already built before the defense) |
| ❌ PARTIAL | 0 |
| ❌ TODO | 0 |
| ❌ PAPER | 10 |

Total: 28 items (9 from Mr. Mesiera, 7 from Ms. Fontanilla, 12 from Mr. Regio).

## Mr. Mesiera

| # | Feedback | Status | Notes |
| --- | --- | --- | --- |
| M1 | Confirmation photo/video of job completion | ✅ DONE | Worker confirms with note, up to 5 photos, 1 video (10 MB); web + mobile; the video plays on both (the app uses `video_player`) |
| M2 | More comprehensive complaint/evidence system | ✅ DONE | Photos + 1 video, and proof can be added after filing; web + mobile |
| M3 | Downloadable reports for worker job history | ✅ DONE | CSV + PDF endpoint, web buttons, and the mobile My Jobs download (opens the phone's share sheet via `share_plus`) |
| M4 | Closed jobs, hired jobs, etc. on a monthly basis | ✅ DONE | Admin chart: posted, hired, completed, cancelled per month; web + mobile |
| M5 | Font mismatch | ❌ PAPER | Web and app already use the same two fonts |
| M6 | KPI of jobs posted vs. number employed | ✅ DONE | Same chart, posted vs. hired side by side |
| M7 | More holistic approach for confirmation | ✅ DONE | Covered by M1 and R6 |
| M8 | Downloadable PDF of employer record | ✅ DONE | PDF + CSV on web and mobile (household My Jobs), as M3 |
| M9 | Expand Ch. 4 and add citations | ❌ PAPER | |

## Ms. Fontanilla

| # | Feedback | Status | Notes |
| --- | --- | --- | --- |
| F1 | Date AND time for scheduling | ✅ DONE | Start and end time on a job; web + mobile |
| F2 | Counter offers | ✅ DONE | Worker proposes rate/start date; household accepts or declines; web + mobile |
| F3 | Video evidence option | ✅ DONE | Covered by M2 |
| F4 | Some citations are too old | ❌ PAPER | |
| F5 | Follow the format | ❌ PAPER | |
| F6 | Data Analysis Plan | ❌ PAPER | |
| F7 | Revise documentation | ❌ PAPER | |

## Mr. Regio

| # | Feedback | Status | Notes |
| --- | --- | --- | --- |
| R1 | Landing page tabs (people, offers, etc.) a little lacking | ✅ DONE | Header links + tabbed section (How it works, Households, Workers, Services, Trust); mobile has collapsible sections |
| R2 | List of qualifications/requirements | ✅ DONE | Requirements text on a job; web + mobile |
| R3 | Still accept/change an offer even if already employed | ✅ DONE | Counter offers (F2) cover changing an offer; the no-overlap rule for employed workers stays |
| R4 | Status as full-time and part-time | ✅ DONE | Schedule Type: One-Time, Part-Time, Full-Time |
| R5 | Shouldn't be able to complain before the job | ✅ DONE | Needs a hire and a started job |
| R6 | Two confirmations of job completion (worker and employer) | ✅ DONE | Worker confirms, household marks done (household can still close without it) |
| R7 | Reapply to the same cancelled job | ✅ DONE | "Post again" on a cancelled job, new dates; web + mobile |
| R8 | Admin notification for complaints | ✅ DONE | Badge count on the Complaints tab (web) and drawer (mobile) |
| R9 | Shorten the objectives | ❌ PAPER | |
| R10 | Paragraph composition too crowded | ❌ PAPER | |
| R11 | Sharpen the schema (blurry) | ❌ PAPER | |
| R12 | Lessen screenshots, use low-fidelity wireframes | ❌ PAPER | |

## Decisions and build order

Decided by the developer, since the panel's items overlap:

1. R5 No complaints before the job has really started (small, a pure rule).
2. R2 Qualifications/requirements on a job.
3. F1 Date and time for scheduling (start time and end time on a job).
4. R8 Admin in-dashboard alert for new complaints.
5. M4 and M6 Monthly closed/hired/completed counts and the jobs-posted-vs-employed KPI.
6. M1, M7, R6 Completion proof and two confirmations. Design: the worker confirms the work is finished with optional photo/video proof; the household confirms and closes the job. The household can still close a job the worker never confirmed, so a quiet worker can't hold a job open. Both confirmations show on the job.
7. M2, F3 Complaint evidence: video, and adding evidence after filing.
8. M3, M8 Downloadable worker job history and employer record, as CSV and PDF.
9. R3, F2 Counter offers: a worker can propose a different rate or date on an application or invitation, the household accepts or declines.
10. R7 Reopen a cancelled job (repost with the same details).
11. R1 Landing page sections.

## Progress log

Filled in as each item is finished and tested.

- 2026-12-13: all system items built on backend, web and mobile. The mobile download (M3, M8) uses `share_plus` (share sheet); it has not been tried on a real phone.
- Tests: backend 530 + 103 new-file tests OK; web 255 tests (one login test flakes under load, passes alone); mobile 302 + 1 new OK. Not yet committed.
- Not yet tried by hand in the running app (website or APK); only the automated tests and builds above.
- New: migrations jobs 0018-0020, complaints 0008; `fpdf2` added to requirements.txt; `share_plus` added to the mobile pubspec.
- 2026-12-14: tried by hand on the website and on a debug APK (Android emulator), both against an isolated copy of the backend with its own database, never the live one. Worked end to end:
  - counter offers (accept and decline);
  - the applicants dialog;
  - posting a cancelled job again;
  - cancelling with a reason;
  - "work is finished" with photo and video proof, with the video playing on both;
  - a complaint's video evidence;
  - CSV and PDF job-history downloads (the app hands the file to the phone's share sheet; tried on the emulator only);
  - sign-up, then the code, then the Terms, for a household and for a worker: the account turns active with `terms_version` 2026-12-07, the worker's skills are saved exactly as ticked, and "Other" is never saved;
  - logins as household, worker and superadmin;
  - the admin complaint and verification sheets.
- The web needed `media-src 'self' blob:` in its Content-Security-Policy (index.html) so evidence and proof videos can play.
- APK screens brought in line with the website: the Terms dialog, the landing (hero, login, sign-up choice), the register forms, the applicants dialog and the "work is finished" dialog. 12 buttons and one dropdown were showing Roboto instead of the app's font. The phone's back button now closes an open menu before leaving a page, and after a finished sign-up it returns to the landing instead of a blank form.
- Kept different on purpose:
  - the app asks a household for a map pin (the website looks up the street);
  - tapping the map replaces "Pin on Map Manually";
  - the bio hint stays readable (the website's is nearly invisible);
  - the dropdown arrow is kept;
  - the landing's pulsing dot and button shine are not animated.
- Not done yet: the website's Tayabas boundary outline and wash on maps are not in the app's maps (a separate follow-up).
- Tests after all of the above: backend 878 OK; web 259/259 and the production build; mobile `flutter analyze` clean and 319/319 tests.
- Deploy order: the backend first (migrations jobs 0018-0020 and complaints 0008, `fpdf2`), then the new APK. The new APK calls routes an older backend doesn't have; older APKs keep working on the new backend. `video_player` was also added to the mobile pubspec.
