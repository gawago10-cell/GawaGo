"""Sign-up and password-reset codes: one request is one account, one code and
one chosen channel (AGENTS.md III.A).

The bug these guard against: two accounts shared a mobile number, and a reset
asked for one of them mailed or texted a code to every account on that number.
"""

import re
from datetime import timedelta
from urllib import error as urllib_error

from django.contrib.auth.models import User
from django.core import mail
from django.core.cache import cache
from django.test import TestCase, override_settings
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from apps.accounts.models import PasswordResetRequest, UserProfile
from apps.accounts.otp import make_account_ref
from apps.common import sms
from apps.common.test_flow_fixes import make_user
from apps.common.test_sms import SMS_ON, gateway

PHONE = "9171234567"  # stored as the ten digits after +63
FULL_PHONES = ("9171234567", "09171234567", "+639171234567", "+63 917 123 4567")
LOCMEM = "django.core.mail.backends.locmem.EmailBackend"


class OtpTestCase(TestCase):
    """Helpers shared by the tests below."""

    def setUp(self):
        cache.clear()
        self.client = APIClient()

    def post(self, name, payload):
        return self.client.post(reverse(name), payload, format="json")

    def lookup(self, identifier):
        return self.post("forgot-password-lookup", {"identifier": identifier})

    def ref(self, identifier, index=0):
        looked_up = self.lookup(identifier)
        self.assertEqual(looked_up.status_code, 200, looked_up.content)
        return looked_up.data["accounts"][index]["account_ref"]

    def send(self, ref, channel):
        return self.post("forgot-password", {"account_ref": ref, "channel": channel})

    def assert_no_full_contact(self, response, *users):
        """The API never returns a whole email address or phone number."""
        body = response.content.decode()
        for user in users:
            self.assertNotIn(user.email, body)
        for phone in FULL_PHONES:
            self.assertNotIn(phone, body)

    def backdate_reset(self, user, seconds=120):
        PasswordResetRequest.objects.filter(user=user).update(created_at=timezone.now() - timedelta(seconds=seconds))

    @staticmethod
    def emailed_code(message):
        return re.search(r"reset code is: (\d{6})", message.body).group(1)

    @staticmethod
    def texted_code(fake, index=-1):
        return re.search(r"reset code is (\d{6})", fake.sent[index]["text"]).group(1)


