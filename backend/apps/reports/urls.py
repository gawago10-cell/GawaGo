from django.urls import path

from apps.reports.views import MyHistoryView, MyReportView, PlatformReportView


urlpatterns = [
    path("me/", MyReportView.as_view(), name="my-report"),
    path("me/history/", MyHistoryView.as_view(), name="my-history"),
    path("platform/", PlatformReportView.as_view(), name="platform-report"),
]
