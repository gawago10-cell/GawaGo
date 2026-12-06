"""
AI-based recommendation engine (content-based filtering), used in both
directions:

  * get_recommended_jobs()    -- ranks OPEN jobs for a WORKER (pull).
  * get_recommended_workers() -- ranks WORKERS for a household's JOB (push).

Both compare each of a worker's skills against a job's required skill using
TF-IDF + cosine similarity, keep the best fit, then blend that with a
proximity score computed from real road distance (reusing the existing Smart
Matching distance pipeline in apps.matching.services) and two credential
scores: the worker's approved certificates and their completed jobs in the
job's skill. Because the score is symmetric in
(job, worker), both directions share the same weights and the same
explainability breakdown via _build_score_result().
"""

from django.contrib.auth.models import User

from apps.accounts.models import currently_suspended_q
from apps.jobs.models import JobApplication, JobPosting
from apps.jobs.privacy import rounded_distance_km
from apps.jobs.services import jobs_accepting_applications
from apps.matching.services import (
    DISTANCE_UNLIMITED,
    get_road_route_for_match,
    normalize_skill_label,
    scope_distance_km,
    straight_line_distance_km,
)

# Smart Matching's six categories and what each is worth in the final score
# (AGENTS.md I.C). They add up to 1, so the score is a plain percentage.
# Skill fit stays the heaviest -- a skill mismatch makes a job irrelevant
# whatever else is true. The categories that don't depend on skill (distance,
# rating, rate fit, certificates, history) can still add up to 0.6 for a worker
# whose skill doesn't fit, so the job-match alert also asks for a real skill
# fit (ALERT_MIN_SKILL_FIT in tasks.py), not just a score over 0.5.
SKILL_WEIGHT = 0.40
PROXIMITY_WEIGHT = 0.15
RATING_WEIGHT = 0.15
RATE_WEIGHT = 0.10
CERTIFICATE_WEIGHT = 0.10
HISTORY_WEIGHT = 0.10

# Rating: the worker's average rating out of 5. A worker nobody has rated yet
# is scored at the platform's own default for a job with no feedback (3.5,
# AGENTS.md II.A), so being new is neither a penalty nor a bonus.
UNRATED_RATING = 3.5
RATING_OUT_OF = 5.0
# Rate fit: when the worker's rate for the job's unit can't be compared (they
# listed none, or the job is paid another way), half the category.
RATE_UNKNOWN_CREDIT = 0.5

# Certificates: an approved, unexpired certificate that names the job's skill
# earns the full category; any other approved, unexpired certificate earns
# this share of it (it shows the worker's papers are checked, not that they
# fit this job).
CERTIFICATE_OTHER_CREDIT = 0.5
# Employment history: completed GawaGo jobs in the job's skill. This many
# earns the full category; fewer earn their share (3 of 5 = 60%).
HISTORY_FULL_AT = 5

# Words that mark a certificate as being for a catalog skill, matched against
# the certificate's name (TESDA names read "Plumbing NC II", "Housekeeping NC
# II", "Cookery NC II"). A skill outside the catalog uses its own words.
CERTIFICATE_KEYWORDS = {
    "house_cleaning": ("clean", "housekeeping", "janitor"),
    "laundry": ("laundry", "launder"),
    "cooking": ("cook", "culinary", "chef", "pastry", "baking"),
    "childcare": ("child", "nanny", "caregiv", "early childhood"),
    "elder_care": ("elder", "caregiv", "geriatric", "nursing"),
    "gardening": ("garden", "landscap", "horticultur"),
    "driving": ("driving", "driver"),
    "electrical_work": ("electric",),
    "plumbing": ("plumb",),
    "carpentry": ("carpent",),
    "painting": ("paint",),
    "aircon_repair": ("aircon", "air-con", "air con", "refrigeration", "hvac"),
    "welding": ("weld",),
}


def _tfidf():
    """Import scikit-learn on first use rather than at module import.

    Serializers and the job-match task import this module, so a module-level
    sklearn import made *every* management command -- runserver included --
    sit through a ~20s import before doing anything. Only a call that
    actually scores something should pay that.
    """
    from sklearn.feature_extraction.text import TfidfVectorizer
    from sklearn.metrics.pairwise import cosine_similarity

    return TfidfVectorizer, cosine_similarity


