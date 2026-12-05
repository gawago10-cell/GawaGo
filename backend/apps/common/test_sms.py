"""SMS through SMS Gate (apps.common.sms): the sender, which notifications
are texted, the sign-up and reset codes by text, reset by mobile number, and
the superadmin's test text. The gateway is never called for real here."""

import json
import re
from unittest import mock

from django.contrib.auth.models import User
from django.core import mail
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import UserProfile
from apps.common import sms
from apps.common.test_flow_fixes import make_user
from apps.notifications.models import Notification
from apps.notifications.services import create_notification

SMS_ON = dict(SMSGATE_USERNAME="gate-user", SMSGATE_PASSWORD="gate-pass", SMSGATE_URL="https://api.sms-gate.app/3rdparty/v1/messages")


class FakeGateway:
    """Stands in for urllib's urlopen and records every text asked for."""

    def __init__(self, fail_with=None):
        self.sent = []
        self.fail_with = fail_with

    def __call__(self, req, timeout=None):
        if self.fail_with:
            raise self.fail_with
        body = json.loads(req.data)
        self.sent.append({
            "to": body["phoneNumbers"],
            "text": body["textMessage"]["text"],
            "auth": req.headers.get("Authorization"),
            # urllib stores header names capitalised, so this is "User-agent".
            "agent": req.get_header("User-agent"),
            "url": req.full_url,
        })
        response = mock.MagicMock()
        response.__enter__.return_value.read.return_value = b'{"id": "msg-1", "state": "Pending"}'
        return response


def gateway(**kwargs):
    fake = FakeGateway(**kwargs)
    return fake, mock.patch("apps.common.sms.request.urlopen", fake)


class SenderTests(TestCase):
    def test_phone_numbers_become_plus_63(self):
        for stored in ("9171234567", "09171234567", "+63 917 123 4567", "639171234567", "0917-123-4567"):
            self.assertEqual(sms.phone_to_e164(stored), "+639171234567", stored)
        for bad in ("", "12345", "0287654321", None):
            self.assertEqual(sms.phone_to_e164(bad), "", bad)
        self.assertEqual(sms.mask_phone("+639171234567"), "+63 9•• ••• 4567")

    def test_off_without_credentials(self):
        self.assertFalse(sms.sms_enabled())
        with self.assertRaises(sms.SMSError):
            sms.send_sms("+639171234567", "hi")

    @override_settings(**SMS_ON)
    def test_send_posts_the_documented_request(self):
        fake, patch = gateway()
        with patch:
            self.assertEqual(sms.send_sms("+639171234567", "Hello"), "msg-1")
        self.assertEqual(fake.sent[0]["to"], ["+639171234567"])
        self.assertEqual(fake.sent[0]["text"], "Hello")
        self.assertEqual(fake.sent[0]["url"], "https://api.sms-gate.app/3rdparty/v1/messages")
        self.assertTrue(fake.sent[0]["auth"].startswith("Basic "))
        # Cloudflare in front of the gateway answers 403 "Error 1010" to
        # urllib's default name, so every text failed until this was set.
        self.assertEqual(fake.sent[0]["agent"], "GawaGo/1.0")
        self.assertNotIn("urllib", (fake.sent[0]["agent"] or "").lower())

    @override_settings(**SMS_ON)
    def test_long_texts_are_cut_and_failures_raise(self):
        fake, patch = gateway()
        with patch:
            sms.send_sms("+639171234567", "x" * 900)
        self.assertLessEqual(len(fake.sent[0]["text"]), sms.MAX_TEXT_LENGTH)
        from urllib import error

        _fake, patch = gateway(fail_with=error.URLError("phone offline"))
        with patch, self.assertRaises(sms.SMSError):
            sms.send_sms("+639171234567", "Hello")

    @override_settings(**SMS_ON)
    def test_demo_accounts_and_missing_numbers_are_never_texted(self):
        demo = User.objects.create_user("demo.person", email="gawago10+demo.person@gmail.com", password="x-12345678")
        UserProfile.objects.create(user=demo, role=UserProfile.ROLE_HOUSEHOLD, phone="9990001000")
        # The live batch imported 2026-12-04 numbers the alias ("demo50."),
        # which the old "gawago10+demo." prefix did not match.
        batch = User.objects.create_user("demo50.person", email="gawago10+demo50.liza.mendoza@gmail.com", password="x-12345678")
        UserProfile.objects.create(user=batch, role=UserProfile.ROLE_HOUSEHOLD, phone="9170000001")
        no_phone = make_user("nophone", UserProfile.ROLE_HOUSEHOLD, phone="")
        real = make_user("real", UserProfile.ROLE_HOUSEHOLD, phone="9171234567")
        fake, patch = gateway()
        with patch:
            self.assertEqual(sms.text_user(demo, "hi"), "")
            self.assertEqual(sms.text_user(batch, "hi"), "")
            self.assertEqual(sms.text_user(no_phone, "hi"), "")
            self.assertEqual(sms.text_user(real, "hi"), "+63 9•• ••• 4567")
        self.assertEqual([s["to"] for s in fake.sent], [["+639171234567"]])

    @override_settings(**SMS_ON)
    def test_a_failed_text_never_raises_to_the_caller(self):
        from urllib import error

        real = make_user("real", UserProfile.ROLE_HOUSEHOLD, phone="9171234567")
        _fake, patch = gateway(fail_with=error.URLError("no signal"))
        with patch:
            self.assertEqual(sms.text_user(real, "hi"), "")


