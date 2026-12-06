"""The Terms & Agreements step after the sign-up code (2026-12-06)."""

import re

from django.contrib.auth.models import User
from django.core import mail
from django.core.cache import cache
from django.core import signing
from django.test import override_settings
from django.urls import reverse
from rest_framework.test import APITestCase

from apps.accounts.models import SignupVerificationRequest, UserProfile
from apps.accounts.otp import TERMS_TOKEN_SALT
from apps.accounts.terms import TERMS_SECTIONS, TERMS_VERSION

PASSWORD = "Signup#2026"


@override_settings(REQUIRE_SIGNUP_EMAIL_CODE=True, EMAIL_BACKEND="django.core.mail.backends.locmem.EmailBackend")
class TermsAfterTheCodeTests(APITestCase):
    def setUp(self):
        # The sign-up and code endpoints are rate-limited per IP.
        cache.clear()

    def sign_up(self, username="terms-new", email="terms@example.com"):
        created = self.client.post(
            reverse("register"),
            {
                "username": username, "email": email, "password": PASSWORD, "role": "household",
                "first_name": "New", "last_name": "Home", "phone": "09170001111",
                "location_label": "Isabang, Tayabas City", "latitude": "13.9622745", "longitude": "121.5632841",
            },
            format="json",
        )
        self.assertEqual(created.status_code, 201, created.data)
        ref = created.data["account_ref"]
        sent = self.client.post(reverse("send-signup-code"), {"account_ref": ref, "channel": "email"}, format="json")
        self.assertEqual(sent.status_code, 200, sent.data)
        code = re.search(r"code is: (\d{6})", mail.outbox[-1].body).group(1)
        return ref, code

    def verify(self, ref, code, terms_step=True):
        return self.client.post(
            reverse("verify-signup"), {"account_ref": ref, "token": code, "terms_step": terms_step}, format="json"
        )

    def accept(self, token, version=TERMS_VERSION):
        return self.client.post(
            reverse("accept-terms"), {"terms_token": token, "terms_version": version}, format="json"
        )

    def can_sign_in(self, username):
        return self.client.post(reverse("login"), {"username": username, "password": PASSWORD}, format="json").status_code == 200

    def test_the_terms_are_public_and_carry_a_version_and_sections(self):
        response = self.client.get(reverse("terms"))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data["version"], TERMS_VERSION)
        self.assertEqual(response.data["title"], "Terms & Agreements")
        self.assertEqual(response.data["agreement_label"], "I have read and agree to the Terms and Agreements")
        self.assertEqual(len(response.data["sections"]), len(TERMS_SECTIONS))
        for section in response.data["sections"]:
            self.assertTrue(section["heading"])
            self.assertTrue(section.get("paragraphs") or section.get("bullets"))

    def test_the_terms_describe_what_gawago_does_and_promise_no_payments_or_subscriptions(self):
        text = " ".join(
            [section["heading"] + " " + " ".join(section.get("paragraphs", []) + section.get("bullets", []))
             for section in self.client.get(reverse("terms")).data["sections"]]
        ).lower()

        self.assertIn("does not process payments", text)
        self.assertIn("tayabas city", text)
        for invented in ("subscription", "pre-paid", "billing", "tax"):
            self.assertNotIn(invented, text)

    def test_a_right_code_with_the_terms_step_waits_for_the_person_to_accept(self):
        ref, code = self.sign_up()

        verified = self.verify(ref, code)

        self.assertEqual(verified.status_code, 200, verified.data)
        self.assertTrue(verified.data["terms_required"])
        self.assertEqual(verified.data["terms_version"], TERMS_VERSION)
        self.assertTrue(verified.data["terms_token"])
        user = User.objects.get(username="terms-new")
        self.assertFalse(user.is_active)
        self.assertFalse(self.can_sign_in("terms-new"))
        self.assertIsNone(SignupVerificationRequest.objects.get(user=user).verified_at)

    def test_accepting_confirms_the_account_and_records_the_version(self):
        ref, code = self.sign_up()
        token = self.verify(ref, code).data["terms_token"]

        accepted = self.accept(token)

        self.assertEqual(accepted.status_code, 200, accepted.data)
        user = User.objects.get(username="terms-new")
        self.assertTrue(user.is_active)
        profile = UserProfile.objects.get(user=user)
        self.assertEqual(profile.terms_version, TERMS_VERSION)
        self.assertIsNotNone(profile.terms_accepted_at)
        self.assertIsNotNone(SignupVerificationRequest.objects.get(user=user).verified_at)
        self.assertTrue(self.can_sign_in("terms-new"))

    def test_cancelling_the_dialog_loses_nothing_the_same_code_works_again(self):
        ref, code = self.sign_up()
        first = self.verify(ref, code)
        self.assertEqual(first.status_code, 200)
        # The person cancelled: nothing was accepted, the account is still waiting.
        again = self.verify(ref, code)

        self.assertEqual(again.status_code, 200, again.data)
        self.assertEqual(self.accept(again.data["terms_token"]).status_code, 200)
        self.assertTrue(User.objects.get(username="terms-new").is_active)

    def test_a_wrong_code_gets_no_terms_token(self):
        ref, code = self.sign_up()
        wrong = "000000" if code != "000000" else "111111"

        response = self.verify(ref, wrong)

        self.assertEqual(response.status_code, 400)
        self.assertNotIn("terms_token", response.data)

    def test_clients_without_the_terms_step_still_confirm_on_the_code(self):
        ref, code = self.sign_up()

        verified = self.verify(ref, code, terms_step=False)

        self.assertEqual(verified.status_code, 200)
        self.assertNotIn("terms_required", verified.data)
        self.assertTrue(User.objects.get(username="terms-new").is_active)
        self.assertEqual(UserProfile.objects.get(user__username="terms-new").terms_version, "")

    def test_a_forged_or_empty_token_is_refused(self):
        for bad in ("nonsense", "", signing.dumps({"u": 1, "r": 1, "v": TERMS_VERSION}, salt="another.salt")):
            response = self.accept(bad or "x")
            self.assertEqual(response.status_code, 400, bad)
            self.assertEqual(response.data["code"], "terms_expired")

    def test_an_old_token_is_refused(self):
        ref, code = self.sign_up()
        user = User.objects.get(username="terms-new")
        row = SignupVerificationRequest.objects.get(user=user)
        self.verify(ref, code)
        stale = signing.dumps({"u": user.pk, "r": row.pk, "v": TERMS_VERSION}, salt=TERMS_TOKEN_SALT)

        with override_settings():
            from unittest.mock import patch

            with patch("apps.accounts.otp.TERMS_TOKEN_MAX_AGE_SECONDS", -1):
                response = self.accept(stale)

        self.assertEqual(response.status_code, 400)
        self.assertFalse(User.objects.get(username="terms-new").is_active)

    def test_a_token_is_spent_once_the_account_is_confirmed(self):
        ref, code = self.sign_up()
        token = self.verify(ref, code).data["terms_token"]
        self.assertEqual(self.accept(token).status_code, 200)

        replay = self.accept(token)

        self.assertEqual(replay.status_code, 400)

    def test_accepting_an_outdated_version_asks_to_read_again(self):
        ref, code = self.sign_up()
        token = self.verify(ref, code).data["terms_token"]

        response = self.accept(token, version="2020-01-01")

        self.assertEqual(response.status_code, 409)
        self.assertEqual(response.data["code"], "terms_changed")
        self.assertFalse(User.objects.get(username="terms-new").is_active)

    def test_a_deactivated_account_cannot_be_switched_on_through_the_terms(self):
        """Only an account waiting for its sign-up code has a row to confirm."""
        admin = User.objects.create_user(username="off-admin", password="x", is_active=False)
        profile = UserProfile.objects.create(user=admin, role=UserProfile.ROLE_HOUSEHOLD)
        forged = signing.dumps({"u": admin.pk, "r": 999, "v": TERMS_VERSION}, salt=TERMS_TOKEN_SALT)

        self.assertEqual(self.accept(forged).status_code, 400)
        admin.refresh_from_db()
        self.assertFalse(admin.is_active)
        self.assertEqual(profile.terms_version, "")