def _worker_skill_document(profile):
    """Flatten a worker's skill list into one text, used to tell whether the
    worker lists any skill at all.

    Skills are normalized with the same normalize_skill_label() used by
    the existing rule-based Smart Matching feature, so both algorithms
    agree on what counts as "the same skill" (aliases, casing, etc).
    A worker has at most 3 skills, so this document is always short.
    """
    return " ".join(_worker_skill_documents(profile))


def _worker_skill_documents(profile):
    """One TF-IDF document per listed skill (normalized, de-duplicated)."""
    documents = []
    for skill in profile.skills or []:
        document = normalize_skill_label(skill)
        if document.strip() and document not in documents:
            documents.append(document)
    return documents


def _job_skill_document(job):
    """Turn a job's single required skill into a TF-IDF text document."""
    return normalize_skill_label(job.required_skill)


class WorkerCredentials:
    """What a worker can show besides skills: the names of their approved,
    unexpired certificates, and how many jobs they have completed on GawaGo
    in each skill (their employment history, AGENTS.md II.C)."""

    __slots__ = ("certificate_names", "completed_by_skill")

    def __init__(self, certificate_names=(), completed_by_skill=None):
        self.certificate_names = list(certificate_names)
        self.completed_by_skill = dict(completed_by_skill or {})


def load_credentials(profiles):
    """Credentials for many workers in two queries, keyed by user id. Callers
    that score a worker against many jobs (or many workers against one job)
    load once and pass the result down, rather than asking per pair."""
    from django.db.models import Q
    from django.utils import timezone

    from apps.accounts.models import WorkerCertification

    user_ids = [profile.user_id for profile in profiles]
    credentials = {user_id: WorkerCredentials() for user_id in user_ids}
    if not user_ids:
        return credentials

    today = timezone.localdate()
    certificates = (
        WorkerCertification.objects.filter(
            worker_id__in=user_ids, verification_status=WorkerCertification.STATUS_APPROVED
        )
        .filter(Q(expiry_date__isnull=True) | Q(expiry_date__gte=today))
        .values_list("worker_id", "certificate_name")
    )
    for worker_id, name in certificates:
        credentials[worker_id].certificate_names.append(str(name or "").lower())

    completed = JobApplication.objects.filter(
        worker_id__in=user_ids, status=JobApplication.STATUS_COMPLETED
    ).values_list("worker_id", "job__required_skill")
    for worker_id, skill in completed:
        key = normalize_skill_label(skill)
        if key:
            by_skill = credentials[worker_id].completed_by_skill
            by_skill[key] = by_skill.get(key, 0) + 1
    return credentials


def _certificate_keywords(job):
    key = normalize_skill_label(job.required_skill)
    if key in CERTIFICATE_KEYWORDS:
        return CERTIFICATE_KEYWORDS[key]
    # A skill outside the catalog: its own words, ignoring short filler.
    return tuple(word for word in str(job.required_skill or "").lower().split() if len(word) >= 4)


def certificate_match(job, credentials):
    """"relevant" when an approved certificate names the job's skill, "other"
    when the worker only has certificates for something else, "none" when
    they have no approved, unexpired certificate."""
    if not credentials.certificate_names:
        return "none"
    keywords = _certificate_keywords(job)
    for name in credentials.certificate_names:
        if any(keyword in name for keyword in keywords):
            return "relevant"
    return "other"


def certificate_score(job, credentials):
    """1 for a certificate that names the job's skill, CERTIFICATE_OTHER_CREDIT
    for any other approved one, 0 for none."""
    return {"relevant": 1.0, "other": CERTIFICATE_OTHER_CREDIT, "none": 0.0}[certificate_match(job, credentials)]


def history_jobs(job, credentials):
    """Jobs the worker has completed in this job's skill."""
    return credentials.completed_by_skill.get(normalize_skill_label(job.required_skill), 0)


def history_score(job, credentials):
    """completed jobs in the job's skill / HISTORY_FULL_AT, at most 1."""
    return min(history_jobs(job, credentials), HISTORY_FULL_AT) / HISTORY_FULL_AT


def worker_rating(profile):
    """(rating out of 5, True when it is the unrated default)."""
    average = getattr(profile, "average_rating", None)
    if getattr(profile, "rating_count", 0) and average is not None:
        return float(average), False
    return UNRATED_RATING, True


def rating_score(profile):
    """The worker's average rating / 5, in [0, 1]."""
    rating, _ = worker_rating(profile)
    return max(0.0, min(rating, RATING_OUT_OF)) / RATING_OUT_OF