class NotificationTextTests(TestCase):
    def setUp(self):
        self.worker = make_user("w1", UserProfile.ROLE_WORKER, phone="9171234567")

    def notify(self, notification_type, **kwargs):
        with self.captureOnCommitCallbacks(execute=True):
            create_notification(recipient=self.worker, notification_type=notification_type, title="You're hired", message="Liza hired you.", **kwargs)

    @override_settings(**SMS_ON)
    def test_key_notifications_are_texted(self):
        fake, patch = gateway()
        with patch:
            self.notify(Notification.TYPE_ACCEPTED)
        self.assertEqual(len(fake.sent), 1)
        self.assertEqual(fake.sent[0]["text"], "GawaGo: You're hired. Liza hired you.")

    @override_settings(**SMS_ON)
    def test_matches_reviews_and_in_app_only_notices_are_not(self):
        fake, patch = gateway()
        with patch:
            self.notify(Notification.TYPE_JOB_MATCH)
            self.notify(Notification.TYPE_REVIEW)
            self.notify(Notification.TYPE_REVIEW_REMINDER)
            self.notify(Notification.TYPE_ACCOUNT_ACTIVITY)
            self.notify(Notification.TYPE_HIRING, send_email=False)
        self.assertEqual(fake.sent, [])

    @override_settings(**SMS_ON)
    def test_account_notices_can_opt_in(self):
        fake, patch = gateway()
        with patch:
            self.notify(Notification.TYPE_ACCOUNT_ACTIVITY, send_sms=True)
        self.assertEqual(len(fake.sent), 1)

    def test_nothing_is_texted_while_sms_is_off(self):
        fake, patch = gateway()
        with patch:
            self.notify(Notification.TYPE_ACCEPTED)
        self.assertEqual(fake.sent, [])

    @override_settings(**SMS_ON)
    def test_admin_alerts_stay_email_only(self):
        from apps.notifications.services import notify_admins

        admin = make_user("boss", superuser=True)
        UserProfile.objects.create(user=admin, role=UserProfile.ROLE_HOUSEHOLD, phone="9170000001")
        fake, patch = gateway()
        with patch, self.captureOnCommitCallbacks(execute=True):
            notify_admins(title="New verification", message="Someone sent documents.")
        self.assertEqual(fake.sent, [])


