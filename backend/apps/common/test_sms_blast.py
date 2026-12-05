"""The superadmin's text blast (Admin Management > Text Messages).

The gateway is never called for real: FakeGateway stands in for it.
"""

import json
from datetime import timedelta
from unittest import mock
from urllib import error as urllib_error

from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework.throttling import ScopedRateThrottle

from apps.accounts.models import UserProfile
from apps.common.models import AdminActionLog, SmsBlast, SmsBlastRecipient
from apps.common.sms_blast import INTERRUPTED_NOTE, candidates, send_sms_blast
from apps.common.test_flow_fixes import make_user
from apps.common.test_sms import SMS_ON, FakeGateway, gateway

WORKER, HOUSEHOLD = UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD
NO_DELAY = dict(SMS_BLAST_DELAY_SECONDS=0)


def number(index: int) -> str:
    """A distinct valid number: 9171230001, 9171230002, ..."""
    return f"917123{index:04d}"


def named_user(username, role, first_name="", last_name="", **profile):
    """make_user puts extra keywords on the profile, so the name is set after."""
    user = make_user(username, role, **profile)
    user.first_name, user.last_name = first_name, last_name
    user.save()
    return user


class PickyGateway(FakeGateway):
    """Refuses the numbers it is told to, accepts the rest."""

    def __init__(self, refuse=()):
        super().__init__()
        self.refuse = set(refuse)

    def __call__(self, req, timeout=None):
        body = json.loads(req.data)
        if body["phoneNumbers"][0] in self.refuse:
            raise urllib_error.URLError("no load")
        return super().__call__(req, timeout)


class BlastTestCase(TestCase):
    def setUp(self):
        cache.clear()
        self.superadmin = make_user("root", superuser=True)
        self.client = APIClient()
        self.client.force_authenticate(self.superadmin)
        self.maria = named_user("maria", WORKER, "Maria", "Santos", phone=number(1))
        self.jun = named_user("jun", HOUSEHOLD, "Jun", "Dela Cruz", phone=number(2))
        self.ana = named_user("ana", WORKER, "Ana", "Reyes", phone=number(3), verification_status="pending")

    def blast(self, **payload):
        return self.client.post(reverse("sms-blast-create"), payload, format="json")

    def send_blast(self, **payload):
        """Make a blast and run the background task it queued."""
        with self.captureOnCommitCallbacks(execute=True):
            return self.blast(**payload)


