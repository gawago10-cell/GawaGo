import os
import sys
from pathlib import Path

from corsheaders.defaults import default_headers
from django.core.exceptions import ImproperlyConfigured

try:
    from dotenv import load_dotenv
except ImportError:
    def load_dotenv(*args, **kwargs):
        return False

BASE_DIR = Path(__file__).resolve().parents[3]

# Load environment variables from common local env files.
load_dotenv(BASE_DIR / ".env")
load_dotenv(BASE_DIR / "backend" / ".env")
load_dotenv(BASE_DIR / "frontend" / ".env")

_INSECURE_DEFAULT_SECRET_KEY = "change-me-for-local-development"
SECRET_KEY = os.environ.get("DJANGO_SECRET_KEY", _INSECURE_DEFAULT_SECRET_KEY)

DEBUG = os.environ.get("DJANGO_DEBUG", "False") == "True"

# config.settings.production already refuses to boot without a real secret
# key, but nothing stops a deployment from pointing DJANGO_SETTINGS_MODULE at
# this base module directly with debug off. create_jwt_token HMACs with
# SECRET_KEY, so the well-known placeholder above would let anyone forge a
# token for any user_id -- refuse the same way production.py does, here too.
if not DEBUG and SECRET_KEY == _INSECURE_DEFAULT_SECRET_KEY:
    raise ImproperlyConfigured(
        "DJANGO_SECRET_KEY must be set to a real value when DJANGO_DEBUG is not True."
    )
ALLOWED_HOSTS = [host.strip() for host in os.environ.get("DJANGO_ALLOWED_HOSTS", "localhost,127.0.0.1").split(",") if host.strip()]

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "rest_framework",
    "corsheaders",
    "django_q",
    "apps.accounts",
    "apps.jobs",
    "apps.matching",
    "apps.reviews",
    "apps.notifications",
    "apps.analytics",
    "apps.common",
    "apps.complaints",
    "apps.reports",
    "apps.chat",
]

REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "apps.common.authentication.JWTAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": [
        "rest_framework.permissions.IsAuthenticatedOrReadOnly",
    ],
    "DEFAULT_PAGINATION_CLASS": "rest_framework.pagination.PageNumberPagination",
    "PAGE_SIZE": 20,
    "DEFAULT_THROTTLE_RATES": {
        # Per IP, and one IP can be a whole room on school Wi-Fi (or every
        # user behind one proxy), so these sit well above what people signing
        # in together need. Guessing is stopped per account instead: 10 wrong
        # passwords lock the account for 15 minutes (accounts/views.py), and
        # a reset or sign-up code dies after 5 wrong tries (2026-12-01; were
        # 10/min and 5/min, the latter shared by sign-up confirmation too).
        "login": os.environ.get("LOGIN_THROTTLE_RATE", "30/min"),
        "password_reset": os.environ.get("PASSWORD_RESET_THROTTLE_RATE", "20/min"),
        # Per-IP, and behind NAT one IP can be a whole room (a demo where
        # every evaluator signs up at once), so this is set well above any
        # legitimate burst -- it exists to make testing addresses in bulk
        # impractical, not to ration signups.
        "signup": os.environ.get("SIGNUP_THROTTLE_RATE", "20/min"),
        # The sign-up form asks which roles an email has as it is typed (one
        # call per pause), so it has its own bucket: it must never use up the
        # "signup" allowance the Create Account button needs.
        "check_email": os.environ.get("CHECK_EMAIL_THROTTLE_RATE", "120/min"),
        # A text blast (or a retry of one): a superadmin action that texts
        # many real phones, so it is rationed well below anything routine.
        "sms_blast": os.environ.get("SMS_BLAST_THROTTLE_RATE", "10/hour"),
    },
    # Proxies in front of Django. Left unset, DRF trusts the whole
    # client-supplied X-Forwarded-For header, so a random value per request
    # escapes the login and password-reset throttles.
    "NUM_PROXIES": int(os.environ.get("DRF_NUM_PROXIES", "0")),
}

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
    "apps.common.middleware.StripControlCharactersMiddleware",
    "apps.common.middleware.AdminLoginRateLimitMiddleware",
    "apps.common.middleware.ContentSecurityPolicyMiddleware",
]

