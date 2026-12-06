from rest_framework import serializers

from apps.jobs.serializers import JobPostingSerializer


class RecommendedJobSerializer(serializers.Serializer):
    """Serializes one ranked recommendation dict from
    apps.matching.recommendations.get_recommended_jobs().
    """

    job = JobPostingSerializer()
    ai_score = serializers.FloatField()
    skill_similarity = serializers.FloatField()
    distance_km = serializers.FloatField(allow_null=True)
    skill_contribution = serializers.FloatField()
    proximity_contribution = serializers.FloatField()
    # Smart Matching's other two categories (AGENTS.md I.C): the worker's
    # approved certificates and their completed jobs in the job's skill, plus
    # the worker's rating and how their rate fits the job's pay.
    certificate_contribution = serializers.FloatField()
    history_contribution = serializers.FloatField()
    certificate_match = serializers.ChoiceField(choices=["relevant", "other", "none"])
    history_jobs = serializers.IntegerField()
    rating_contribution = serializers.FloatField()
    rate_contribution = serializers.FloatField()
    rating_value = serializers.FloatField()
    rating_is_default = serializers.BooleanField()
    rate_match = serializers.ChoiceField(choices=["within", "above", "unknown"])
    exact_skill_match = serializers.BooleanField()


class MatchRequestSerializer(serializers.Serializer):
    job_id = serializers.IntegerField()


class MatchResultSerializer(serializers.Serializer):
    """A candidate the household has not hired. Deliberately carries no exact
    coordinates and no route line -- only a rounded distance and a ~1 km
    grid-snapped point for the matches map."""

    worker_id = serializers.IntegerField()
    worker_username = serializers.CharField()
    worker_name = serializers.CharField()
    worker_location_label = serializers.CharField(allow_blank=True)
    worker_approximate_latitude = serializers.FloatField(allow_null=True)
    worker_approximate_longitude = serializers.FloatField(allow_null=True)
    # The road there, cut off at the ~1 km area around the pin.
    worker_approximate_route = serializers.ListField(
        child=serializers.ListField(child=serializers.FloatField()), default=list
    )
    worker_bio = serializers.CharField(allow_blank=True)
    worker_profile_photo_url = serializers.SerializerMethodField()
    worker_rating_count = serializers.IntegerField()
    worker_completed_jobs = serializers.IntegerField()
    skills = serializers.ListField(child=serializers.CharField())
    matches_skill = serializers.BooleanField()
    verification_status = serializers.CharField()
    distance_km = serializers.FloatField(allow_null=True)
    distance_label = serializers.CharField()
    match_score = serializers.FloatField()
    rating_label = serializers.CharField()
    rating_score = serializers.FloatField()
    available_at_requested_time = serializers.BooleanField()
    rate_score = serializers.FloatField()
    worker_rate = serializers.CharField(allow_blank=True)
    worker_rate_label = serializers.CharField(allow_blank=True, default="")
    ai_score = serializers.FloatField()
    skill_similarity = serializers.FloatField()
    skill_contribution = serializers.FloatField()
    proximity_contribution = serializers.FloatField()
    certificate_contribution = serializers.FloatField()
    history_contribution = serializers.FloatField()
    certificate_match = serializers.ChoiceField(choices=["relevant", "other", "none"])
    history_jobs = serializers.IntegerField()
    rating_contribution = serializers.FloatField()
    rate_contribution = serializers.FloatField()
    rating_value = serializers.FloatField()
    rating_is_default = serializers.BooleanField()
    rate_match = serializers.ChoiceField(choices=["within", "above", "unknown"])
    exact_skill_match = serializers.BooleanField()

    def get_worker_profile_photo_url(self, obj):
        # build_match_results() stores the storage-relative URL; the mobile app
        # resolves images against its own API host, so hand both clients an
        # absolute one whenever the request is in context.
        url = obj.get("worker_profile_photo_url") or ""
        if not url:
            return ""
        request = self.context.get("request")
        return request.build_absolute_uri(url) if request else url