def _worker_rate_for_job(job, profile):
    """The worker's rate in the unit the job pays in, or None when they
    haven't listed one. A fixed-rate job is a total, so it is compared with
    the worker's daily rate over the job's estimated days."""
    rate_type = getattr(job, "rate_type", "per_day")
    daily = getattr(profile, "daily_rate", None)
    hourly = getattr(profile, "hourly_rate", None)
    if rate_type == "per_hour":
        return float(hourly) if hourly else None
    if daily:
        days = getattr(job, "estimated_working_days", None) or 1
        return float(daily) * (days if rate_type == "fixed" else 1)
    return None


def rate_match(job, profile):
    """"within" when the worker's rate is at or under what the job pays,
    "above" when it is higher, "unknown" when it can't be compared."""
    pay = getattr(job, "service_rate", None)
    rate = _worker_rate_for_job(job, profile)
    if rate is None or not pay or float(pay) <= 0:
        return "unknown"
    return "within" if rate <= float(pay) else "above"


def rate_score(job, profile):
    """1 when the worker's rate is at or under the job's pay; otherwise the
    job's pay / the worker's rate (asking double scores 0.5); half the
    category when there is nothing to compare."""
    status = rate_match(job, profile)
    if status == "unknown":
        return RATE_UNKNOWN_CREDIT
    if status == "within":
        return 1.0
    return float(job.service_rate) / _worker_rate_for_job(job, profile)


def _has_exact_skill_match(profile, job):
    """True if one of the worker's skills is exactly the job's required skill
    (after normalization), as opposed to a partial/related TF-IDF match.

    Used to explain *why* a job matched -- an exact match is a stronger,
    easier-to-state reason than "62% skill similarity".
    """
    required = normalize_skill_label(job.required_skill)
    worker_skills = {normalize_skill_label(skill) for skill in (profile.skills or [])}
    return required in worker_skills


def _within_radius(job, distance_km):
    """Hard scope filter: True only if the job accepts workers this far away.

    Applied BEFORE ranking/scoring, not as a ranking penalty -- jobs
    outside their configured search radius are excluded entirely, not
    merely ranked lower.
    """
    if job.geographic_boundary == DISTANCE_UNLIMITED:
        return True
    if distance_km is None:
        return False
    return distance_km <= job.max_distance_km


def _beyond_radius_in_a_straight_line(job, profile):
    """True when the pair is outside the job's radius even as the crow
    flies. A road is never shorter than that, so the routing call -- the
    slow part of scoring -- can be skipped. Smart Matching's
    build_match_results() applies the same shortcut."""
    if job.geographic_boundary == DISTANCE_UNLIMITED or not job.max_distance_km:
        return False
    straight_km = straight_line_distance_km(job.latitude, job.longitude, profile.latitude, profile.longitude)
    return straight_km is not None and straight_km > float(job.max_distance_km)


def _proximity_score(distance_km):
    """proximity_score = 1 / (1 + distance_km).

    0km -> 1.0, 1km -> 0.5, 4km -> 0.2, approaching 0 as distance grows.
    Bounded, monotonically decreasing, never negative -- no arbitrary
    "max distance" normalization constant required.
    """
    if distance_km is None:
        return 0.0
    return 1.0 / (1.0 + distance_km)


def score_job_for_worker(job, profile, credentials=None):
    """Score a single (job, worker profile) pair using the same content-based
    algorithm as get_recommended_jobs(): TF-IDF skill similarity blended with
    road-distance proximity, gated by the job's hard radius filter.

    Shares its scoring (score_pair_with_distance) with the push-based
    background task in apps.matching.tasks, so both agree on what counts as
    a match.

    Returns:
        dict with "ai_score", "skill_similarity", "distance_km", plus an
        explainability breakdown ("skill_contribution",
        "proximity_contribution", "exact_skill_match" -- see
        _build_score_result()), or None if the worker has no
        location/skills or the job is outside their radius.
    """
    if profile is None or not profile.has_location:
        return None
    if _beyond_radius_in_a_straight_line(job, profile):
        return None

    route = get_road_route_for_match(job, profile)
    distance_km = scope_distance_km(job, profile, route["distance_km"])
    if not _within_radius(job, distance_km):
        return None

    return score_pair_with_distance(job, profile, distance_km, credentials)