@override_settings(**SMS_ON, EMAIL_BACKEND=LOCMEM)
class SharedPhoneResetTests(OtpTestCase):
    """A household and a worker on one mobile number, with their own emails."""

    def setUp(self):
        super().setUp()
        self.household = make_user("felix", UserProfile.ROLE_HOUSEHOLD, phone=PHONE)
        self.worker = make_user("wanda", UserProfile.ROLE_WORKER, phone=PHONE)

    # (c) the account picker
    def test_a_shared_number_lists_each_account_and_sends_nothing(self):
        fake, patch = gateway()
        with patch:
            response = self.lookup("0917 123 4567")

        self.assertEqual(response.status_code, 200, response.content)
        accounts = response.data["accounts"]
        self.assertEqual([account["label"] for account in accounts], ["Household", "Worker"])
        self.assertEqual(accounts[0]["title"], "Household - fe***@example.com")
        self.assertEqual(accounts[1]["title"], "Worker - wa***@example.com")
        # Each account is offered only its own email and number, masked.
        for account in accounts:
            self.assertEqual([option["channel"] for option in account["options"]], ["email", "sms"])
            self.assertEqual(account["options"][1]["masked"], "0917****7")
        self.assertNotEqual(accounts[0]["account_ref"], accounts[1]["account_ref"])
        self.assertEqual(mail.outbox, [])
        self.assertEqual(fake.sent, [])
        self.assertFalse(PasswordResetRequest.objects.exists())
        self.assert_no_full_contact(response, self.household, self.worker)

    def test_an_email_or_username_names_exactly_one_account(self):
        for typed in ("felix@example.com", "FELIX@example.com", "felix", "Felix"):
            response = self.lookup(typed)
            self.assertEqual([account["label"] for account in response.data["accounts"]], ["Household"], typed)
        self.assertEqual(self.lookup("wanda").data["accounts"][0]["label"], "Worker")

    def test_a_username_spelled_like_the_number_cannot_hide_the_real_accounts(self):
        make_user("09171234567")
        labels = [account["label"] for account in self.lookup("09171234567").data["accounts"]]
        self.assertEqual(sorted(labels), ["Account", "Household", "Worker"])

    def test_a_deactivated_account_is_not_listed_for_its_number(self):
        User.objects.filter(pk=self.worker.pk).update(is_active=False)
        labels = [account["label"] for account in self.lookup(PHONE).data["accounts"]]
        self.assertEqual(labels, ["Household"])

    # (a) the shared phone: only the account asked for gets a code
    def test_a_text_reset_for_one_account_reaches_only_its_number_and_nobody_by_email(self):
        ref = self.ref("0917 123 4567", 0)  # the household
        fake, patch = gateway()
        with patch:
            response = self.send(ref, "sms")

        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual(response.data["channel"], "sms")
        self.assertEqual(response.data["sent_to"], "0917****7")
        self.assertEqual(len(fake.sent), 1)
        self.assertEqual(fake.sent[0]["to"], ["+639171234567"])
        # Text only: no email to anyone, not the household and not the worker.
        self.assertEqual(mail.outbox, [])
        self.assertEqual(PasswordResetRequest.objects.filter(user=self.household, channel="sms").count(), 1)
        self.assertFalse(PasswordResetRequest.objects.filter(user=self.worker).exists())
        self.assert_no_full_contact(response, self.household, self.worker)

    def test_an_email_reset_for_one_account_mails_only_that_account_and_texts_nobody(self):
        ref = self.ref("0917 123 4567", 0)  # the household
        fake, patch = gateway()
        with patch:
            response = self.send(ref, "email")

        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual(response.data["sent_to"], "fe***@example.com")
        self.assertEqual(len(mail.outbox), 1)
        self.assertEqual(mail.outbox[0].to, ["felix@example.com"])
        # The shared number is not texted when email was chosen.
        self.assertEqual(fake.sent, [])
        self.assertEqual(PasswordResetRequest.objects.filter(user=self.household, channel="email").count(), 1)
        self.assertFalse(PasswordResetRequest.objects.filter(user=self.worker).exists())
        self.assert_no_full_contact(response, self.household, self.worker)

    def test_asking_for_the_worker_never_touches_the_household(self):
        ref = self.ref(PHONE, 1)  # the worker
        fake, patch = gateway()
        with patch:
            self.send(ref, "email")
        self.assertEqual([message.to for message in mail.outbox], [["wanda@example.com"]])
        self.assertEqual(fake.sent, [])
        self.assertFalse(PasswordResetRequest.objects.filter(user=self.household).exists())

    # (b) the same email scenario: asked by email while another account shares the number
    def test_a_reset_started_from_an_email_does_not_also_text_the_shared_number(self):
        ref = self.ref("felix@example.com")
        fake, patch = gateway()
        with patch:
            response = self.send(ref, "email")

        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual([message.to for message in mail.outbox], [["felix@example.com"]])
        self.assertEqual(fake.sent, [])
        self.assertFalse(PasswordResetRequest.objects.filter(user=self.worker).exists())

    def test_the_database_allows_one_account_per_email_per_role(self):
        # A Worker and a Household may share an email; two of one role may
        # not (the constraint behind the sign-up check, 2026-12-05).
        from django.db import IntegrityError, transaction

        sibling = User.objects.create_user(username="felix-worker", email="FELIX@example.com", password="x-Pass#2026")
        UserProfile.objects.create(user=sibling, role=UserProfile.ROLE_WORKER)
        self.assertEqual(UserProfile.objects.get(user=sibling).email_key, "felix@example.com")

        twin = User.objects.create_user(username="felix-two", email="felix@EXAMPLE.com", password="x-Pass#2026")
        with self.assertRaises(IntegrityError), transaction.atomic():
            UserProfile.objects.create(user=twin, role=UserProfile.ROLE_HOUSEHOLD)

    def test_a_code_only_resets_the_account_it_was_issued_for(self):
        household_ref = self.ref(PHONE, 0)
        worker_ref = self.ref(PHONE, 1)
        self.send(household_ref, "email")
        code = self.emailed_code(mail.outbox[-1])

        # The household's code is no good with the worker's reference.
        wrong = self.post("verify-reset-token", {"account_ref": worker_ref, "token": code})
        self.assertEqual(wrong.status_code, 400)
        self.assertNotIn("reset_token", wrong.data)
        self.worker.refresh_from_db()
        self.assertTrue(self.worker.check_password("pass-12345"))

        verified = self.post("verify-reset-token", {"account_ref": household_ref, "token": code})
        self.assertEqual(verified.status_code, 200, verified.content)
        token = verified.data["reset_token"]
        done = self.post("reset-password", {"reset_token": token, "new_password": "Brand#New2026"})
        self.assertEqual(done.status_code, 200, done.content)
        self.assertEqual(done.data["username"], "felix")
        self.household.refresh_from_db()
        self.worker.refresh_from_db()
        self.assertTrue(self.household.check_password("Brand#New2026"))
        self.assertTrue(self.worker.check_password("pass-12345"))
        # The code and the token are spent.
        again = self.post("reset-password", {"reset_token": token, "new_password": "Other#New2026"})
        self.assertEqual(again.status_code, 400)
        self.assertEqual(self.post("verify-reset-token", {"account_ref": household_ref, "token": code}).status_code, 400)

    def test_a_code_made_for_one_channel_is_recorded_with_it(self):
        ref = self.ref(PHONE, 0)
        fake, patch = gateway()
        with patch:
            self.send(ref, "sms")
            code = self.texted_code(fake)
        row = PasswordResetRequest.objects.get(user=self.household)
        self.assertEqual(row.channel, "sms")
        self.assertEqual(self.post("verify-reset-token", {"account_ref": ref, "token": code}).status_code, 200)


