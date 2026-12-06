import json

from datetime import timedelta
from urllib import error

from django.contrib.auth.models import User
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from decimal import Decimal
from unittest.mock import patch

from apps.accounts.models import UserProfile, WorkerAvailability
from apps.common.authentication import create_jwt_token
from apps.jobs.models import JobApplication, JobPosting
from apps.matching.models import RouteDistanceCache
from apps.matching.services import (
    fetch_osrm_route,
    fetch_road_route,
    normalize_skill_label,
    skill_matches,
)
from apps.notifications.models import Notification


class SkillNormalizationTests(TestCase):
    def test_skill_matching_is_case_insensitive(self):
        self.assertTrue(skill_matches("house cleaning", ["HOUSE CLEANING"]))

    def test_skill_matching_uses_aliases(self):
        self.assertTrue(skill_matches("House Cleaning", ["cleaning"]))
        self.assertTrue(skill_matches("Plumbing", ["plumber"]))
        self.assertTrue(skill_matches("Electrical Work", ["electrician"]))
        self.assertTrue(skill_matches("Aircon Repair/Cleaning", ["aircon repair"]))

    def test_unknown_skill_normalizes_consistently(self):
        self.assertEqual(normalize_skill_label("Pet Care"), "pet_care")


class RoadRoutingProviderTests(TestCase):
    @override_settings(OSRM_DIRECTIONS_URL="https://router.example/route/v1/driving")
    def test_osrm_route_returns_driving_distance_and_geometry(self):
        payload = {
            "code": "Ok",
            "routes": [
                {
                    "distance": 2450.5,
                    "geometry": {
                        "coordinates": [
                            [121.5632841, 13.9622745],
                            [121.5812345, 13.9787654],
                        ]
                    },
                }
            ],
        }

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps(payload).encode("utf-8")

        with patch("apps.matching.services.request.urlopen", return_value=FakeResponse()) as urlopen:
            route = fetch_osrm_route(13.9622745, 121.5632841, 13.9787654, 121.5812345)

        self.assertEqual(route["distance_km"], 2.4505)
        self.assertEqual(
            route["route_points"],
            [
                [13.9622745, 121.5632841],
                [13.9787654, 121.5812345],
            ],
        )
        self.assertIn("geometries=geojson", urlopen.call_args.args[0].full_url)

    def _osrm_reply(self, snapped_meters):
        payload = {
            "code": "Ok",
            "waypoints": [{"distance": meters} for meters in snapped_meters],
            "routes": [{"distance": 8027.0, "geometry": {"coordinates": [[121.53, 14.05], [121.54, 14.06]]}}],
        }

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps(payload).encode("utf-8")

        return FakeResponse()

    @override_settings(OSRM_DIRECTIONS_URL="https://router.example/route/v1/driving")
    def test_a_pin_far_from_any_road_is_measured_in_a_straight_line(self):
        """OSRM snapped an off-road pin to roads kilometres away: a worker
        0.39 km from the job read as 8 km (flow audit, 2026-11-04)."""
        with patch("apps.matching.services.request.urlopen", return_value=self._osrm_reply([2638, 40])):
            route = fetch_osrm_route(14.0537324, 121.5336725, 14.0567, 121.5356)

        self.assertAlmostEqual(route["distance_km"], 0.39, places=2)
        self.assertEqual(route["route_points"], [])

    @override_settings(OSRM_DIRECTIONS_URL="https://router.example/route/v1/driving")
    def test_pins_near_roads_keep_the_road_distance(self):
        """A longer road than the straight line is the spec'd measure (AGENTS.md I.B)."""
        with patch("apps.matching.services.request.urlopen", return_value=self._osrm_reply([120, 350])):
            route = fetch_osrm_route(14.0537324, 121.5336725, 14.0567, 121.5356)

        self.assertEqual(route["distance_km"], 8.027)
        self.assertEqual(len(route["route_points"]), 2)

    OSRM_RESULT = {"distance_km": 3.58, "route_points": [[13.96, 121.56], [13.98, 121.58]]}

    @override_settings(OPENROUTESERVICE_API_KEY="a-configured-key")
    def test_a_failing_openrouteservice_falls_back_to_osrm(self):
        """A configured key that stops working -- daily quota spent, the
        40/min rate limit tripped by a job-match pass, an expired key, an
        outage -- used to return nothing at all, so every distance on both
        clients read "Road distance unavailable". An unset key already
        degraded to OSRM, so a broken one must not be worse than no key."""
        failures = [
            error.HTTPError("https://ors.example", 403, "Quota exceeded", {}, None),
            error.HTTPError("https://ors.example", 401, "Invalid key", {}, None),
            error.URLError("connection refused"),
            TimeoutError("timed out"),
            ValueError("not json"),
        ]
        for failure in failures:
            with self.subTest(failure=type(failure).__name__):
                with patch("apps.matching.services.request.urlopen", side_effect=failure), patch(
                    "apps.matching.services.fetch_osrm_route", return_value=self.OSRM_RESULT
                ) as osrm:
                    route = fetch_road_route(13.9622745, 121.5632841, 13.9787654, 121.5812345)

                self.assertEqual(route, self.OSRM_RESULT)
                osrm.assert_called_once()

    @override_settings(OPENROUTESERVICE_API_KEY="a-configured-key")
    def test_a_200_with_no_usable_distance_falls_back_to_osrm(self):
        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps({"features": []}).encode("utf-8")

        with patch("apps.matching.services.request.urlopen", return_value=FakeResponse()), patch(
            "apps.matching.services.fetch_osrm_route", return_value=self.OSRM_RESULT
        ) as osrm:
            route = fetch_road_route(13.9622745, 121.5632841, 13.9787654, 121.5812345)

        self.assertEqual(route, self.OSRM_RESULT)
        osrm.assert_called_once()

    @override_settings(OPENROUTESERVICE_API_KEY="a-configured-key")
    def test_a_working_openrouteservice_is_not_sent_to_osrm(self):
        payload = {
            "features": [
                {
                    "properties": {"summary": {"distance": 4380.0}},
                    "geometry": {"coordinates": [[121.5632841, 13.9622745], [121.5812345, 13.9787654]]},
                }
            ]
        }

        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self):
                return json.dumps(payload).encode("utf-8")

        with patch("apps.matching.services.request.urlopen", return_value=FakeResponse()), patch(
            "apps.matching.services.fetch_osrm_route"
        ) as osrm:
            route = fetch_road_route(13.9622745, 121.5632841, 13.9787654, 121.5812345)

        self.assertEqual(route["distance_km"], 4.38)
        osrm.assert_not_called()

    def test_an_unset_key_still_goes_straight_to_osrm(self):
        with override_settings(OPENROUTESERVICE_API_KEY=""):
            with patch(
                "apps.matching.services.fetch_osrm_route", return_value=self.OSRM_RESULT
            ) as osrm, patch("apps.matching.services.request.urlopen") as urlopen:
                route = fetch_road_route(13.9622745, 121.5632841, 13.9787654, 121.5812345)

        self.assertEqual(route, self.OSRM_RESULT)
        osrm.assert_called_once()
        urlopen.assert_not_called()