class WhoCanBeTextedTests(BlastTestCase):
    def listed(self, **params):
        response = self.client.get(reverse("sms-blast-recipients"), params)
        self.assertEqual(response.status_code, 200, response.content)
        return response.data

    def test_only_superadmins_can_use_any_of_it(self):
        staff = make_user("staff", staff=True)
        blast = SmsBlast.objects.create(message="hi")
        urls = [
            ("get", reverse("sms-blast-recipients")),
            ("get", reverse("sms-blast-limits")),
            ("post", reverse("sms-blast-create")),
            ("get", reverse("sms-blast-list")),
            ("get", reverse("sms-blast-detail", args=[blast.pk])),
            ("get", reverse("sms-blast-recipient-list", args=[blast.pk])),
            ("post", reverse("sms-blast-retry", args=[blast.pk])),
        ]
        for user in (staff, self.maria, None):
            client = APIClient()
            if user:
                client.force_authenticate(user)
            for method, url in urls:
                response = getattr(client, method)(url, {}, format="json")
                self.assertEqual(response.status_code, 403 if user else 401, f"{user} {method} {url}")

    def test_the_path_is_the_one_asked_for(self):
        self.assertEqual(reverse("sms-blast-create"), "/api/admin/sms/blast/")

    def test_lists_name_number_role_and_verification(self):
        data = self.listed()
        self.assertEqual(data["count"], 3)
        first = data["results"][0]
        self.assertEqual(
            (first["name"], first["phone"], first["role_label"], first["verified"]),
            ("Maria Santos", "0917 123 0001", "Worker", True),
        )
        by_name = {row["name"]: row for row in data["results"]}
        self.assertFalse(by_name["Ana Reyes"]["verified"])

    def test_everyone_is_listed_and_those_who_cannot_be_texted_say_why(self):
        demo = make_user("demo1", HOUSEHOLD, phone=number(10))
        demo.email = "gawago10+demo50.demo1@gmail.com"
        demo.save()
        suspended = make_user("suspended", WORKER, phone=number(11))
        UserProfile.objects.filter(user=suspended).update(is_blocked=True)
        expired = make_user("expired", WORKER, phone=number(14))
        UserProfile.objects.filter(user=expired).update(
            is_blocked=True, blocked_until=timezone.now() - timedelta(days=1)
        )
        inactive = make_user("inactive", WORKER, phone=number(12))
        inactive.is_active = False
        inactive.save()
        make_user("nophone", WORKER, phone="")
        make_user("badphone", WORKER, phone="12345")
        make_user("staffer", staff=True)

        rows = {row["username"]: row for row in self.listed()["results"]}
        # Staff and not-yet-active accounts are not "users" here; everyone
        # else is listed. An ended suspension doesn't block anyone.
        self.assertEqual(
            set(rows), {"maria", "jun", "ana", "expired", "demo1", "suspended", "nophone", "badphone"}
        )
        self.assertEqual(
            {name: row["blocked"] for name, row in rows.items() if row["blocked"]},
            {"demo1": "demo", "suspended": "suspended", "nophone": "no_number", "badphone": "no_number"},
        )
        self.assertEqual(rows["demo1"]["blocked_label"], "Demo account, never texted")
        # A demo account's made-up number is never shown.
        self.assertEqual(rows["demo1"]["phone"], "")
        # Those who can be texted come first.
        order = [row["blocked"] for row in self.listed()["results"]]
        self.assertEqual(order, sorted(order, key=bool))

    def test_the_ticked_list_is_exactly_who_a_blast_would_text(self):
        demo = make_user("demo1", HOUSEHOLD, phone=number(10))
        demo.email = "gawago10+demo50.demo1@gmail.com"
        demo.save()
        make_user("maria_home", HOUSEHOLD, phone="09171230001")
        make_user("nophone", WORKER, phone="")
        for params in ({}, {"role": "worker"}, {"verified": "true"}, {"q": "mar"}):
            listed = {row["id"] for row in self.listed(**params)["results"] if not row["blocked"]}
            texted = {
                entry["id"]
                for entry in candidates(
                    role=params.get("role", ""),
                    verified=True if params.get("verified") == "true" else None,
                    query=params.get("q", ""),
                )
            }
            self.assertEqual(listed, texted, params)

    def test_a_shared_number_is_listed_once_and_the_other_account_says_so(self):
        twin = make_user("maria_home", HOUSEHOLD, phone="09171230001")
        data = self.listed()
        rows = {row["username"]: row for row in data["results"]}
        self.assertEqual(data["count"], 4)
        self.assertEqual(rows["maria"]["blocked"], "")
        self.assertEqual(rows[twin.username]["blocked"], "same_number")
        self.assertEqual(rows[twin.username]["blocked_label"], "Same number as Maria Santos")

    def test_filters_and_search(self):
        self.assertEqual({r["username"] for r in self.listed(role="worker")["results"]}, {"maria", "ana"})
        self.assertEqual({r["username"] for r in self.listed(role="household")["results"]}, {"jun"})
        self.assertEqual({r["username"] for r in self.listed(verified="true")["results"]}, {"maria", "jun"})
        self.assertEqual({r["username"] for r in self.listed(verified="false")["results"]}, {"ana"})
        self.assertEqual({r["username"] for r in self.listed(role="worker", verified="true")["results"]}, {"maria"})
        self.assertEqual({r["username"] for r in self.listed(q="dela")["results"]}, {"jun"})
        self.assertEqual({r["username"] for r in self.listed(q="0917 123 0003")["results"]}, {"ana"})
        self.assertEqual({r["username"] for r in self.listed(q="9171230002")["results"]}, {"jun"})
        self.assertEqual(self.listed(q="nobody")["count"], 0)

    def test_twenty_a_page_with_a_next_link(self):
        for index in range(20, 45):
            make_user(f"extra{index}", WORKER, phone=number(index))
        first = self.listed()
        self.assertEqual((first["count"], len(first["results"])), (28, 20))
        self.assertIsNotNone(first["next"])
        second = self.client.get(first["next"])
        self.assertEqual(len(second.data["results"]), 8)

    def test_limits_for_the_composer(self):
        limits = self.client.get(reverse("sms-blast-limits")).data
        self.assertEqual((limits["segment_length"], limits["max_length"]), (160, 300))


