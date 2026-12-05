"""One email, up to two accounts: a Worker and a Household (2026-12-05).

Sign-up refuses only a role the email already has; login, password reset and
the confirmation code each stay tied to the one account they were issued for.
"""

import time
from unittest.mock import patch

from django.contrib.auth.models import User
from django.core import mail
from django.core.cache import cache
from django.db import IntegrityError, transaction
from django.test import TestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework.throttling import ScopedRateThrottle

from apps.accounts.models import BannedCredential, PasswordResetRequest, SignupVerificationRequest, UserProfile
from apps.accounts.otp import load_account
from apps.accounts.test_otp_channels import LOCMEM, PHONE, OtpTestCase
from apps.common.test_flow_fixes import make_user
from apps.common.test_sms import SMS_ON, gateway

SHARED = "jojo@gmail.com"
WORKER, HOUSEHOLD = UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD


def make_pair(email=SHARED, phone=PHONE):
    """A worker and a household account that share one email (and a number)."""
    worker = make_user("jojo_worker", WORKER, phone=phone)
    household = make_user("jojo_home", HOUSEHOLD, phone=phone)
    for user in (worker, household):
        user.first_name, user.last_name = "Jojo", "Reyes"
        user.email = email
        user.save()
    return worker, household


def signup_payload(role, email=SHARED, username=None, phone="09171234567"):
    payload = {
        "username": username or f"jojo_{role}",
        "email": email,
        "password": "Sturdy#Pass2026",
        "first_name": "Jojo",
        "last_name": "Reyes",
        "role": role,
        "phone": phone,
    }
    if role == WORKER:
        payload.update(
            skills=["House Cleaning"],
            hourly_rate="150.00",
            location_label="Isabang, Tayabas City",
            latitude="13.9622745",
            longitude="121.5632841",
        )
    return payload


