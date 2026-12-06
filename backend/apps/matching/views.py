from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import UserProfile
from apps.jobs.models import JobPosting
from apps.jobs.services import workers_held_from
from apps.matching.recommendations import (
    EMPTY_MESSAGES,
    get_recommended_jobs,
    get_recommended_workers,
    recommended_jobs_empty_reason,
)
from apps.matching.serializers import (
    MatchRequestSerializer,
    MatchResultSerializer,
    RecommendedJobSerializer,
)
from apps.matching.services import build_match_results

# Ranking modes for RecommendedWorkersView. "smart" is the deterministic rule
# ordering (skill, then verification, then distance, then rating/rate) that
# the job's applicant list still uses. "ai" is the single list households are
# shown: since the separate "Smart Matching" view was removed from both
# clients, it carries Smart Matching's rules with the content-based AI score
# standing in for the plain distance step -- see _ai_rank_key below.
RANK_SMART = "smart"
RANK_AI = "ai"


def _ai_rank_key(result):
    """The household-facing ranking: Smart Matching's rule order with the AI
    score in place of its road-distance step.

    Households used to choose between "AI match" and "Smart Matching"; one
    list is clearer, and it must still honour both. Skill match comes first,
    then verified workers (AGENTS.md I.B keeps verification above distance),
    then the Smart Matching score (skill fit 40% + distance 15% + rating 15% + rate fit 10% + certificates 10% + employment history 10%, AGENTS.md I.C),
    and finally rating and rate as tie-breakers.
    """
    return (
        0 if result["matches_skill"] else 1,
        0 if result["verification_status"] == "verified" else 1,
        -result["_ai_sort"],
        -result["rating_score"],
        -result["rate_score"],
    )


class RecommendedJobsView(APIView):
    """GET /api/matching/recommended-jobs/

    Returns open job postings ranked for the logged-in worker by the
    content-based AI recommendation engine. See
    apps.matching.recommendations.get_recommended_jobs for the algorithm.
    """

    permission_classes = [IsAuthenticated]

    def get(self, request):
        profile = getattr(request.user, "profile", None)
        if profile is None or profile.role != UserProfile.ROLE_WORKER:
            return Response(
                {"detail": "Only workers can view job recommendations."},
                status=status.HTTP_403_FORBIDDEN,
            )

        recommendations = get_recommended_jobs(request.user)
        serializer = RecommendedJobSerializer(
            recommendations, many=True, context={"request": request}
        )
        # An empty list says why, worded here so web and mobile agree.
        empty_reason = "" if recommendations else recommended_jobs_empty_reason(request.user)
        return Response(
            {
                "results": serializer.data,
                "empty_reason": empty_reason,
                "empty_message": EMPTY_MESSAGES.get(empty_reason, ""),
            }
        )


class RecommendedWorkersView(APIView):
    """GET|POST /api/matching/recommended-workers/?job_id=N[&rank=ai]

    Returns candidate workers for a household's job. Every result carries
    both the rule-based Smart Matching signals (verification, rating, rate,
    road distance) and the content-based AI score with the same
    explainability breakdown the worker-facing recommendations expose.

    `rank` selects the ordering: "ai" is what both clients show the
    household -- Smart Matching's rules with the AI score in place of its
    distance step (_ai_rank_key) -- while the default "smart" keeps the
    plain rule order the job's applicant list ranks by. Neither drops a
    worker for a skill mismatch: the search radius is the only distance
    filter, and a worker whose skill doesn't fit the job simply ranks below
    every worker whose skill does (AGENTS.md I.C weights skill over
    distance), so the household sees them last, flagged as another skill,
    rather than not at all.
    """

    permission_classes = [IsAuthenticated]

    def get(self, request):
        serializer = MatchRequestSerializer(data=request.query_params)
        serializer.is_valid(raise_exception=True)
        return self._build_response(
            request, serializer.validated_data["job_id"], request.query_params.get("rank")
        )

    def post(self, request):
        serializer = MatchRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return self._build_response(
            request, serializer.validated_data["job_id"], request.data.get("rank")
        )

    def _build_response(self, request, job_id, rank):
        try:
            job = JobPosting.objects.get(pk=job_id)
        except JobPosting.DoesNotExist:
            return Response(
                {
                    "detail": "Job posting not found.",
                    "job_id": job_id,
                    "results": [],
                },
                status=status.HTTP_404_NOT_FOUND,
            )
        if job.household != request.user and not request.user.is_staff:
            return Response(
                {"detail": "Only the job owner or staff can view recommended workers for this job."},
                status=status.HTTP_403_FORBIDDEN,
            )
        workers = list(
            UserProfile.objects.select_related("user")
            .prefetch_related("user__availability_windows")
            .filter(role=UserProfile.ROLE_WORKER, user__is_staff=False)
            .not_suspended()
            # A worker another job holds (full-time, or on the same days)
            # can't be invited or hired, so they aren't offered (a worker
            # hired on this job still is).
            .exclude(user_id__in=workers_held_from(job))
        )
        match_results = build_match_results(job, workers)
        # Both scores on every result (AGENTS.md I.C), whichever order was
        # asked for. The Smart order used to carry placeholder zeros to skip
        # this pass, which read as "0% match"; the routes it needs are the
        # ones build_match_results just resolved, so it is now cheap.
        results = _merge_ai_scores(job, workers, match_results)
        if rank == RANK_AI:
            # Everyone inside the job's search radius is "available": skill
            # fit ranks workers (matching skill first, _ai_rank_key) but no
            # longer removes them, so widening the radius to "All" lists
            # every worker the job can reach. A worker the scorer can't rank
            # (no saved location) stays, at 0 and last.
            results.sort(key=_ai_rank_key)
        return Response(
            {
                "job_id": job.id,
                "job_title": job.title,
                "required_skill": job.required_skill,
                "rank": rank if rank == RANK_AI else RANK_SMART,
                "results": MatchResultSerializer(results, many=True, context={"request": request}).data,
            }
        )