# Failed sign-ins allowed at Django's /admin/ form before that IP is locked
# out, and for how long. Per-IP only -- see the middleware's docstring for why
# this deliberately isn't per-account.
ADMIN_LOGIN_FAILURE_LIMIT = int(os.environ.get("ADMIN_LOGIN_FAILURE_LIMIT", "10"))
ADMIN_LOGIN_LOCKOUT_SECONDS = int(os.environ.get("ADMIN_LOGIN_LOCKOUT_SECONDS", str(15 * 60)))

ROOT_URLCONF = "config.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

SETTINGS_MODULE = os.environ.get("DJANGO_SETTINGS_MODULE", "")
USE_SQLITE_FOR_TESTS = os.environ.get("DJANGO_USE_SQLITE_FOR_TESTS", "False") == "True" or "test" in sys.argv

RUNNING_TESTS = "test" in sys.argv

# Proactive AI job-match notifications (apps.matching.tasks), scheduled by the
# job-create view with transaction.on_commit + apps.common.background.enqueue.
# Off during the test suite so ordinary job-creating tests don't run a scoring
# pass with a routing call per worker; the job-match tests switch it back on.
ENABLE_JOB_MATCH_NOTIFICATIONS = os.environ.get(
    "ENABLE_JOB_MATCH_NOTIFICATIONS", "False" if RUNNING_TESTS else "True"
) == "True"
JOB_MATCH_NOTIFY_THRESHOLD = float(os.environ.get("JOB_MATCH_NOTIFY_THRESHOLD", "0.5"))

# How apps.common.background.enqueue() runs work: "django_q" (a qcluster
# process, using this database as the queue), "thread" (in-process daemon
# thread) or "sync" (inline -- tests/debugging only).
BACKGROUND_TASK_BACKEND = os.environ.get(
    "BACKGROUND_TASK_BACKEND", "sync" if RUNNING_TESTS else "django_q"
).strip().lower()

# Django-Q2, ORM broker: the queue lives in the existing database, no Redis.
# A task is killed after `timeout` seconds; one not acknowledged within
# `retry` seconds (e.g. its worker died) is re-queued, at most `max_attempts`
# times -- the job-match task is idempotent, so a re-run is harmless.
Q_CLUSTER = {
    "name": "gawago",
    "orm": "default",
    "workers": int(os.environ.get("Q_WORKERS", "2")),
    "timeout": int(os.environ.get("Q_TIMEOUT_SECONDS", "600")),
    "retry": int(os.environ.get("Q_RETRY_SECONDS", "720")),
    "max_attempts": 3,
    "ack_failures": True,
    "catch_up": False,
    "save_limit": 250,
    "poll": 2,
}

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {"simple": {"format": "%(asctime)s %(levelname)s %(name)s: %(message)s"}},
    "handlers": {"console": {"class": "logging.StreamHandler", "formatter": "simple"}},
    "loggers": {
        "apps": {"handlers": ["console"], "level": os.environ.get("APP_LOG_LEVEL", "INFO"), "propagate": False},
    },
}
USE_SQLITE_FOR_DEV = (
    SETTINGS_MODULE.endswith(".development")
    and os.environ.get("DJANGO_USE_SQLITE_FOR_DEV", "True") == "True"
)
MYSQL_DRIVER = os.environ.get("DJANGO_MYSQL_DRIVER", "auto").strip().lower()