class SignupRulesTests(TestCase):
    def setUp(self):
        cache.clear()
        self.client = APIClient()

    def register(self, role, email=SHARED, username=None):
        return self.client.post(reverse("register"), signup_payload(role, email, username), format="json")

    def test_one_email_can_hold_a_worker_and_a_household_account(self):
        first = self.register(WORKER)
        second = self.register(HOUSEHOLD)

        self.assertEqual(first.status_code, 201, first.content)
        self.assertEqual(second.status_code, 201, second.content)
        self.assertEqual(User.objects.filter(email__iexact=SHARED).count(), 2)
        self.assertEqual(
            sorted(UserProfile.objects.filter(email_key=SHARED).values_list("role", flat=True)),
            [HOUSEHOLD, WORKER],
        )

    def test_the_same_role_twice_is_refused_in_any_letter_case(self):
        self.assertEqual(self.register(WORKER).status_code, 201)

        again = self.register(WORKER, email="JoJo@Gmail.COM", username="jojo_worker_two")
        self.assertEqual(again.status_code, 400)
        self.assertIn("already has a Worker account", again.data["detail"])
        self.assertIn("1 Household account", again.data["detail"])
        self.assertEqual(again.data["email"], [again.data["detail"]])
        self.assertEqual(User.objects.filter(email__iexact=SHARED).count(), 1)
        # The other role is still open.
        self.assertEqual(self.register(HOUSEHOLD, email="JOJO@gmail.com").status_code, 201)

    def test_a_third_account_is_refused_with_a_clear_message(self):
        self.register(WORKER)
        self.register(HOUSEHOLD)

        for role in (WORKER, HOUSEHOLD):
            refused = self.register(role, username=f"third_{role}")
            self.assertEqual(refused.status_code, 400, role)
            self.assertEqual(refused.data["detail"], "This email already has a Worker and a Household account.")
        self.assertEqual(User.objects.filter(email__iexact=SHARED).count(), 2)

    def test_an_admins_email_cannot_be_used_and_the_reply_does_not_say_why(self):
        make_user("boss", staff=True)
        for role in (WORKER, HOUSEHOLD):
            refused = self.register(role, email="boss@example.com", username=f"copy_{role}")
            self.assertEqual(refused.status_code, 400, role)
            self.assertEqual(refused.data["detail"], "An account already uses this email.")

    def test_the_username_stays_unique(self):
        self.register(WORKER)
        refused = self.register(HOUSEHOLD, username="JOJO_WORKER")
        self.assertEqual(refused.status_code, 400)
        self.assertIn("username", refused.data)

    def test_check_email_says_which_roles_are_free(self):
        def check(email):
            response = self.client.post(reverse("check-email"), {"email": email}, format="json")
            self.assertEqual(response.status_code, 200, response.content)
            return response.data

        self.assertEqual(check(SHARED), {"taken": [], "available": ["worker", "household"], "message": ""})
        self.register(WORKER)
        worker_only = check("JOJO@gmail.com")
        self.assertEqual(worker_only["taken"], ["worker"])
        self.assertEqual(worker_only["available"], ["household"])
        self.assertEqual(
            worker_only["message"], "This email already has a Worker account. You can still create 1 Household account."
        )
        self.register(HOUSEHOLD)
        both = check(SHARED)
        self.assertEqual(both["available"], [])
        self.assertEqual(both["message"], "This email already has a Worker and a Household account.")

    def test_check_email_gives_the_plain_wording_for_admin_and_blocked_emails(self):
        make_user("boss", staff=True)
        admin = self.client.post(reverse("check-email"), {"email": "boss@example.com"}, format="json").data
        self.assertEqual(admin, {"taken": [], "available": [], "message": "An account already uses this email."})
        self.assertNotIn("admin", str(admin).lower())

        BannedCredential.objects.create(kind=BannedCredential.KIND_EMAIL, value="gone@gmail.com", username="x")
        blocked = self.client.post(reverse("check-email"), {"email": "gone@gmail.com"}, format="json").data
        self.assertEqual(blocked["available"], [])
        self.assertNotIn("ban", blocked["message"].lower())

    def test_check_email_ignores_junk_and_is_rate_limited(self):
        junk = self.client.post(reverse("check-email"), {"email": "not-an-email"}, format="json")
        self.assertEqual(junk.data["message"], "")
        cache.clear()  # the throttle counts that request too
        with patch.dict(ScopedRateThrottle.THROTTLE_RATES, {"check_email": "2/min"}):
            codes = [
                self.client.post(reverse("check-email"), {"email": SHARED}, format="json").status_code for _ in range(3)
            ]
        self.assertEqual(codes, [200, 200, 429])

    def test_typing_in_the_form_never_uses_up_the_sign_up_allowance(self):
        # The form asks once per pause while the email is typed; those calls
        # have their own bucket, so Create Account still goes through.
        cache.clear()
        with patch.dict(ScopedRateThrottle.THROTTLE_RATES, {"signup": "2/min", "check_email": "50/min"}):
            for _ in range(10):
                self.assertEqual(
                    self.client.post(reverse("check-email"), {"email": SHARED}, format="json").status_code, 200
                )
            self.assertEqual(self.register(WORKER).status_code, 201)


class EmailChangeTests(TestCase):
    def setUp(self):
        cache.clear()
        self.worker, self.household = make_pair()
        self.stranger = make_user("stranger", HOUSEHOLD)
        self.client = APIClient()

    def patch_profile(self, user, **data):
        self.client.force_authenticate(user)
        return self.client.patch(reverse("profile-me"), data, format="json")

    def test_moving_onto_an_address_another_account_uses_is_refused(self):
        refused = self.patch_profile(
            self.worker, email="stranger@example.com", current_password="pass-12345"
        )
        self.assertEqual(refused.status_code, 400)
        self.assertIn("email", refused.data)

    def test_saving_the_profile_with_the_unchanged_shared_email_works(self):
        saved = self.patch_profile(self.household, email=SHARED.upper(), bio="Hello")
        self.assertEqual(saved.status_code, 200, saved.content)

    def test_a_blocked_sibling_does_not_lock_the_other_account_out_of_its_profile(self):
        BannedCredential.objects.create(
            kind=BannedCredential.KIND_EMAIL, value=SHARED, user=self.worker, username=self.worker.username
        )
        saved = self.patch_profile(self.household, email=SHARED, bio="Still here")
        self.assertEqual(saved.status_code, 200, saved.content)

    def test_a_changed_email_moves_the_constraint_key_with_it(self):
        changed = self.patch_profile(self.worker, email="Fresh@Example.com", current_password="pass-12345")
        self.assertEqual(changed.status_code, 200, changed.content)
        self.assertEqual(UserProfile.objects.get(user=self.worker).email_key, "fresh@example.com")
        # The freed role slot is real: nothing else holds jojo@gmail.com as a worker now.
        user = User.objects.create_user(username="newcomer", email=SHARED, password="x-Pass#2026")
        UserProfile.objects.create(user=user, role=WORKER)

    def test_the_database_refuses_a_race_that_slips_past_the_check(self):
        # Two same-role accounts can't end up with one email, whichever path
        # writes it.
        other = make_user("other_household", HOUSEHOLD)
        other.email = SHARED
        with self.assertRaises(IntegrityError), transaction.atomic():
            other.save()


