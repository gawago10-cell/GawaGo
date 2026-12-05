"""One Worker and one Household account may share an email (2026-12-05).

Migration 0019 put a unique index on LOWER(auth_user.email), which made a
second account with the same email impossible whatever its role. It goes, and
a constraint on (email_key, role) takes its place: the same email can belong
to a Worker and a Household account, never to two of the same role.

Only the email index is dropped; the username index from 0019 stays.
"""

from django.db import migrations, models

EMAIL_INDEX = "accounts_user_email_lower_uniq"
SUPPORTED_VENDORS = {"postgresql", "sqlite"}


def refuse_duplicate_roles(apps, schema_editor):
    UserProfile = apps.get_model("accounts", "UserProfile")
    seen = {}
    for key, role in UserProfile.objects.exclude(email_key="").values_list("email_key", "role"):
        if (key, role) in seen:
            raise RuntimeError(
                f"Cannot allow two {role} accounts on {key}. Merge or change one of them first."
            )
        seen[(key, role)] = True


def drop_email_index(apps, schema_editor):
    connection = schema_editor.connection
    if connection.vendor not in SUPPORTED_VENDORS:
        return
    with connection.cursor() as cursor:
        cursor.execute(f"DROP INDEX IF EXISTS {EMAIL_INDEX}")


def restore_email_index(apps, schema_editor):
    """Going back to one account per email only works while no email is
    shared; otherwise the index can't be built and this says so."""
    connection = schema_editor.connection
    if connection.vendor not in SUPPORTED_VENDORS:
        return
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT LOWER(email), COUNT(*) FROM auth_user WHERE email <> '' "
            "GROUP BY LOWER(email) HAVING COUNT(*) > 1"
        )
        shared = cursor.fetchall()
        if shared:
            listed = ", ".join(f"{value} x{count}" for value, count in shared)
            raise RuntimeError(f"Cannot go back to one account per email: shared emails ({listed}).")
        cursor.execute(
            f"CREATE UNIQUE INDEX IF NOT EXISTS {EMAIL_INDEX} ON auth_user (LOWER(email)) WHERE email <> ''"
        )


class Migration(migrations.Migration):
    dependencies = [("accounts", "0028_userprofile_email_key")]

    operations = [
        migrations.RunPython(refuse_duplicate_roles, migrations.RunPython.noop),
        migrations.AddConstraint(
            model_name="userprofile",
            constraint=models.UniqueConstraint(
                condition=models.Q(("email_key", ""), _negated=True),
                fields=("email_key", "role"),
                name="accounts_profile_one_email_per_role",
            ),
        ),
        migrations.RunPython(drop_email_index, restore_email_index),
    ]