class RecommendedWorkersAvailabilityTests(TestCase):
    def setUp(self):
        self.household = User.objects.create_user(username="household-match", password="password")
        UserProfile.objects.create(user=self.household, role=UserProfile.ROLE_HOUSEHOLD)
        self.available_worker = User.objects.create_user(username="available-worker", password="password")
        self.unavailable_worker = User.objects.create_user(username="unavailable-worker", password="password")
        UserProfile.objects.create(
            user=self.available_worker,
            role=UserProfile.ROLE_WORKER,
            skills=["House Cleaning"],
            latitude="13.9622745",
            longitude="121.5632841",
            verification_status="verified",
        )
        UserProfile.objects.create(
            user=self.unavailable_worker,
            role=UserProfile.ROLE_WORKER,
            skills=["House Cleaning"],
            latitude="13.9622745",
            longitude="121.5632841",
            verification_status="verified",
        )
        self.job = JobPosting.objects.create(
            household=self.household,
            title="Structured cleaning",
            job_type="House Cleaning",
            required_skill="House Cleaning",
            schedule="One-Time on 2026-06-02 at 09:30",
            schedule_type="One-Time",
            location_label="Isabang, Tayabas",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
        )
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.household.id})}"

    def test_anonymous_user_cannot_fetch_recommended_workers(self):
        self.client.defaults.pop("HTTP_AUTHORIZATION", None)

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 401)

    def test_unrelated_household_cannot_fetch_recommended_workers(self):
        other_household = User.objects.create_user(username="other-household-match", password="password")
        UserProfile.objects.create(user=other_household, role=UserProfile.ROLE_HOUSEHOLD)
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': other_household.id})}"

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 403)

    def test_worker_cannot_fetch_recommended_workers_for_household_job(self):
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.available_worker.id})}"

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 403)

    def test_staff_can_fetch_recommended_workers_for_any_job(self):
        admin = User.objects.create_superuser(username="matching-admin", password="password")
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': admin.id})}"

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)

    def test_matching_keeps_workers_regardless_of_requested_datetime(self):
        WorkerAvailability.objects.create(
            worker=self.available_worker,
            date="2026-06-02",
            start_time="09:00",
            end_time="10:00",
        )
        WorkerAvailability.objects.create(
            worker=self.unavailable_worker,
            date="2026-06-02",
            start_time="13:00",
            end_time="14:00",
        )

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        usernames = [item["worker_username"] for item in response.data["results"]]
        self.assertEqual(set(usernames), {"available-worker", "unavailable-worker"})
        self.assertTrue(all(item["available_at_requested_time"] for item in response.data["results"]))

    def test_matching_keeps_workers_without_availability(self):
        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            {item["worker_username"] for item in response.data["results"]},
            {"available-worker", "unavailable-worker"},
        )

    def test_matching_does_not_filter_date_specific_availability(self):
        WorkerAvailability.objects.create(
            worker=self.available_worker,
            date="2026-06-02",
            start_time="00:00",
            end_time="23:59",
            is_available=False,
        )

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            {item["worker_username"] for item in response.data["results"]},
            {"available-worker", "unavailable-worker"},
        )

    def test_match_results_carry_the_profile_fields_the_cards_render(self):
        profile = self.available_worker.profile
        profile.bio = "Five years of deep cleaning."
        profile.location_label = "Poblacion, Tayabas"
        profile.rating_count = 4
        profile.save(update_fields=["bio", "location_label", "rating_count"])
        self.available_worker.first_name = "Ava"
        self.available_worker.last_name = "Lopez"
        self.available_worker.save(update_fields=["first_name", "last_name"])
        finished = JobPosting.objects.create(
            household=self.household,
            title="Past job",
            job_type="House Cleaning",
            required_skill="House Cleaning",
            schedule="One-Time",
            location_label="Isabang, Tayabas",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
            status=JobPosting.STATUS_COMPLETED,
        )
        JobApplication.objects.create(
            job=finished,
            worker=self.available_worker,
            status=JobApplication.STATUS_COMPLETED,
        )

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        result = next(
            item for item in response.data["results"] if item["worker_username"] == "available-worker"
        )
        self.assertEqual(result["worker_name"], "Ava Lopez")
        self.assertEqual(result["worker_bio"], "Five years of deep cleaning.")
        # The barangay only: a worker who has not applied keeps street and pin private.
        self.assertEqual(result["worker_location_label"], "Poblacion")
        self.assertEqual(result["worker_rating_count"], 4)
        self.assertEqual(result["worker_completed_jobs"], 1)
        self.assertEqual(result["worker_profile_photo_url"], "")

    def test_matching_ranks_alias_skill_matches_first(self):
        self.job.required_skill = "house cleaning"
        self.job.save(update_fields=["required_skill"])
        alias_worker = User.objects.create_user(username="alias-worker", password="password")
        UserProfile.objects.create(
            user=alias_worker,
            role=UserProfile.ROLE_WORKER,
            skills=["cleaning"],
            latitude="13.9622745",
            longitude="121.5632841",
        )

        response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        alias_result = next(item for item in response.data["results"] if item["worker_username"] == "alias-worker")
        self.assertTrue(alias_result["matches_skill"])

    @override_settings(OPENROUTESERVICE_API_KEY="")
    def test_matching_does_not_fall_back_to_straight_line_distance(self):
        WorkerAvailability.objects.create(
            worker=self.available_worker,
            date="2026-06-02",
            start_time="09:00",
            end_time="10:00",
        )
        with patch("apps.matching.services.fetch_osrm_route", return_value=None):
            response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(response.data["results"]), 2)
        self.assertTrue(all(item["distance_km"] is None for item in response.data["results"]))
        self.assertTrue(all(item["distance_label"] == "Road distance unavailable" for item in response.data["results"]))