class LoginTests(TestCase):
    def setUp(self):
        cache.clear()
        self.worker, self.household = make_pair()
        self.client = APIClient()

    def login(self, name, password, **extra):
        return self.client.post(reverse("login"), {"username": name, "password": password, **extra}, format="json")

    def test_a_username_always_means_its_own_account(self):
        self.assertEqual(self.login("jojo_home", "pass-12345").data["role"], HOUSEHOLD)
        self.assertEqual(self.login("jojo_worker", "pass-12345").data["role"], WORKER)

    def test_different_passwords_let_the_password_pick_the_account(self):
        self.household.set_password("Household#Pass2026")
        self.household.save()

        as_worker = self.login(SHARED, "pass-12345")
        as_household = self.login(SHARED.upper(), "Household#Pass2026")
        self.assertEqual((as_worker.status_code, as_worker.data["role"], as_worker.data["username"]), (200, WORKER, "jojo_worker"))
        self.assertEqual(
            (as_household.status_code, as_household.data["role"], as_household.data["username"]),
            (200, HOUSEHOLD, "jojo_home"),
        )

    def test_the_same_password_on_both_asks_which_account_and_logs_in_to_neither(self):
        from apps.accounts.views import _login_failure_cache_key

        asked = self.login(SHARED, "pass-12345")
        self.assertEqual(asked.status_code, 400)
        self.assertEqual(asked.data["code"], "choose_account")
        self.assertNotIn("access", asked.data)
        self.assertEqual(
            sorted((account["role"], account["username"]) for account in asked.data["accounts"]),
            [(HOUSEHOLD, "jojo_home"), (WORKER, "jojo_worker")],
        )
        # Not a wrong password: no strike against the email.
        self.assertEqual(cache.get(_login_failure_cache_key(SHARED), 0), 0)

        household = self.login(SHARED, "pass-12345", role=HOUSEHOLD)
        self.assertEqual((household.status_code, household.data["username"]), (200, "jojo_home"))
        worker = self.login(SHARED, "pass-12345", role=WORKER)
        self.assertEqual((worker.status_code, worker.data["username"]), (200, "jojo_worker"))

    def test_a_wrong_password_for_a_shared_email_is_a_normal_failure(self):
        from apps.accounts.views import _login_failure_cache_key

        wrong = self.login(SHARED, "not-it")
        self.assertEqual(wrong.status_code, 400)
        self.assertTrue(wrong.data["detail"].startswith("Wrong password."))
        self.assertNotIn("code", wrong.data)
        self.assertEqual(cache.get(_login_failure_cache_key(SHARED)), 1)

    def test_a_role_that_does_not_exist_on_that_email_finds_no_account(self):
        self.household.delete()
        missing = self.login(SHARED, "pass-12345", role=HOUSEHOLD)
        self.assertEqual(missing.status_code, 400)
        self.assertIn("No GawaGo account", missing.data["detail"])

    def test_the_account_still_waiting_for_its_code_is_the_one_the_password_picks(self):
        self.household.set_password("Household#Pass2026")
        self.household.is_active = False
        self.household.save()
        SignupVerificationRequest.create_pending(self.household)

        waiting = self.login(SHARED, "Household#Pass2026")
        self.assertEqual(waiting.status_code, 403)
        self.assertTrue(waiting.data["verification_required"])
        self.assertEqual(load_account(waiting.data["account_ref"], "signup"), self.household)
        # The worker on the same email still signs in with its own password.
        self.assertEqual(self.login(SHARED, "pass-12345").data["role"], WORKER)