def configure_mysql_driver():
    if MYSQL_DRIVER in {"mysqlclient", "mysqldb"}:
        return
    if MYSQL_DRIVER == "pymysql":
        try:
            import pymysql
        except ImportError as exc:
            raise ImportError(
                "DJANGO_MYSQL_DRIVER=pymysql requires PyMySQL. "
                "Install backend dependencies with: pip install -r backend/requirements.txt"
            ) from exc

        pymysql.install_as_MySQLdb()
        return
    if MYSQL_DRIVER == "auto":
        try:
            import MySQLdb  # noqa: F401
        except ImportError:
            try:
                import pymysql
            except ImportError as exc:
                raise ImportError(
                    "Neither mysqlclient nor PyMySQL is installed. "
                    "Install backend dependencies with: pip install -r backend/requirements.txt"
                ) from exc

            pymysql.install_as_MySQLdb()
        return
    raise ValueError("DJANGO_MYSQL_DRIVER must be one of: auto, mysqlclient, pymysql")

if USE_SQLITE_FOR_TESTS or USE_SQLITE_FOR_DEV:
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": BASE_DIR / ("test-db.sqlite3" if USE_SQLITE_FOR_TESTS else "dev-db.sqlite3"),
        }
    }
else:
    # PostgreSQL is the project's database (AGENTS.md) and what production
    # provisions. This defaulted to "mysql", so omitting one line from a
    # production .env sent Django to port 3306 instead -- and only the MySQL
    # branch needs a driver that isn't installed by default.
    DB_ENGINE = os.environ.get("DJANGO_DB_ENGINE", "postgresql").strip().lower()
    if DB_ENGINE == "postgresql":
        DATABASES = {
            "default": {
                "ENGINE": "django.db.backends.postgresql",
                "NAME": os.environ.get("DB_NAME", ""),
                "USER": os.environ.get("DB_USER", ""),
                "PASSWORD": os.environ.get("DB_PASSWORD", ""),
                "HOST": os.environ.get("DB_HOST", "127.0.0.1"),
                "PORT": os.environ.get("DB_PORT", "5432"),
            }
        }
    elif DB_ENGINE == "mysql":
        configure_mysql_driver()
        DATABASES = {
            "default": {
                "ENGINE": "django.db.backends.mysql",
                "NAME": os.environ.get("DB_NAME", ""),
                "USER": os.environ.get("DB_USER", ""),
                "PASSWORD": os.environ.get("DB_PASSWORD", ""),
                "HOST": os.environ.get("DB_HOST", "127.0.0.1"),
                "PORT": os.environ.get("DB_PORT", "3306"),
            }
        }
    else:
        raise ValueError("DJANGO_DB_ENGINE must be one of: mysql, postgresql")

CORS_ALLOWED_ORIGINS = [
    origin.strip()
    for origin in os.environ.get("CORS_ALLOWED_ORIGINS", "http://localhost:5173,http://localhost:8000").split(",")
    if origin.strip()
]

# The mobile app sends this on every request (mobile/lib/src/core/api/gawago_api.dart)
# to skip ngrok's interstitial warning page when testing against a tunneled backend.
# Native Android/iOS ignore CORS entirely, but Flutter web enforces it like any browser,
# so without this the preflight for every request fails before it reaches a view.
CORS_ALLOW_HEADERS = list(default_headers) + ["ngrok-skip-browser-warning"]

AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator", "OPTIONS": {"min_length": 8}},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

LANGUAGE_CODE = "en-us"
TIME_ZONE = "Asia/Manila"
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"
# Where `collectstatic` gathers files for WhiteNoise to serve in production.
STATIC_ROOT = BASE_DIR / "staticfiles"
MEDIA_URL = "/media/"
MEDIA_ROOT = BASE_DIR / "media"
# Uploads that must never be reachable by URL (e.g. complaint evidence).
# Kept outside MEDIA_ROOT so neither DEBUG static serving nor a web server's
# /media/ alias can expose them.
PRIVATE_MEDIA_ROOT = BASE_DIR / "private_media"

