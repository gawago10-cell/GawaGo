import mimetypes

from django.db import transaction
from django.http import FileResponse
from django.utils import timezone
from django.shortcuts import get_object_or_404
from rest_framework import generics, status
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.banned import ID_BLOCKED_MESSAGE, banned_match
from apps.accounts.models import BannedCredential, UserProfile
from apps.accounts.serializers import UserProfileSerializer
from apps.common.audit import log_admin_action
from apps.common.models import AdminActionLog, VerificationRequest
from apps.common.pagination import paginated_response
from apps.common.permissions import IsPlatformAdmin, IsPlatformSuperAdmin, is_platform_admin
from apps.common.serializers import AdminActionLogSerializer, VerificationRequestCreateSerializer, VerificationRequestSerializer
from apps.notifications.models import Notification
from apps.notifications.services import create_notification, notify_admins


class VerificationRequestListCreateView(APIView):
    permission_classes = [IsAuthenticated]
    parser_classes = [JSONParser, MultiPartParser, FormParser]

    def get(self, request):
        requests = (
            VerificationRequest.objects.select_related("worker", "worker__profile")
            .filter(worker__is_staff=False)
            .order_by("-submitted_at")
        )
        if not is_platform_admin(request.user):
            profile = getattr(request.user, "profile", None)
            if not profile or profile.role not in {UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD}:
                return Response({"detail": "Not allowed."}, status=status.HTTP_403_FORBIDDEN)
            requests = requests.filter(worker=request.user)
        return paginated_response(
            request,
            requests.order_by("-submitted_at", "-id"),
            VerificationRequestSerializer,
            context={"request": request},
        )

    def post(self, request):
        serializer = VerificationRequestCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        account = request.user
        profile = getattr(account, "profile", None)
        if account.is_staff or not profile or profile.role not in {UserProfile.ROLE_WORKER, UserProfile.ROLE_HOUSEHOLD}:
            return Response({"detail": "Only worker and household accounts can submit verification requests."}, status=status.HTTP_403_FORBIDDEN)

        with transaction.atomic():
            profile = UserProfile.objects.select_for_update().get(pk=profile.pk)
            active_request = (
                VerificationRequest.objects.filter(worker=account)
                .exclude(status=VerificationRequest.STATUS_REJECTED)
                .order_by("-submitted_at")
                .first()
            )
            if active_request or profile.verification_status == "verified":
                message = (
                    "Your account is already verified."
                    if profile.verification_status == "verified"
                    else "Your verification request is already under review."
                )
                return Response({"detail": message}, status=status.HTTP_409_CONFLICT)

            # An ID number that belongs to a permanently blocked account is
            # turned down on arrival (AGENTS.md II.D). The applicant only
            # hears that the ID couldn't be verified; the superadmin is told
            # which banned account it matched.
            banned = banned_match(
                BannedCredential.KIND_ID_NUMBER,
                serializer.validated_data["primary_id_number"],
                exclude_user=account,
            )
            request_record = VerificationRequest.objects.create(
                worker=account,
                primary_id_type=serializer.validated_data["primary_id_type"],
                primary_id_name=serializer.validated_data["primary_id_name"],
                primary_id_number=serializer.validated_data["primary_id_number"],
                secondary_doc_name=serializer.validated_data["secondary_doc_name"],
                primary_id_file=serializer.validated_data["primary_id_file"],
                secondary_doc_file=serializer.validated_data["secondary_doc_file"],
                notes=serializer.validated_data.get("notes", ""),
                **(
                    {
                        "status": VerificationRequest.STATUS_REJECTED,
                        "reviewed_at": timezone.now(),
                        "review_note": ID_BLOCKED_MESSAGE,
                        "banned_match_username": banned.username,
                    }
                    if banned
                    else {}
                ),
            )
            new_status = "rejected" if banned else "pending"
            if profile.verification_status != new_status:
                profile.verification_status = new_status
                profile.save(update_fields=["verification_status"])
        if banned:
            create_notification(
                recipient=account,
                notification_type=Notification.TYPE_VERIFICATION,
                title="Verification rejected",
                message=ID_BLOCKED_MESSAGE,
            )
            notify_admins(
                title="Verification rejected automatically",
                message=f"@{account.username} ({profile.role}) sent an ID number that belongs to the permanently "
                f"blocked account @{banned.username}, so the request was rejected. It is under Rejected in the "
                "Verification Queue.",
                superadmins_only=True,
            )
        else:
            notify_admins(
                title="New verification request",
                message=f"@{account.username} ({profile.role}) submitted an ID for verification. "
                "Review it in the Verification Queue.",
            )
        return Response(
            {
                "verification_request": VerificationRequestSerializer(request_record, context={"request": request}).data,
                "account": {
                    "id": account.id,
                    "username": account.username,
                    "email": account.email,
                    "first_name": account.first_name,
                    "last_name": account.last_name,
                    "display_name": account.get_full_name().strip() or account.username,
                    "is_staff": account.is_staff,
                    "profile": UserProfileSerializer(profile, context={"request": request}).data,
                },
                "worker": {
                    "id": account.id,
                    "username": account.username,
                    "email": account.email,
                    "first_name": account.first_name,
                    "last_name": account.last_name,
                    "display_name": account.get_full_name().strip() or account.username,
                    "is_staff": account.is_staff,
                    "profile": UserProfileSerializer(profile, context={"request": request}).data,
                },
            },
            status=status.HTTP_201_CREATED,
        )