@override_settings(**SMS_ON, EMAIL_BACKEND="django.core.mail.backends.locmem.EmailBackend")
class CodeTextTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    @override_settings(REQUIRE_SIGNUP_EMAIL_CODE=True)
    def test_sign_up_code_goes_by_text_when_that_is_chosen(self):
        payload = {
            "username": "sms-new", "email": "smsnew@example.com", "password": "Signup#2026", "role": "household",
            "first_name": "New", "last_name": "Home", "phone": "09171234567", "location_label": "Isabang, Tayabas City",
            "latitude": "13.9622745", "longitude": "121.5632841",
        }
        fake, patch = gateway()
        with patch:
            created = self.client.post(reverse("register"), payload, format="json")
            self.assertEqual(created.status_code, 201, created.data)
            # Nothing goes out until the person chooses.
            self.assertEqual(fake.sent, [])
            self.assertEqual(mail.outbox, [])
            sent = self.client.post(
                reverse("send-signup-code"), {"account_ref": created.data["account_ref"], "channel": "sms"}, format="json"
            )
        self.assertEqual(sent.status_code, 200, sent.data)
        self.assertEqual(sent.data["sent_to"], "0917****7")
        # By text only: no email copy.
        self.assertEqual(mail.outbox, [])
        texted = re.search(r"code is (\d{6})", fake.sent[0]["text"]).group(1)
        verified = self.client.post(
            reverse("verify-signup"), {"account_ref": created.data["account_ref"], "token": texted}, format="json"
        )
        self.assertEqual(verified.status_code, 200)

    def test_reset_by_mobile_number_end_to_end(self):
        user = make_user("resetme", UserProfile.ROLE_WORKER, phone="9171234567")
        fake, patch = gateway()
        with patch:
            found = self.client.post(reverse("forgot-password-lookup"), {"identifier": "0917 123 4567"}, format="json")
            self.assertEqual(found.status_code, 200, found.data)
            ref = found.data["accounts"][0]["account_ref"]
            sent = self.client.post(reverse("forgot-password"), {"account_ref": ref, "channel": "sms"}, format="json")
        self.assertEqual(sent.status_code, 200, sent.data)
        code = re.search(r"reset code is (\d{6})", fake.sent[0]["text"]).group(1)
        self.assertEqual(fake.sent[0]["to"], ["+639171234567"])
        # The text is the only copy: nothing is emailed.
        self.assertEqual(mail.outbox, [])

        wrong = self.client.post(reverse("verify-reset-token"), {"account_ref": ref, "token": "000000" if code != "000000" else "111111"}, format="json")
        self.assertEqual(wrong.status_code, 400)
        ok = self.client.post(reverse("verify-reset-token"), {"account_ref": ref, "token": code}, format="json")
        self.assertEqual(ok.status_code, 200, ok.data)
        done = self.client.post(reverse("reset-password"), {"reset_token": ok.data["reset_token"], "new_password": "Fresh#Pass2026"}, format="json")
        self.assertEqual(done.status_code, 200, done.data)
        user.refresh_from_db()
        self.assertTrue(user.check_password("Fresh#Pass2026"))

    def test_reset_by_email_texts_nothing_unless_text_is_chosen(self):
        make_user("bymail", UserProfile.ROLE_WORKER, phone="9171234567")
        fake, patch = gateway()
        with patch:
            ref = self.client.post(reverse("forgot-password-lookup"), {"identifier": "bymail@example.com"}, format="json").data["accounts"][0]["account_ref"]
            self.client.post(reverse("forgot-password"), {"account_ref": ref, "channel": "email"}, format="json")
        self.assertEqual(fake.sent, [])
        self.assertEqual(len(mail.outbox), 1)

    def test_unknown_number_gets_a_neutral_answer_and_a_known_one_is_shown_masked(self):
        make_user("known", UserProfile.ROLE_WORKER, phone="9171234567")
        unknown = self.client.post(reverse("forgot-password-lookup"), {"identifier": "09180000000"}, format="json")
        cache.clear()
        known = self.client.post(reverse("forgot-password-lookup"), {"identifier": "09171234567"}, format="json")
        # Neutral: nothing tells an unregistered number from a registered one
        # except the empty list.
        self.assertEqual(unknown.status_code, 200)
        self.assertEqual(unknown.data["accounts"], [])
        self.assertIn("If an account exists", unknown.data["detail"])
        self.assertEqual(known.status_code, 200)
        account = known.data["accounts"][0]
        self.assertEqual(account["masked_email"], "kn***@example.com")
        self.assertEqual(account["options"][1], {"channel": "sms", "label": "Text message", "masked": "0917****7"})
        self.assertNotIn("known@example.com", known.content.decode())
        self.assertNotIn("09171234567", known.content.decode())

    def test_a_lookup_needs_something_to_look_up(self):
        self.assertEqual(self.client.post(reverse("forgot-password-lookup"), {}, format="json").status_code, 400)
        self.assertEqual(self.client.post(reverse("forgot-password-lookup"), {"identifier": "  "}, format="json").status_code, 400)


