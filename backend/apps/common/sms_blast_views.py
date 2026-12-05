"""The superadmin's text blast endpoints, under /api/admin/sms/.

    GET  recipients/                 everyone, those who can be texted first (20 a page)
    POST blast/                      record a blast; a background task sends it
    GET  blasts/                     the blast history, newest first
    GET  blasts/<id>/                one blast with its counts
    GET  blasts/<id>/recipients/     each recipient's status, 20 a page
    POST blasts/<id>/retry/          queue the failed texts again
"""

from django.shortcuts import get_object_or_404
from rest_framework import serializers, status
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from apps.common.models import SmsBlast, SmsBlastRecipient
from apps.common.pagination import paginated_response
from apps.common.permissions import IsPlatformSuperAdmin
from apps.common.sms import MAX_TEXT_LENGTH, sms_enabled
from apps.common.sms_blast import (
    SEGMENT_LENGTH,
    BlastError,
    blast_counts,
    candidates,
    create_blast,
    fail_stale_sending,
    format_phone,
    people_list,
    retry_failed,
)

ROLE_LABELS = {"worker": "Worker", "household": "Household"}


def _flag(value):
    """"true"/"false" from a query string or JSON, else None (don't filter)."""
    if isinstance(value, bool):
        return value
    text = str(value if value is not None else "").strip().lower()
    if text in {"1", "true", "yes", "verified"}:
        return True
    if text in {"0", "false", "no", "unverified"}:
        return False
    return None


def _filters(source) -> dict:
    return {
        "role": str(source.get("role") or "").strip().lower(),
        "verified": _flag(source.get("verified")),
        "query": str(source.get("q") or source.get("query") or "").strip(),
    }


class RecipientSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    name = serializers.CharField()
    first_name = serializers.CharField()
    username = serializers.CharField()
    role = serializers.CharField()
    role_label = serializers.SerializerMethodField()
    verified = serializers.BooleanField()
    phone = serializers.CharField(source="phone_display")
    # "" for someone who can be texted; otherwise why not (see people_list).
    blocked = serializers.CharField()
    blocked_label = serializers.CharField()

    def get_role_label(self, entry):
        return ROLE_LABELS.get(entry["role"], "")


class BlastSerializer(serializers.ModelSerializer):
    total = serializers.IntegerField(read_only=True)
    sent = serializers.IntegerField(read_only=True)
    failed = serializers.IntegerField(read_only=True)
    pending = serializers.IntegerField(read_only=True)
    status = serializers.SerializerMethodField()

    class Meta:
        model = SmsBlast
        fields = ["id", "created_at", "created_by_username", "message", "total", "sent", "failed", "pending", "status"]

    def get_status(self, blast):
        if blast.pending:
            return "sending"
        return "done_with_failures" if blast.failed else "done"


class BlastRecipientSerializer(serializers.ModelSerializer):
    phone = serializers.SerializerMethodField()
    status_label = serializers.CharField(source="get_status_display")

    class Meta:
        model = SmsBlastRecipient
        fields = ["id", "name", "role", "phone", "status", "status_label", "error", "sent_at"]

    def get_phone(self, row):
        return format_phone(row.phone)


class ListPagination(PageNumberPagination):
    """20 a page, like every collection endpoint, for a Python list."""


