from django.urls import path

from apps.complaints.views import (
    ComplaintAddEvidenceView,
    ComplaintCreateView,
    ComplaintDetailView,
    ComplaintEvidenceView,
    ComplaintListView,
    ComplaintListAdminView,
    ComplaintRespondentBlockAdminView,
    ComplaintRespondentWarnAdminView,
    FileableJobListView,
    ComplaintUpdateAdminView,
)

urlpatterns = [
    path("", ComplaintListView.as_view(), name="complaint-list"),
    path("create/", ComplaintCreateView.as_view(), name="complaint-create"),
    path("fileable-jobs/", FileableJobListView.as_view(), name="complaint-fileable-jobs"),
    path("<int:pk>/", ComplaintDetailView.as_view(), name="complaint-detail"),
    path(
        "<int:pk>/evidence/<int:evidence_id>/",
        ComplaintEvidenceView.as_view(),
        name="complaint-evidence",
    ),
    path("<int:pk>/add-evidence/", ComplaintAddEvidenceView.as_view(), name="complaint-add-evidence"),
    path("admin/", ComplaintListAdminView.as_view(), name="complaint-list-admin"),
    path("admin/<int:pk>/", ComplaintUpdateAdminView.as_view(), name="complaint-update-admin"),
    path(
        "admin/<int:pk>/block/",
        ComplaintRespondentBlockAdminView.as_view(),
        name="complaint-block-admin",
    ),
    path(
        "admin/<int:pk>/warn/",
        ComplaintRespondentWarnAdminView.as_view(),
        name="complaint-warn-admin",
    ),
]