@override_settings(**SMS_ON, EMAIL_BACKEND=LOCMEM)
class ResetForTwoAccountsTests(OtpTestCase):
    def setUp(self):
        super().setUp()
        self.worker, self.household = make_pair()

    def ref_for(self, identifier, username):
        accounts = self.lookup(identifier).data["accounts"]
        return next(account["account_ref"] for account in accounts if account["username"] == username)

    def test_the_lookup_lists_both_accounts_as_cards_with_masked_contact_only(self):
        response = self.lookup(SHARED)
        self.assertEqual(response.status_code, 200, response.content)
        self.assertEqual(response.data["heading"], "2 accounts use jo***@gmail.com. Pick the one you want to reset.")
        cards = {card["username"]: card for card in response.data["accounts"]}
        self.assertEqual(set(cards), {"jojo_worker", "jojo_home"})
        self.assertEqual(cards["jojo_worker"]["display_name"], "Jojo Reyes")
        self.assertEqual(cards["jojo_worker"]["label"], "Worker")
        self.assertEqual(cards["jojo_home"]["label"], "Household")
        self.assertEqual(cards["jojo_home"]["masked_email"], "jo***@gmail.com")
        self.assert_no_full_contact(response, self.worker, self.household)
        self.assertFalse(PasswordResetRequest.objects.exists())
        self.assertEqual(mail.outbox, [])

    def test_a_number_shared_by_both_says_so_and_one_account_skips_the_picker(self):
        response = self.lookup("09171234567")
        self.assertEqual(response.data["heading"], "2 accounts use 0917****7. Pick the one you want to reset.")
        # A username names exactly one account, so there's nothing to pick.
        single = self.lookup("jojo_home")
        self.assertEqual(len(single.data["accounts"]), 1)
        self.assertEqual(single.data["heading"], "")

    def test_resetting_the_worker_sends_one_code_and_changes_only_the_worker(self):
        ref = self.ref_for(SHARED, "jojo_worker")
        fake, patch_gateway = gateway()
        with patch_gateway:
            sent = self.send(ref, "email")
        self.assertEqual(sent.status_code, 200, sent.content)
        # One code, to the one address, for the one account; nothing texted.
        self.assertEqual(len(mail.outbox), 1)
        self.assertEqual(fake.sent, [])
        self.assertEqual(PasswordResetRequest.objects.filter(user=self.worker).count(), 1)
        self.assertFalse(PasswordResetRequest.objects.filter(user=self.household).exists())

        code = self.emailed_code(mail.outbox[0])
        verified = self.post("verify-reset-token", {"account_ref": ref, "token": code})
        self.assertEqual(verified.status_code, 200, verified.content)
        self.assertEqual((verified.data["username"], verified.data["role_label"]), ("jojo_worker", "Worker"))
        done = self.post("reset-password", {"reset_token": verified.data["reset_token"], "new_password": "Brand#New2026"})

        self.assertEqual(done.status_code, 200, done.content)
        self.assertEqual(done.data["role_label"], "Worker")
        self.assertEqual(done.data["note"], "Your Household account was not changed.")
        self.worker.refresh_from_db()
        self.household.refresh_from_db()
        self.assertTrue(self.worker.check_password("Brand#New2026"))
        self.assertTrue(self.household.check_password("pass-12345"))

    def test_a_note_is_only_given_when_another_account_shares_the_email_or_number(self):
        loner = make_user("loner", WORKER, phone="9180000001")
        ref = self.ref("loner")
        self.send(ref, "email")
        code = self.emailed_code(mail.outbox[-1])
        token = self.post("verify-reset-token", {"account_ref": ref, "token": code}).data["reset_token"]
        done = self.post("reset-password", {"reset_token": token, "new_password": "Brand#New2026"})
        self.assertEqual(done.data["note"], "")
        loner.refresh_from_db()
        self.assertTrue(loner.check_password("Brand#New2026"))

    def test_the_reset_token_is_refused_when_forged_old_or_replaced(self):
        ref = self.ref("jojo_worker")
        self.send(ref, "email")
        code = self.emailed_code(mail.outbox[-1])
        token = self.post("verify-reset-token", {"account_ref": ref, "token": code}).data["reset_token"]

        forged = self.post("reset-password", {"reset_token": token[:-4] + "abcd", "new_password": "Brand#New2026"})
        self.assertEqual((forged.status_code, forged.data["code"]), (400, "reset_expired"))

        # A newer code voids the token earned by the older one.
        self.backdate_reset(self.worker)
        self.assertEqual(self.send(ref, "email").status_code, 200)
        replaced = self.post("reset-password", {"reset_token": token, "new_password": "Brand#New2026"})
        self.assertEqual(replaced.status_code, 400)

        newest = self.emailed_code(mail.outbox[-1])
        fresh = self.post("verify-reset-token", {"account_ref": ref, "token": newest}).data["reset_token"]
        with patch("django.core.signing.time.time", return_value=time.time() + 11 * 60):
            old = self.post("reset-password", {"reset_token": fresh, "new_password": "Brand#New2026"})
        self.assertEqual((old.status_code, old.data["code"]), (400, "reset_expired"))
        self.worker.refresh_from_db()
        self.assertTrue(self.worker.check_password("pass-12345"))
        # Inside its ten minutes the same token still works, once.
        ok = self.post("reset-password", {"reset_token": fresh, "new_password": "Brand#New2026"})
        self.assertEqual(ok.status_code, 200, ok.content)
        self.assertEqual(self.post("reset-password", {"reset_token": fresh, "new_password": "Again#New2026"}).status_code, 400)

    def test_the_reset_screen_cannot_be_reached_by_a_code_alone(self):
        self.assertEqual(self.post("reset-password", {"new_password": "Brand#New2026"}).status_code, 400)
        ref = self.ref("jojo_worker")
        self.send(ref, "email")
        code = self.emailed_code(mail.outbox[-1])
        direct = self.post("reset-password", {"account_ref": ref, "token": code, "new_password": "Brand#New2026"})
        self.assertEqual(direct.status_code, 400)
        self.worker.refresh_from_db()
        self.assertTrue(self.worker.check_password("pass-12345"))

    def test_the_lookup_is_rate_limited(self):
        with patch.dict(ScopedRateThrottle.THROTTLE_RATES, {"password_reset": "2/min"}):
            codes = [self.lookup(SHARED).status_code for _ in range(3)]
        self.assertEqual(codes, [200, 200, 429])

    def test_a_resend_waits_thirty_seconds(self):
        ref = self.ref("jojo_worker")
        self.assertEqual(self.send(ref, "email").data["resend_in"], 30)
        blocked = self.send(ref, "email")
        self.assertEqual((blocked.status_code, blocked.data["code"]), (400, "cooldown"))
        self.assertLessEqual(blocked.data["retry_after"], 30)
        self.backdate_reset(self.worker, 31)
        self.assertEqual(self.send(ref, "email").status_code, 200)