def _merge_ai_scores(job, worker_profiles, match_results):
    """Attach the AI score + explainability breakdown to each Smart Matching
    result, without changing their order.

    Workers the content-based scorer cannot rank (no location, no listed
    skills, or outside the job's radius) keep their Smart Matching fields
    but score 0, so they still appear -- the household keeps the final
    hiring choice either way.
    """
    ai_by_worker = {
        result["profile"].user_id: result
        for result in get_recommended_workers(job, worker_profiles, limit=len(worker_profiles))
    }

    # Two decimals (the UI shows whole percentages): proximity_contribution
    # is 0.2 / (1 + distance_km), so at 4 decimals it -- or ai_score minus
    # the other parts -- gives back the worker's distance to within a few
    # metres, undoing the rounding of distance_km.
    # ai_score is the whole score rounded once, exactly as the applicant
    # card and "Find Jobs for Me" round it. It used to be the sum of the
    # rounded parts (0.41 + 0.20 = 0.61 for a 0.6012 pair), so one pair read
    # 61% here and 60% elsewhere. The proximity part takes the remainder so
    # the breakdown still adds up. The unrounded score is kept
    # (unserialized) so rounding never reorders candidates.
    for result in match_results:
        scored = ai_by_worker.get(result["worker_id"])
        ai_score = round(scored["ai_score"], 2) if scored else 0.0
        skill_contribution = round(scored["skill_contribution"], 2) if scored else 0.0
        parts = {
            name: round(scored[name], 2) if scored else 0.0
            for name in (
                "skill_contribution", "rating_contribution", "rate_contribution",
                "certificate_contribution", "history_contribution",
            )
        }
        proximity_contribution = 0.0
        if scored:
            proximity_contribution = round(ai_score - sum(parts.values()), 2)
            if proximity_contribution < 0:
                # Rounding six parts can overshoot the total by a cent or two;
                # take it from the skill part so the parts still add up.
                parts["skill_contribution"] = round(parts["skill_contribution"] + proximity_contribution, 2)
                proximity_contribution = 0.0
        result["_ai_sort"] = scored["ai_score"] if scored else 0.0
        result["ai_score"] = ai_score
        result["skill_similarity"] = round(scored["skill_similarity"], 2) if scored else 0.0
        result.update(parts)
        result["proximity_contribution"] = proximity_contribution
        result["rating_value"] = scored["rating_value"] if scored else 0.0
        result["rating_is_default"] = scored["rating_is_default"] if scored else False
        result["rate_match"] = scored["rate_match"] if scored else "unknown"
        result["certificate_match"] = scored["certificate_match"] if scored else "none"
        result["history_jobs"] = scored["history_jobs"] if scored else 0
        result["exact_skill_match"] = scored["exact_skill_match"] if scored else False

    return match_results