class RecommendedWorkersRankingTests(TestCase):
    def setUp(self):
        self.household = User.objects.create_user(username="ranking-household", password="password")
        UserProfile.objects.create(user=self.household, role=UserProfile.ROLE_HOUSEHOLD)
        self.job = JobPosting.objects.create(
            household=self.household,
            title="Ranking job",
            job_type="House Cleaning",
            required_skill="House Cleaning",
            schedule="Flexible schedule",
            location_label="Isabang, Tayabas",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
            max_distance_km=10.0,
        )
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.household.id})}"

    def create_worker_profile(
        self,
        username,
        skills,
        verification_status="pending",
        latitude="13.9622745",
        longitude="121.5632841",
        average_rating=None,
        daily_rate=None,
    ):
        user = User.objects.create_user(username=username, password="password")
        return UserProfile.objects.create(
            user=user,
            role=UserProfile.ROLE_WORKER,
            skills=skills,
            verification_status=verification_status,
            latitude=latitude,
            longitude=longitude,
            average_rating=average_rating,
            rating_count=1 if average_rating is not None else 0,
            daily_rate=daily_rate,
        )

    def fake_road_route(self, lat1, lon1, lat2, lon2):
        if str(lat2) == "13.9622745" and str(lon2) == "121.5632841":
            distance_km = 0.1
        elif str(lat2) == "13.9800000" and str(lon2) == "121.5800000":
            distance_km = 7.5
        else:
            distance_km = 3.0
        return {
            "distance_km": distance_km,
            "route_points": [[float(lat1), float(lon1)], [float(lat2), float(lon2)]],
        }

    def get_ranked_usernames(self):
        with patch("apps.matching.services.fetch_road_route", self.fake_road_route):
            response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})
        self.assertEqual(response.status_code, 200)
        return [item["worker_username"] for item in response.data["results"]]

    def test_matching_caches_backend_route_distance_and_points(self):
        self.create_worker_profile("cached-worker", ["House Cleaning"], verification_status="verified")

        with patch("apps.matching.services.fetch_road_route", side_effect=self.fake_road_route) as route_fetch:
            first_response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})
            second_response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        self.assertEqual(first_response.status_code, 200)
        self.assertEqual(second_response.status_code, 200)
        self.assertEqual(route_fetch.call_count, 1)
        cached_result = first_response.data["results"][0]
        self.assertEqual(cached_result["distance_km"], 0.1)
        # The route is cached server-side for later (post-hire) use, but a
        # candidate's route line is never sent -- its far end is their home.
        self.assertNotIn("route_points", cached_result)
        self.assertEqual(RouteDistanceCache.objects.get().route_points[0], [13.9622745, 121.5632841])

    def test_unlimited_boundary_bypasses_max_distance_km_in_smart_matching(self):
        # A job can end up with geographic_boundary='unlimited' while
        # max_distance_km still holds a small number (the two fields are
        # written independently, with nothing keeping them in sync). The AI
        # ranker already treats 'unlimited' as no limit regardless of
        # max_distance_km; Smart Matching's build_match_results must agree,
        # or the same job produces different candidate pools on the two
        # screens.
        self.job.max_distance_km = 1.0
        self.job.geographic_boundary = "unlimited"
        self.job.save(update_fields=["max_distance_km", "geographic_boundary"])
        self.create_worker_profile(
            "far-worker", ["House Cleaning"], verification_status="verified",
            latitude="13.9800000", longitude="121.5800000",
        )

        self.assertIn("far-worker", self.get_ranked_usernames())

    def test_skill_match_ranks_before_other_factors(self):
        self.create_worker_profile("skilled-worker", ["cleaning"], verification_status="pending")
        self.create_worker_profile("near-verified-worker", ["Plumbing"], verification_status="verified")

        self.assertEqual(self.get_ranked_usernames()[0], "skilled-worker")

    def test_verification_ranks_before_distance_when_skill_matches(self):
        self.create_worker_profile(
            "verified-far-worker",
            ["House Cleaning"],
            verification_status="verified",
            latitude="13.9800000",
            longitude="121.5800000",
        )
        self.create_worker_profile(
            "unverified-near-worker",
            ["House Cleaning"],
            verification_status="pending",
        )

        self.assertEqual(self.get_ranked_usernames()[0], "verified-far-worker")

    def test_distance_ranks_before_rating_when_skill_and_verification_match(self):
        self.create_worker_profile(
            "near-lower-rated-worker",
            ["House Cleaning"],
            verification_status="verified",
            average_rating=Decimal("3.00"),
        )
        self.create_worker_profile(
            "far-higher-rated-worker",
            ["House Cleaning"],
            verification_status="verified",
            latitude="13.9800000",
            longitude="121.5800000",
            average_rating=Decimal("5.00"),
        )

        self.assertEqual(self.get_ranked_usernames()[0], "near-lower-rated-worker")

    def test_rating_ranks_before_rate_when_skill_verification_and_distance_match(self):
        self.create_worker_profile(
            "higher-rated-expensive-worker",
            ["House Cleaning"],
            verification_status="verified",
            average_rating=Decimal("5.00"),
            daily_rate=Decimal("900.00"),
        )
        self.create_worker_profile(
            "lower-rated-rate-fit-worker",
            ["House Cleaning"],
            verification_status="verified",
            average_rating=Decimal("4.00"),
            daily_rate=Decimal("500.00"),
        )

        self.assertEqual(self.get_ranked_usernames()[0], "higher-rated-expensive-worker")

    def test_rate_fit_breaks_otherwise_equal_ties(self):
        self.create_worker_profile(
            "rate-fit-worker",
            ["House Cleaning"],
            verification_status="verified",
            average_rating=Decimal("5.00"),
            daily_rate=Decimal("500.00"),
        )
        self.create_worker_profile(
            "over-budget-worker",
            ["House Cleaning"],
            verification_status="verified",
            average_rating=Decimal("5.00"),
            daily_rate=Decimal("900.00"),
        )

        self.assertEqual(self.get_ranked_usernames()[0], "rate-fit-worker")


class RecommendedWorkersAiRankingTests(TestCase):
    """Household-facing AI matching: ?rank=ai scores the same candidates with
    the content-based recommender, ordered by Smart Matching's rules with
    that score standing in for their road-distance step.
    """

    def setUp(self):
        self.household = User.objects.create_user(username="ai-household", password="password")
        UserProfile.objects.create(user=self.household, role=UserProfile.ROLE_HOUSEHOLD)
        self.job = JobPosting.objects.create(
            household=self.household,
            title="AI ranking job",
            job_type="House Cleaning",
            required_skill="House Cleaning",
            schedule="Flexible schedule",
            location_label="Isabang, Tayabas",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
            max_distance_km=10.0,
        )
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.household.id})}"

    def create_worker_profile(self, username, skills, verification_status="pending", latitude="13.9622745", longitude="121.5632841"):
        user = User.objects.create_user(username=username, password="password")
        return UserProfile.objects.create(
            user=user,
            role=UserProfile.ROLE_WORKER,
            skills=skills,
            verification_status=verification_status,
            latitude=latitude,
            longitude=longitude,
        )

    def fake_road_route(self, lat1, lon1, lat2, lon2):
        distance_km = 0.1 if str(lat2) == "13.9622745" else 7.5
        return {
            "distance_km": distance_km,
            "route_points": [[float(lat1), float(lon1)], [float(lat2), float(lon2)]],
        }

    def fetch_results(self, **params):
        with patch("apps.matching.services.fetch_road_route", self.fake_road_route):
            response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id, **params})
        self.assertEqual(response.status_code, 200)
        return response.data

    def test_ai_rank_keeps_verified_workers_above_unverified_ones(self):
        """The household now sees one list, so the AI ranking carries Smart
        Matching's rules too: verification outranks a nearer unverified
        worker, exactly as the deleted Smart Matching view did."""
        self.create_worker_profile(
            "verified-far-worker",
            ["House Cleaning"],
            verification_status="verified",
            latitude="13.9800000",
            longitude="121.5800000",
        )
        self.create_worker_profile("unverified-near-worker", ["House Cleaning"])

        data = self.fetch_results(rank="ai")

        self.assertEqual(data["rank"], "ai")
        self.assertEqual(data["results"][0]["worker_username"], "verified-far-worker")

    def test_ai_rank_orders_equally_verified_workers_by_their_score(self):
        self.create_worker_profile(
            "far-worker",
            ["House Cleaning"],
            latitude="13.9800000",
            longitude="121.5800000",
        )
        self.create_worker_profile("near-worker", ["House Cleaning"])

        results = self.fetch_results(rank="ai")["results"]

        self.assertEqual(results[0]["worker_username"], "near-worker")
        self.assertGreater(results[0]["ai_score"], results[1]["ai_score"])

    def test_default_rank_keeps_smart_matching_order(self):
        self.create_worker_profile(
            "verified-far-worker",
            ["House Cleaning"],
            verification_status="verified",
            latitude="13.9800000",
            longitude="121.5800000",
        )
        self.create_worker_profile("unverified-near-worker", ["House Cleaning"])

        data = self.fetch_results()

        self.assertEqual(data["rank"], "smart")
        self.assertEqual(data["results"][0]["worker_username"], "verified-far-worker")

    def test_every_result_carries_the_explainability_breakdown(self):
        self.create_worker_profile("skilled-worker", ["House Cleaning"])

        result = self.fetch_results(rank="ai")["results"][0]

        self.assertTrue(result["exact_skill_match"])
        self.assertGreater(result["ai_score"], 0)
        self.assertAlmostEqual(
            result["skill_contribution"]
            + result["proximity_contribution"]
            + result["rating_contribution"]
            + result["rate_contribution"]
            + result["certificate_contribution"]
            + result["history_contribution"],
            result["ai_score"],
            places=3,
        )

    def test_worker_without_location_is_kept_but_scores_zero(self):
        self.create_worker_profile("skilled-worker", ["House Cleaning"])
        self.create_worker_profile("no-location-worker", ["House Cleaning"], latitude=None, longitude=None)

        results = self.fetch_results(rank="ai")["results"]
        scores = {item["worker_username"]: item["ai_score"] for item in results}

        self.assertEqual(scores["no-location-worker"], 0.0)
        self.assertEqual(results[-1]["worker_username"], "no-location-worker")

    def test_smart_rank_carries_the_same_ai_score_as_the_ai_rank(self):
        """AGENTS.md I.C: both scores on every result. The Smart order used
        to send placeholder zeros, which read as "0% match"."""
        self.create_worker_profile("skilled-worker", ["House Cleaning"])

        smart = self.fetch_results()["results"][0]
        ai = self.fetch_results(rank="ai")["results"][0]

        self.assertGreater(smart["ai_score"], 0)
        self.assertTrue(smart["exact_skill_match"])
        self.assertEqual(smart["ai_score"], ai["ai_score"])
        self.assertEqual(smart["skill_contribution"], ai["skill_contribution"])

    def test_worker_list_rounds_the_score_like_the_applicant_card(self):
        """M2: one pair, one number. The list used to add the two rounded
        parts (0.41 + 0.20 = 0.61) while the applicant card rounded the
        whole 0.6012 to 0.60."""
        from apps.matching.recommendations import get_recommended_workers

        self.create_worker_profile("two-skill-worker", ["House Cleaning", "Laundry"])
        result = self.fetch_results(rank="ai")["results"][0]
        profile = UserProfile.objects.get(user__username="two-skill-worker")
        raw = get_recommended_workers(self.job, [profile])[0]

        self.assertEqual(result["ai_score"], round(raw["ai_score"], 2))
        self.assertAlmostEqual(
            result["skill_contribution"]
            + result["proximity_contribution"]
            + result["rating_contribution"]
            + result["rate_contribution"]
            + result["certificate_contribution"]
            + result["history_contribution"],
            result["ai_score"],
            places=6,
        )

    def test_ai_view_lists_workers_with_another_skill_after_the_ones_who_fit(self):
        """The radius is the only filter: a worker whose skill doesn't fit
        is still available inside it, ranked below every worker whose skill
        does -- even a verified one ranks below a skill match."""
        self.create_worker_profile("skilled-worker", ["House Cleaning"])
        self.create_worker_profile(
            "verified-electrician-next-door", ["Electrical Work"], verification_status="verified"
        )

        results = self.fetch_results(rank="ai")["results"]

        self.assertEqual(
            [item["worker_username"] for item in results],
            ["skilled-worker", "verified-electrician-next-door"],
        )
        self.assertTrue(results[0]["matches_skill"])
        self.assertFalse(results[1]["matches_skill"])

    def test_all_radius_lists_every_worker_the_job_can_reach(self):
        """'All' means every worker, skill or not -- the household asked why
        12 registered workers showed as 2."""
        self.job.geographic_boundary = "unlimited"
        self.job.max_distance_km = 999999
        self.job.save(update_fields=["geographic_boundary", "max_distance_km"])
        for index in range(3):
            self.create_worker_profile(f"cleaner-{index}", ["House Cleaning"])
        for index in range(4):
            self.create_worker_profile(f"other-{index}", ["Plumbing"])

        names = [item["worker_username"] for item in self.fetch_results(rank="ai")["results"]]

        self.assertEqual(len(names), 7)
        self.assertEqual({name.split("-")[0] for name in names[:3]}, {"cleaner"})

    def test_scoring_does_not_route_workers_already_outside_the_radius(self):
        """Road distance is never shorter than straight-line, so the AI pass
        skips routing for anyone outside the radius as the crow flies, the
        same shortcut Smart Matching takes."""
        self.job.geographic_boundary = "1km"
        self.job.max_distance_km = 1.0
        self.job.save(update_fields=["geographic_boundary", "max_distance_km"])
        self.create_worker_profile("far-away-worker", ["House Cleaning"], latitude="14.0700000", longitude="121.6200000")
        calls = []

        def counting_route(lat1, lon1, lat2, lon2):
            calls.append((lat2, lon2))
            return self.fake_road_route(lat1, lon1, lat2, lon2)

        with patch("apps.matching.services.fetch_road_route", counting_route):
            response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id, "rank": "ai"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(calls, [])