class SmsBlastRecipientsView(APIView):
    """GET /api/admin/sms/recipients/?role=&verified=&q=&page= -- every Worker
    and Household account, those who can be texted first. The ones who can't
    are listed too, with `blocked` and `blocked_label` saying why (demo,
    suspended, no mobile number, a number already listed); a blast never
    texts them whatever the client sends."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request):
        entries = people_list(**_filters(request.query_params))
        paginator = ListPagination()
        page = paginator.paginate_queryset(entries, request)
        return paginator.get_paginated_response(RecipientSerializer(page, many=True).data)


class SmsBlastCreateView(APIView):
    """POST /api/admin/sms/blast/ {message, recipient_ids | filter} -- record a
    blast and queue its texts. `filter` is {role, verified, q}; with neither
    key the blast goes to every eligible account. Whatever the client sends,
    only accounts that can be texted are used, and the reply says how many
    were left out."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = "sms_blast"

    def post(self, request):
        if not sms_enabled():
            return Response(
                {"detail": "SMS isn't set up yet. Add SMSGATE_USERNAME and SMSGATE_PASSWORD to the backend first."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        message = str(request.data.get("message") or "").strip()
        if not message:
            return Response({"detail": "Type the message to send.", "message": ["Type the message to send."]}, status=400)

        ids = request.data.get("recipient_ids")
        if ids is not None:
            if not isinstance(ids, list) or not all(isinstance(item, int) and not isinstance(item, bool) for item in ids):
                return Response({"detail": "recipient_ids must be a list of account ids."}, status=400)
            recipients = candidates(ids=ids)
            asked = len(set(ids))
        else:
            filters = request.data.get("filter")
            recipients = candidates(**_filters(filters if isinstance(filters, dict) else {}))
            asked = len(recipients)

        try:
            blast = create_blast(request.user, message, recipients)
        except BlastError as error:
            return Response({"detail": str(error)}, status=status.HTTP_400_BAD_REQUEST)
        data = BlastSerializer(blast_counts(SmsBlast.objects.filter(pk=blast.pk)).get()).data
        data["skipped"] = max(0, asked - len(recipients))
        return Response(data, status=status.HTTP_201_CREATED)


class SmsBlastListView(APIView):
    """GET /api/admin/sms/blasts/ -- the history: date, message, total, sent,
    failed."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request):
        return paginated_response(request, blast_counts(SmsBlast.objects.all()), BlastSerializer)


class SmsBlastDetailView(APIView):
    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request, pk):
        blast = get_object_or_404(SmsBlast, pk=pk)
        fail_stale_sending(blast)
        return Response(BlastSerializer(blast_counts(SmsBlast.objects.filter(pk=pk)).get()).data)


class SmsBlastRecipientListView(APIView):
    """GET /api/admin/sms/blasts/<id>/recipients/?status= -- who got (or
    didn't get) the text, 20 a page."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request, pk):
        blast = get_object_or_404(SmsBlast, pk=pk)
        fail_stale_sending(blast)
        rows = blast.recipients.all()
        wanted = str(request.query_params.get("status") or "").strip().lower()
        if wanted in {"queued", "sending", "sent", "failed"}:
            rows = rows.filter(status=wanted)
        return paginated_response(request, rows, BlastRecipientSerializer)


class SmsBlastRetryView(APIView):
    """POST /api/admin/sms/blasts/<id>/retry/ -- send the failed texts again."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = "sms_blast"

    def post(self, request, pk):
        blast = get_object_or_404(SmsBlast, pk=pk)
        if not sms_enabled():
            return Response({"detail": "SMS isn't set up yet."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            count = retry_failed(request.user, blast)
        except BlastError as error:
            return Response({"detail": str(error)}, status=status.HTTP_400_BAD_REQUEST)
        data = BlastSerializer(blast_counts(SmsBlast.objects.filter(pk=pk)).get()).data
        data["retried"] = count
        return Response(data)


class SmsBlastLimitsView(APIView):
    """GET /api/admin/sms/limits/ -- the numbers the composer counts against,
    so the screen never hard-codes them."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]

    def get(self, request):
        from django.conf import settings

        return Response(
            {
                "enabled": sms_enabled(),
                "segment_length": SEGMENT_LENGTH,
                "max_length": MAX_TEXT_LENGTH,
                "max_recipients": int(getattr(settings, "SMS_BLAST_MAX_RECIPIENTS", 500)),
                "delay_seconds": float(getattr(settings, "SMS_BLAST_DELAY_SECONDS", 2)),
            }
        )
