"""Panel feedback, 2026-12-07: a job's hours (start and end time) and what it
requires of a worker."""

from django.contrib.auth.models import User
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import UserProfile
from apps.common.authentication import create_jwt_token
from apps.jobs.models import JobApplication, JobPosting
from apps.notifications.models import Notification

SOON = (timezone.localdate() + timezone.timedelta(days=7)).isoformat()


def job_payload(**extra):
    payload = {
        "title": "Evening cook",
        "job_type": "Cooking",
        "required_skill": "Cooking",
        "schedule_type": "One-Time",
        "location_label": "Calumpang, Tayabas City",
        "latitude": "13.9622745",
        "longitude": "121.5632841",
        "service_rate": "500.00",
        "worker_slots": 1,
        "job_start_date": SOON,
    }
    payload.update(extra)
    return payload


class JobHoursAndRequirementsTests(TestCase):
    def setUp(self):
        self.client = APIClient()
        self.household = User.objects.create_user(username="hrs-household", password="password")
        UserProfile.objects.create(
            user=self.household, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified"
        )
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {create_jwt_token({'user_id': self.household.id})}")

    def post(self, **extra):
        return self.client.post(reverse("job-list"), job_payload(**extra), format="json")

    def test_a_job_keeps_its_hours_and_requirements(self):
        response = self.post(
            start_time="08:30", end_time="17:00", requirements="Must cook Filipino dishes.\nOwn apron."
        )
        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(response.data["start_time"], "08:30")
        self.assertEqual(response.data["end_time"], "17:00")
        self.assertIn("Own apron.", response.data["requirements"])
        detail = self.client.get(reverse("job-detail", args=[response.data["id"]])).data
        self.assertEqual((detail["start_time"], detail["end_time"]), ("08:30", "17:00"))

    def test_hours_and_requirements_are_optional(self):
        response = self.post()
        self.assertEqual(response.status_code, 201, response.content)
        self.assertIsNone(response.data["start_time"])
        self.assertEqual(response.data["requirements"], "")

    def test_both_times_or_neither(self):
        response = self.post(start_time="08:30")
        self.assertEqual(response.status_code, 400)
        self.assertIn("end_time", response.json())

    def test_the_end_must_be_after_the_start(self):
        response = self.post(start_time="17:00", end_time="08:00")
        self.assertEqual(response.status_code, 400)
        self.assertIn("end_time", response.json())

    def test_requirements_are_capped(self):
        self.assertEqual(self.post(requirements="x" * 1001).status_code, 400)

    def test_editing_the_hours_tells_waiting_applicants(self):
        created = self.post(start_time="08:00", end_time="12:00").data
        worker = User.objects.create_user(username="hrs-worker", password="password")
        UserProfile.objects.create(user=worker, role=UserProfile.ROLE_WORKER, verification_status="verified")
        JobApplication.objects.create(job_id=created["id"], worker=worker)
        response = self.client.patch(
            reverse("job-detail", args=[created["id"]]), {"start_time": "09:00", "end_time": "13:00"}, format="json"
        )
        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual(response.data["start_time"], "09:00")
        note = Notification.objects.get(recipient=worker, title="Job details changed")
        self.assertIn("start time 8:00 AM → 9:00 AM", note.message)
        self.assertIn("end time 12:00 PM → 1:00 PM", note.message)

    def test_an_applicant_sees_the_hours_on_their_application(self):
        created = self.post(start_time="08:00", end_time="12:00", requirements="Bring a mask.").data
        worker = User.objects.create_user(username="hrs-worker2", password="password")
        UserProfile.objects.create(user=worker, role=UserProfile.ROLE_WORKER, verification_status="verified")
        job = JobPosting.objects.get(pk=created["id"])
        application = JobApplication.objects.create(job=job, worker=worker)
        from apps.jobs.serializers import JobApplicationSerializer

        data = JobApplicationSerializer(application, context={}).data
        self.assertEqual((data["job_start_time"], data["job_end_time"]), ("08:00", "12:00"))
        self.assertEqual(data["job_requirements"], "Bring a mask.")