JOB_SITE = ("13.9622745", "121.5632841")


def _route_for(distances):
    """Fake fetch_road_route: distance keyed by the worker's latitude string;
    an Exception value is raised instead (routing service failure)."""

    def fake(lat1, lon1, lat2, lon2):
        outcome = distances.get(str(lat2), 1.0)
        if isinstance(outcome, Exception):
            raise outcome
        return {"distance_km": outcome, "route_points": []}

    return fake


@override_settings(
    ENABLE_JOB_MATCH_NOTIFICATIONS=True, JOB_MATCH_NOTIFY_THRESHOLD=0.5, BACKGROUND_TASK_BACKEND="sync"
)
class JobMatchNotificationTaskTests(TestCase):
    """The job-match pass runs after the job commits, outside the request,
    and is safe to run more than once."""

    def setUp(self):
        self.household = User.objects.create_user(username="notify-household", password="password")
        UserProfile.objects.create(user=self.household, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified")
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.household.id})}"

    def make_worker(self, username, skills=("House Cleaning",), latitude=JOB_SITE[0], longitude=JOB_SITE[1], **extra):
        user = User.objects.create_user(username=username, password="password")
        # Only verified workers are alerted (flow audit, 2026-11-04).
        extra.setdefault("verification_status", "verified")
        UserProfile.objects.create(
            user=user, role=UserProfile.ROLE_WORKER, skills=list(skills), latitude=latitude, longitude=longitude, **extra
        )
        return user

    def make_job(self, **extra):
        values = dict(
            household=self.household, title="Cleaning job", job_type="House Cleaning", required_skill="House Cleaning",
            schedule="Flexible", location_label="Isabang, Tayabas", latitude=JOB_SITE[0], longitude=JOB_SITE[1],
            service_rate="500.00", status=JobPosting.STATUS_OPEN, max_distance_km=10.0, geographic_boundary="10km",
        )
        values.update(extra)
        return JobPosting.objects.create(**values)

    def post_job(self):
        return self.client.post(
            reverse("job-list"),
            {
                "title": "Cleaning job", "job_type": "House Cleaning", "required_skill": "House Cleaning",
                "schedule": "Saturday", "location_label": "Isabang, Tayabas", "latitude": JOB_SITE[0],
                "longitude": JOB_SITE[1], "service_rate": "500.00", "geographic_boundary": "10km", "max_distance_km": 10,
                "job_start_date": (timezone.localdate() + timedelta(days=3)).isoformat(),
            },
            content_type="application/json",
        )

    def notified(self, job=None):
        rows = Notification.objects.filter(notification_type=Notification.TYPE_JOB_MATCH)
        if job is not None:
            rows = rows.filter(related_job_id=job.id)
        return sorted(rows.values_list("recipient__username", flat=True))

    def run_pass(self, job, distances=None):
        from apps.matching.tasks import run_job_match_notifications

        with patch("apps.matching.services.fetch_road_route", side_effect=_route_for(distances or {})):
            return run_job_match_notifications(job.id)

    # --- request / commit behaviour --------------------------------------

    def test_post_does_no_scoring_routing_or_notifying_during_the_request(self):
        self.make_worker("cleaner")
        with patch("apps.matching.services.fetch_road_route") as route, patch(
            "apps.matching.tasks.score_pair_with_distance"
        ) as score, patch("apps.matching.tasks.create_notification") as notify, self.captureOnCommitCallbacks(
            execute=False
        ) as callbacks:
            response = self.post_job()

        self.assertEqual(response.status_code, 201)
        route.assert_not_called()
        score.assert_not_called()
        notify.assert_not_called()
        self.assertEqual(len(callbacks), 1, "exactly one on_commit callback is scheduled")
        self.assertEqual(self.notified(), [])

    def test_after_commit_the_pass_is_enqueued_with_the_job_id(self):
        from apps.matching.tasks import JOB_MATCH_TASK_TIMEOUT_SECONDS, run_job_match_notifications

        with patch("apps.jobs.views.enqueue") as enqueue, self.captureOnCommitCallbacks(execute=True):
            response = self.post_job()

        enqueue.assert_called_once_with(
            run_job_match_notifications, response.data["id"], timeout=JOB_MATCH_TASK_TIMEOUT_SECONDS
        )

    def test_rolled_back_create_enqueues_nothing(self):
        from django.db import transaction

        with patch("apps.jobs.views.enqueue") as enqueue, self.captureOnCommitCallbacks(execute=True) as callbacks:
            with self.assertRaises(RuntimeError):
                with transaction.atomic():
                    self.assertEqual(self.post_job().status_code, 201)
                    raise RuntimeError("roll the job back")

        enqueue.assert_not_called()
        self.assertEqual(callbacks, [])
        self.assertFalse(JobPosting.objects.exists())

    def test_post_end_to_end_with_sync_backend_notifies_after_commit(self):
        self.make_worker("cleaner")
        with patch("apps.matching.services.fetch_road_route", side_effect=_route_for({})), \
                self.captureOnCommitCallbacks(execute=True):
            self.post_job()
        self.assertEqual(self.notified(), ["cleaner"])

    def test_disabled_setting_schedules_nothing(self):
        with override_settings(ENABLE_JOB_MATCH_NOTIFICATIONS=False), patch("apps.jobs.views.enqueue") as enqueue, \
                self.captureOnCommitCallbacks(execute=True):
            self.post_job()
        enqueue.assert_not_called()

    # --- the pass itself --------------------------------------------------

    def test_pass_notifies_matching_workers_only(self):
        self.make_worker("cleaner")
        self.make_worker("far-cleaner", latitude="14.0500000")
        self.make_worker("plumber", skills=["Plumbing"])
        job = self.make_job()

        sent = self.run_pass(job, {"14.0500000": 25.0})

        self.assertEqual(sent, 1)
        self.assertEqual(self.notified(job), ["cleaner"])
        note = Notification.objects.get(notification_type=Notification.TYPE_JOB_MATCH)
        self.assertEqual(note.related_job_id, job.id)
        self.assertEqual(note.action_type, Notification.ACTION_JOB_DETAIL)

    def test_running_twice_creates_no_duplicate_notifications(self):
        self.make_worker("cleaner")
        self.make_worker("cleaner-2", latitude="13.9630000")
        job = self.make_job()

        self.assertEqual(self.run_pass(job), 2)
        self.assertEqual(self.run_pass(job), 0)
        self.assertEqual(self.notified(job), ["cleaner", "cleaner-2"])

    def test_overlapping_runs_are_stopped_by_the_database_constraint(self):
        from apps.matching import tasks

        worker = self.make_worker("cleaner")
        job = self.make_job()
        Notification.objects.create(
            recipient=worker, notification_type=Notification.TYPE_JOB_MATCH, title="x", message="x", related_job_id=job.id
        )
        profile = UserProfile.objects.get(user=worker)

        self.assertFalse(tasks._notify(job, profile, {"ai_score": 0.9}))
        self.assertEqual(self.notified(job), ["cleaner"])

    def test_routing_failure_for_one_worker_does_not_stop_the_others(self):
        self.make_worker("unroutable", latitude="13.9630000")
        self.make_worker("routable", latitude="13.9640000")
        job = self.make_job()

        self.run_pass(job, {"13.9630000": OSError("routing service down")})

        # The unroutable worker falls back to straight-line distance (~0.1 km).
        self.assertEqual(self.notified(job), ["routable", "unroutable"])

    def test_routing_returning_nothing_falls_back_to_straight_line(self):
        from apps.matching import tasks

        self.make_worker("cleaner", latitude="13.9630000")
        job = self.make_job()
        with patch("apps.matching.services.fetch_road_route", return_value=None), \
                self.assertLogs("apps.matching.tasks", level="INFO") as logs:
            sent = tasks.run_job_match_notifications(job.id)

        self.assertEqual(sent, 1)
        self.assertTrue(any("routing_fallbacks=1" in line for line in logs.output), logs.output)
        self.assertTrue(any("job-match: start" in line for line in logs.output))

    def test_one_workers_scoring_error_does_not_stop_the_others(self):
        from apps.matching import tasks

        self.make_worker("cleaner")
        self.make_worker("broken", latitude="13.9630000")
        job = self.make_job()
        real_score = tasks.score_pair_with_distance

        def flaky(job_, profile, distance_km, credentials=None):
            if profile.user.username == "broken":
                raise ValueError("bad worker data")
            return real_score(job_, profile, distance_km, credentials)

        with patch("apps.matching.tasks.score_pair_with_distance", side_effect=flaky):
            self.run_pass(job)
        self.assertEqual(self.notified(job), ["cleaner"])

    def test_a_worker_whose_skill_does_not_fit_is_not_alerted_however_strong_everything_else(self):
        """Distance, rating, rate fit, certificates and history can add up to
        0.6 without any skill fit, so the alert asks for the skill to fit too."""
        from apps.accounts.models import WorkerCertification
        from apps.matching.recommendations import score_pair_with_distance

        laundry = self.make_worker(
            "laundry-only", skills=("Laundry",), average_rating="5.0", rating_count=3, daily_rate="400.00"
        )
        WorkerCertification.objects.create(
            worker=laundry, certificate_name="Housekeeping NC II", verification_status="approved"
        )
        for _ in range(6):
            past = self.make_job(status=JobPosting.STATUS_COMPLETED)
            JobApplication.objects.create(job=past, worker=laundry, status=JobApplication.STATUS_COMPLETED)
        job = self.make_job()

        # The score alone would clear the 0.5 bar ...
        from apps.matching.recommendations import load_credentials

        profile = laundry.profile
        scored = score_pair_with_distance(job, profile, 0.0, load_credentials([profile])[laundry.id])
        self.assertGreaterEqual(scored["ai_score"], 0.5)
        self.assertEqual(scored["skill_similarity"], 0)

        self.run_pass(job)

        # ... but nobody is told about a job their skill doesn't fit.
        self.assertEqual(self.notified(job), [])

    def test_deleted_or_closed_job_exits_quietly(self):
        from apps.matching.tasks import run_job_match_notifications

        self.make_worker("cleaner")
        closed = self.make_job(status=JobPosting.STATUS_CANCELLED)
        deleted = self.make_job()
        deleted_id = deleted.id
        deleted.delete()

        with patch("apps.matching.services.fetch_road_route") as route:
            self.assertEqual(run_job_match_notifications(closed.id), 0)
            self.assertEqual(run_job_match_notifications(deleted_id), 0)
        route.assert_not_called()
        self.assertEqual(self.notified(), [])

    def test_exact_skill_match_is_notified_despite_score_dilution_from_other_skills(self):
        self.make_worker("multi-skill", skills=["House Cleaning", "Cooking", "Laundry", "Gardening"])
        job = self.make_job()
        self.run_pass(job, {JOB_SITE[0]: 5.0})
        self.assertEqual(self.notified(job), ["multi-skill"])

    def test_suspended_or_inactive_workers_are_never_notified(self):
        self.make_worker("blocked-permanent", is_blocked=True)
        self.make_worker("blocked-timed", is_blocked=True, blocked_until=timezone.now() + timedelta(days=1))
        self.make_worker("blocked-expired", is_blocked=True, blocked_until=timezone.now() - timedelta(days=1))
        self.make_worker("eligible-worker")
        inactive = self.make_worker("inactive-worker")
        inactive.is_active = False
        inactive.save(update_fields=["is_active"])
        job = self.make_job()

        self.run_pass(job)
        self.assertEqual(self.notified(job), ["blocked-expired", "eligible-worker"])