def score_pair_with_distance(job, profile, distance_km, credentials=None):
    """The scoring half of score_job_for_worker(), for callers that already
    resolved the road distance themselves.

    Serializers resolve a route once per row (and may be restricted to the
    cache-only lookup on collection endpoints); routing them back through
    score_job_for_worker() would silently re-resolve it live, one outbound
    request per row.
    """
    if profile is None:
        return None

    worker_documents = _worker_skill_documents(profile)
    if not worker_documents:
        return None

    # Callers scoring many pairs hand the credentials in; a single pair looks
    # them up here (two queries).
    if credentials is None:
        user_id = getattr(profile, "user_id", None)
        credentials = load_credentials([profile])[user_id] if user_id else WorkerCredentials()
    return _build_score_result(job, profile, _skill_similarity(worker_documents, job), distance_km, credentials)


def _skill_similarity(worker_documents, job):
    """The best TF-IDF cosine similarity between one of the worker's skills
    and the job's required skill.

    Each skill is compared with the job on its own and the best fit kept.
    Comparing the whole skill list as one document diluted an exact match
    with every other skill listed, so a plumber who also listed Carpentry
    and Painting scored 45% skill fit on a Plumbing job, against 100% for
    one who listed only Plumbing (fourth scan, 2026-11-01).
    """
    TfidfVectorizer, cosine_similarity = _tfidf()
    job_document = _job_skill_document(job)
    skill_similarity = 0.0
    for worker_document in worker_documents:
        tfidf_matrix = TfidfVectorizer().fit_transform([worker_document, job_document])
        similarity = float(cosine_similarity(tfidf_matrix[0:1], tfidf_matrix[1:2])[0][0])
        skill_similarity = max(skill_similarity, similarity)
    return skill_similarity


def _build_score_result(job, profile, skill_similarity, distance_km, credentials):
    """Assemble the score + explainability breakdown shared by
    score_job_for_worker() and get_recommended_jobs().

    The six "..._contribution" values are the weighted terms that sum to
    ai_score -- exposing them lets the UI explain *why* a job matched (skill
    fit, distance, rating, rate fit, certificates, employment history)
    instead of showing only the combined score:

        ai_score = 0.40 x skill fit + 0.15 x 1/(1 + km) + 0.15 x rating / 5
                 + 0.10 x rate fit + 0.10 x certificate score
                 + 0.10 x history score
    """
    # The proximity score itself is computed from the precise distance --
    # only the *displayed* distance_km is coarsened. A worker controls their
    # own registered location, so a precise reading here would let repeated
    # self-reported moves trilaterate the job's ~1 km-masked pin before
    # they're hired (SEC-13); 0.1 km resolution is enough to compare
    # candidates without that.
    proximity_score = _proximity_score(distance_km)
    cert_score = certificate_score(job, credentials)
    hist_score = history_score(job, credentials)
    skill_contribution = skill_similarity * SKILL_WEIGHT
    proximity_contribution = proximity_score * PROXIMITY_WEIGHT
    certificate_contribution = cert_score * CERTIFICATE_WEIGHT
    history_contribution = hist_score * HISTORY_WEIGHT
    rating_contribution = rating_score(profile) * RATING_WEIGHT
    rate_contribution = rate_score(job, profile) * RATE_WEIGHT
    rating_value, rating_is_default = worker_rating(profile)
    ai_score = (
        skill_contribution + proximity_contribution + rating_contribution
        + rate_contribution + certificate_contribution + history_contribution
    )
    return {
        "ai_score": round(ai_score, 4),
        "skill_similarity": round(skill_similarity, 4),
        "distance_km": rounded_distance_km(distance_km),
        "skill_contribution": round(skill_contribution, 4),
        "proximity_contribution": round(proximity_contribution, 4),
        "certificate_contribution": round(certificate_contribution, 4),
        "history_contribution": round(history_contribution, 4),
        "rating_contribution": round(rating_contribution, 4),
        "rate_contribution": round(rate_contribution, 4),
        "rating_value": round(rating_value, 1),
        "rating_is_default": rating_is_default,
        "rate_match": rate_match(job, profile),
        "certificate_match": certificate_match(job, credentials),
        "history_jobs": history_jobs(job, credentials),
        "exact_skill_match": _has_exact_skill_match(profile, job),
    }