@override_settings(**SMS_ON, EMAIL_BACKEND=LOCMEM)
class CodeRulesTests(OtpTestCase):
    """Expiry, attempts, cooldown, invalidation and the refusals."""

    def setUp(self):
        super().setUp()
        self.user = make_user("margarette", UserProfile.ROLE_WORKER, phone=PHONE)
        self.ref_value = self.ref("margarette")

    def test_a_code_lasts_five_minutes(self):
        self.send(self.ref_value, "email")
        row = PasswordResetRequest.objects.get(user=self.user)
        lifetime = (row.expires_at - row.created_at).total_seconds()
        self.assertAlmostEqual(lifetime, 5 * 60, delta=2)

        row.expires_at = timezone.now() - timedelta(seconds=1)
        row.save(update_fields=["expires_at"])
        code = self.emailed_code(mail.outbox[-1])
        self.assertEqual(self.post("verify-reset-token", {"account_ref": self.ref_value, "token": code}).status_code, 400)

    def test_five_wrong_tries_kill_the_code(self):
        self.send(self.ref_value, "email")
        code = self.emailed_code(mail.outbox[-1])
        wrong = "000000" if code != "000000" else "111111"
        for _ in range(5):
            self.assertEqual(self.post("verify-reset-token", {"account_ref": self.ref_value, "token": wrong}).status_code, 400)
        self.assertEqual(self.post("verify-reset-token", {"account_ref": self.ref_value, "token": code}).status_code, 400)

    def test_a_second_code_needs_a_wait_even_on_the_other_channel(self):
        fake, patch = gateway()
        with patch:
            self.assertEqual(self.send(self.ref_value, "email").status_code, 200)
            again = self.send(self.ref_value, "email")
            other = self.send(self.ref_value, "sms")
        for refused in (again, other):
            self.assertEqual(refused.status_code, 400)
            self.assertEqual(refused.data["code"], "cooldown")
            self.assertTrue(0 < refused.data["retry_after"] <= 60)
        self.assertEqual(len(mail.outbox), 1)
        self.assertEqual(fake.sent, [])

    def test_a_new_code_kills_the_older_one_and_resend_keeps_the_channel(self):
        fake, patch = gateway()
        with patch:
            self.assertEqual(self.send(self.ref_value, "email").status_code, 200)
            first = self.emailed_code(mail.outbox[-1])
            self.backdate_reset(self.user)
            self.assertEqual(self.send(self.ref_value, "email").status_code, 200)
            second = self.emailed_code(mail.outbox[-1])
            self.backdate_reset(self.user)
            self.assertEqual(self.send(self.ref_value, "sms").status_code, 200)
            third = self.texted_code(fake)

        # Only the newest is live: one open request, and it is the text one.
        live = PasswordResetRequest.objects.filter(user=self.user, used_at__isnull=True)
        self.assertEqual([row.channel for row in live], ["sms"])
        verify = lambda token: self.post("verify-reset-token", {"account_ref": self.ref_value, "token": token}).status_code
        for old in {first, second} - {third}:
            self.assertEqual(verify(old), 400)
        self.assertEqual(verify(third), 200)

    def test_an_unavailable_channel_is_refused_and_sends_nothing(self):
        # Texts are off: only email is on offer.
        with override_settings(SMSGATE_USERNAME="", SMSGATE_PASSWORD=""):
            options = self.lookup("margarette").data["accounts"][0]["options"]
            self.assertEqual([option["channel"] for option in options], ["email"])
            refused = self.send(self.ref_value, "sms")
        self.assertEqual(refused.status_code, 400)
        self.assertEqual(refused.data["code"], "channel_unavailable")
        self.assertFalse(PasswordResetRequest.objects.exists())

    def test_the_channel_is_required_and_must_be_known(self):
        self.assertEqual(self.post("forgot-password", {"account_ref": self.ref_value}).status_code, 400)
        self.assertEqual(self.post("forgot-password", {"account_ref": self.ref_value, "channel": "both"}).status_code, 400)
        self.assertEqual(mail.outbox, [])

    def test_an_account_with_no_phone_or_no_email_is_offered_only_what_it_has(self):
        UserProfile.objects.filter(user=self.user).update(phone="")
        options = self.lookup("margarette").data["accounts"][0]["options"]
        self.assertEqual([option["channel"] for option in options], ["email"])

        UserProfile.objects.filter(user=self.user).update(phone=PHONE)
        User.objects.filter(pk=self.user.pk).update(email="")
        options = self.lookup("margarette").data["accounts"][0]["options"]
        self.assertEqual([option["channel"] for option in options], ["sms"])

    def test_a_demo_account_is_never_offered_a_text(self):
        demo = make_user("demo-one", UserProfile.ROLE_HOUSEHOLD, phone="9170000099")
        User.objects.filter(pk=demo.pk).update(email="gawago10+demo.one@gmail.com")
        options = self.lookup("demo-one").data["accounts"][0]["options"]
        self.assertEqual([option["channel"] for option in options], ["email"])

    def test_a_failed_text_says_so_keeps_the_old_code_and_costs_no_wait(self):
        self.send(self.ref_value, "email")
        old_code = self.emailed_code(mail.outbox[-1])
        self.backdate_reset(self.user)
        fake, patch = gateway(fail_with=urllib_error.URLError("no sim"))
        with patch, self.assertLogs("apps.accounts.otp", level="ERROR"):
            failed = self.send(self.ref_value, "sms")

        self.assertEqual(failed.status_code, 503)
        self.assertEqual(failed.data["code"], "send_failed")
        self.assertIn("text message", failed.data["detail"])
        self.assertIn("Try email instead", failed.data["detail"])
        self.assertNotIn("no sim", failed.content.decode())
        # The code that went out before still works, and email can be tried at once.
        self.assertEqual(PasswordResetRequest.objects.filter(user=self.user, used_at__isnull=True).count(), 1)
        still = self.post("verify-reset-token", {"account_ref": self.ref_value, "token": old_code})
        self.assertEqual(still.status_code, 200)
        self.assertEqual(self.send(self.ref_value, "email").status_code, 200)

    def test_a_bad_or_foreign_reference_is_refused(self):
        self.assertEqual(self.send("", "email").status_code, 400)
        for bad in ("garbage", self.ref_value[:-3] + "abc"):
            refused = self.send(bad, "email")
            self.assertEqual(refused.status_code, 400, bad)
            self.assertEqual(refused.data["code"], "account_expired", bad)
        # A sign-up reference can't be used for a reset.
        refused = self.send(make_account_ref(self.user, "signup"), "email")
        self.assertEqual(refused.status_code, 400)
        self.assertEqual(mail.outbox, [])

    def test_unknown_accounts_get_a_neutral_answer_and_nothing_is_made(self):
        for unknown in ("nobody-at-all", "09180000000"):
            response = self.lookup(unknown)
            self.assertEqual(response.status_code, 200, unknown)
            self.assertEqual(response.data["accounts"], [], unknown)
            self.assertIn("If an account exists", response.data["detail"])
        self.assertFalse(PasswordResetRequest.objects.exists())