class BackgroundDispatchTests(TestCase):
    def test_sync_backend_runs_inline(self):
        from apps.common.background import enqueue

        calls = []
        with override_settings(BACKGROUND_TASK_BACKEND="sync"):
            enqueue(calls.append, 7)
        self.assertEqual(calls, [7])

    def test_thread_backend_runs_in_a_daemon_thread(self):
        import threading

        from apps.common.background import enqueue

        seen = []
        with override_settings(BACKGROUND_TASK_BACKEND="thread"):
            thread = enqueue(lambda value: seen.append((value, threading.current_thread().name)), 3)
        thread.join(timeout=5)
        self.assertTrue(thread.daemon)
        self.assertEqual(seen[0][0], 3)
        self.assertNotEqual(seen[0][1], threading.current_thread().name)

    def test_django_q_backend_queues_by_dotted_path(self):
        from apps.common.background import enqueue
        from apps.matching.tasks import run_job_match_notifications

        with override_settings(BACKGROUND_TASK_BACKEND="django_q"), patch("django_q.tasks.async_task") as async_task:
            enqueue(run_job_match_notifications, 42, timeout=600)
        args, kwargs = async_task.call_args
        self.assertEqual(args, ("apps.matching.tasks.run_job_match_notifications", 42))
        self.assertEqual(kwargs["timeout"], 600)

    def test_unknown_backend_is_rejected(self):
        from apps.common.background import enqueue

        with override_settings(BACKGROUND_TASK_BACKEND="celery"), self.assertRaises(ValueError):
            enqueue(print, 1)