# Cloudinary for PUBLIC uploads (profile photos, job images, portfolio work
# samples). Off by default: a host with a persistent disk does not need it. It
# matters where the filesystem is ephemeral (Render/Railway free tier), and
# uploads would otherwise be lost on every redeploy.
#
# Government IDs, worker certificates and complaint evidence pin
# PrivateMediaStorage on the field. With this on they go to Cloudinary too, but
# as "authenticated" assets with no public URL: only the backend, holding the
# secret, can fetch them, and it serves them through permission-checked views.
# Without it, a free-plan redeploy wiped every uploaded ID.
#
# Never during tests, whatever the environment says: the suite saves a lot of
# images, and letting those reach the real account would make every run slow,
# dependent on the network, and quietly consume the plan's credits.
# Ask new accounts for the 6-digit code emailed at sign-up before their first
# login (third scan, 2026-11-01). Off until production can send email (Brevo):
# with it on and no email, nobody could finish signing up.
REQUIRE_SIGNUP_EMAIL_CODE = os.environ.get("REQUIRE_SIGNUP_EMAIL_CODE", "False") == "True"

USE_CLOUDINARY = (
    os.environ.get("USE_CLOUDINARY", "False") == "True" and not USE_SQLITE_FOR_TESTS
)
CLOUDINARY_CLOUD_NAME = os.environ.get("CLOUDINARY_CLOUD_NAME", "")
CLOUDINARY_API_KEY = os.environ.get("CLOUDINARY_API_KEY", "")
CLOUDINARY_API_SECRET = os.environ.get("CLOUDINARY_API_SECRET", "")

# Cloudinary's dashboard offers one combined credential,
# `cloudinary://<api_key>:<api_secret>@<cloud_name>`, with a copy button.
# Accepting it means the secret is pasted rather than retyped -- the
# dashboard's font renders capital I and lowercase l identically, which is
# exactly how a hand-copied secret ends up failing with "Invalid Signature".
# The three separate variables still work and win if both are set.
CLOUDINARY_URL = os.environ.get("CLOUDINARY_URL", "").strip()
if CLOUDINARY_URL and not (CLOUDINARY_CLOUD_NAME and CLOUDINARY_API_KEY and CLOUDINARY_API_SECRET):
    from urllib.parse import unquote, urlparse

    _parsed = urlparse(CLOUDINARY_URL)
    if _parsed.scheme != "cloudinary":
        raise ImproperlyConfigured(
            "CLOUDINARY_URL must start with 'cloudinary://' "
            "(cloudinary://<api_key>:<api_secret>@<cloud_name>)."
        )
    # The dashboard percent-encodes any reserved character in the secret.
    CLOUDINARY_CLOUD_NAME = CLOUDINARY_CLOUD_NAME or (_parsed.hostname or "")
    CLOUDINARY_API_KEY = CLOUDINARY_API_KEY or unquote(_parsed.username or "")
    CLOUDINARY_API_SECRET = CLOUDINARY_API_SECRET or unquote(_parsed.password or "")

if USE_CLOUDINARY:
    if not (CLOUDINARY_CLOUD_NAME and CLOUDINARY_API_KEY and CLOUDINARY_API_SECRET):
        raise ImproperlyConfigured(
            "USE_CLOUDINARY=True requires either CLOUDINARY_URL, or all of "
            "CLOUDINARY_CLOUD_NAME, CLOUDINARY_API_KEY and CLOUDINARY_API_SECRET. "
            "Refusing to start rather than silently writing uploads to a disk "
            "that will not survive a redeploy."
        )
    _default_storage_backend = "apps.common.cloudinary_storage.CloudinaryMediaStorage"
else:
    _default_storage_backend = "django.core.files.storage.FileSystemStorage"

STORAGES = {
    "default": {"BACKEND": _default_storage_backend},
    "staticfiles": {"BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage"},
}

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