class MaskTests(TestCase):
    def test_emails_and_numbers_are_masked_in_the_backend(self):
        self.assertEqual(sms.mask_email("johnjose@gmail.com"), "jo***@gmail.com")
        self.assertEqual(sms.mask_email("fe@gmail.com"), "f***@gmail.com")
        self.assertEqual(sms.mask_email("abc@gmail.com"), "a***@gmail.com")
        self.assertEqual(sms.mask_email("not-an-email"), "")
        self.assertEqual(sms.mask_phone_local("+639991234561"), "0999****1")
        self.assertEqual(sms.mask_phone_local(""), "")
        self.assertEqual(sms.mask_phone_local("+6391"), "")


@override_settings(**SMS_ON, EMAIL_BACKEND=LOCMEM, REQUIRE_SIGNUP_EMAIL_CODE=True)
class SignupCodeChannelTests(OtpTestCase):
    PAYLOAD = {
        "username": "sms-new", "email": "smsnew@example.com", "password": "Signup#2026", "role": "household",
        "first_name": "New", "last_name": "Home", "phone": "09171234567", "location_label": "Isabang, Tayabas City",
        "latitude": "13.9622745", "longitude": "121.5632841",
    }

    def register(self):
        created = self.post("register", self.PAYLOAD)
        self.assertEqual(created.status_code, 201, created.data)
        return created

    def test_registering_sends_nothing_and_offers_both_ways(self):
        fake, patch = gateway()
        with patch:
            created = self.register()
        self.assertEqual(mail.outbox, [])
        self.assertEqual(fake.sent, [])
        self.assertEqual(
            [(option["channel"], option["masked"]) for option in created.data["options"]],
            [("email", "sm***@example.com"), ("sms", "0917****7")],
        )
        self.assertNotIn("smsnew@example.com", created.content.decode())
        self.assertNotIn("09171234567", created.content.decode())
        self.assertNotIn("email", created.data)

    def test_the_code_goes_only_by_the_chosen_channel(self):
        ref = self.register().data["account_ref"]
        fake, patch = gateway()
        with patch:
            sent = self.post("send-signup-code", {"account_ref": ref, "channel": "sms"})
        self.assertEqual(sent.status_code, 200, sent.data)
        self.assertEqual(sent.data["sent_to"], "0917****7")
        self.assertEqual(mail.outbox, [])
        code = re.search(r"code is (\d{6})", fake.sent[0]["text"]).group(1)

        wrong = "000000" if code != "000000" else "111111"
        self.assertEqual(self.post("verify-signup", {"account_ref": ref, "token": wrong}).status_code, 400)
        self.assertEqual(self.post("verify-signup", {"account_ref": ref, "token": code}).status_code, 200)
        self.assertTrue(User.objects.get(username="sms-new").is_active)

    def test_email_choice_sends_only_an_email_and_resend_waits(self):
        ref = self.register().data["account_ref"]
        fake, patch = gateway()
        with patch:
            self.assertEqual(self.post("send-signup-code", {"account_ref": ref, "channel": "email"}).status_code, 200)
            waiting = self.post("send-signup-code", {"account_ref": ref, "channel": "email"})
        self.assertEqual(fake.sent, [])
        self.assertEqual(len(mail.outbox), 1)
        self.assertEqual(mail.outbox[0].to, ["smsnew@example.com"])
        self.assertEqual(waiting.status_code, 400)
        self.assertEqual(waiting.data["code"], "cooldown")