class RadiusWithoutRoutingTests(TestCase):
    """When the routing service is down the radius must still hold (AGENTS.md
    I.B): straight-line distance stands in for the missing road distance."""

    def setUp(self):
        RecommendedWorkersRankingTests.setUp(self)
        self.near = RecommendedWorkersRankingTests.create_worker_profile(
            self, "near-worker", ["House Cleaning"], verification_status="verified"
        )
        self.far = RecommendedWorkersRankingTests.create_worker_profile(
            self, "far-worker", ["House Cleaning"], verification_status="verified",
            latitude="14.3000000", longitude="121.9000000",
        )
        self.no_route = {"distance_km": None, "route_points": []}

    def test_smart_matching_excludes_workers_beyond_radius_without_routing(self):
        with patch("apps.matching.services.get_road_route_for_match", return_value=self.no_route):
            response = self.client.get(reverse("recommended-workers"), {"job_id": self.job.id})

        usernames = [row["worker_username"] for row in response.json()["results"]]
        self.assertIn("near-worker", usernames)
        self.assertNotIn("far-worker", usernames)

    def test_ai_recommendation_keeps_nearby_job_without_routing(self):
        from apps.matching.recommendations import get_recommended_jobs

        with patch("apps.matching.recommendations.get_road_route_for_match", return_value=self.no_route):
            near_jobs = [row["job"].id for row in get_recommended_jobs(self.near.user)]
            far_jobs = [row["job"].id for row in get_recommended_jobs(self.far.user)]

        self.assertIn(self.job.id, near_jobs)
        self.assertNotIn(self.job.id, far_jobs)

    def test_ai_recommendation_keeps_a_job_with_openings_after_its_first_hire(self):
        from apps.jobs.models import JobApplication
        from apps.matching.recommendations import get_recommended_jobs

        JobPosting.objects.filter(pk=self.job.pk).update(worker_slots=2, status=JobPosting.STATUS_ASSIGNED)
        JobApplication.objects.create(job=self.job, worker=self.far.user, status=JobApplication.STATUS_HIRED)
        with patch("apps.matching.recommendations.get_road_route_for_match", return_value=self.no_route):
            self.assertIn(self.job.id, [row["job"].id for row in get_recommended_jobs(self.near.user)])

        JobPosting.objects.filter(pk=self.job.pk).update(worker_slots=1)
        with patch("apps.matching.recommendations.get_road_route_for_match", return_value=self.no_route):
            self.assertNotIn(self.job.id, [row["job"].id for row in get_recommended_jobs(self.near.user)])


class RecommendedJobsLeaveOutTests(TestCase):
    """Find Jobs for Me recommends only jobs the worker's skills fit and can
    still apply to (Find Jobs audit, 2026-11-12)."""

    def setUp(self):
        RecommendedWorkersRankingTests.setUp(self)
        self.worker = RecommendedWorkersRankingTests.create_worker_profile(
            self, "audit-worker", ["House Cleaning"], verification_status="verified"
        ).user
        self.route = {"distance_km": 0.2, "route_points": []}

    def recommended_ids(self):
        from apps.matching.recommendations import get_recommended_jobs

        with patch("apps.matching.recommendations.get_road_route_for_match", return_value=self.route):
            return [row["job"].id for row in get_recommended_jobs(self.worker)]

    def test_a_nearby_job_no_skill_fits_is_not_recommended(self):
        elder_care = JobPosting.objects.create(
            household=self.household, title="Elder care", job_type="Elder Care", required_skill="Elder Care",
            schedule="Flexible schedule", location_label="Isabang, Tayabas",
            latitude="13.9622745", longitude="121.5632841", service_rate="500.00", max_distance_km=10.0,
        )

        ids = self.recommended_ids()
        self.assertIn(self.job.id, ids)
        self.assertNotIn(elder_care.id, ids)

    def test_jobs_already_applied_to_are_left_out_until_the_worker_may_apply_again(self):
        application = JobApplication.objects.create(
            job=self.job, worker=self.worker, status=JobApplication.STATUS_PENDING
        )
        for status in [
            JobApplication.STATUS_PENDING,
            JobApplication.STATUS_HIRE_REQUESTED,
            JobApplication.STATUS_REJECTED,
        ]:
            JobApplication.objects.filter(pk=application.pk).update(status=status)
            self.assertNotIn(self.job.id, self.recommended_ids(), status)

        for status in [JobApplication.STATUS_WITHDRAWN, JobApplication.STATUS_CLOSED]:
            JobApplication.objects.filter(pk=application.pk).update(status=status)
            self.assertIn(self.job.id, self.recommended_ids(), status)


class RecommendedJobsEmptyReasonTests(TestCase):
    """An empty "Find Jobs for Me" says why. It always blamed the households'
    search radius, even for a worker who had already applied to the only job
    that fits, posted with no radius at all (2026-12-03)."""

    def setUp(self):
        RecommendedWorkersRankingTests.setUp(self)
        JobPosting.objects.filter(pk=self.job.pk).update(geographic_boundary="unlimited", max_distance_km=999999.0)
        self.profile = RecommendedWorkersRankingTests.create_worker_profile(
            self, "reason-worker", ["House Cleaning"], daily_rate="500.00"
        )
        self.worker = self.profile.user
        self.client.defaults["HTTP_AUTHORIZATION"] = f"Bearer {create_jwt_token({'user_id': self.worker.id})}"
        self.route = {"distance_km": 4.0, "route_points": []}

    def fetch(self):
        with patch("apps.matching.recommendations.get_road_route_for_match", return_value=self.route):
            response = self.client.get(reverse("recommended-jobs"))
        self.assertEqual(response.status_code, 200)
        return response.json()

    def assert_reason(self, reason):
        from apps.matching.recommendations import EMPTY_MESSAGES

        data = self.fetch()
        self.assertEqual(data["results"], [])
        self.assertEqual(data["empty_reason"], reason)
        self.assertEqual(data["empty_message"], EMPTY_MESSAGES[reason])

    def test_a_list_with_results_carries_no_reason(self):
        data = self.fetch()
        self.assertEqual([row["job"]["id"] for row in data["results"]], [self.job.id])
        self.assertEqual(data["empty_reason"], "")
        self.assertEqual(data["empty_message"], "")

    def test_already_applied_or_invited_is_named_not_the_radius(self):
        application = JobApplication.objects.create(job=self.job, worker=self.worker)
        for status in [
            JobApplication.STATUS_PENDING,
            JobApplication.STATUS_HIRE_REQUESTED,
            JobApplication.STATUS_REJECTED,
        ]:
            JobApplication.objects.filter(pk=application.pk).update(status=status)
            self.assert_reason("already_applied")

    def test_out_of_range_when_a_fitting_job_is_beyond_its_radius(self):
        JobPosting.objects.filter(pk=self.job.pk).update(geographic_boundary="1km", max_distance_km=1.0)
        self.assert_reason("out_of_range")

    def test_out_of_range_wins_when_only_some_fitting_jobs_were_applied_to(self):
        JobPosting.objects.filter(pk=self.job.pk).update(geographic_boundary="1km", max_distance_km=1.0)
        applied = JobPosting.objects.create(
            household=self.household, title="Second", job_type="House Cleaning", required_skill="House Cleaning",
            schedule="Flexible schedule", location_label="Isabang, Tayabas", latitude="13.9622745",
            longitude="121.5632841", service_rate="500.00", geographic_boundary="unlimited", max_distance_km=999999.0,
        )
        JobApplication.objects.create(job=applied, worker=self.worker)
        self.assert_reason("out_of_range")

    def test_no_skill_fit(self):
        JobPosting.objects.filter(pk=self.job.pk).update(required_skill="Welding", job_type="Welding")
        self.assert_reason("no_skill_fit")

    def test_no_open_jobs(self):
        JobPosting.objects.filter(pk=self.job.pk).update(status=JobPosting.STATUS_CANCELLED)
        self.assert_reason("no_open_jobs")

    def test_own_profile_gaps(self):
        UserProfile.objects.filter(pk=self.profile.pk).update(skills=[])
        self.assert_reason("no_skills")
        UserProfile.objects.filter(pk=self.profile.pk).update(skills=["House Cleaning"], latitude=None, longitude=None)
        self.assert_reason("no_location")