EMAIL_BACKEND = os.environ.get("EMAIL_BACKEND", "django.core.mail.backends.smtp.EmailBackend")
EMAIL_HOST = os.environ.get("EMAIL_HOST", "smtp.gmail.com")
EMAIL_PORT = int(os.environ.get("EMAIL_PORT", "587"))
EMAIL_USE_TLS = os.environ.get("EMAIL_USE_TLS", "True") == "True"
EMAIL_HOST_USER = os.environ.get("EMAIL_HOST_USER", "")
EMAIL_HOST_PASSWORD = os.environ.get("EMAIL_HOST_PASSWORD", "")
DEFAULT_FROM_EMAIL = os.environ.get("DEFAULT_FROM_EMAIL", EMAIL_HOST_USER or "no-reply@gawago.local")
# Where suspended, blocked or refused members can write (apps.common.support).
# Unset, the messages leave the contact line out instead of pointing at a
# support channel that doesn't exist.
SUPPORT_EMAIL = os.environ.get("GAWAGO_SUPPORT_EMAIL", "").strip()
# Without this, Django's SMTP backend falls back to the OS socket default
# (minutes, not seconds), so an unreachable mail host hangs whatever request
# triggered the email -- e.g. complete_job sends one inline per hired worker.
EMAIL_TIMEOUT = int(os.environ.get("EMAIL_TIMEOUT_SECONDS", "10"))
# Used only when EMAIL_BACKEND is apps.common.email_backends.BrevoAPIEmailBackend.
# That backend exists because Brevo's SMTP relay rejects unlisted IPs
# (525 Unauthorized IP address) and residential IPs here are dynamic.
BREVO_API_KEY = os.environ.get("BREVO_API_KEY", "")
# Text messages go out through SMS Gate (https://sms-gate.app): an Android
# phone running the SMS Gate app in Cloud Server mode sends them from its own
# SIM. The username and password are the ones that app shows. Unset, SMS is
# off and everything still works by email (apps.common.sms).
SMSGATE_USERNAME = os.environ.get("SMSGATE_USERNAME", "").strip()
SMSGATE_PASSWORD = os.environ.get("SMSGATE_PASSWORD", "").strip()
SMSGATE_URL = os.environ.get("SMSGATE_URL", "https://api.sms-gate.app/3rdparty/v1/messages").strip()
SMSGATE_TIMEOUT = int(os.environ.get("SMSGATE_TIMEOUT_SECONDS", "10"))
# A text blast sends one text at a time with this pause between them, so the
# SMS Gate phone isn't flooded, and works through at most this many per
# background task before queueing the rest as a new one (a long blast must
# not hold the one worker, or outlive Q_CLUSTER's timeout).
SMS_BLAST_DELAY_SECONDS = float(os.environ.get("SMS_BLAST_DELAY_SECONDS", "2"))
SMS_BLAST_CHUNK_SIZE = int(os.environ.get("SMS_BLAST_CHUNK_SIZE", "25"))
# Most people one blast may text.
SMS_BLAST_MAX_RECIPIENTS = int(os.environ.get("SMS_BLAST_MAX_RECIPIENTS", "500"))
if RUNNING_TESTS:
    # A local .env with real credentials must never text anyone from the
    # test suite; tests that need SMS turn it on with override_settings.
    SMSGATE_USERNAME = SMSGATE_PASSWORD = ""
# How long a sign-in lasts. It was a fixed 60 minutes with no refresh, so the
# mobile app (and the web) signed people out mid-use every hour (2026-12-01).
# A longer life is safe because every request re-checks the account: logout
# revokes the token, a password change or reset ends it, and a suspension or
# deactivation takes effect at once (apps/common/authentication.py).
ACCESS_TOKEN_TTL_MINUTES = int(os.environ.get("ACCESS_TOKEN_TTL_MINUTES", str(7 * 24 * 60)))
OPENROUTESERVICE_API_KEY = os.environ.get("OPENROUTESERVICE_API_KEY") or os.environ.get(
    "VITE_OPENROUTESERVICE_API_KEY",
    "",
)
OPENROUTESERVICE_DIRECTIONS_URL = os.environ.get(
    "OPENROUTESERVICE_DIRECTIONS_URL",
    "https://api.openrouteservice.org/v2/directions/driving-car/geojson",
)
OPENROUTESERVICE_TIMEOUT_SECONDS = float(os.environ.get("OPENROUTESERVICE_TIMEOUT_SECONDS", "4"))
OSRM_DIRECTIONS_URL = os.environ.get(
    "OSRM_DIRECTIONS_URL",
    "https://router.project-osrm.org/route/v1/driving",
)
