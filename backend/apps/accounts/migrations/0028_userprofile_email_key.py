"""UserProfile.email_key: the lower-cased email, so the database can hold the
rule "one account per email per role" (the next migration adds the rule).

Add-and-fill here, constraint there: on PostgreSQL an UPDATE followed by an
ALTER TABLE on the same table in one transaction can fail with "pending
trigger events", so the two steps are separate migrations.
"""

from django.db import migrations, models


def fill_email_key(apps, schema_editor):
    UserProfile = apps.get_model("accounts", "UserProfile")
    for profile in UserProfile.objects.select_related("user").iterator():
        key = str(profile.user.email or "").strip().lower()
        if profile.email_key != key:
            UserProfile.objects.filter(pk=profile.pk).update(email_key=key)


class Migration(migrations.Migration):
    dependencies = [("accounts", "0027_otp_channel_attempts_sent_at")]

    operations = [
        migrations.AddField(
            model_name="userprofile",
            name="email_key",
            field=models.CharField(blank=True, default="", editable=False, max_length=254),
        ),
        migrations.RunPython(fill_email_key, migrations.RunPython.noop),
    ]
