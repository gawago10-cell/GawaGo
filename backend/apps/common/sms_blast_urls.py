from django.urls import path

from apps.common.sms_blast_views import (
    SmsBlastCreateView,
    SmsBlastDetailView,
    SmsBlastLimitsView,
    SmsBlastListView,
    SmsBlastRecipientListView,
    SmsBlastRecipientsView,
    SmsBlastRetryView,
)

urlpatterns = [
    path("recipients/", SmsBlastRecipientsView.as_view(), name="sms-blast-recipients"),
    path("limits/", SmsBlastLimitsView.as_view(), name="sms-blast-limits"),
    path("blast/", SmsBlastCreateView.as_view(), name="sms-blast-create"),
    path("blasts/", SmsBlastListView.as_view(), name="sms-blast-list"),
    path("blasts/<int:pk>/", SmsBlastDetailView.as_view(), name="sms-blast-detail"),
    path("blasts/<int:pk>/recipients/", SmsBlastRecipientListView.as_view(), name="sms-blast-recipient-list"),
    path("blasts/<int:pk>/retry/", SmsBlastRetryView.as_view(), name="sms-blast-retry"),
]
