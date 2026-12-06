"""The Terms & Agreements a person accepts to finish signing up.

One copy, served to both clients by `GET /api/accounts/terms/`, so the web
and the app always show the same words. Change the text, bump TERMS_VERSION:
the version a person accepted is stored on their profile.

The text only describes what GawaGo actually does (AGENTS.md); it makes no
promise the platform can't keep. It does not mention payments or fees beyond
saying that GawaGo handles none.
"""

from apps.common.support import support_email

TERMS_VERSION = "2026-12-06"
TERMS_TITLE = "Terms & Agreements"
TERMS_AGREEMENT_LABEL = "I have read and agree to the Terms and Agreements"

TERMS_SECTIONS = [
    {
        "heading": "About GawaGo",
        "paragraphs": [
            "GawaGo connects households in Tayabas City with domestic helpers and skilled workers. A household "
            "posts a job, workers apply or are invited, the household chooses who to hire, and both sides can "
            "review each other once the job is done.",
            "GawaGo is a platform, not an employer. It is not a party to the agreement between a household and a "
            "worker, and it does not process payments. The rate on a job is what the household offers, and payment "
            "is settled directly between the household and the worker.",
        ],
    },
    {
        "heading": "Your account",
        "paragraphs": [
            "You agree to give accurate information when you sign up and to keep it up to date.",
        ],
        "bullets": [
            "GawaGo serves Tayabas City only. Workers and job sites must be pinned on the map inside the city.",
            "One email can hold up to two accounts: one Worker and one Household.",
            "Keep your password and any one-time codes to yourself. You are responsible for what happens "
            "under your account.",
        ],
    },
    {
        "heading": "Verification",
        "paragraphs": [
            "Before you can post a job, apply or hire, GawaGo staff review the identity documents you send. "
            "Workers may also upload certificates for staff to review.",
            "Verification checks the documents you submitted. It is not a guarantee of a person's character, "
            "skill or the quality of their work, so use your own judgment before you hire or accept a job.",
        ],
    },
    {
        "heading": "Posting, applying and hiring",
        "bullets": [
            "Post real jobs with accurate details. A job pays at least PHP 1.",
            "Only the household marks a job done, and never before its start date.",
            "A household cannot post a new job while a hired job of theirs is past its last day and not marked "
            "done, or while a finished job's worker has not been rated.",
            "A worker hired on a job cannot apply for, be invited to or be hired for another job on the same "
            "days. The hold ends 3 days after the job's last day.",
            "A household can cancel a job until it is done, giving a reason once someone is hired. A worker can "
            "withdraw an application or back out of a hire, with a reason, before the job's first day.",
        ],
    },
    {
        "heading": "Smart Matching",
        "paragraphs": [
            "Smart Matching scores how well a worker and a job fit, using skill fit, distance, rating, service "
            "rate compatibility, certificates and employment history. The score is a reference only. The "
            "household always makes the final choice of who to hire.",
        ],
    },
    {
        "heading": "Reviews and ratings",
        "paragraphs": [
            "Reviews can only be written for a completed job and should be honest and fair. If a household does "
            "not rate a worker after a job, GawaGo records a default rating of 3.5 stars, which the household can "
            "replace later. Do not post reviews that are false, abusive or written to harm someone.",
        ],
    },
    {
        "heading": "Complaints, suspension and removal",
        "paragraphs": [
            "You can file a complaint about a job or a person you worked with. Complaints are confidential: "
            "only GawaGo's superadministrators read them, and the person named is not told about the complaint.",
            "GawaGo may send a warning, suspend an account with a reason, or permanently block an account for "
            "serious or repeated misconduct. A permanently blocked person's email, phone number, ID numbers and "
            "name may not be used to open another account.",
        ],
    },
    {
        "heading": "Your information and privacy",
        "paragraphs": [
            "GawaGo collects what it needs to run the platform: your name, email, phone number, location pin, "
            "identity documents, certificates, photos and your activity on the platform. It uses them to verify "
            "accounts, match workers and jobs, show your profile to the people you work with, and send you "
            "notifications by email and, where available, text message.",
        ],
        "bullets": [
            "Visitors who are not signed in see only an approximate job location, about 1 km wide.",
            "A household's phone number and email stay hidden from a worker until that worker is hired.",
            "Identity documents and certificate files are private and are seen only by GawaGo staff who review them.",
        ],
    },
    {
        "heading": "Using GawaGo properly",
        "bullets": [
            "Do not create fake accounts, impersonate anyone or share an account.",
            "Do not harass, threaten or discriminate against anyone.",
            "Do not post or offer illegal work, or work that puts anyone in danger.",
            "Do not collect other people's information from GawaGo or try to get around its rules.",
        ],
    },
    {
        "heading": "Limits of GawaGo",
        "paragraphs": [
            "GawaGo is provided as it is. It is not responsible for how users behave, the quality or safety of "
            "the work, or any payment between a household and a worker. Meet and work safely, and report "
            "anything that worries you through a complaint.",
        ],
    },
    {
        "heading": "Changes and contact",
        "paragraphs": [
            "GawaGo may update these Terms. The version you accept is recorded with your account.",
        ],
    },
]


def terms_payload() -> dict:
    """What `GET /api/accounts/terms/` returns."""
    sections = [dict(section) for section in TERMS_SECTIONS]
    contact = support_email()
    if contact:
        sections[-1] = {
            **sections[-1],
            "paragraphs": [*sections[-1]["paragraphs"], f"Questions about these Terms: email {contact}."],
        }
    return {
        "version": TERMS_VERSION,
        "title": TERMS_TITLE,
        "agreement_label": TERMS_AGREEMENT_LABEL,
        "sections": sections,
    }
