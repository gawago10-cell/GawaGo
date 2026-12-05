"""Keeps UserProfile.email_key equal to the user's email, so the
one-account-per-email-per-role constraint holds however the email changes."""

from django.contrib.auth.models import User
from django.db.models.signals import post_save
from django.dispatch import receiver


@receiver(post_save, sender=User)
def sync_profile_email_key(sender, instance, created, update_fields=None, **kwargs):
    # last_login and password saves name their fields and leave the email
    # alone: no extra query for them.
    if created or (update_fields is not None and "email" not in update_fields):
        return
    from apps.accounts.models import UserProfile

    key = UserProfile.email_key_for(instance.email)
    # Hitting the constraint here raises IntegrityError; the one view that
    # changes an email turns it into a validation error.
    UserProfile.objects.filter(user=instance).exclude(email_key=key).update(email_key=key)