class WorkerConfirmsFinishedTests(TestCase):
    """The worker says the work is finished, with optional proof; the
    household still decides when the job is done."""

    @staticmethod
    def _png():
        import io

        from PIL import Image

        buffer = io.BytesIO()
        Image.new("RGB", (8, 8), "white").save(buffer, format="PNG")
        return buffer.getvalue()

    MP4 = b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom" + b"\x00" * 64

    def setUp(self):
        from django.core.files.uploadedfile import SimpleUploadedFile
        from apps.jobs.models import CompletionProof  # noqa: F401

        self.upload = SimpleUploadedFile
        self.household = User.objects.create_user(username="cf-household", password="password")
        UserProfile.objects.create(
            user=self.household, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified"
        )
        self.worker = User.objects.create_user(username="cf-worker", password="password")
        UserProfile.objects.create(user=self.worker, role=UserProfile.ROLE_WORKER, verification_status="verified")
        self.other = User.objects.create_user(username="cf-other", password="password")
        UserProfile.objects.create(user=self.other, role=UserProfile.ROLE_WORKER, verification_status="verified")
        today = timezone.localdate()
        self.job = JobPosting.objects.create(
            household=self.household,
            title="Deep clean",
            job_type="Cleaning",
            required_skill="Cleaning",
            schedule_type="One-Time",
            location_label="Calumpang, Tayabas City",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
            job_start_date=today,
            job_end_date=today,
            status=JobPosting.STATUS_ASSIGNED,
        )
        self.application = JobApplication.objects.create(
            job=self.job, worker=self.worker, status=JobApplication.STATUS_HIRED
        )

    def as_user(self, user):
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {create_jwt_token({'user_id': user.id})}")
        return client

    def url(self):
        return reverse("job-application-confirm-completion", args=[self.application.id])

    def test_the_worker_confirms_and_the_household_is_told_once(self):
        client = self.as_user(self.worker)
        response = client.post(self.url(), {"note": "All rooms done."}, format="multipart")
        self.assertEqual(response.status_code, 200, response.content)
        self.assertIsNotNone(response.data["worker_confirmed_at"])
        self.assertEqual(response.data["completion_note"], "All rooms done.")
        self.assertEqual(response.data["status_stage"], "awaiting_confirmation")
        self.job.refresh_from_db()
        self.assertEqual(self.job.status, JobPosting.STATUS_ASSIGNED)  # not completed by the worker
        self.assertEqual(
            Notification.objects.filter(recipient=self.household, title="Worker says the job is finished").count(),
            1,
        )
        client.post(self.url(), {"note": "Updated."}, format="multipart")
        self.assertEqual(
            Notification.objects.filter(recipient=self.household, title="Worker says the job is finished").count(),
            1,
        )

    def test_photos_and_a_video_are_kept_and_the_household_can_open_them(self):
        photo = self.upload("room.png", self._png(), content_type="image/png")
        video = self.upload("clip.mp4", self.MP4, content_type="video/mp4")
        response = self.as_user(self.worker).post(
            self.url(), {"note": "Done", "photos": [photo], "video": video}, format="multipart"
        )
        self.assertEqual(response.status_code, 200, response.content)
        proofs = response.data["completion_proofs"]
        self.assertEqual(sorted(p["kind"] for p in proofs), ["photo", "video"])
        opened = self.as_user(self.household).get(reverse("job-completion-proof", args=[proofs[0]["id"]]))
        self.assertEqual(opened.status_code, 200)
        self.assertEqual(self.as_user(self.worker).get(reverse("job-completion-proof", args=[proofs[0]["id"]])).status_code, 200)

    def test_an_outsider_cannot_open_a_proof_or_confirm(self):
        photo = self.upload("room.png", self._png(), content_type="image/png")
        proofs = self.as_user(self.worker).post(self.url(), {"photos": [photo]}, format="multipart").data[
            "completion_proofs"
        ]
        outsider = self.as_user(self.other)
        self.assertEqual(outsider.get(reverse("job-completion-proof", args=[proofs[0]["id"]])).status_code, 404)
        self.assertEqual(outsider.post(self.url(), {}, format="multipart").status_code, 403)
        self.assertEqual(self.as_user(self.household).post(self.url(), {}, format="multipart").status_code, 403)

    def test_a_fake_video_and_too_many_photos_are_refused(self):
        client = self.as_user(self.worker)
        fake = self.upload("clip.mp4", b"not a video at all, just text", content_type="video/mp4")
        self.assertEqual(client.post(self.url(), {"video": fake}, format="multipart").status_code, 400)
        photos = [self.upload(f"p{i}.png", self._png(), content_type="image/png") for i in range(6)]
        self.assertEqual(client.post(self.url(), {"photos": photos}, format="multipart").status_code, 400)
        self.application.refresh_from_db()
        self.assertIsNone(self.application.worker_confirmed_at)

    def test_only_a_hired_worker_on_a_started_job_can_confirm(self):
        self.job.job_start_date = timezone.localdate() + timezone.timedelta(days=3)
        self.job.job_end_date = self.job.job_start_date
        self.job.save()
        response = self.as_user(self.worker).post(self.url(), {}, format="multipart")
        self.assertEqual(response.status_code, 400)
        self.assertIn("starts on", response.json()["detail"])
        self.job.job_start_date = self.job.job_end_date = timezone.localdate()
        self.job.save()
        self.application.status = JobApplication.STATUS_PENDING
        self.application.save()
        self.assertEqual(self.as_user(self.worker).post(self.url(), {}, format="multipart").status_code, 400)

    def test_the_household_can_still_mark_done_without_the_workers_confirmation(self):
        from apps.jobs.services import complete_job

        complete_job(self.job, self.household)
        self.job.refresh_from_db()
        self.assertEqual(self.job.status, JobPosting.STATUS_COMPLETED)
        self.assertEqual(self.as_user(self.worker).post(self.url(), {}, format="multipart").status_code, 400)

    def test_the_application_reports_who_can_confirm(self):
        mine = self.as_user(self.worker).get(reverse("job-application-detail", args=[self.application.id])) \
            if False else None
        from apps.jobs.serializers import JobApplicationSerializer
        from rest_framework.test import APIRequestFactory

        request = APIRequestFactory().get("/")
        request.user = self.worker
        data = JobApplicationSerializer(self.application, context={"request": request}).data
        self.assertTrue(data["can_confirm_completion"])
        request.user = self.household
        data = JobApplicationSerializer(self.application, context={"request": request}).data
        self.assertFalse(data["can_confirm_completion"])