def reviewer_display_name(user):
    return user.get_full_name().strip() or user.username


class VerificationRequestReviewView(APIView):
    permission_classes = [IsPlatformAdmin]

    def post(self, request, pk):
        request_record = get_object_or_404(VerificationRequest.objects.select_related("worker", "worker__profile"), pk=pk)
        # A decided request is closed. Re-deciding one used to flip the
        # account's verification status each time, so an approved worker could
        # be quietly un-verified through a stale queue entry. A resubmission
        # creates a new request, which is what should be reviewed.
        if request_record.status != VerificationRequest.STATUS_PENDING:
            return Response(
                {
                    "detail": (
                        f"This request was already {request_record.get_status_display().lower()}. "
                        "Ask the applicant to resubmit if their documents changed."
                    )
                },
                status=status.HTTP_409_CONFLICT,
            )
        action = request.data.get("action")
        if action == "approve":
            request_record.status = VerificationRequest.STATUS_APPROVED
            request_record.review_note = "Approved by admin review."
            profile_status = "verified"
            notification_title = "Verification approved"
            notification_message = f"Your {request_record.worker.profile.get_role_display().lower()} account is now Verified."
        elif action == "reject":
            request_record.status = VerificationRequest.STATUS_REJECTED
            request_record.review_note = request.data.get("review_note", "Rejected by admin.")
            profile_status = "rejected"
            notification_title = "Verification rejected"
            notification_message = request_record.review_note
        else:
            return Response({"detail": "Action must be 'approve' or 'reject'."}, status=status.HTTP_400_BAD_REQUEST)
        request_record.reviewed_at = timezone.now()
        request_record.reviewed_by_name = reviewer_display_name(request.user)
        request_record.save(update_fields=["status", "review_note", "reviewed_at", "reviewed_by_name"])
        profile, _ = UserProfile.objects.get_or_create(user=request_record.worker, defaults={"role": UserProfile.ROLE_WORKER})
        profile.verification_status = profile_status
        profile.save(update_fields=["verification_status"])
        create_notification(
            recipient=request_record.worker,
            notification_type=Notification.TYPE_VERIFICATION,
            title=notification_title,
            message=notification_message,
        )
        log_admin_action(
            request.user,
            AdminActionLog.ACTION_VERIFICATION_APPROVED if action == "approve" else AdminActionLog.ACTION_VERIFICATION_REJECTED,
            target_label=request_record.worker.username,
            target_type="verification_request",
            target_id=request_record.id,
            detail=request_record.review_note,
        )
        request_data = VerificationRequestSerializer(request_record, context={"request": request}).data
        return Response(
            {
                "verification_request": request_data,
                "account": {
                    "id": request_record.worker.id,
                    "username": request_record.worker.username,
                    "email": request_record.worker.email,
                    "first_name": request_record.worker.first_name,
                    "last_name": request_record.worker.last_name,
                    "display_name": request_record.worker.get_full_name().strip() or request_record.worker.username,
                    "is_staff": request_record.worker.is_staff,
                    "profile": UserProfileSerializer(profile, context={"request": request}).data,
                },
                "worker": {
                    "id": request_record.worker.id,
                    "username": request_record.worker.username,
                    "email": request_record.worker.email,
                    "first_name": request_record.worker.first_name,
                    "last_name": request_record.worker.last_name,
                    "display_name": request_record.worker.get_full_name().strip() or request_record.worker.username,
                    "is_staff": request_record.worker.is_staff,
                    "profile": UserProfileSerializer(profile, context={"request": request}).data,
                },
            }
        )


class VerificationRequestDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, pk):
        request_record = get_object_or_404(VerificationRequest.objects.select_related("worker", "worker__profile"), pk=pk)
        if request_record.worker != request.user and not is_platform_admin(request.user):
            return Response({"detail": "Not allowed."}, status=status.HTTP_403_FORBIDDEN)
        return Response(
            {
                "verification_request": VerificationRequestSerializer(request_record, context={"request": request}).data,
                "worker": {
                    "id": request_record.worker.id,
                    "username": request_record.worker.username,
                    "email": request_record.worker.email,
                    "first_name": request_record.worker.first_name,
                    "last_name": request_record.worker.last_name,
                    "display_name": request_record.worker.get_full_name().strip() or request_record.worker.username,
                    "is_staff": request_record.worker.is_staff,
                    "profile": UserProfileSerializer(request_record.worker.profile, context={"request": request}).data if getattr(request_record.worker, "profile", None) else None,
                },
            }
        )


class VerificationRequestDocumentView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, pk, document_type):
        request_record = get_object_or_404(VerificationRequest.objects.select_related("worker"), pk=pk)
        if request_record.worker != request.user and not is_platform_admin(request.user):
            return Response({"detail": "Not allowed."}, status=status.HTTP_403_FORBIDDEN)
        if document_type == "primary":
            document = request_record.primary_id_file
        elif document_type == "secondary":
            document = request_record.secondary_doc_file
        else:
            return Response({"detail": "Document not found."}, status=status.HTTP_404_NOT_FOUND)
        if not document:
            return Response({"detail": "Document not found."}, status=status.HTTP_404_NOT_FOUND)
        # The type comes from the stored file, whose extension was validated
        # on upload -- never from the uploader-chosen display name, which
        # could claim .html and make the document render as a page.
        try:
            file = document.open("rb")
        except FileNotFoundError:
            return Response(
                {"detail": "This document is no longer stored on the server, so it can't be opened."},
                status=status.HTTP_404_NOT_FOUND,
            )
        content_type = mimetypes.guess_type(document.name)[0] or "application/octet-stream"
        response = FileResponse(file, content_type=content_type)
        response["Content-Disposition"] = "inline"
        response["X-Content-Type-Options"] = "nosniff"
        response["Cache-Control"] = "private, no-store"
        return response


class AdminActionLogListView(generics.ListAPIView):
    """GET /api/common/admin-action-log/ -- the superadmin Audit Logs
    screen. Superuser-only, since it surfaces every admin's actions
    (account suspensions, complaint decisions, verification and
    certificate reviews, job edits/deletes made as an admin), not just
    the viewer's own.
    """

    permission_classes = [IsPlatformSuperAdmin]
    serializer_class = AdminActionLogSerializer
    queryset = AdminActionLog.objects.all()


class SMSStatusView(APIView):
    """GET /api/common/sms-status/ -> {"enabled": bool}, for anyone.

    The sign-up and password-reset screens say a code also comes "by text"
    only while this is true, so they never promise a text that can't be sent
    (2026-12-01). It ignores any Authorization header, so a stale token can't
    turn it into a 401, and it says nothing about the gateway or its account."""

    permission_classes = [AllowAny]
    authentication_classes = []

    def get(self, request):
        from apps.common.sms import sms_enabled

        return Response({"enabled": sms_enabled()})


class SMSGatewayView(APIView):
    """The superadmin's SMS check (Admin Management).

    GET  /api/common/sms-gateway/          -> {"enabled": bool, "gateway": host}
    POST /api/common/sms-gateway/ {phone}  -> sends one fixed test text

    The text is fixed on purpose: this proves the gateway phone is on and
    sending, and must not become a way to text anyone anything."""

    permission_classes = [IsAuthenticated, IsPlatformSuperAdmin]
    TEST_MESSAGE = "GawaGo test message: text messages from GawaGo are working."

    def get(self, request):
        from urllib.parse import urlparse

        from django.conf import settings

        from apps.common.sms import sms_enabled

        return Response({"enabled": sms_enabled(), "gateway": urlparse(settings.SMSGATE_URL).netloc})

    def post(self, request):
        from apps.accounts.serializers import PHONE_FORMAT_MESSAGE
        from apps.common.sms import SMSError, mask_phone, phone_to_e164, send_sms, sms_enabled

        if not sms_enabled():
            return Response(
                {"detail": "SMS isn't set up yet. Add SMSGATE_USERNAME and SMSGATE_PASSWORD to the backend first."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        phone = phone_to_e164(request.data.get("phone", ""))
        if not phone:
            return Response({"detail": PHONE_FORMAT_MESSAGE, "phone": [PHONE_FORMAT_MESSAGE]}, status=status.HTTP_400_BAD_REQUEST)
        try:
            message_id = send_sms(phone, self.TEST_MESSAGE)
        except SMSError as exc:
            return Response(
                {"detail": f"The test text didn't go out. {exc} Check that the SMS Gate phone is on, online and has load."},
                status=status.HTTP_502_BAD_GATEWAY,
            )
        return Response(
            {
                "detail": f"Test text sent to {mask_phone(phone)}. It should arrive within a minute.",
                "id": message_id,
            }
        )