@override_settings(**SMS_ON, EMAIL_BACKEND=LOCMEM, REQUIRE_SIGNUP_EMAIL_CODE=True)
class SignupCodeForTwoAccountsTests(OtpTestCase):
    def register(self, role, phone="09171234567"):
        return self.post("register", signup_payload(role, phone=phone))

    def test_a_second_account_with_the_same_number_can_confirm_by_text_or_email(self):
        first = self.register(WORKER)
        self.assertEqual([option["channel"] for option in first.data["options"]], ["email", "sms"])

        second = self.register(HOUSEHOLD)
        self.assertEqual(second.status_code, 201, second.content)
        self.assertEqual([option["channel"] for option in second.data["options"]], ["email", "sms"])

        fake, patch_gateway = gateway()
        with patch_gateway:
            by_text = self.post("send-signup-code", {"account_ref": second.data["account_ref"], "channel": "sms"})
        self.assertEqual(by_text.status_code, 200, by_text.content)
        # Only the number both accounts hold is texted, and nobody is emailed.
        self.assertEqual([item["to"] for item in fake.sent], [["+639171234567"]])
        self.assertEqual(mail.outbox, [])

    def test_a_second_account_with_another_number_can_only_confirm_by_email(self):
        self.register(WORKER)
        stranger = self.register(HOUSEHOLD, phone="09991112222")
        self.assertEqual(stranger.status_code, 201, stranger.content)
        self.assertEqual([option["channel"] for option in stranger.data["options"]], ["email"])

        fake, patch_gateway = gateway()
        with patch_gateway:
            by_text = self.post("send-signup-code", {"account_ref": stranger.data["account_ref"], "channel": "sms"})
        self.assertEqual((by_text.status_code, by_text.data["code"]), (400, "channel_unavailable"))
        self.assertEqual(fake.sent, [])
        by_email = self.post("send-signup-code", {"account_ref": stranger.data["account_ref"], "channel": "email"})
        self.assertEqual(by_email.status_code, 200, by_email.content)
        self.assertEqual([message.to for message in mail.outbox], [[SHARED]])

    def test_an_admins_email_never_gets_the_text_option(self):
        make_user("boss", staff=True)
        User.objects.filter(username="boss").update(email="boss@example.com")
        # Registering on an admin's email is refused outright (see the sign-up
        # rules); the option check itself also says no for a number-less sibling.
        from apps.accounts.otp import sms_allowed_for_signup

        admin_sibling = make_user("sibling", WORKER, phone="09171234567")
        User.objects.filter(pk=admin_sibling.pk).update(email="boss@example.com")
        admin_sibling.refresh_from_db()
        self.assertFalse(sms_allowed_for_signup(admin_sibling))

    def test_two_accounts_waiting_on_one_email_are_offered_as_a_choice(self):
        self.register(WORKER)
        self.register(HOUSEHOLD)
        response = self.post("signup-code-options", {"identifier": SHARED})
        self.assertEqual(response.status_code, 200, response.content)
        self.assertNotIn("account_ref", response.data)
        self.assertEqual(
            sorted(account["username"] for account in response.data["accounts"]), ["jojo_household", "jojo_worker"]
        )
        self.assert_no_full_contact(response)
        # A username still names one account.
        single = self.post("signup-code-options", {"identifier": "jojo_worker"})
        self.assertIn("account_ref", single.data)

    def test_confirming_one_account_leaves_the_other_waiting(self):
        self.register(WORKER)
        household = self.register(HOUSEHOLD)
        ref = household.data["account_ref"]
        self.post("send-signup-code", {"account_ref": ref, "channel": "email"})
        code = self.emailed_code_signup(mail.outbox[-1])
        self.assertEqual(self.post("verify-signup", {"account_ref": ref, "token": code}).status_code, 200)

        self.assertTrue(User.objects.get(username="jojo_household").is_active)
        self.assertFalse(User.objects.get(username="jojo_worker").is_active)

    @staticmethod
    def emailed_code_signup(message):
        import re

        return re.search(r"(\d{6})", message.body).group(1)