class SuperadminTestTextTests(TestCase):
    def setUp(self):
        self.superadmin = make_user("root", superuser=True)
        self.staff = make_user("staff", staff=True)
        self.client = APIClient()

    def test_only_superadmins(self):
        self.client.force_authenticate(self.staff)
        self.assertEqual(self.client.get(reverse("sms-gateway")).status_code, 403)

    def test_status_and_not_set_up(self):
        self.client.force_authenticate(self.superadmin)
        status = self.client.get(reverse("sms-gateway"))
        self.assertEqual(status.data["enabled"], False)
        self.assertEqual(self.client.post(reverse("sms-gateway"), {"phone": "09171234567"}, format="json").status_code, 400)

    @override_settings(**SMS_ON)
    def test_sends_the_fixed_test_text(self):
        self.client.force_authenticate(self.superadmin)
        fake, patch = gateway()
        with patch:
            sent = self.client.post(reverse("sms-gateway"), {"phone": "0917 123 4567", "message": "ignored"}, format="json")
        self.assertEqual(sent.status_code, 200, sent.data)
        self.assertEqual(fake.sent[0]["text"], "GawaGo test message: text messages from GawaGo are working.")
        self.assertEqual(self.client.post(reverse("sms-gateway"), {"phone": "123"}, format="json").status_code, 400)

    @override_settings(**SMS_ON)
    def test_gateway_failure_is_explained(self):
        from urllib import error

        self.client.force_authenticate(self.superadmin)
        _fake, patch = gateway(fail_with=error.URLError("offline"))
        with patch:
            sent = self.client.post(reverse("sms-gateway"), {"phone": "09171234567"}, format="json")
        self.assertEqual(sent.status_code, 502)
        self.assertIn("SMS Gate phone", sent.data["detail"])


class PublicSmsStatusTests(TestCase):
    """The sign-up and reset screens promise "and by text" only while SMS is
    on, so they ask this public endpoint first."""

    def setUp(self):
        self.client = APIClient()

    def test_off_says_so_to_anyone(self):
        status = self.client.get(reverse("sms-status"))
        self.assertEqual(status.status_code, 200)
        self.assertEqual(status.data, {"enabled": False})

    @override_settings(**SMS_ON)
    def test_on_says_so_and_nothing_about_the_gateway(self):
        status = self.client.get(reverse("sms-status"))
        self.assertEqual(status.status_code, 200)
        self.assertEqual(status.data, {"enabled": True})

    @override_settings(**SMS_ON)
    def test_a_stale_token_still_gets_an_answer(self):
        status = self.client.get(reverse("sms-status"), HTTP_AUTHORIZATION="Bearer not-a-real-token")
        self.assertEqual(status.status_code, 200)
        self.assertEqual(status.data, {"enabled": True})

    def test_it_is_read_only(self):
        self.assertEqual(self.client.post(reverse("sms-status"), {}, format="json").status_code, 405)
