from django.urls import path

from apps.accounts.views import (
    AdminAccountDetailView,
    AdminAccountListCreateView,
    ForgotPasswordLookupView,
    ForgotPasswordRequestView,
    CheckEmailView,
    LoginView,
    LogoutView,
    MeProfileView,
    RegisterView,
    ResetPasswordView,
    UserAccountBlockAdminView,
    UserProfileListView,
    VerifyResetTokenView,
    VerifySignupView,
    AcceptTermsView,
    TermsView,
    SendSignupCodeView,
    SignupCodeOptionsView,
    ChangePasswordView,
    WorkerAvailabilityView,
    WorkerPortfolioView,
    WorkerSkillView,
    WorkerCertificationView,
    WorkerCertificationFileView,
    WorkerPortfolioItemView,
    SkillRatingView,
    CertificateVerificationAdminView,
)


urlpatterns = [
    path("me/", MeProfileView.as_view(), name="profile-me"),
    path("me/availability/", WorkerAvailabilityView.as_view(), name="worker-availability"),
    path("me/portfolio/", WorkerPortfolioView.as_view(), name="worker-portfolio"),
    path("me/portfolio/skills/", WorkerSkillView.as_view(), name="worker-skill"),
    path("me/portfolio/skills/<int:skill_id>/", WorkerSkillView.as_view(), name="worker-skill-detail"),
    path("me/portfolio/certifications/", WorkerCertificationView.as_view(), name="worker-certification"),
    path("me/portfolio/certifications/<int:cert_id>/", WorkerCertificationView.as_view(), name="worker-certification-detail"),
    path("portfolio/certifications/<int:cert_id>/file/", WorkerCertificationFileView.as_view(), name="worker-certification-file"),
    path("me/portfolio/items/", WorkerPortfolioItemView.as_view(), name="worker-portfolio-item"),
    path("me/portfolio/items/<int:item_id>/", WorkerPortfolioItemView.as_view(), name="worker-portfolio-item-detail"),
    path("profiles/", UserProfileListView.as_view(), name="profile-list"),
    path("profiles/<int:user_id>/portfolio/", WorkerPortfolioView.as_view(), name="worker-portfolio-public"),
    path("profiles/<str:username>/block/", UserAccountBlockAdminView.as_view(), name="profile-block-admin"),
    path("register/", RegisterView.as_view(), name="register"),
    path("login/", LoginView.as_view(), name="login"),
    path("check-email/", CheckEmailView.as_view(), name="check-email"),
    path("logout/", LogoutView.as_view(), name="logout"),
    path("verify-signup/", VerifySignupView.as_view(), name="verify-signup"),
    path("terms/", TermsView.as_view(), name="terms"),
    path("accept-terms/", AcceptTermsView.as_view(), name="accept-terms"),
    path("signup-code-options/", SignupCodeOptionsView.as_view(), name="signup-code-options"),
    path("send-signup-code/", SendSignupCodeView.as_view(), name="send-signup-code"),
    # The name the first version of this endpoint went by.
    path("resend-signup-code/", SendSignupCodeView.as_view(), name="resend-signup-code"),
    path("me/password/", ChangePasswordView.as_view(), name="change-password"),
    path("forgot-password/lookup/", ForgotPasswordLookupView.as_view(), name="forgot-password-lookup"),
    path("forgot-password/", ForgotPasswordRequestView.as_view(), name="forgot-password"),
    path("verify-reset-token/", VerifyResetTokenView.as_view(), name="verify-reset-token"),
    path("reset-password/", ResetPasswordView.as_view(), name="reset-password"),
]

# Skill rating endpoints (for reviewing jobs)
urlpatterns += [
    path("jobs/<int:job_id>/skill-ratings/", SkillRatingView.as_view(), name="skill-rating"),
]

# Admin certificate verification endpoints
urlpatterns += [
    path("admin/certificates/", CertificateVerificationAdminView.as_view(), name="certificate-admin-list"),
    path("admin/certificates/<int:cert_id>/", CertificateVerificationAdminView.as_view(), name="certificate-admin-verify"),
]

# Superadmin "Admin Management" endpoints
urlpatterns += [
    path("admin/admins/", AdminAccountListCreateView.as_view(), name="admin-account-list"),
    path("admin/admins/<str:username>/", AdminAccountDetailView.as_view(), name="admin-account-detail"),
]

# Verification document endpoints
urlpatterns += [
]