class AdminScreensTests(TestCase):
    """Two accounts on one email show as two rows everywhere an admin looks."""

    def setUp(self):
        cache.clear()
        self.worker, self.household = make_pair()
        self.superadmin = make_user("root", superuser=True)
        self.client = APIClient()
        self.client.force_authenticate(self.superadmin)

    def test_user_management_lists_both_accounts_with_their_own_role(self):
        response = self.client.get(reverse("profile-list"))
        self.assertEqual(response.status_code, 200, response.content)
        rows = {row["username"]: row for row in response.data["results"]}
        self.assertEqual(rows["jojo_worker"]["role"], WORKER)
        self.assertEqual(rows["jojo_home"]["role"], HOUSEHOLD)
        self.assertEqual(rows["jojo_worker"]["email"], rows["jojo_home"]["email"])
        self.assertNotEqual(rows["jojo_worker"]["id"], rows["jojo_home"]["id"])

    def test_suspending_one_account_leaves_the_other_alone(self):
        blocked = self.client.post(
            reverse("profile-block-admin", args=["jojo_worker"]),
            {"blocked": True, "reason": "Testing the split."},
            format="json",
        )
        self.assertEqual(blocked.status_code, 200, blocked.content)
        self.assertTrue(UserProfile.objects.get(user=self.worker).is_blocked)
        self.assertFalse(UserProfile.objects.get(user=self.household).is_blocked)

    def test_the_audit_log_names_each_account_separately(self):
        from apps.common.models import AdminActionLog

        for username in ("jojo_worker", "jojo_home"):
            self.client.post(
                reverse("profile-block-admin", args=[username]),
                {"blocked": True, "reason": "Testing the split."},
                format="json",
            )
        log = self.client.get(reverse("admin-action-log"))
        self.assertEqual(log.status_code, 200, log.content)
        labels = {entry["target_label"] for entry in log.data["results"]}
        self.assertEqual(labels, {"jojo_worker", "jojo_home"})
        self.assertEqual(AdminActionLog.objects.count(), 2)