def get_recommended_jobs(worker: User, limit: int = 20):
    """Return open jobs ranked for `worker` by AI recommendation score.

    Algorithm (content-based filtering):
      1. Build one text document per skill the worker lists, and one per
         open job from its required skill.
      2. For each job, fit TF-IDF on each pair -- one of the worker's skill
         documents and the job's -- take their cosine similarity, and keep
         the best as skill_similarity in [0, 1]. Fitting on the pair (not on
         every open job at once) is what makes a worker and a job score the
         same on every screen: the IDF of a shared corpus changed with
         whoever else was in it, so one pair read 51% in one place and 53%
         in another.
      4. distance_km comes from get_road_route_for_match(), the same
         OSRM-backed, cached road-distance lookup the rule-based Smart
         Matching feature already uses -- "distance" means the same
         thing in both algorithms.
      5. ai_score = 0.40 * skill_similarity + 0.15 * proximity_score
         + 0.15 * rating_score + 0.10 * rate_score
         + 0.10 * certificate_score + 0.10 * history_score (the worker's
         rating, how their rate fits the job's pay, approved certificates
         and completed jobs in the job's skill).
      6. Jobs outside their own configured search radius are dropped
         BEFORE scoring/ranking (see _within_radius) -- a hard filter,
         not a ranking penalty.

    FUTURE ENHANCEMENT (not built now): once enough historical
    hire/application/rating data exists, extend this into a hybrid
    recommender by blending in collaborative filtering -- e.g. "workers
    with similar skill/hire profiles to you were hired for jobs like X"
    -- as an additional signal on top of this content-based score. That
    needs a worker-job interaction dataset that doesn't exist yet, so it
    is intentionally left out of this version.

    Args:
        worker: the logged-in worker's User instance.
        limit: max number of recommendations to return.

    Returns:
        list[dict]: {"job", "ai_score", "skill_similarity", "distance_km"}
        sorted by ai_score descending.
    """
    profile = getattr(worker, "profile", None)
    if profile is None or not profile.has_location:
        return []

    worker_document = _worker_skill_document(profile)
    if not worker_document.strip():
        return []

    # Same market the job list shows: open jobs and multi-worker jobs with
    # openings left, minus a suspended household's jobs, which can't be
    # applied to.
    open_jobs = list(
        _worker_job_market(worker)
        # Leave out jobs the worker already applied to, was hired on (a
        # multi-worker job stays open after a hire; second scan, 2026-11-01)
        # or was turned down for. A withdrawn or closed application can
        # apply again (JobApplicationView), so those jobs stay.
        .exclude(pk__in=_jobs_already_taken_up(worker).values("job_id"))
        .select_related("household")
    )
    if not open_jobs:
        return []

    credentials = load_credentials([profile])[profile.user_id]
    results = []
    for job in open_jobs:
        if _beyond_radius_in_a_straight_line(job, profile):
            continue
        route = get_road_route_for_match(job, profile)
        distance_km = scope_distance_km(job, profile, route["distance_km"])

        if not _within_radius(job, distance_km):
            continue

        scored = score_pair_with_distance(job, profile, distance_km, credentials)
        # A job none of the worker's skills fit isn't a recommendation, however
        # close it is -- the household direction drops these too
        # (RecommendedWorkersView). Browsing still lists it.
        if scored is None or scored["skill_similarity"] <= 0:
            continue
        results.append({"job": job, **scored})

    results.sort(key=lambda r: r["ai_score"], reverse=True)
    return results[:limit]


def _worker_job_market(worker):
    """The jobs the worker's job list offers: open jobs and multi-worker
    jobs with openings left, minus their own and a suspended household's,
    which can't be applied to."""
    return (
        jobs_accepting_applications(JobPosting.objects.all())
        .exclude(household_id=worker.id)
        .exclude(currently_suspended_q("household__profile__"))
    )


def _jobs_already_taken_up(worker):
    """The worker's applications that keep a job out of their
    recommendations: pending, invited, hired or turned down. Withdrawn and
    closed ones don't, since the worker can apply again."""
    return JobApplication.objects.filter(worker=worker).exclude(
        status__in=[JobApplication.STATUS_WITHDRAWN, JobApplication.STATUS_CLOSED]
    )


# Why "Find Jobs for Me" came back empty. The list used to always blame the
# households' search radius, even for a worker who had already applied to
# (or been invited to) every job that fits, on a job with no radius at all.
EMPTY_NO_LOCATION = "no_location"
EMPTY_NO_SKILLS = "no_skills"
EMPTY_NO_OPEN_JOBS = "no_open_jobs"
EMPTY_NO_SKILL_FIT = "no_skill_fit"
EMPTY_ALREADY_APPLIED = "already_applied"
EMPTY_OUT_OF_RANGE = "out_of_range"