@override_settings(**SMS_ON, **NO_DELAY)
class SendingTests(BlastTestCase):
    def test_nothing_is_sent_inside_the_request(self):
        fake, patch_gateway = gateway()
        with patch_gateway, self.captureOnCommitCallbacks(execute=False) as callbacks:
            response = self.blast(message="Hi {name}!", recipient_ids=[self.maria.pk, self.jun.pk])

        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(fake.sent, [])
        self.assertEqual(len(callbacks), 1)
        self.assertEqual(response.data["total"], 2)
        self.assertEqual((response.data["sent"], response.data["pending"]), (0, 2))
        self.assertEqual(response.data["status"], "sending")
        self.assertEqual(
            set(SmsBlastRecipient.objects.values_list("status", flat=True)), {SmsBlastRecipient.STATUS_QUEUED}
        )

    def test_each_person_gets_their_own_text_one_by_one(self):
        fake, patch_gateway = gateway()
        with patch_gateway:
            response = self.send_blast(
                message="Hi {name}, may bagong update sa GawaGo.", recipient_ids=[self.maria.pk, self.jun.pk]
            )

        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual(
            [(item["to"], item["text"]) for item in fake.sent],
            [
                (["+639171230001"], "Hi Maria, may bagong update sa GawaGo."),
                (["+639171230002"], "Hi Jun, may bagong update sa GawaGo."),
            ],
        )
        detail = self.client.get(reverse("sms-blast-detail", args=[response.data["id"]])).data
        self.assertEqual((detail["total"], detail["sent"], detail["failed"], detail["pending"]), (2, 2, 0, 0))
        self.assertEqual(detail["status"], "done")

    def test_a_pause_separates_the_texts(self):
        fake, patch_gateway = gateway()
        with override_settings(SMS_BLAST_DELAY_SECONDS=1.5), patch_gateway, mock.patch(
            "apps.common.sms_blast.time.sleep"
        ) as sleep:
            self.send_blast(message="Hello", recipient_ids=[self.maria.pk, self.jun.pk, self.ana.pk])
        self.assertEqual(len(fake.sent), 3)
        self.assertEqual(sleep.call_args_list, [mock.call(1.5)] * 3)

    def test_a_long_blast_is_sent_in_chunks_by_new_tasks(self):
        for index in range(20, 25):
            make_user(f"extra{index}", WORKER, phone=number(index))
        fake, patch_gateway = gateway()
        with override_settings(SMS_BLAST_CHUNK_SIZE=2), patch_gateway, mock.patch(
            "apps.common.sms_blast.enqueue", wraps=__import__("apps.common.background", fromlist=["enqueue"]).enqueue
        ) as enqueue:
            self.send_blast(message="Hello")
        self.assertEqual(len(fake.sent), 8)
        # One task from the request, then one more after each full chunk but the last.
        self.assertEqual(enqueue.call_count, 4)

    def test_the_whole_filter_can_be_the_audience(self):
        fake, patch_gateway = gateway()
        with patch_gateway:
            response = self.send_blast(message="Hello", filter={"role": "worker", "verified": False})
        self.assertEqual(response.data["total"], 1)
        self.assertEqual([item["to"] for item in fake.sent], [["+639171230003"]])

    def test_ids_that_cannot_be_texted_are_dropped_and_counted(self):
        demo = make_user("demo1", HOUSEHOLD, phone=number(10))
        demo.email = "gawago10+demo.demo1@gmail.com"
        demo.save()
        suspended = make_user("suspended", WORKER, phone=number(11))
        UserProfile.objects.filter(user=suspended).update(is_blocked=True)
        fake, patch_gateway = gateway()
        with patch_gateway:
            response = self.send_blast(
                message="Hello", recipient_ids=[self.maria.pk, demo.pk, suspended.pk, self.superadmin.pk, 99999]
            )
        self.assertEqual(response.status_code, 201, response.content)
        self.assertEqual((response.data["total"], response.data["skipped"]), (1, 4))
        self.assertEqual([item["to"] for item in fake.sent], [["+639171230001"]])

    def test_a_shared_number_is_texted_once(self):
        twin = make_user("maria_home", HOUSEHOLD, phone="09171230001")
        fake, patch_gateway = gateway()
        with patch_gateway:
            response = self.send_blast(message="Hello", recipient_ids=[self.maria.pk, twin.pk])
        self.assertEqual(response.data["total"], 1)
        self.assertEqual(len(fake.sent), 1)

    def test_a_task_that_runs_twice_texts_nobody_twice(self):
        fake, patch_gateway = gateway()
        with patch_gateway:
            response = self.send_blast(message="Hello", recipient_ids=[self.maria.pk, self.jun.pk])
            send_sms_blast(response.data["id"])
            send_sms_blast(response.data["id"])
        self.assertEqual(len(fake.sent), 2)

    def test_validation(self):
        self.assertEqual(self.blast(message="   ", recipient_ids=[self.maria.pk]).status_code, 400)
        self.assertEqual(self.blast(recipient_ids=[self.maria.pk]).status_code, 400)
        none = self.blast(message="Hello", recipient_ids=[])
        self.assertEqual(none.status_code, 400)
        self.assertIn("at least one", none.data["detail"])
        self.assertEqual(self.blast(message="Hello", recipient_ids="1,2").status_code, 400)
        self.assertEqual(self.blast(message="Hello", recipient_ids=[True]).status_code, 400)
        self.assertEqual(self.blast(message="Hello", recipient_ids=[99999]).status_code, 400)
        self.assertFalse(SmsBlast.objects.exists())
        self.assertFalse(AdminActionLog.objects.filter(action=AdminActionLog.ACTION_SMS_BLAST_SENT).exists())

    def test_a_message_too_long_once_the_name_is_filled_in_is_refused(self):
        long_name = named_user("longname", WORKER, "N" * 60, phone=number(30))
        refused = self.blast(message="x" * 270 + " {name}", recipient_ids=[long_name.pk])
        self.assertEqual(refused.status_code, 400)
        self.assertIn("300", refused.data["detail"])
        self.assertEqual(self.blast(message="x" * 270 + " {name}", recipient_ids=[self.maria.pk]).status_code, 201)

    @override_settings(SMS_BLAST_MAX_RECIPIENTS=2)
    def test_a_blast_has_a_size_limit(self):
        refused = self.blast(message="Hello")
        self.assertEqual(refused.status_code, 400)
        self.assertIn("up to 2", refused.data["detail"])

    def test_a_blast_is_rate_limited(self):
        with mock.patch.dict(ScopedRateThrottle.THROTTLE_RATES, {"sms_blast": "2/hour"}):
            codes = [self.blast(message="Hello", recipient_ids=[self.maria.pk]).status_code for _ in range(3)]
        self.assertEqual(codes, [201, 201, 429])

    def test_every_blast_is_written_to_the_audit_log(self):
        response = self.blast(message="Maintenance ngayong gabi", recipient_ids=[self.maria.pk, self.jun.pk])
        entry = AdminActionLog.objects.get(action=AdminActionLog.ACTION_SMS_BLAST_SENT)
        self.assertEqual(entry.actor, self.superadmin)
        self.assertEqual(entry.actor_username, "root")
        self.assertEqual((entry.target_type, entry.target_id), ("sms_blast", response.data["id"]))
        self.assertEqual(entry.target_label, "2 recipients")
        self.assertIn("Maintenance ngayong gabi", entry.detail)
        self.assertIn("2 recipients", entry.detail)
        self.assertEqual(entry.get_action_display(), "Sent a text blast")

    @override_settings(SMSGATE_USERNAME="", SMSGATE_PASSWORD="")
    def test_nothing_can_be_sent_while_sms_is_off(self):
        refused = self.blast(message="Hello", recipient_ids=[self.maria.pk])
        self.assertEqual(refused.status_code, 400)
        self.assertIn("isn't set up", refused.data["detail"])
        self.assertFalse(SmsBlast.objects.exists())