class RepostCancelledJobTests(TestCase):
    """Panel feedback, 2026-12-07: post a cancelled job again with its details."""

    def setUp(self):
        self.household = User.objects.create_user(username="rp-household", password="password")
        UserProfile.objects.create(
            user=self.household, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified"
        )
        self.client = APIClient()
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {create_jwt_token({'user_id': self.household.id})}")
        created = self.client.post(
            reverse("job-list"),
            job_payload(start_time="08:00", end_time="12:00", requirements="Own tools"),
            format="json",
        )
        self.job_id = created.data["id"]

    def repost(self, **body):
        return self.client.post(reverse("job-repost", args=[self.job_id]), body, format="json")

    def cancel(self):
        self.client.patch(reverse("job-detail", args=[self.job_id]), {"status": "cancelled"}, format="json")

    def test_an_open_job_cannot_be_reposted(self):
        response = self.repost(job_start_date=SOON)
        self.assertEqual(response.status_code, 400)

    def test_a_cancelled_job_is_posted_again_with_its_details(self):
        self.cancel()
        later = (timezone.localdate() + timezone.timedelta(days=14)).isoformat()
        response = self.repost(job_start_date=later)
        self.assertEqual(response.status_code, 201, response.content)
        self.assertNotEqual(response.data["id"], self.job_id)
        self.assertEqual(response.data["title"], "Evening cook")
        self.assertEqual(response.data["requirements"], "Own tools")
        self.assertEqual(response.data["start_time"], "08:00")
        self.assertEqual(response.data["job_start_date"], later)
        self.assertEqual(response.data["status"], "open")

    def test_a_new_start_date_is_required_and_other_households_get_404(self):
        self.cancel()
        self.assertEqual(self.repost().status_code, 400)
        other = User.objects.create_user(username="rp-other", password="password")
        UserProfile.objects.create(user=other, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified")
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {create_jwt_token({'user_id': other.id})}")
        response = client.post(reverse("job-repost", args=[self.job_id]), {"job_start_date": SOON}, format="json")
        self.assertEqual(response.status_code, 404)


class CounterOfferTests(TestCase):
    """Panel feedback, 2026-12-07: a worker proposes a different rate or
    start date; the household accepts or declines."""

    def setUp(self):
        self.household = User.objects.create_user(username="co-household", password="password")
        UserProfile.objects.create(
            user=self.household, role=UserProfile.ROLE_HOUSEHOLD, verification_status="verified"
        )
        self.worker = User.objects.create_user(username="co-worker", password="password")
        UserProfile.objects.create(user=self.worker, role=UserProfile.ROLE_WORKER, verification_status="verified")
        self.job = JobPosting.objects.create(
            household=self.household,
            title="Weekend cook",
            job_type="Cooking",
            required_skill="Cooking",
            schedule_type="One-Time",
            location_label="Calumpang, Tayabas City",
            latitude="13.9622745",
            longitude="121.5632841",
            service_rate="500.00",
            job_start_date=timezone.localdate() + timezone.timedelta(days=7),
            status=JobPosting.STATUS_OPEN,
        )
        self.application = JobApplication.objects.create(
            job=self.job, worker=self.worker, status=JobApplication.STATUS_PENDING
        )

    def as_user(self, user):
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION=f"Bearer {create_jwt_token({'user_id': user.id})}")
        return client

    def counter(self, **body):
        return self.as_user(self.worker).post(
            reverse("job-application-counter-offer", args=[self.application.id]), body, format="json"
        )

    def test_the_worker_proposes_and_the_household_is_told(self):
        response = self.counter(rate="650", message="Includes groceries.")
        self.assertEqual(response.status_code, 201, response.content)
        offer = response.data["counter_offer"]
        self.assertEqual((offer["status"], offer["proposed_rate"]), ("pending", "650.00"))
        self.assertTrue(
            Notification.objects.filter(recipient=self.household, title="Counter offer received").exists()
        )
        household_view = self.as_user(self.household).get(reverse("job-application-list"))
        self.assertEqual(household_view.status_code, 200)

    def test_accepting_records_the_agreed_terms_and_leaves_the_job_alone(self):
        offer_id = self.counter(rate="650").data["counter_offer"]["id"]
        response = self.as_user(self.household).post(
            reverse("job-counter-offer-decision", args=[offer_id]), {"decision": "accept"}, format="json"
        )
        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual(response.data["agreed_rate"], "650.00")
        self.assertEqual(response.data["counter_offer"]["status"], "accepted")
        self.job.refresh_from_db()
        self.assertEqual(str(self.job.service_rate), "500.00")
        self.application.refresh_from_db()
        self.assertEqual(self.application.status, JobApplication.STATUS_PENDING)  # still has to be hired
        self.assertTrue(Notification.objects.filter(recipient=self.worker, title="Counter offer accepted").exists())

    def test_declining_keeps_the_original_terms(self):
        offer_id = self.counter(rate="650").data["counter_offer"]["id"]
        response = self.as_user(self.household).post(
            reverse("job-counter-offer-decision", args=[offer_id]), {"decision": "decline"}, format="json"
        )
        self.assertEqual(response.status_code, 200)
        self.assertIsNone(response.data["agreed_rate"])
        self.assertEqual(response.data["counter_offer"]["status"], "declined")
        again = self.as_user(self.household).post(
            reverse("job-counter-offer-decision", args=[offer_id]), {"decision": "accept"}, format="json"
        )
        self.assertEqual(again.status_code, 400)

    def test_a_new_offer_replaces_the_open_one(self):
        first = self.counter(rate="650").data["counter_offer"]["id"]
        second = self.counter(rate="600").data["counter_offer"]["id"]
        self.assertNotEqual(first, second)
        from apps.jobs.models import CounterOffer

        self.assertEqual(CounterOffer.objects.get(pk=first).status, "withdrawn")

    def test_bad_offers_are_refused(self):
        self.assertEqual(self.counter().status_code, 400)  # nothing proposed
        self.assertEqual(self.counter(rate="500").status_code, 400)  # same as the job's
        self.assertEqual(self.counter(rate="0.5").status_code, 400)
        self.assertEqual(self.counter(start_date="2020-01-01").status_code, 400)
        self.assertEqual(self.counter(rate="abc").status_code, 400)

    def test_only_the_worker_proposes_and_only_the_household_answers(self):
        household = self.as_user(self.household)
        response = household.post(
            reverse("job-application-counter-offer", args=[self.application.id]), {"rate": "600"}, format="json"
        )
        self.assertEqual(response.status_code, 404)
        offer_id = self.counter(rate="600").data["counter_offer"]["id"]
        worker_try = self.as_user(self.worker).post(
            reverse("job-counter-offer-decision", args=[offer_id]), {"decision": "accept"}, format="json"
        )
        self.assertEqual(worker_try.status_code, 404)

    def test_no_offers_once_hired(self):
        self.application.status = JobApplication.STATUS_HIRED
        self.application.save()
        self.assertEqual(self.counter(rate="650").status_code, 400)