EMPTY_MESSAGES = {
    EMPTY_NO_LOCATION: "Pin your location on My Profile so jobs can be matched to you.",
    EMPTY_NO_SKILLS: "Add at least one skill on My Profile so jobs can be matched to you.",
    EMPTY_NO_OPEN_JOBS: "There are no open jobs right now. Check back later.",
    EMPTY_NO_SKILL_FIT: (
        "No open job needs your skills right now. Go back to browsing to see every open job; "
        "you can still apply to any of them."
    ),
    EMPTY_ALREADY_APPLIED: (
        "You've already applied to, or been invited to, every open job that fits your skills. "
        "See My Applications for where each one stands."
    ),
    EMPTY_OUT_OF_RANGE: (
        "No job that fits your skills is within the distance its household set. Each household "
        "chooses how far away its workers can be. Jobs farther off still show when you go back "
        "to browsing, and you can apply to them there."
    ),
}


def recommended_jobs_empty_reason(worker):
    """Why get_recommended_jobs() found nothing for ``worker``: one of the
    EMPTY_* codes. Only called when the list is empty, so a normal visit
    pays nothing for it, and it never asks the routing service for a
    distance.

    The checks follow the order the recommender drops jobs in: no profile
    data to score with, no market, no skill fit, then the worker's own
    applications. Whatever is left out after that was out of range.
    """
    profile = getattr(worker, "profile", None)
    if profile is None or not profile.has_location:
        return EMPTY_NO_LOCATION
    worker_documents = _worker_skill_documents(profile)
    if not worker_documents:
        return EMPTY_NO_SKILLS
    market = list(_worker_job_market(worker))
    if not market:
        return EMPTY_NO_OPEN_JOBS
    fitting = [job for job in market if _skill_similarity(worker_documents, job) > 0]
    if not fitting:
        return EMPTY_NO_SKILL_FIT
    taken = set(_jobs_already_taken_up(worker).filter(job__in=fitting).values_list("job_id", flat=True))
    if all(job.id in taken for job in fitting):
        return EMPTY_ALREADY_APPLIED
    return EMPTY_OUT_OF_RANGE


def get_recommended_workers(job, worker_profiles, limit: int = 20):
    """Return workers ranked for `job` by the same content-based score
    get_recommended_jobs() applies in the opposite direction.

    This is the household-facing half of AI matching: after a household
    posts a job, it sees candidate workers ranked by TF-IDF skill
    similarity blended with road-route proximity, each carrying the same
    explainability breakdown a worker sees on a recommended job.

    Each worker is scored against the job on its own (score_pair_with_distance),
    the same pairwise fit the worker's side, the applicant cards and the
    job-match alerts use, so a pair shows one score everywhere.

    Workers with no location or no listed skills cannot be scored and are
    dropped, as are workers outside the job's configured search radius
    (the same hard filter, not a ranking penalty, that _within_radius
    applies on the pull side).

    Args:
        job: the JobPosting to rank workers for.
        worker_profiles: candidate UserProfile instances (the caller owns
            the queryset so it can apply its own role/staff filtering).
        limit: max number of recommendations to return.

    Returns:
        list[dict]: {"profile", "ai_score", "skill_similarity",
        "distance_km", "skill_contribution", "proximity_contribution",
        "exact_skill_match"} sorted by ai_score descending.
    """
    job_document = _job_skill_document(job)
    if not job_document.strip():
        return []

    candidates = [
        profile
        for profile in worker_profiles
        if profile.has_location and _worker_skill_document(profile).strip()
    ]
    if not candidates:
        return []

    credentials = load_credentials(candidates)
    results = []
    for profile in candidates:
        if _beyond_radius_in_a_straight_line(job, profile):
            continue
        route = get_road_route_for_match(job, profile)
        distance_km = scope_distance_km(job, profile, route["distance_km"])

        if not _within_radius(job, distance_km):
            continue

        scored = score_pair_with_distance(job, profile, distance_km, credentials[profile.user_id])
        if scored is None:
            continue
        results.append({"profile": profile, **scored})

    results.sort(key=lambda r: r["ai_score"], reverse=True)
    return results[:limit]