@override_settings(**SMS_ON, **NO_DELAY)
class FailuresAndHistoryTests(BlastTestCase):
    def failing_blast(self):
        picky = PickyGateway(refuse={"+639171230002"})
        with mock.patch("apps.common.sms.request.urlopen", picky):
            response = self.send_blast(message="Hello {name}", recipient_ids=[self.maria.pk, self.jun.pk, self.ana.pk])
        return response, picky

    def test_a_failed_text_is_recorded_and_the_rest_still_go(self):
        response, picky = self.failing_blast()
        self.assertEqual([item["to"] for item in picky.sent], [["+639171230001"], ["+639171230003"]])
        self.assertEqual((response.data["total"], response.data["pending"]), (3, 3))
        detail = self.client.get(reverse("sms-blast-detail", args=[response.data["id"]])).data
        self.assertEqual((detail["sent"], detail["failed"], detail["pending"]), (2, 1, 0))
        self.assertEqual(detail["status"], "done_with_failures")
        rows = {row["name"]: row for row in self.client.get(reverse("sms-blast-recipient-list", args=[detail["id"]])).data["results"]}
        self.assertEqual(rows["Maria Santos"]["status"], "sent")
        self.assertEqual(rows["Jun Dela Cruz"]["status"], "failed")
        self.assertIn("no load", rows["Jun Dela Cruz"]["error"])
        self.assertEqual(rows["Jun Dela Cruz"]["phone"], "0917 123 0002")

    def test_retry_sends_only_the_failed_ones_and_is_logged(self):
        response, _picky = self.failing_blast()
        fake, patch_gateway = gateway()
        with patch_gateway, self.captureOnCommitCallbacks(execute=True):
            retried = self.client.post(reverse("sms-blast-retry", args=[response.data["id"]]))
        self.assertEqual(retried.status_code, 200, retried.content)
        self.assertEqual(retried.data["retried"], 1)
        self.assertEqual([item["to"] for item in fake.sent], [["+639171230002"]])
        self.assertEqual(fake.sent[0]["text"], "Hello Jun")
        detail = self.client.get(reverse("sms-blast-detail", args=[response.data["id"]])).data
        self.assertEqual((detail["sent"], detail["failed"], detail["status"]), (3, 0, "done"))
        self.assertTrue(AdminActionLog.objects.filter(action=AdminActionLog.ACTION_SMS_BLAST_RETRIED).exists())
        # Nothing left to retry.
        again = self.client.post(reverse("sms-blast-retry", args=[response.data["id"]]))
        self.assertEqual(again.status_code, 400)

    def test_a_text_cut_off_mid_send_shows_as_failed_and_can_be_retried(self):
        blast = SmsBlast.objects.create(message="Hello", created_by=self.superadmin)
        row = SmsBlastRecipient.objects.create(
            blast=blast, user=self.maria, name="Maria Santos", phone="+639171230001", text="Hello",
            status=SmsBlastRecipient.STATUS_SENDING,
        )
        SmsBlastRecipient.objects.filter(pk=row.pk).update(updated_at=timezone.now() - timedelta(minutes=30))
        fresh = SmsBlastRecipient.objects.create(
            blast=blast, user=self.jun, name="Jun", phone="+639171230002", text="Hello",
            status=SmsBlastRecipient.STATUS_SENDING,
        )

        detail = self.client.get(reverse("sms-blast-detail", args=[blast.pk])).data
        row.refresh_from_db()
        fresh.refresh_from_db()
        self.assertEqual((row.status, row.error), ("failed", INTERRUPTED_NOTE))
        self.assertEqual(fresh.status, "sending")
        self.assertEqual((detail["failed"], detail["pending"]), (1, 1))

    def test_history_is_newest_first_twenty_a_page_with_counts(self):
        for index in range(22):
            SmsBlast.objects.create(message=f"Blast {index}", created_by=self.superadmin, created_by_username="root")
        newest = SmsBlast.objects.order_by("-id").first()
        SmsBlastRecipient.objects.create(blast=newest, name="A", phone="+639171230001", text="x", status="sent")
        SmsBlastRecipient.objects.create(blast=newest, name="B", phone="+639171230002", text="x", status="failed")
        SmsBlastRecipient.objects.create(blast=newest, name="C", phone="+639171230003", text="x", status="queued")

        page = self.client.get(reverse("sms-blast-list")).data
        self.assertEqual((page["count"], len(page["results"])), (22, 20))
        top = page["results"][0]
        self.assertEqual(top["message"], "Blast 21")
        self.assertEqual((top["total"], top["sent"], top["failed"], top["pending"]), (3, 1, 1, 1))
        self.assertIsNotNone(page["next"])

    def test_recipient_status_can_be_filtered(self):
        response, _picky = self.failing_blast()
        only_failed = self.client.get(reverse("sms-blast-recipient-list", args=[response.data["id"]]), {"status": "failed"})
        self.assertEqual([row["name"] for row in only_failed.data["results"]], ["Jun Dela Cruz"])
        self.assertEqual(self.client.get(reverse("sms-blast-detail", args=[99999])).status_code, 404)