class ApproximateRouteTests(TestCase):
    def test_route_stops_at_the_grid_cell_around_the_approximate_pin(self):
        from apps.jobs.privacy import approximate_route

        route = [[13.96, 121.56], [13.97, 121.565], [13.9795, 121.5648], [13.9833, 121.5652]]
        # Approximate pin (13.98, 121.56 after snapping to the 0.01 grid).
        cut = approximate_route(route, 13.98, 121.56)
        self.assertEqual(cut[0], [13.96, 121.56])
        self.assertEqual(cut[-1], [13.98, 121.56])
        # Nothing finer than the cell: the exact last points are not sent.
        self.assertNotIn([13.9833, 121.5652], cut)
        self.assertNotIn([13.9795, 121.5648], cut)

    def test_no_pin_or_no_route_sends_nothing(self):
        from apps.jobs.privacy import approximate_route

        self.assertEqual(approximate_route([], 13.98, 121.57), [])
        self.assertEqual(approximate_route([[13.9, 121.5]], None, None), [])


class SmartMatchingCategoriesTests(TestCase):
    """Smart Matching scores six categories (AGENTS.md I.C): skill fit 40%,
    distance 15%, rating 15%, rate fit 10%, certificates 10% and employment
    history 10%."""

    def setUp(self):
        self.household = User.objects.create_user(username="cat-household", password="password")
        UserProfile.objects.create(user=self.household, role=UserProfile.ROLE_HOUSEHOLD)
        self.job = self.make_job("House Cleaning")
        self.worker = self.make_worker("cat-worker", ["House Cleaning"])

    def make_job(self, skill, status=JobPosting.STATUS_OPEN):
        return JobPosting.objects.create(
            household=self.household, title=f"{skill} job", job_type=skill, required_skill=skill,
            schedule="Flexible", location_label="Isabang, Tayabas", latitude="13.9622745",
            longitude="121.5632841", service_rate="500.00", max_distance_km=10.0,
            geographic_boundary="10km", status=status,
        )

    def make_worker(self, username, skills):
        user = User.objects.create_user(username=username, password="password")
        return UserProfile.objects.create(
            user=user, role=UserProfile.ROLE_WORKER, skills=skills, verification_status="verified",
            latitude="13.9622745", longitude="121.5632841",
        )

    def certify(self, profile, name, status="approved", expiry=None):
        from apps.accounts.models import WorkerCertification

        return WorkerCertification.objects.create(
            worker=profile.user, certificate_name=name, verification_status=status, expiry_date=expiry
        )

    def complete_jobs(self, profile, skill, count):
        for _ in range(count):
            done = self.make_job(skill, status=JobPosting.STATUS_COMPLETED)
            JobApplication.objects.create(job=done, worker=profile.user, status=JobApplication.STATUS_COMPLETED)

    def score(self, job=None, profile=None, distance_km=0.0):
        from apps.matching.recommendations import score_pair_with_distance

        return score_pair_with_distance(job or self.job, profile or self.worker, distance_km)

    def test_weights_add_up_to_one(self):
        from apps.matching import recommendations as r

        self.assertAlmostEqual(
            r.SKILL_WEIGHT + r.PROXIMITY_WEIGHT + r.RATING_WEIGHT + r.RATE_WEIGHT
            + r.CERTIFICATE_WEIGHT + r.HISTORY_WEIGHT,
            1.0,
        )

    def test_every_catalog_skill_has_certificate_keywords(self):
        from apps.common.skills import SKILL_CATALOG
        from apps.matching.recommendations import CERTIFICATE_KEYWORDS

        for name in SKILL_CATALOG:
            self.assertIn(normalize_skill_label(name), CERTIFICATE_KEYWORDS, name)

    def test_no_credentials_scores_skill_distance_and_the_neutral_rating_and_rate(self):
        """An unrated worker with no listed rate: 0.40 skill + 0.15 distance
        + 0.075 (2.5 of 5 rating) + 0.05 (half the rate category)."""
        result = self.score()

        self.assertAlmostEqual(result["ai_score"], 0.675, places=3)
        self.assertEqual(result["certificate_contribution"], 0)
        self.assertEqual(result["history_contribution"], 0)
        self.assertEqual(result["certificate_match"], "none")
        self.assertEqual(result["history_jobs"], 0)

    def test_a_perfect_worker_scores_a_full_hundred(self):
        UserProfile.objects.filter(pk=self.worker.pk).update(
            average_rating="5.0", rating_count=4, daily_rate="450.00"
        )
        self.worker.refresh_from_db()
        self.certify(self.worker, "Housekeeping NC II")
        self.complete_jobs(self.worker, "House Cleaning", 5)

        result = self.score()

        self.assertAlmostEqual(result["ai_score"], 1.0, places=3)
        self.assertAlmostEqual(result["certificate_contribution"], 0.1, places=4)
        self.assertAlmostEqual(result["history_contribution"], 0.1, places=4)
        self.assertAlmostEqual(result["rating_contribution"], 0.15, places=4)
        self.assertAlmostEqual(result["rate_contribution"], 0.1, places=4)
        self.assertEqual(result["certificate_match"], "relevant")

    def test_only_an_approved_unexpired_certificate_counts(self):
        yesterday = timezone.localdate() - timedelta(days=1)
        self.certify(self.worker, "Housekeeping NC II", status="pending")
        self.certify(self.worker, "Housekeeping Level 1", status="rejected")
        self.certify(self.worker, "Housekeeping Level 2", expiry=yesterday)

        self.assertEqual(self.score()["certificate_match"], "none")

        self.certify(self.worker, "Housekeeping Level 3", expiry=timezone.localdate())
        self.assertEqual(self.score()["certificate_match"], "relevant")

    def test_a_certificate_for_something_else_earns_half_the_category(self):
        self.certify(self.worker, "Plumbing NC II")

        result = self.score()

        self.assertEqual(result["certificate_match"], "other")
        self.assertAlmostEqual(result["certificate_contribution"], 0.05, places=4)

    def test_history_counts_completed_jobs_in_the_jobs_own_skill_up_to_five(self):
        self.complete_jobs(self.worker, "House Cleaning", 3)
        self.complete_jobs(self.worker, "Laundry", 4)

        result = self.score()
        self.assertEqual(result["history_jobs"], 3)
        self.assertAlmostEqual(result["history_contribution"], 0.06, places=4)

        self.complete_jobs(self.worker, "House Cleaning", 4)
        result = self.score()
        self.assertEqual(result["history_jobs"], 7)
        self.assertAlmostEqual(result["history_contribution"], 0.1, places=4)

    def test_unfinished_applications_are_not_history(self):
        done = self.make_job("House Cleaning", status=JobPosting.STATUS_COMPLETED)
        for status in (JobApplication.STATUS_PENDING, JobApplication.STATUS_HIRED, JobApplication.STATUS_REJECTED):
            JobApplication.objects.create(job=done, worker=self.worker.user, status=status)
            done = self.make_job("House Cleaning", status=JobPosting.STATUS_COMPLETED)

        self.assertEqual(self.score()["history_jobs"], 0)

    def test_history_depends_on_the_job_so_it_reorders_a_workers_recommended_jobs(self):
        """Find Jobs for Me scores one worker against many jobs: history in
        Laundry must lift the Laundry job above an equally near cleaning job."""
        from apps.matching.recommendations import get_recommended_jobs

        profile = self.make_worker("two-skills", ["House Cleaning", "Laundry"])
        laundry_job = self.make_job("Laundry")
        self.complete_jobs(profile, "Laundry", 5)

        with patch("apps.matching.recommendations.get_road_route_for_match",
                   return_value={"distance_km": 0.2, "route_points": []}):
            rows = get_recommended_jobs(profile.user)
        scores = {row["job"].id: row["ai_score"] for row in rows}

        self.assertGreater(scores[laundry_job.id], scores[self.job.id])
        self.assertEqual(rows[0]["job"].id, laundry_job.id)

    def test_a_skill_mismatch_scores_at_most_sixty_whatever_else_is_perfect(self):
        from apps.matching.recommendations import score_pair_with_distance

        other = self.make_worker("laundry-worker", ["Laundry"])
        UserProfile.objects.filter(pk=other.pk).update(average_rating="5.0", rating_count=4, daily_rate="400.00")
        other.refresh_from_db()
        self.certify(other, "Housekeeping NC II")
        self.complete_jobs(other, "House Cleaning", 9)

        result = score_pair_with_distance(self.job, other, 0.0)

        self.assertEqual(result["skill_similarity"], 0)
        self.assertAlmostEqual(result["ai_score"], 0.6, places=3)

    def test_an_unrated_worker_earns_half_the_rating_category(self):
        result = self.score()

        self.assertTrue(result["rating_is_default"])
        self.assertEqual(result["rating_value"], 2.5)
        self.assertAlmostEqual(result["rating_contribution"], 0.075, places=4)

    def test_rating_counts_as_a_share_of_five(self):
        UserProfile.objects.filter(pk=self.worker.pk).update(average_rating="4.0", rating_count=2)
        self.worker.refresh_from_db()

        result = self.score()

        self.assertFalse(result["rating_is_default"])
        self.assertEqual(result["rating_value"], 4.0)
        self.assertAlmostEqual(result["rating_contribution"], 0.12, places=4)

    def set_rate(self, **fields):
        UserProfile.objects.filter(pk=self.worker.pk).update(**fields)
        self.worker.refresh_from_db()

    def test_a_rate_at_or_under_the_jobs_pay_earns_the_full_category(self):
        self.set_rate(daily_rate="500.00")
        within = self.score()
        self.set_rate(daily_rate="350.00")
        cheaper = self.score()

        self.assertEqual(within["rate_match"], "within")
        self.assertAlmostEqual(within["rate_contribution"], 0.1, places=4)
        self.assertAlmostEqual(cheaper["rate_contribution"], 0.1, places=4)

    def test_a_rate_above_the_jobs_pay_earns_pay_over_rate(self):
        self.set_rate(daily_rate="1000.00")

        result = self.score()

        self.assertEqual(result["rate_match"], "above")
        self.assertAlmostEqual(result["rate_contribution"], 0.05, places=4)

    def test_no_listed_rate_earns_half_the_category(self):
        result = self.score()

        self.assertEqual(result["rate_match"], "unknown")
        self.assertAlmostEqual(result["rate_contribution"], 0.05, places=4)

    def test_rate_is_compared_in_the_jobs_own_unit(self):
        hourly_job = self.make_job("House Cleaning")
        JobPosting.objects.filter(pk=hourly_job.pk).update(rate_type="per_hour", service_rate="100.00")
        hourly_job.refresh_from_db()
        # A daily rate says nothing about an hourly job; an hourly one does.
        self.set_rate(daily_rate="800.00")
        self.assertEqual(self.score(hourly_job)["rate_match"], "unknown")
        self.set_rate(hourly_rate="150.00")
        self.assertEqual(self.score(hourly_job)["rate_match"], "above")
        self.assertAlmostEqual(self.score(hourly_job)["rate_contribution"], 0.1 * 100 / 150, places=4)

    def test_a_fixed_rate_job_is_compared_with_the_daily_rate_over_its_days(self):
        fixed_job = self.make_job("House Cleaning")
        JobPosting.objects.filter(pk=fixed_job.pk).update(
            rate_type="fixed", service_rate="1500.00", estimated_working_days=3
        )
        fixed_job.refresh_from_db()
        self.set_rate(daily_rate="400.00")
        self.assertEqual(self.score(fixed_job)["rate_match"], "within")
        self.set_rate(daily_rate="600.00")
        self.assertEqual(self.score(fixed_job)["rate_match"], "above")

    def test_rate_fit_depends_on_the_job_so_it_reorders_a_workers_recommended_jobs(self):
        from apps.matching.recommendations import get_recommended_jobs

        self.set_rate(daily_rate="600.00")
        cheap_job = self.make_job("House Cleaning")
        JobPosting.objects.filter(pk=cheap_job.pk).update(service_rate="1200.00")

        with patch("apps.matching.recommendations.get_road_route_for_match",
                   return_value={"distance_km": 0.2, "route_points": []}):
            rows = get_recommended_jobs(self.worker.user)
        scores = {row["job"].id: row["ai_score"] for row in rows}

        # Same skill, same distance: the job that pays 1,200 fits a 600 rate;
        # the one paying 500 does not.
        self.assertGreater(scores[cheap_job.id], scores[self.job.id])

    def test_the_household_list_breaks_the_score_into_six_parts_that_add_up(self):
        self.certify(self.worker, "Housekeeping NC II")
        self.complete_jobs(self.worker, "House Cleaning", 2)
        token = create_jwt_token({"user_id": self.household.id})

        with patch("apps.matching.services.fetch_road_route",
                   return_value={"distance_km": 0.1, "route_points": []}):
            response = self.client.get(
                reverse("recommended-workers"), {"job_id": self.job.id, "rank": "ai"},
                HTTP_AUTHORIZATION=f"Bearer {token}",
            )
        self.assertEqual(response.status_code, 200)
        row = response.data["results"][0]

        self.assertEqual(row["certificate_match"], "relevant")
        self.assertEqual(row["history_jobs"], 2)
        self.assertAlmostEqual(row["certificate_contribution"], 0.1, places=2)
        self.assertAlmostEqual(row["history_contribution"], 0.04, places=2)
        self.assertAlmostEqual(
            row["skill_contribution"] + row["proximity_contribution"]
            + row["rating_contribution"] + row["rate_contribution"]
            + row["certificate_contribution"] + row["history_contribution"],
            row["ai_score"],
            places=6,
        )

    def test_a_workers_credentials_load_in_two_queries_however_many_workers(self):
        from apps.matching.recommendations import load_credentials

        profiles = [self.make_worker(f"bulk-{index}", ["House Cleaning"]) for index in range(5)]
        for profile in profiles:
            self.certify(profile, "Housekeeping NC II")
            self.complete_jobs(profile, "House Cleaning", 1)

        with self.assertNumQueries(2):
            credentials = load_credentials(profiles)

        self.assertEqual(len(credentials), 5)
