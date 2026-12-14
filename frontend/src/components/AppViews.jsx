import React, { useEffect, useMemo, useRef, useState } from "react";
import { DashboardSidebar, MobileDashboardTopbar, SidebarIcon } from "./DashboardLayout";
import { buildAdminNavItems } from "../utils/roles";
import HomeView from "./HomeView";
import ComplaintModal from "./ComplaintModal";
import AdminCredentialsQueue from "./AdminCredentialsQueue";
import { CertificateThumb } from "./CertificatePreview";
import HouseholdJobMapPanel from "./HouseholdJobMapPanel";
import JobImageUpload from "./JobImageUpload";
import LocationDistanceMap from "./LocationDistanceMap";
import WorkerJobsMap from "./WorkerJobsMap";
import HouseholdWorkersMap, { MatchFilterBar } from "./HouseholdWorkersMap";
import WorkerLocationPicker from "./WorkerLocationPicker";
import WorkerSkillsDialog from "./WorkerSkillsDialog";
import CompletionProofs from "./CompletionProofs";
import CounterOfferDialog from "./CounterOfferDialog";
import CounterOfferNote from "./CounterOfferNote";
import JobHistoryDownload from "./JobHistoryDownload";
import RepostJobDialog from "./RepostJobDialog";
import ConfirmFinishedDialog from "./ConfirmFinishedDialog";
import EditJobDialog from "./EditJobDialog";
import VerificationBanFlag from "./VerificationBanFlag";
import WorkerPortfolioViewPublic from "./WorkerPortfolioViewPublic";
import VerificationRoleTabs, { filterVerificationRequestsByRole } from "./VerificationRoleTabs";
import RequiredMark, { hasAnswer } from "./RequiredMark";
import RegisterEmailNote, { isRoleBlocked } from "./RegisterEmailNote";
import JobScheduleBox, { JobScheduleLines, workingDaysText } from "./JobScheduleBox";
import RateGuideHint from "./RateGuideHint";
import ChangePasswordCard from "./ChangePasswordCard";
import ProfileTabs from "./ProfileTabs";
import { CertificateCard, EmploymentHistoryList, SkillCard, WorkSampleCard } from "./PortfolioSections";
import { getBarangayFromBoundary } from "../utils/geofenceUtils";
import { getBarangayCenter, getNearestBarangay } from "../utils/locationUtils";
import {
  findJobApplicationForWorker,
  getApplicationStatusLabel,
  getHiredWorkerCount,
  getPendingApplicationCount,
  getWorkersNeeded,
} from "../utils/jobUtils";
import {
  formatNotificationTime,
  getHouseholdInitials,
  isSameWorker,
  notificationDayGroup,
  rateUnit,
} from "../utils/formatters";
import { householdJobFormErrors, MAX_WORKERS_NEEDED } from "../utils/jobFormValidation";
import { isConfirmedJobPin } from "../hooks/useHouseholdJobLocation";
import { deleteBackendNotification, fetchRecommendedJobs } from "../services/backendDataService";
import { EMPTY_HOUSEHOLD_REVIEW_FORM, GOVERNMENT_ID_TYPES, MAX_WORKER_SKILLS, OTHER_SKILL, SIGNUP_SKILLS, SMART_MATCH_WEIGHTS } from "../constants/appConstants";
import { isInsideTayabasCity } from "../utils/tayabasMapFrame";
import { describeJobSpan, formatExperience, formatJobDate, formatTimeAgo, formatTimestamp, formatWorkerRate, getWorkerPhoto, parseRatingValue } from "../utils/formatters";
import { getVerificationNavLabel, getVerificationStageLabel } from "../utils/normalizers";
import { averageRating, getReviewMetricAverage } from "../utils/reviewUtils";
import { workerProfileFieldErrors } from "../utils/profileValidation";
import { confirmDialog } from "./AppDialogs";
import { usePostingStatus } from "../hooks/usePostingStatus";

const HOUSEHOLD_DISMISSED_NOTIFICATIONS_KEY = "gawago-household-dismissed-notifications";
const WORKER_DISMISSED_NOTIFICATIONS_KEY = "gawago-worker-dismissed-notifications";
const AI_SCAN_STATUS_PHASES = [
  "Scanning open jobs near you…",
  "Comparing your skills to job requirements…",
  "Ranking by skills, distance, rating, rate, certificates and work history…",
];
// The score a review counts for: the average of the four metrics when they
// were given (AGENTS.md II.A), otherwise the star rating -- the same rule the
// backend uses for a worker's average, so the two can't disagree.
// The calendar day in the viewer's own timezone, as a date <input> gives it.
// toISOString() is UTC, which filed anything posted before 8am in the
// Philippines under the previous day.
function localDateKey(date) {
  return new Date(date.getTime() - date.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
}

function reviewScore(review) {
  const value = review.overallRating ?? review.rating;
  return value == null ? null : Number(value);
}

const AI_SCAN_MIN_DURATION_MS = 2400;
const HOUSEHOLD_SCAN_MAX_DURATION_MS = 25000;
const HOUSEHOLD_SCAN_STATUS_PHASES = [
  "Scanning available workers nearby…",
  "Comparing worker skills to your job…",
  "Ranking by skills, distance, rating, rate, certificates and work history…",
];

export default function AppViews({
  SKILLS,
  adminSection,
  adminVisibleWorkers,
  approvedVerificationRequests,
  buildMatchedWorkersForJob,
  currentHousehold,
  currentUser,
  currentWorker,
  dashboardMetrics,
  formatCurrency,
  formatDateTime,
  formatDistance,
  formatLocation,
  formatRate,
  formatScheduleLabel,
  getDisplayName,
  goBack,
  handleAdminApproveVerification,
  handleAdminRejectVerification,
  handleApplyToJob,
  handleCancelJob,
  handleWorkerWithdraw,
  handleConfirmWorkFinished,
  handleProposeCounterOffer,
  handleDecideCounterOffer,
  handleRepostJob,
  handleConfirmJobCompleted,
  handleHireWorker,
  handleHouseholdChange,
  handleHouseholdJobChange,
  handleHouseholdJobSubmit,
  isSubmittingJob,
  householdJobShowErrors = false,
  householdJobSubmitError = "",
  isActionPending,
  portfolioSaving = false,
  handleSetSkillProficiency = () => {},
  handleHouseholdProfileChange,
  handleHouseholdProfileSave,
  handleHouseholdRegisterSubmit,
  registerErrors,
  emailRoleStatus = null,
  setEmailRoleStatus,
  handleHouseholdReviewSubmit,
  handleLoginChange,
  handleLoginSubmit,
  recommendedWorkersLoading,
  handleLogout,
  handleRejectApplication,
  handleWorkerHireDecision,
  handleVerificationChange,
  handleVerificationSubmit,
  handleWorkerChange,
  handleWorkerFeedbackForReviewSubmit,
  handleWorkerRateHousehold,
  handleUpdateJob,
  handleUpdateJobRadius = async () => {},
  handleWorkerProfileChange,
  handleWorkerProfileSave,
  handleWorkerRegisterSubmit,
  householdForm,
  householdJobCoordinates,
  householdJobForm,
  householdJobImages,
  householdJobLocationPreview,
  householdJobMapMode,
  householdJobMapRef,
  householdJobMapViewRef,
  householdJobs,
  householdNotificationsWithReadState,
  householdProfileForm,
  householdReviewForm,
  householdUnreadCount,
  isAdminPortalPath,
  loginError,
  loginForm,
  markAllNotificationsRead,
  markNotificationRead,
  openAdminDashboard,
  openAdminWorkersHistory,
  openAdminAccount,
  openAdminCredentials,
  openFilePreview,
  openForgotPassword,
  openHouseholdDashboard,
  openHouseholdFeedbackAll,
  openHouseholdGetVerified,
  openHouseholdJobMatches,
  openHouseholdMyJobs,
  openMyComplaints,
  openHouseholdNotifications,
  openHouseholdPostJob,
  openHouseholdProfile,
  openHouseholdRegister,
  openHouseholdReviewsAll,
  openLogin,
  openMatchedWorkerProfile,
  openVerificationRequest,
  openWorkerApplications,
  openWorkerDashboard,
  openWorkerFindJobs,
  openWorkerGetVerified,
  openWorkerJobDetail,
  openWorkerMyJobs,
  openWorkerNotifications,
  openWorkerProfile,
  openWorkerRegister,
  pendingVerificationRequests,
  registeredHouseholds,
  registeredWorkers,
  rejectedVerificationRequests,
  renderBarangayOptions,
  captureHouseholdJobLocation,
  loadLeafletAssets,
  placeHouseholdJobPin,
  selectedJob,
  selectedMatchedWorkers,
  selectedVerificationRequestId,
  selectedWorker,
  selectedWorkerPhoto,
  setHouseholdReviewForm,
  setHouseholdJobMapMode,
  setSelectedJobId,
  setSelectedWorkerId,
  setWorkerForm,
  setWorkerProfileForm,
  toggleSkill,
  toggleWorkerProfileSkill,
  handleSaveWorkerSkills,
  showCertificationModal,
  setShowCertificationModal,
  showSkillModal,
  setShowSkillModal,
  showWorkSampleModal,
  setShowWorkSampleModal,
  certificationForm,
  setCertificationForm,
  workSampleForm,
  setWorkSampleForm,
  handleAddCertification,
  handleAddWorkSample,
  handleDeleteCertification,
  handleDeleteWorkSample,
  handleEditCertification,
  handleEditWorkSample,
  handleOpenCertificationModal,
  handleOpenWorkSampleModal,
  editingCertificationIndex,
  editingWorkSampleIndex,
  viewingWorkSampleIndex,
  setViewingWorkSampleIndex,
  portfolioGalleryOpen,
  setPortfolioGalleryOpen,
  employmentHistory,
  addToast,
  verificationForm,
  verificationRequests,
  view,
  workerApplicationUnreadCount,
  workerApplications,
  workerForm,
  workerMatchedJobs,
  workerMiniPhoto,
  workerNotificationsWithReadState,
  workerProfileForm,
  workerUnreadCount,
  workerVisibleJobs,
}) {
  const [showComplaintModal, setShowComplaintModal] = useState(false);
  const [workerProfileTab, setWorkerProfileTab] = useState("profile");
  const [workerPortfolioEditing, setWorkerPortfolioEditing] = useState(false);
  const [householdProfileTab, setHouseholdProfileTab] = useState("profile");
  // My Profile always opens on its first tab, and portfolio editing ends when you leave.
  useEffect(() => {
    if (view !== "worker-profile") {
      setWorkerProfileTab("profile");
      setWorkerPortfolioEditing(false);
    }
    if (view !== "household-profile") {
      setHouseholdProfileTab("profile");
    }
  }, [view]);
  // Offered right after a household's review, as on mobile: per-skill
  // ratings (AGENTS.md II.A) roll up into the worker's portfolio skills.
  const [householdFeedbackDateFilter, setHouseholdFeedbackDateFilter] = useState("");
  const [householdNotificationDateFilter, setHouseholdNotificationDateFilter] = useState("");
  const [householdReviewDateFilter, setHouseholdReviewDateFilter] = useState("");
  const [householdReviewRatingFilter, setHouseholdReviewRatingFilter] = useState("");
  const [workerFeedbackDateFilter, setWorkerFeedbackDateFilter] = useState("");
  const [workerHouseholdReplyDrafts, setWorkerHouseholdReplyDrafts] = useState({});
  const [workerRatingDateFilter, setWorkerRatingDateFilter] = useState("");
  const [workerProfilePanel, setWorkerProfilePanel] = useState("profile");
  const [workerJobTypeFilter, setWorkerJobTypeFilter] = useState("All Types");
  const [workerBarangayFilter, setWorkerBarangayFilter] = useState("");
  const [workerApplicationStatusFilter, setWorkerApplicationStatusFilter] = useState("All");
  const [adminVerificationRoleFilter, setAdminVerificationRoleFilter] = useState("all");
  const visibleAdminVerificationRequests = filterVerificationRequestsByRole(
    verificationRequests || [],
    adminVerificationRoleFilter,
  );
  const [workerFindJobsView, setWorkerFindJobsView] = useState("list");
  const [householdMatchesView, setHouseholdMatchesView] = useState("list");
  const [aiModeActive, setAiModeActive] = useState(false);
  const [aiRecommendedJobs, setAiRecommendedJobs] = useState(null);
  // Why the AI list is empty, worded by the backend.
  const [aiEmptyMessage, setAiEmptyMessage] = useState("");
  const [aiRecommendationsLoading, setAiRecommendationsLoading] = useState(false);
  const [aiRecommendationsError, setAiRecommendationsError] = useState("");
  const [scatterTags, setScatterTags] = useState([]);
  const [scatterStatusIndex, setScatterStatusIndex] = useState(0);
  const scatterJitterIntervalRef = useRef(null);
  const scatterStatusIntervalRef = useRef(null);
  const [householdScanActive, setHouseholdScanActive] = useState(false);
  const [householdScatterTags, setHouseholdScatterTags] = useState([]);
  const [householdScanStatusIndex, setHouseholdScanStatusIndex] = useState(0);
  const householdScanLoadingRef = useRef(false);
  householdScanLoadingRef.current = Boolean(recommendedWorkersLoading);
  const [ratingExtraSkillChoice, setRatingExtraSkillChoice] = useState("");
  const [workerMarketSearch, setWorkerMarketSearch] = useState("");
  const [workerMarketExpanded, setWorkerMarketExpanded] = useState(false);
  const [householdNotificationMenuId, setHouseholdNotificationMenuId] = useState(null);
  const [householdNotificationDeletingId, setHouseholdNotificationDeletingId] = useState(null);
  const [workerNotificationPreview, setWorkerNotificationPreview] = useState(null);
  const [workerNotificationMenuId, setWorkerNotificationMenuId] = useState(null);
  const [workerNotificationDeletingId, setWorkerNotificationDeletingId] = useState(null);
  const [householdDismissedNotificationIds, setHouseholdDismissedNotificationIds] = useState(() => {
    if (typeof window === "undefined") {
      return [];
    }
    try {
      const stored = JSON.parse(window.localStorage.getItem(HOUSEHOLD_DISMISSED_NOTIFICATIONS_KEY) || "{}");
      return stored?.[currentUser?.username] || [];
    } catch {
      return [];
    }
  });
  const [workerDismissedNotificationIds, setWorkerDismissedNotificationIds] = useState(() => {
    if (typeof window === "undefined") {
      return [];
    }
    try {
      const stored = JSON.parse(window.localStorage.getItem(WORKER_DISMISSED_NOTIFICATIONS_KEY) || "{}");
      return stored?.[currentUser?.username] || [];
    } catch {
      return [];
    }
  });
  const addWorkerDateAvailability = () => {
    setWorkerProfileForm((prev) => ({
      ...prev,
      availabilityWindows: [
        ...(prev.availabilityWindows || []),
        {
          id: `availability-${Date.now()}`,
          date: "",
          startTime: "09:00",
          endTime: "17:00",
          isAvailable: true,
        },
      ],
    }));
  };
  const updateWorkerDateAvailability = (id, field, value) => {
    setWorkerProfileForm((prev) => ({
      ...prev,
      availabilityWindows: (prev.availabilityWindows || []).map((window) =>
        window.id === id ? { ...window, [field]: value } : window,
      ),
    }));
  };
  const removeWorkerDateAvailability = (id) => {
    setWorkerProfileForm((prev) => ({
      ...prev,
      availabilityWindows: (prev.availabilityWindows || []).filter((window) => window.id !== id),
    }));
  };
  const [workerProfileEditing, setWorkerProfileEditing] = useState(false);
  // My Profile's field errors, shown under each field (full audit, 2026-11-16).
  const [workerProfileErrors, setWorkerProfileErrors] = useState({});
  const [workerPhotoModalOpen, setWorkerPhotoModalOpen] = useState(false);
  // A saved photo whose file is gone (uploads don't survive a redeploy on
  // the free host) showed a broken image; show the initial instead.
  const [brokenWorkerPhoto, setBrokenWorkerPhoto] = useState("");
  const showWorkerPhoto = Boolean(workerMiniPhoto) && workerMiniPhoto !== brokenWorkerPhoto;
  const workerVerificationLabel = getVerificationStageLabel(currentWorker);
  const householdEmailChanged =
    String(householdProfileForm?.email || "").trim().toLowerCase() !==
    String(currentHousehold?.email || "").trim().toLowerCase();
  const workerEmailChanged =
    String(workerProfileForm.email || "").trim().toLowerCase() !==
    String(currentWorker?.email || "").trim().toLowerCase();
  const [dashboardModal, setDashboardModal] = useState(null);
  const [myJobsFilter, setMyJobsFilter] = useState("all");
  const [pendingHireWorkerId, setPendingHireWorkerId] = useState(null);
  const [householdProfileEditing, setHouseholdProfileEditing] = useState(false);
  // What the last save said, shown beside the button: { ok, message }.
  const [householdProfileNotice, setHouseholdProfileNotice] = useState(null);
  const [selectedWorkerRouteDistanceKm, setSelectedWorkerRouteDistanceKm] = useState(null);
  const [workerHireRequestPreview, setWorkerHireRequestPreview] = useState(null);
  const [workerRateHouseholdJob, setWorkerRateHouseholdJob] = useState(null);
  const [editingJob, setEditingJob] = useState(null);
  const [confirmingFinishedJob, setConfirmingFinishedJob] = useState(null);
  const [repostingJob, setRepostingJob] = useState(null);
  const [counterOfferJob, setCounterOfferJob] = useState(null);
  const [matchRadiusSaving, setMatchRadiusSaving] = useState(false);
  // Match / Non-match on the matched-workers page, shared by the List View
  // and the map. Both start on; the last one on can't be switched off.
  const [matchShow, setMatchShow] = useState({ match: true, other: true });
  // Phone width folds each card's score breakdown away; these cards are open.
  const [matchWhyOpen, setMatchWhyOpen] = useState(() => new Set());
  const toggleMatchWhy = (key) => setMatchWhyOpen((current) => {
    const next = new Set(current);
    if (next.has(key)) next.delete(key);
    else next.add(key);
    return next;
  });
  const toggleMatchShow = (key) =>
    setMatchShow((current) => {
      const otherKey = key === "match" ? "other" : "match";
      if (current[key] && !current[otherKey]) return current;
      return { ...current, [key]: !current[key] };
    });
  const [workerRateHouseholdDraft, setWorkerRateHouseholdDraft] = useState({ rating: "", feedback: "" });
  const hasRatedHouseholdForJob = (jobId) =>
    (currentWorker?.givenFeedback || []).some((feedback) => String(feedback.jobId) === String(jobId));
  const verificationAccount = currentUser?.role === "household" ? currentHousehold : currentWorker;
  const isHouseholdVerification = currentUser?.role === "household";
  const verificationNavLabel = getVerificationNavLabel(verificationAccount);
  // Local date (not UTC) so late-evening users in PH aren't blocked from today.
  const todayIsoDate = new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10);
  // Post a Job: each field's problem, shown once "Post Job" was pressed.
  const householdJobErrors = householdJobShowErrors
    ? householdJobFormErrors(householdJobForm, {
        pinConfirmed: isConfirmedJobPin(householdJobLocationPreview),
        today: todayIsoDate,
      })
    : {};
  // Shown at once: the start date can move after the end date was picked.
  const householdJobEndBeforeStart = Boolean(
    householdJobForm?.jobEndDate &&
      householdJobForm?.jobStartDate &&
      householdJobForm.jobEndDate < householdJobForm.jobStartDate,
  );
  // An unverified household learned it couldn't post only after filling in
  // the whole form and pressing Post Job.
  const householdCanPostJobs = currentHousehold?.verification === "Verified";
  const pendingVerificationSubmission =
    verificationAccount?.verificationSubmission &&
    ["Pending", "Under Review"].includes(verificationAccount.verificationSubmission.status);
  const navIcon = (name) => <SidebarIcon name={name} />;
  const getDistancePoint = (record, requireTayabasLocation = false) => {
    const latitude = record?.latitude ?? null;
    const longitude = record?.longitude ?? null;
    if (
      latitude !== null &&
      longitude !== null &&
      Number.isFinite(Number(latitude)) &&
      Number.isFinite(Number(longitude))
    ) {
      const numericLatitude = Number(latitude);
      const numericLongitude = Number(longitude);
      if (requireTayabasLocation && !isInsideTayabasCity(numericLatitude, numericLongitude)) {
        return null;
      }
      return {
        latitude: numericLatitude,
        longitude: numericLongitude,
        boundaryBarangay:
          getBarangayFromBoundary(numericLatitude, numericLongitude) ||
          getNearestBarangay(numericLatitude, numericLongitude),
      };
    }
    if (requireTayabasLocation) {
      return null;
    }
    return getBarangayCenter(record?.barangay || "");
  };
  const getWorkerJobDistanceLabel = (job) => {
    if (!currentWorker || !job) {
      return "";
    }
    if (job.distanceLabel) {
      return job.distanceLabel;
    }
    const backendDistanceKm = job.routeDistanceKm ?? job.distanceKm ?? null;
    return backendDistanceKm !== null && backendDistanceKm !== undefined && backendDistanceKm !== ""
      ? formatDistance(backendDistanceKm)
      : "Road distance unavailable";
  };
  const workerPendingHireRequests = workerApplications.filter((job) => job.canAcceptHireRequest);
  const visibleWorkerNotifications = workerNotificationsWithReadState.filter(
    (notification) => !workerDismissedNotificationIds.includes(notification.id),
  );
  const workerPendingHireRequestNotifications = visibleWorkerNotifications.filter(
    (item) => item.actionType === "hire_request" && item.requiresAction && item.applicationId,
  );
  const workerHireRequestCards =
    workerPendingHireRequestNotifications.length > 0
      ? workerPendingHireRequestNotifications.map((notification) => {
          const matchingJob =
            workerPendingHireRequests.find(
              (job) =>
                String(job.applicationId) === String(notification.applicationId) ||
                String(job.id) === String(notification.jobId),
            ) || {};
          return {
            ...matchingJob,
            notificationId: notification.id,
            notificationBackendId: notification.backendId,
            notificationMessage: notification.message,
            notificationTitle: notification.title,
            actorUsername: notification.actorUsername,
            actionUrl: notification.actionUrl,
            requiresAction: notification.requiresAction,
            applicationId: notification.applicationId,
            applicationStatus: "Hire Request",
            id: notification.jobId ?? matchingJob.id,
            updatedAt: notification.date || matchingJob.updatedAt,
            unread: notification.unread,
          };
        })
      : workerPendingHireRequests
          .map((job) => ({
            ...job,
            notificationId: `hire-request-${job.applicationId || job.id}`,
          }))
          .filter((job) => !workerDismissedNotificationIds.includes(job.notificationId));
  const workerHireRequestPreviewJob = workerHireRequestPreview
    ? workerHireRequestCards.find(
        (job) => String(job.applicationId) === String(workerHireRequestPreview.applicationId),
      ) || workerHireRequestPreview
    : null;
  // Still waiting for the worker's answer (not accepted, rejected or closed).
  const workerHireRequestPreviewIsOpen = Boolean(
    workerHireRequestPreviewJob?.applicationId &&
      workerPendingHireRequests.some(
        (job) => String(job.applicationId) === String(workerHireRequestPreviewJob.applicationId),
      ),
  );
  const hiringNotificationHasRequestCard = (notification) => {
    if (notification.actionType === "hire_request" && notification.requiresAction && notification.applicationId) {
      return true;
    }
    if (notification.notificationType !== "hiring") {
      return false;
    }
    const message = String(notification.message || "").toLowerCase();
    return workerPendingHireRequests.some((job) => {
      const title = String(job.jobTitle || "").trim().toLowerCase();
      const serviceType = String(job.serviceType || "").trim().toLowerCase();
      return (title && message.includes(title)) || (serviceType && message.includes(serviceType));
    });
  };
  const workerGeneralNotifications = visibleWorkerNotifications.filter(
    (item) => item.notificationType !== "hiring" || !hiringNotificationHasRequestCard(item),
  );
  const selectedWorkerApplication =
    selectedJob && selectedWorker
      ? (selectedJob.applications || []).find(
          (item) =>
            String(item.workerId) === String(selectedWorker.id) ||
            item.workerUsername === selectedWorker.username,
        )
      : null;
  const selectedJobVisibleApplications = (selectedJob?.applications || []).filter(
    (application) => !["Rejected", "Closed", "Withdrawn"].includes(application.status),
  );
  const selectedJobApplicantWorkers = selectedJobVisibleApplications.map((application) => {
    const existingWorker = registeredWorkers.find(
      (worker) =>
        String(worker.id) === String(application.workerId) ||
        worker.username === application.workerUsername,
    );
    return {
      ...(existingWorker || {}),
      id: existingWorker?.id || application.workerId,
      username: existingWorker?.username || application.workerUsername,
      firstName: existingWorker?.firstName || application.workerName || "",
      lastName: existingWorker?.lastName || "",
      // The application now carries the worker's profile details, so an
      // applicant card renders fully even when registeredWorkers hasn't
      // loaded (or never included this worker).
      displayName: application.workerName || existingWorker?.displayName || "",
      profilePhotoPreview: application.workerPhotoUrl || existingWorker?.profilePhotoPreview || "",
      barangay: existingWorker?.barangay || application.workerLocationLabel || "",
      bio: application.workerBio || existingWorker?.bio || "",
      skills: application.workerSkills?.length ? application.workerSkills : existingWorker?.skills || [],
      verification: application.workerVerification || existingWorker?.verification || "Not Yet Verified",
      rating: application.workerRatingLabel || existingWorker?.rating || "No ratings yet",
      reviewsDone: application.workerRatingCount ?? existingWorker?.reviewsDone ?? 0,
      completedJobs: application.workerCompletedJobs ?? 0,
      aiScore: application.workerMatchScore ?? null,
      distanceKm: application.routeDistanceKm ?? null,
      distanceLabel: application.distanceLabel || "",
      dailyRate: application.workerDailyRate || existingWorker?.dailyRate || "0.00",
      avatar: existingWorker?.avatar || (application.workerName || application.workerUsername || "W").slice(0, 1).toUpperCase(),
      applicationStatus: application.status,
      applicationStatusLabel: application.statusLabel || "",
      applicationId: application.id,
      counterOffer: application.counterOffer || null,
      canDecideCounterOffer: Boolean(application.canDecideCounterOffer),
      agreedRate: application.agreedRate ?? null,
      workerAvailable: application.workerAvailable !== false,
      appliedAt: application.appliedAt,
    };
  });
  // Only badge a "Top match" when there is something to compare: a single
  // applicant, or applicants the scorer couldn't rank, shouldn't get one.
  const topApplicantKey = (() => {
    const scored = selectedJobApplicantWorkers.filter((applicant) => Number(applicant.aiScore) > 0);
    if (scored.length < 2) {
      return null;
    }
    const best = scored.reduce((leader, applicant) =>
      Number(applicant.aiScore) > Number(leader.aiScore) ? applicant : leader,
    );
    return String(best.id || best.username);
  })();
  const selectedJobApplicantKeys = new Set(
    selectedJobVisibleApplications.flatMap((application) =>
      [application.workerId, application.workerUsername]
        .filter((value) => value !== null && value !== undefined && value !== "")
        .map((value) => String(value)),
    ),
  );
  const selectedSuggestedWorkers = selectedMatchedWorkers.filter(
    (worker) =>
      !selectedJobApplicantKeys.has(String(worker.id)) &&
      !selectedJobApplicantKeys.has(String(worker.workerId)) &&
      !selectedJobApplicantKeys.has(String(worker.username)),
  );
  // Matched workers left out above because they already applied or were
  // invited: they are in the job's applicants, so an empty list here doesn't
  // mean nobody fits.
  const selectedMatchedApplicantCount = selectedMatchedWorkers.length - selectedSuggestedWorkers.length;
  const selectedJobHasNoRadius = selectedJob?.geographicBoundary === "unlimited";
  // The backend already returns this list in the household's one ranking
  // (AGENTS.md I.B/I.C: matching skill first, then verified workers, then
  // the AI score, then rating and rate), so its order is kept as sent.
  const aiMatchedWorkersForSelectedJob = [...selectedSuggestedWorkers];
  // Everyone inside the job's search radius; Match / Non-match (above the
  // list and on the map) narrow what is shown.
  const visibleMatchedWorkers = aiMatchedWorkersForSelectedJob;
  const matchedSkillCount = visibleMatchedWorkers.filter((worker) => worker.matchesSkill).length;
  const shownMatchedWorkers = visibleMatchedWorkers.filter((worker) =>
    worker.matchesSkill ? matchShow.match : matchShow.other,
  );
  // Another job starts with both groups shown again.
  const selectedJobIdForMatches = selectedJob?.id;
  useEffect(() => {
    setMatchShow({ match: true, other: true });
  }, [selectedJobIdForMatches]);
  const changeMatchRadius = async (value) => {
    setMatchRadiusSaving(true);
    try {
      await handleUpdateJobRadius(selectedJob, value);
    } catch (error) {
      window.alert(error.message || "Unable to change this job's search radius.");
    } finally {
      setMatchRadiusSaving(false);
    }
  };
  const canRejectSelectedWorkerApplication =
    selectedWorkerApplication && !["Hire Request", "Hired", "Rejected"].includes(selectedWorkerApplication.status);
  const selectedWorkerHireButtonLabel =
    selectedWorkerApplication?.status === "Pending"
      ? "Accept Applicant"
      : selectedWorkerApplication?.status === "Hired"
        ? "Already Hired"
        : selectedWorkerApplication?.status === "Hire Request"
          ? "Hire Request Sent"
          : "Send Hire Request";
  const selectedWorkerHireButtonDisabled = ["Hired", "Hire Request", "Completed"].includes(
    selectedWorkerApplication?.status,
  );
  // Only a verified worker can be hired (AGENTS.md trust gates), so the button
  // says so up front instead of looking clickable and warning on tap.
  const selectedWorkerHireLocked =
    Boolean(selectedWorker) &&
    !selectedWorkerHireButtonDisabled &&
    String(selectedWorker.verification || "").toLowerCase() !== "verified";
  const householdWorkerFeedback = currentHousehold?.receivedFeedback || [];
  const householdSubmittedReviews = currentHousehold?.givenFeedback || [];
  // What the household actually wrote, newest first. The automatic 3.5 for
  // a job it didn't rate in time was listed as a review it "submitted"; it
  // shows under "Waiting for your rating" instead, where it can be replaced.
  const householdWrittenReviews = useMemo(
    () =>
      householdSubmittedReviews
        .filter((review) => !review.isAutomatic)
        .sort((a, b) => String(b.createdAt || "").localeCompare(String(a.createdAt || ""))),
    [householdSubmittedReviews],
  );
  // "Nov 12, 2026", as the other pages write dates. The timestamp is already
  // in Philippine time, so its date part is the local day.
  const reviewDay = (value) => (value ? formatJobDate(String(value).slice(0, 10)) : "");
  const workerHouseholdReviews = currentWorker?.receivedReviews || [];
  const workerHouseholdFeedback = workerHouseholdReviews.filter((review) => review.feedback || review.comment);
  const workerHouseholdRatings = workerHouseholdReviews.filter((review) => reviewScore(review) != null);
  // "My Jobs" splits the worker's hired work from their finished history. The
  // application stays Hired while the job runs, including once completion has
  // been requested, so the job status is what separates the two lists.
  const workerInProgressJobs = workerApplications.filter(
    (job) =>
      job.applicationStatus === "Hired" && job.status !== "Completed" && job.status !== "Cancelled",
  );
  const workerCompletedJobs = workerApplications.filter(
    (job) => job.applicationStatus === "Completed" || job.status === "Completed",
  );
  const getWorkerReviewForJob = (jobId) =>
    workerHouseholdRatings.find((review) => String(review.jobId) === String(jobId)) || null;
  const workerRatingCounts = [5, 4, 3, 2, 1].map((rating) => ({
    rating,
    count: workerHouseholdRatings.filter((review) => Math.round(reviewScore(review)) === rating).length,
  }));
  const workerTotalReviews = workerHouseholdRatings.length;
  const workerAverageRating = averageRating(workerHouseholdRatings.map((review) => reviewScore(review) || 0));
  const workerFiveStarRate =
    workerTotalReviews > 0
      ? Math.round(((workerRatingCounts.find((item) => item.rating === 5)?.count || 0) / workerTotalReviews) * 100)
      : 0;
  useEffect(() => {
    if (view !== "worker-profile" && workerProfilePanel !== "profile") {
      setWorkerProfilePanel("profile");
    }
  }, [view, workerProfilePanel]);
  useEffect(() => {
    if (view === "worker-profile" && workerProfilePanel === "ratings") {
      setWorkerProfilePanel("feedback");
    }
  }, [view, workerProfilePanel]);
  useEffect(() => {
    if (view !== "household-profile" && householdProfileEditing) {
      setHouseholdProfileEditing(false);
    }
  }, [householdProfileEditing, view]);
  useEffect(() => {
    if (view !== "worker-profile" && workerProfileEditing) {
      setWorkerProfileEditing(false);
      setWorkerProfileErrors({});
    }
  }, [view, workerProfileEditing]);
  useEffect(() => {
    setSelectedWorkerRouteDistanceKm(null);
  }, [selectedJob?.id, selectedWorker?.id, selectedWorker?.username]);
  useEffect(() => {
    if (view !== "worker-notifications") {
      setWorkerNotificationPreview(null);
      setWorkerHireRequestPreview(null);
      setWorkerNotificationMenuId(null);
    }
  }, [view]);
  useEffect(() => {
    if (typeof window === "undefined") {
      return;
    }
    try {
      const stored = JSON.parse(window.localStorage.getItem(HOUSEHOLD_DISMISSED_NOTIFICATIONS_KEY) || "{}");
      setHouseholdDismissedNotificationIds(stored?.[currentUser?.username] || []);
    } catch {
      setHouseholdDismissedNotificationIds([]);
    }
  }, [currentUser?.username]);
  useEffect(() => {
    if (typeof window === "undefined") {
      return;
    }
    try {
      const stored = JSON.parse(window.localStorage.getItem(WORKER_DISMISSED_NOTIFICATIONS_KEY) || "{}");
      setWorkerDismissedNotificationIds(stored?.[currentUser?.username] || []);
    } catch {
      setWorkerDismissedNotificationIds([]);
    }
  }, [currentUser?.username]);
  useEffect(() => {
    const closeNotificationMenu = () => {
      setHouseholdNotificationMenuId(null);
      setWorkerNotificationMenuId(null);
    };
    const closeNotificationMenuOnEscape = (event) => {
      if (event.key === "Escape") {
        closeNotificationMenu();
      }
    };
    document.addEventListener("click", closeNotificationMenu);
    document.addEventListener("keydown", closeNotificationMenuOnEscape);
    return () => {
      document.removeEventListener("click", closeNotificationMenu);
      document.removeEventListener("keydown", closeNotificationMenuOnEscape);
    };
  }, []);
  const submitWorkerProfileForm = (event) => {
    if (!workerProfileEditing) {
      event.preventDefault();
      setWorkerProfileEditing(true);
      return;
    }
    const fieldErrors = workerProfileFieldErrors(workerProfileForm);
    setWorkerProfileErrors(fieldErrors);
    if (Object.keys(fieldErrors).length > 0) {
      event.preventDefault();
      focusWorkerProfileError(fieldErrors);
      return false;
    }
    const result = handleWorkerProfileSave(event, {
      onFieldErrors: (serverErrors) => {
        setWorkerProfileErrors(serverErrors);
        focusWorkerProfileError(serverErrors);
      },
    });
    // Only a save that went through ends editing; a refused one keeps the
    // form open with what the worker typed.
    Promise.resolve(result).then((saved) => {
      if (saved) setWorkerProfileEditing(false);
    });
    return result;
  };
  const focusWorkerProfileError = (errors) => {
    const first = ["firstName", "lastName", "email", "phone", "currentPassword", "bio", "hourlyRate", "dailyRate"].find(
      (name) => errors[name],
    );
    if (!first || typeof document === "undefined") return;
    window.setTimeout(() => {
      const element = document.querySelector(`#worker-profile-panel-profile [name="${first}"]`);
      element?.focus?.();
      element?.scrollIntoView?.({ block: "center", behavior: "smooth" });
    }, 0);
  };
  const clearWorkerProfileError = (event) => {
    const { name } = event.target;
    if (workerProfileErrors[name] || (name === "hourlyRate" && workerProfileErrors.dailyRate)) {
      setWorkerProfileErrors((prev) => ({ ...prev, [name]: "", ...(name === "hourlyRate" ? { dailyRate: "" } : {}) }));
    }
    handleWorkerProfileChange(event);
  };
  const workerProfileErrorProps = (name) =>
    workerProfileErrors[name]
      ? { "aria-invalid": true, "aria-describedby": `worker-profile-${name}-error` }
      : {};
  const workerProfileInputClass = (name, base = "form-control") =>
    `${base}${workerProfileErrors[name] ? " is-invalid" : ""}`;
  const renderWorkerProfileError = (name) =>
    workerProfileErrors[name] ? (
      <div id={`worker-profile-${name}-error`} className="invalid-feedback d-block">
        {workerProfileErrors[name]}
      </div>
    ) : null;
  const workerMarketCategories = useMemo(() => {
    const defaultServiceTypes = SKILLS.filter((serviceType) => serviceType !== "Other");
    const knownServiceKeys = new Set(defaultServiceTypes.map((serviceType) => serviceType.trim().toLowerCase()));
    const customServiceTypes = [
      ...new Set(
        workerVisibleJobs
          .map((job) => String(job.serviceType || "").trim())
          .filter((serviceType) => serviceType && !knownServiceKeys.has(serviceType.toLowerCase())),
      ),
    ].sort((first, second) => first.localeCompare(second));
    return [...defaultServiceTypes, ...customServiceTypes].map((serviceType) => {
      // Jobs, not worker slots, and only the ones the worker can apply to,
      // so the categories add up to the Open Jobs tile (and match the app).
      const openJobs = workerVisibleJobs.filter((job) => job.serviceType === serviceType && job.canApply).length;
      const matchesWorkerSkills = (currentWorker?.skills || []).includes(serviceType);
      return {
        serviceType,
        openJobs,
        matchesWorkerSkills,
      };
    });
  }, [SKILLS, currentWorker, workerVisibleJobs]);
  const filteredWorkerMarketCategories = useMemo(() => {
    const searchTerm = workerMarketSearch.trim().toLowerCase();
    if (!searchTerm) {
      return workerMarketCategories;
    }
    return workerMarketCategories.filter((category) => category.serviceType.toLowerCase().includes(searchTerm));
  }, [workerMarketCategories, workerMarketSearch]);
  // Categories with open jobs or in the worker's skills come first, the
  // worker's own skills ahead of the rest, each group by open jobs. On a
  // phone the rest fold behind a "Show more" button (see main.css) so the
  // dashboard isn't a long scroll of empty categories; a search shows all.
  const workerMarketList = useMemo(() => {
    const isPriority = (category) => category.matchesWorkerSkills || category.openJobs > 0;
    const priority = filteredWorkerMarketCategories
      .filter(isPriority)
      .sort(
        (first, second) =>
          Number(second.matchesWorkerSkills) - Number(first.matchesWorkerSkills) || second.openJobs - first.openJobs,
      );
    const rest = filteredWorkerMarketCategories.filter((category) => !isPriority(category));
    const foldRest = !workerMarketSearch.trim() && priority.length > 0;
    return {
      categories: [...priority, ...rest.map((category) => ({ ...category, folded: foldRest }))],
      foldedCount: foldRest ? rest.length : 0,
    };
  }, [filteredWorkerMarketCategories, workerMarketSearch]);
  const filteredWorkerVisibleJobs = useMemo(() => {
    return workerVisibleJobs.filter((job) => {
      const matchesJobType = workerJobTypeFilter === "All Types" || job.serviceType === workerJobTypeFilter;
      const matchesBarangay =
        !workerBarangayFilter.trim() ||
        String(job.barangay || "")
          .toLowerCase()
          .includes(workerBarangayFilter.trim().toLowerCase());
      return matchesJobType && matchesBarangay;
    });
  }, [workerBarangayFilter, workerJobTypeFilter, workerVisibleJobs]);
  const stopAiScanAnimation = () => {
    if (scatterJitterIntervalRef.current) {
      clearInterval(scatterJitterIntervalRef.current);
      scatterJitterIntervalRef.current = null;
    }
    if (scatterStatusIntervalRef.current) {
      clearInterval(scatterStatusIntervalRef.current);
      scatterStatusIntervalRef.current = null;
    }
    setScatterTags([]);
    setScatterStatusIndex(0);
  };
  const startAiScanAnimation = () => {
    const skillPool = (currentWorker?.skills || []).filter(Boolean);
    const labels = skillPool.length > 0 ? skillPool.slice(0, 6) : ["Matching your profile"];
    const randomTag = (id, label) => ({
      id,
      label,
      left: Math.random() * 70 + 5,
      top: Math.random() * 55 + 10,
      rotate: Math.random() * 24 - 12,
    });
    setScatterTags(labels.map((label, index) => randomTag(index, label)));
    setScatterStatusIndex(0);
    scatterStatusIntervalRef.current = setInterval(() => {
      setScatterStatusIndex((previous) => (previous + 1) % AI_SCAN_STATUS_PHASES.length);
    }, 900);
    scatterJitterIntervalRef.current = setInterval(() => {
      setScatterTags((previous) =>
        previous.map((tag) => ({
          ...tag,
          left: Math.min(88, Math.max(2, tag.left + (Math.random() * 18 - 9))),
          top: Math.min(78, Math.max(2, tag.top + (Math.random() * 14 - 7))),
          rotate: Math.random() * 22 - 11,
        })),
      );
    }, 420);
  };
  const runAiJobRecommendations = async () => {
    setAiModeActive(true);
    setAiRecommendationsLoading(true);
    setAiRecommendationsError("");
    startAiScanAnimation();
    const minAnimationDelay = new Promise((resolve) => setTimeout(resolve, AI_SCAN_MIN_DURATION_MS));
    try {
      const [results] = await Promise.all([fetchRecommendedJobs(), minAnimationDelay]);
      if (results === null) {
        setAiRecommendationsError("Unable to load Smart Matching right now. Try again in a moment.");
        setAiRecommendedJobs([]);
        setAiEmptyMessage("");
      } else {
        setAiRecommendedJobs(results.jobs);
        setAiEmptyMessage(results.emptyMessage);
      }
    } catch (error) {
      setAiRecommendationsError(error?.message || "Unable to load Smart Matching right now.");
      setAiRecommendedJobs([]);
      setAiEmptyMessage("");
    } finally {
      stopAiScanAnimation();
      setAiRecommendationsLoading(false);
    }
  };
  const exitAiJobRecommendations = () => {
    setAiModeActive(false);
  };
  useEffect(() => {
    if (view !== "household-job-matches") {
      return undefined;
    }
    const labelPool = [
      selectedJob?.serviceType,
      selectedJob?.barangay,
      selectedJob?.scheduleType,
      selectedJob?.offeredRate ? formatRate(selectedJob.offeredRate, selectedJob.rateType) : "",
      "Nearby workers",
    ].filter(Boolean);
    const labels = labelPool.length > 0 ? labelPool.slice(0, 6) : ["Matching your job"];
    // Lay tags out in bands so they jitter in place instead of piling onto each other.
    const bandFor = (index) => ({
      baseLeft: (index % 3) * 30 + 4,
      baseTop: Math.floor(index / 3) * 34 + 8,
    });
    const makeTag = (id, label) => {
      const { baseLeft, baseTop } = bandFor(id);
      return {
        id,
        label,
        baseLeft,
        baseTop,
        left: baseLeft + Math.random() * 8,
        top: baseTop + Math.random() * 10,
        rotate: Math.random() * 16 - 8,
      };
    };
    setHouseholdScanActive(true);
    setHouseholdScatterTags(labels.map((label, index) => makeTag(index, label)));
    setHouseholdScanStatusIndex(0);
    const statusInterval = setInterval(() => {
      setHouseholdScanStatusIndex((previous) => (previous + 1) % HOUSEHOLD_SCAN_STATUS_PHASES.length);
    }, 900);
    const jitterInterval = setInterval(() => {
      setHouseholdScatterTags((previous) =>
        previous.map((tag) => ({
          ...tag,
          left: tag.baseLeft + Math.random() * 8,
          top: tag.baseTop + Math.random() * 10,
          rotate: Math.random() * 16 - 8,
        })),
      );
    }, 620);
    const startedAt = Date.now();
    const stop = () => {
      clearInterval(statusInterval);
      clearInterval(jitterInterval);
      clearInterval(doneCheck);
      setHouseholdScanActive(false);
      setHouseholdScatterTags([]);
    };
    const doneCheck = setInterval(() => {
      const elapsed = Date.now() - startedAt;
      if (elapsed < AI_SCAN_MIN_DURATION_MS) {
        return;
      }
      if (householdScanLoadingRef.current && elapsed < HOUSEHOLD_SCAN_MAX_DURATION_MS) {
        return;
      }
      stop();
    }, 200);
    return () => {
      clearInterval(statusInterval);
      clearInterval(jitterInterval);
      clearInterval(doneCheck);
      setHouseholdScanActive(false);
      setHouseholdScatterTags([]);
      setHouseholdScanStatusIndex(0);
    };
  }, [view]);
  const openWorkerFindJobsForCategory = (serviceType) => {
    setWorkerJobTypeFilter(serviceType);
    setWorkerBarangayFilter("");
    openWorkerFindJobs();
  };
  const openAllWorkerFindJobs = () => {
    setWorkerJobTypeFilter("All Types");
    setWorkerBarangayFilter("");
    openWorkerFindJobs();
  };
  const renderWorkerJobImages = (job) => {
    const images = Array.isArray(job.images) ? job.images : [];
    if (images.length === 0) {
      return <span className="text-muted">None</span>;
    }
    return (
      <div className="worker-job-image-strip">
        {images.slice(0, 4).map((image, index) => (
          <img key={image.id || image.image || index} src={image.image} alt={`Reference ${index + 1}`} />
        ))}
        {images.length > 4 && <span className="worker-job-image-count">+{images.length - 4}</span>}
      </div>
    );
  };
  // Smart Matching's six categories (AGENTS.md I.C), each worth a share of
  // the score: skill fit 40, distance 15, rating 15, rate fit 10, certificates
  // 10, employment history 10. The bar is the match score itself split into
  // the points each earned; the chips give "points earned / most it can earn"
  // and the words say why.
  const renderAiMatchBreakdown = (item) => {
    const skillPart = Number(item.aiSkillContribution) || 0;
    const distancePart = Number(item.aiProximityContribution) || 0;
    const ratingPart = Number(item.aiRatingContribution) || 0;
    const ratePart = Number(item.aiRateContribution) || 0;
    const certificatePart = Number(item.aiCertificateContribution) || 0;
    const historyPart = Number(item.aiHistoryContribution) || 0;
    const total = skillPart + distancePart + ratingPart + ratePart + certificatePart + historyPart;
    if (total <= 0) {
      return null;
    }
    // Rounded so the six always add up to the "N% match" shown with them:
    // each part takes its own rounded points, distance takes what is left.
    const matchPoints = Math.round(total * 100);
    let remaining = matchPoints;
    const take = (part) => {
      const points = Math.min(remaining, Math.round(part * 100));
      remaining -= points;
      return points;
    };
    const skillPoints = take(skillPart);
    const ratingPoints = take(ratingPart);
    const ratePoints = take(ratePart);
    const certificatePoints = take(certificatePart);
    const historyPoints = take(historyPart);
    const distancePoints = remaining;
    const skillFitPct = Math.round((Number(item.aiSkillSimilarity) || 0) * 100);
    const distanceKm = item.aiDistanceKm ?? item.distanceKm;
    const km = distanceKm === null || distanceKm === undefined || distanceKm === "" ? NaN : Number(distanceKm);
    const distanceText = Number.isFinite(km) ? (km < 0.1 ? "under 0.1 km away" : `${km.toFixed(1)} km away`) : "";
    const historyJobs = Number(item.aiHistoryJobs) || 0;
    const ratingValue = Number(item.aiRatingValue);
    const ratingText = Number.isFinite(ratingValue) && ratingValue > 0
      ? item.aiRatingIsDefault
        ? "not rated yet (half credit)"
        : `rated ${ratingValue.toFixed(1)} of 5`
      : "";
    const rateText =
      item.aiRateMatch === "within"
        ? "rate within the job's pay"
        : item.aiRateMatch === "above"
          ? "rate above the job's pay"
          : "no rate to compare";
    const certificateText =
      item.aiCertificateMatch === "relevant"
        ? "certificate for this skill"
        : item.aiCertificateMatch === "other"
          ? "verified certificate in another skill"
          : "no verified certificate";
    const historyText =
      historyJobs > 0
        ? `${historyJobs} completed ${historyJobs === 1 ? "job" : "jobs"} in this skill`
        : "no completed jobs in this skill yet";
    const parts = [
      ["skill", "Skill fit", skillPoints, SMART_MATCH_WEIGHTS.skill],
      ["proximity", "Distance", distancePoints, SMART_MATCH_WEIGHTS.distance],
      ["rating", "Rating", ratingPoints, SMART_MATCH_WEIGHTS.rating],
      ["rate", "Rate fit", ratePoints, SMART_MATCH_WEIGHTS.rate],
      ["certificate", "Certificates", certificatePoints, SMART_MATCH_WEIGHTS.certificates],
      ["history", "History", historyPoints, SMART_MATCH_WEIGHTS.history],
    ];
    return (
      <div className="worker-ai-match-breakdown mb-2">
        <div
          className="worker-ai-match-breakdown-bar"
          title={`${matchPoints}% match: ${skillPoints} points from skill fit, ${distancePoints} from distance, ${ratingPoints} from rating, ${ratePoints} from rate fit, ${certificatePoints} from certificates, ${historyPoints} from employment history`}
        >
          {parts.map(([key, , points]) => (
            <span key={key} className={`worker-ai-match-breakdown-${key}`} style={{ width: `${points}%` }} />
          ))}
        </div>
        <ul className="worker-ai-match-parts">
          {parts.map(([key, label, points, most]) => (
            <li key={key} className={`is-${key}`}>
              <i aria-hidden="true" />
              {label} <strong>{points}</strong>/{most}
            </li>
          ))}
        </ul>
        <p className="small text-muted mb-0">
          Why this match: {skillFitPct}% skill fit{item.aiExactSkillMatch ? " (exact skill match)" : ""}
          {distanceText ? `, ${distanceText}` : ""}
          {ratingText ? `, ${ratingText}` : ""}, {rateText}, {certificateText}, {historyText}
        </p>
      </div>
    );
  };
  // Shared by the AI match cards and the applicant cards so a worker reads
  // the same way in both places: one ring, one star row, one photo/initials
  // fallback.
  const renderMatchRing = (score, size = 52) => {
    const percent = Math.max(0, Math.min(100, Math.round((Number(score) || 0) * 100)));
    const radius = size / 2 - 4;
    const circumference = 2 * Math.PI * radius;
    const strong = percent >= 85;
    return (
      <span className={`gg-match-ring ${strong ? "strong" : ""}`} style={{ width: size, height: size }}>
        <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-hidden="true">
          <circle className="gg-match-ring-track" cx={size / 2} cy={size / 2} r={radius} strokeWidth="4" fill="none" />
          <circle
            className="gg-match-ring-value"
            cx={size / 2}
            cy={size / 2}
            r={radius}
            strokeWidth="4"
            fill="none"
            strokeDasharray={circumference}
            strokeDashoffset={circumference * (1 - percent / 100)}
            transform={`rotate(-90 ${size / 2} ${size / 2})`}
          />
        </svg>
        <span className="gg-match-ring-label">{percent}%</span>
      </span>
    );
  };
  const renderStarRow = (ratingLabel, reviewCount) => {
    const value = parseRatingValue(ratingLabel);
    const rounded = Math.round(value || 0);
    return (
      <span className="gg-star-row">
        {[1, 2, 3, 4, 5].map((star) => (
          <svg
            key={star}
            className={star <= rounded ? "filled" : ""}
            width="13"
            height="13"
            viewBox="0 0 24 24"
            fill="currentColor"
            aria-hidden="true"
          >
            <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
          </svg>
        ))}
        {value ? (
          <>
            <strong>{value}</strong>
            {reviewCount ? <span className="gg-star-count">({reviewCount})</span> : null}
          </>
        ) : (
          <span className="gg-star-count">No ratings yet</span>
        )}
      </span>
    );
  };
  const renderWorkerPhoto = (worker, name, className) => {
    const photo = getWorkerPhoto(worker);
    if (photo) {
      return <img className={className} src={photo} alt={name} loading="lazy" />;
    }
    return (
      <span className={`${className} is-initials`} aria-hidden="true">
        {String(name || "W").slice(0, 2).toUpperCase()}
      </span>
    );
  };
  const filteredHouseholdNotifications = useMemo(() => {
    const visibleNotifications = householdNotificationsWithReadState.filter(
      (notification) => !householdDismissedNotificationIds.includes(notification.id),
    );
    if (!householdNotificationDateFilter) {
      return visibleNotifications;
    }
    return visibleNotifications.filter((notification) => {
      const notificationDate = new Date(notification.date || notification.createdAt || "");
      if (Number.isNaN(notificationDate.getTime())) {
        return false;
      }
      return localDateKey(notificationDate) === householdNotificationDateFilter;
    });
  }, [
    householdDismissedNotificationIds,
    householdNotificationDateFilter,
    householdNotificationsWithReadState,
  ]);
  const rememberDismissedHouseholdNotification = (notificationId) => {
    setHouseholdDismissedNotificationIds((previousIds) => {
      if (previousIds.includes(notificationId)) {
        return previousIds;
      }
      const nextIds = [...previousIds, notificationId];
      if (typeof window !== "undefined" && currentUser?.username) {
        try {
          const stored = JSON.parse(window.localStorage.getItem(HOUSEHOLD_DISMISSED_NOTIFICATIONS_KEY) || "{}");
          window.localStorage.setItem(
            HOUSEHOLD_DISMISSED_NOTIFICATIONS_KEY,
            JSON.stringify({
              ...stored,
              [currentUser.username]: nextIds,
            }),
          );
        } catch {
          // The notification still disappears for the current session.
        }
      }
      return nextIds;
    });
  };
  // A household notice opens what it's about; clicking it did nothing, and
  // its menu only had Delete (household notifications audit, 2026-11-13).
  const openHouseholdNotification = (notification) => {
    setHouseholdNotificationMenuId(null);
    if (notification.id) {
      markNotificationRead(notification.id);
    }
    const type = notification.notificationType;
    if (notification.actionType === "complaint") {
      // A complaint update: My Complaints shows the status and resolution
      // (mobile worker audit, 2026-11-23).
      openMyComplaints();
    } else if (type === "verification") {
      openHouseholdGetVerified();
    } else if (type === "review") {
      // Feedback from a worker: it lives under My Profile.
      openHouseholdProfile();
      setHouseholdProfileTab("feedback");
    } else if (notification.jobId) {
      // Applications, hires, reminders: the job's card is on the Dashboard.
      openHouseholdDashboard();
    }
  };
  // Newest first, under "Today", "Yesterday" and "Earlier".
  const householdNotificationGroups = (() => {
    const now = new Date();
    const time = (item) => {
      const parsed = new Date(item.date || item.createdAt || "").getTime();
      return Number.isNaN(parsed) ? -Infinity : parsed;
    };
    const groups = [];
    [...filteredHouseholdNotifications]
      .sort((a, b) => time(b) - time(a))
      .forEach((item) => {
        const label = notificationDayGroup(item.date || item.createdAt, now);
        const last = groups[groups.length - 1];
        if (last && last.label === label) {
          last.items.push(item);
        } else {
          groups.push({ label, items: [item] });
        }
      });
    return groups;
  })();
  const deleteHouseholdNotification = async (notification) => {
    setHouseholdNotificationMenuId(null);
    if (!(await confirmDialog({ title: "Delete this notification?", confirmLabel: "Delete", tone: "danger" }))) {
      return;
    }
    setHouseholdNotificationDeletingId(notification.id);
    try {
      if (notification.backendId) {
        await deleteBackendNotification(notification.backendId);
      }
      rememberDismissedHouseholdNotification(notification.id);
    } catch (error) {
      window.alert(error.message || "Unable to delete notification.");
    } finally {
      setHouseholdNotificationDeletingId(null);
    }
  };
  const rememberDismissedWorkerNotification = (notificationId) => {
    setWorkerDismissedNotificationIds((previousIds) => {
      if (previousIds.includes(notificationId)) {
        return previousIds;
      }
      const nextIds = [...previousIds, notificationId];
      if (typeof window !== "undefined" && currentUser?.username) {
        try {
          const stored = JSON.parse(window.localStorage.getItem(WORKER_DISMISSED_NOTIFICATIONS_KEY) || "{}");
          window.localStorage.setItem(
            WORKER_DISMISSED_NOTIFICATIONS_KEY,
            JSON.stringify({
              ...stored,
              [currentUser.username]: nextIds,
            }),
          );
        } catch {
          // The notification still disappears for the current session.
        }
      }
      return nextIds;
    });
  };
  // Where a worker's notification leads when it's clicked; null opens its
  // details instead. Reaching a job used to take three clicks (the menu,
  // "View details", then "View Job Details").
  const workerNotificationDestination = (notification) => {
    if (!notification) return null;
    const type = notification.notificationType;
    if (type === "review") {
      return {
        label: "See the review",
        open: () => {
          openWorkerProfile();
          setWorkerProfilePanel("feedback");
        },
      };
    }
    if (type === "completion" && notification.actionType === "review") {
      // "Job marked done": rating the household happens on My Jobs.
      return { label: "Go to My Jobs", open: openWorkerMyJobs };
    }
    if (type === "verification") {
      return { label: "Go to Verification", open: openWorkerGetVerified };
    }
    if (notification.actionType === "complaint") {
      // A complaint update: My Complaints shows the status and resolution
      // (mobile worker audit, 2026-11-23).
      return { label: "Go to My Complaints", open: openMyComplaints };
    }
    if (type === "account_activity") {
      return null;
    }
    if (notification.jobId) {
      return { label: "View job", open: () => openWorkerJobDetail(notification.jobId, "notifications") };
    }
    return null;
  };
  const openWorkerNotification = (notification) => {
    const destination = workerNotificationDestination(notification);
    if (!destination) {
      openWorkerNotificationPreview(notification);
      return;
    }
    setWorkerNotificationMenuId(null);
    if (notification.id) {
      markNotificationRead(notification.id);
    }
    destination.open();
  };
  // Newest first, under "Today", "Yesterday" and "Earlier".
  const workerNotificationGroups = (() => {
    const now = new Date();
    const time = (item) => {
      const parsed = new Date(item.date || "").getTime();
      return Number.isNaN(parsed) ? -Infinity : parsed;
    };
    const groups = [];
    [...workerGeneralNotifications]
      .sort((a, b) => time(b) - time(a))
      .forEach((item) => {
        const label = notificationDayGroup(item.date, now);
        const last = groups[groups.length - 1];
        if (last && last.label === label) {
          last.items.push(item);
        } else {
          groups.push({ label, items: [item] });
        }
      });
    return groups;
  })();
  const openWorkerNotificationPreview = (notification) => {
    setWorkerNotificationMenuId(null);
    if (notification.id) {
      markNotificationRead(notification.id);
    }
    setWorkerNotificationPreview(notification);
  };
  const deleteWorkerNotification = async (notification) => {
    setWorkerNotificationMenuId(null);
    if (!(await confirmDialog({ title: "Delete this notification?", confirmLabel: "Delete", tone: "danger" }))) {
      return;
    }
    const notificationId =
      notification.notificationId || notification.id || `hire-request-${notification.applicationId}`;
    const backendId = notification.notificationBackendId || notification.backendId;
    setWorkerNotificationDeletingId(notificationId);
    try {
      if (backendId) {
        await deleteBackendNotification(backendId);
      }
      rememberDismissedWorkerNotification(notificationId);
      if (
        workerHireRequestPreview?.notificationId === notificationId ||
        workerNotificationPreview?.id === notificationId
      ) {
        setWorkerHireRequestPreview(null);
        setWorkerNotificationPreview(null);
      }
    } catch (error) {
      window.alert(error.message || "Unable to delete notification.");
    } finally {
      setWorkerNotificationDeletingId(null);
    }
  };
  const openStructuredNotificationAction = (notification) => {
    if (!notification?.requiresAction && !notification?.actionType) {
      return false;
    }
    if (notification.id) {
      markNotificationRead(notification.id);
    }
    if (currentUser?.role === "worker" && notification.jobId) {
      openWorkerJobDetail(notification.jobId);
      return true;
    }
    if (currentUser?.role === "household" && notification.jobId) {
      openHouseholdDashboard();
      return true;
    }
    return false;
  };
  const filteredHouseholdWorkerFeedback = useMemo(() => {
    if (!householdFeedbackDateFilter) {
      return householdWorkerFeedback;
    }
    return householdWorkerFeedback.filter((review) => {
      const reviewDate = new Date(review.createdAt || review.date || "");
      if (Number.isNaN(reviewDate.getTime())) {
        return false;
      }
      return localDateKey(reviewDate) === householdFeedbackDateFilter;
    });
  }, [householdFeedbackDateFilter, householdWorkerFeedback]);
  const filteredHouseholdSubmittedReviews = useMemo(() => {
    return householdWrittenReviews.filter((review) => {
      if (householdReviewDateFilter) {
        const reviewDate = new Date(review.createdAt || review.date || "");
        if (Number.isNaN(reviewDate.getTime()) || localDateKey(reviewDate) !== householdReviewDateFilter) {
          return false;
        }
      }
      if (householdReviewRatingFilter) {
        // The backend sends "4.0", the filter "4": compare the star a review
        // shows (its overall rating, rounded), the same way the summary counts.
        return Math.round(reviewScore(review) || 0) === Number(householdReviewRatingFilter);
      }
      return true;
    });
  }, [householdReviewDateFilter, householdReviewRatingFilter, householdWrittenReviews]);
  const filteredWorkerHouseholdFeedback = useMemo(() => {
    if (!workerFeedbackDateFilter) {
      return workerHouseholdReviews;
    }
    return workerHouseholdReviews.filter((review) => {
      const reviewDate = new Date(review.createdAt || review.date || "");
      if (Number.isNaN(reviewDate.getTime())) {
        return false;
      }
      return localDateKey(reviewDate) === workerFeedbackDateFilter;
    });
  }, [workerFeedbackDateFilter, workerHouseholdReviews]);
  const filteredWorkerHouseholdRatings = useMemo(() => {
    if (!workerRatingDateFilter) {
      return workerHouseholdRatings;
    }
    return workerHouseholdRatings.filter((review) => {
      const reviewDate = new Date(review.createdAt || review.date || "");
      if (Number.isNaN(reviewDate.getTime())) {
        return false;
      }
      return localDateKey(reviewDate) === workerRatingDateFilter;
    });
  }, [workerHouseholdRatings, workerRatingDateFilter]);
  const hasSentHouseholdFeedbackForReview = (review) =>
    (currentWorker?.givenFeedback || []).some((feedback) => {
      const sameHousehold =
        (feedback.targetUsername && review.authorUsername && feedback.targetUsername === review.authorUsername) ||
        (feedback.targetName && review.authorName && feedback.targetName === review.authorName);
      const sameJob = !review.jobTitle || !feedback.jobTitle || feedback.jobTitle === review.jobTitle;
      return sameHousehold && sameJob;
    });
  const submitHouseholdFeedbackReply = (event, review) => {
    event.preventDefault();
    const draftKey = review.id || `${review.authorUsername}-${review.createdAt}`;
    const draft = workerHouseholdReplyDrafts[draftKey] || { feedback: "", rating: "5" };
    const feedback = typeof draft === "string" ? draft : draft.feedback;
    const rating = typeof draft === "string" ? "5" : draft.rating;
    handleWorkerFeedbackForReviewSubmit(review, feedback, rating);
    setWorkerHouseholdReplyDrafts((prev) => ({
      ...prev,
      [draftKey]: { feedback: "", rating: "5" },
    }));
  };
  // The backend computes this from both the application and the job status
  // (apps/jobs/statuses.py) so web and mobile show the same words. The
  // branches below only cover records not yet refreshed from the API.
  const getWorkerApplicationDisplayStatus = (job) => {
    if (job.applicationStatusLabel) {
      return job.applicationStatusLabel;
    }
    if (job.status === "Completed" || job.applicationStatus === "Completed") {
      return "Completed";
    }
    if (job.status === "Waiting for Household Confirmation") {
      return "Awaiting confirmation";
    }
    if (job.applicationStatus === "Hired") {
      return "In progress";
    }
    if (job.applicationStatus === "Hire Request") {
      return "Awaiting worker response";
    }
    return "Pending";
  };
  // Options come from the statuses actually present, so the filter can never
  // offer a label the list doesn't use (it used to offer "In Progress").
  const workerApplicationStatusOptions = [
    ...new Set(workerApplications.map((job) => getWorkerApplicationDisplayStatus(job))),
  ];
  const visibleWorkerApplications =
    workerApplicationStatusFilter === "All"
      ? workerApplications
      : workerApplications.filter((job) => getWorkerApplicationDisplayStatus(job) === workerApplicationStatusFilter);
  const selectedWorkerJobPoint = getDistancePoint({
    barangay: selectedJob?.barangay || currentHousehold?.barangay,
    latitude: selectedJob?.latitude ?? currentHousehold?.latitude ?? null,
    longitude: selectedJob?.longitude ?? currentHousehold?.longitude ?? null,
  }, true);
  // The exact pin arrives once the worker applies or is invited. Before that
  // the household still gets the worker's general area (a ~1 km grid-snapped
  // point from the matches), so the map is never blocked on an application.
  const selectedWorkerExactPoint = selectedWorker
    ? getDistancePoint({
        barangay: selectedWorker.barangay,
        latitude: selectedWorker.latitude ?? null,
        longitude: selectedWorker.longitude ?? null,
      }, true)
    : null;
  const selectedWorkerApproximatePoint =
    selectedWorker && !selectedWorkerExactPoint
      ? getDistancePoint({
          barangay: selectedWorker.barangay,
          latitude: selectedWorker.approximateLatitude ?? null,
          longitude: selectedWorker.approximateLongitude ?? null,
        }, true)
      : null;
  const selectedWorkerPoint = selectedWorkerExactPoint || selectedWorkerApproximatePoint;
  const selectedWorkerPointIsApproximate = !selectedWorkerExactPoint && Boolean(selectedWorkerApproximatePoint);
  const selectedWorkerJobLatitude = selectedWorkerJobPoint?.latitude ?? null;
  const selectedWorkerJobLongitude = selectedWorkerJobPoint?.longitude ?? null;
  const selectedWorkerJobLocationLabel = selectedWorkerJobPoint?.boundaryBarangay
    ? `Near ${selectedWorkerJobPoint.boundaryBarangay}, Tayabas City`
    : formatLocation(selectedJob?.barangay, selectedJob?.streetAddress);
  const selectedWorkerLocationLabel = selectedWorkerPoint?.boundaryBarangay
    ? `Near ${selectedWorkerPoint.boundaryBarangay}, Tayabas City`
    : formatLocation(selectedWorker?.barangay, selectedWorker?.streetAddress);
  const selectedWorkerDistanceKm =
    selectedWorker?.distanceKm !== null &&
    selectedWorker?.distanceKm !== undefined &&
    selectedWorker?.distanceKm !== "" &&
    Number.isFinite(Number(selectedWorker.distanceKm))
      ? Number(selectedWorker.distanceKm)
      : null;
  const selectedWorkerRouteLabel =
    selectedWorkerRouteDistanceKm !== null && selectedWorkerRouteDistanceKm !== undefined
      ? formatDistance(selectedWorkerRouteDistanceKm)
      : "";
  const selectedWorkerDistanceLabel =
    selectedWorkerRouteLabel ||
    selectedWorker?.distanceLabel ||
    (selectedWorkerDistanceKm !== null ? formatDistance(selectedWorkerDistanceKm) : "Road distance unavailable");
  const selectedWorkerLocationShared = Boolean(selectedWorkerPoint);
  const selectedWorkerReviews = selectedWorker?.receivedReviews || [];
  const selectedWorkerRatings = selectedWorkerReviews.filter((review) => reviewScore(review) != null);
  const selectedWorkerRatingCounts = [5, 4, 3, 2, 1].map((rating) => ({
    rating,
    count: selectedWorkerRatings.filter((review) => Math.round(reviewScore(review)) === rating).length,
  }));
  const selectedWorkerTotalReviews = selectedWorkerRatings.length;
  const selectedWorkerRatingTotal = selectedWorkerRatings.reduce((total, review) => total + (reviewScore(review) || 0), 0);
  const selectedWorkerAverageRating =
    selectedWorkerTotalReviews > 0 ? selectedWorkerRatingTotal / selectedWorkerTotalReviews : null;
  const selectedWorkerFiveStarRate =
    selectedWorkerTotalReviews > 0
      ? Math.round(
          ((selectedWorkerRatingCounts.find((item) => item.rating === 5)?.count || 0) / selectedWorkerTotalReviews) *
            100,
        )
      : 0;
  // On a job with several hired workers, the one still waiting for this
  // household's review -- the Rate buttons used to always open the first
  // worker, so the others could never be reviewed.
  function getWorkerToReviewForJob(job) {
    return getAssignedWorkerForJob(job, (application) => application.householdCanReview);
  }
  // The worker a hire stands for. The worker list leaves suspended accounts
  // out, but their hire still stands: the dashboard said "No worker hired
  // yet" for it (household dashboard audit, 2026-11-13), so name them from
  // the hire itself.
  function getWorkerForApplication(application) {
    const matchedWorker = registeredWorkers.find((worker) => isSameWorker(worker, application));
    if (matchedWorker) {
      return matchedWorker;
    }
    return {
      id: application.workerId,
      username: application.workerUsername,
      firstName: application.workerName,
      lastName: "",
      verification: application.workerVerification,
      unavailable: application.workerAvailable === false,
      fromHireOnly: true,
    };
  }
  // Every worker hired on a job, each with this household's rating of them
  // and whether one is still owed. A job can hire several workers, and the
  // Completed cards showed only the first.
  function getHiredWorkersForJob(job) {
    if (!job) {
      return [];
    }
    const hired = (job.applications || []).filter((application) =>
      ["Completed", "Hired"].includes(application.status),
    );
    if (hired.length === 0) {
      const worker = getAssignedWorkerForJob(job);
      return worker
        ? [{ key: String(worker.id), worker, review: getHouseholdReviewForJobWorker(job, worker), canReview: Boolean(job.canReview) }]
        : [];
    }
    return hired.map((application) => {
      const worker = getWorkerForApplication(application);
      return {
        key: String(application.id ?? application.workerId),
        worker,
        review: getHouseholdReviewForJobWorker(job, worker),
        // With several hires each carries its own flag; a single hire is
        // the job's own.
        canReview: hired.length > 1 ? Boolean(application.householdCanReview) : Boolean(job.canReview),
      };
    });
  }
  function getAssignedWorkerForJob(job, preferApplication = null) {
    if (!job) {
      return null;
    }
    const applications = job.applications || [];
    const acceptedApplication =
      (preferApplication && applications.find(preferApplication)) ||
      applications.find((application) => ["Completed", "Hired"].includes(application.status)) ||
      null;
    if (acceptedApplication) {
      return getWorkerForApplication(acceptedApplication);
    }
    const matchedWorkerId = (job.matchedWorkerIds || [])[0];
    return registeredWorkers.find((worker) => String(worker.id) === String(matchedWorkerId)) || null;
  }
  function getHouseholdReviewForJobWorker(job, worker) {
    if (!job || !worker) {
      return null;
    }
    const workerNames = [
      worker.username,
      worker.workerUsername,
      getDisplayName(worker.firstName, worker.lastName, worker.username),
    ].filter(Boolean);
    const jobTitles = [job.jobTitle, job.serviceType].filter(Boolean);
    return (
      (currentHousehold?.givenFeedback || []).find((review) => {
        const sameWorker =
          workerNames.includes(review.targetUsername) ||
          workerNames.includes(review.targetName) ||
          workerNames.includes(review.target);
        // Prefer matching by job id -- two different job postings can share
        // the same title/service type (e.g. hiring the same worker for
        // "House Cleaning" twice), and matching by title alone would treat
        // an old review as if it already covered the new job.
        const sameJob = review.jobId
          ? String(review.jobId) === String(job.id)
          : !review.jobTitle || jobTitles.includes(review.jobTitle);
        return sameWorker && sameJob && reviewScore(review) != null;
      }) || null
    );
  }
  // Dashboard = jobs still in motion; My Jobs = finished history. A job
  // moves from one to the other the moment it's Completed or Cancelled --
  // nothing lives in both places.
  const inProcessHouseholdJobs = useMemo(
    () => householdJobs.filter((job) => job.status !== "Completed" && job.status !== "Cancelled"),
    [householdJobs],
  );
  // A completed job still owes a review, so it also surfaces on the Dashboard
  // under "Completed" as a reminder until it's rated -- it doesn't leave My
  // Jobs though: that page is the complete record, rated or not.
  const pendingHouseholdReviewJobs = useMemo(
    () => householdJobs.filter((job) => job.status === "Completed" && job.canReview),
    [householdJobs],
  );
  const historyHouseholdJobs = useMemo(
    () => householdJobs.filter((job) => job.status === "Completed" || job.status === "Cancelled"),
    [householdJobs],
  );
  const historyCompletedJobs = useMemo(
    () => historyHouseholdJobs.filter((job) => job.status === "Completed"),
    [historyHouseholdJobs],
  );
  const historyCancelledJobs = useMemo(
    () => historyHouseholdJobs.filter((job) => job.status === "Cancelled"),
    [historyHouseholdJobs],
  );
  // An estimate at the agreed rates (the backend's: rate x working days x
  // workers); it used to add the bare rates, so a five-day PHP 700-a-day job
  // counted as PHP 700. Hourly jobs have no estimate: their hours aren't kept.
  const householdTotalSpent = useMemo(
    () =>
      historyCompletedJobs.reduce(
        (sum, job) => sum + (job.estimatedValue == null ? 0 : Number(job.estimatedValue) || 0),
        0,
      ),
    [historyCompletedJobs],
  );
  const householdHourlyJobsLeftOut = historyCompletedJobs.filter(
    (job) => job.estimatedValue == null && /hour/i.test(job.rateType || ""),
  ).length;
  // Only ratings the household gave: the automatic 3.5 for a job it didn't
  // rate in time was counted as its own.
  const householdRatingsGiven = useMemo(
    () =>
      householdSubmittedReviews
        .filter((review) => !review.isAutomatic && reviewScore(review) != null)
        .map((review) => reviewScore(review)),
    [householdSubmittedReviews],
  );
  const householdAvgRatingGiven = averageRating(householdRatingsGiven) ?? 0;
  const renderHouseholdStarRatingInput = (labelId) => {
    // Once any metric below is rated, the overall rating is their average
    // and the stars here only show it. They used to stay at the default 5,
    // which was saved beside a 4.5 metric average.
    const metricAverage = getReviewMetricAverage(householdReviewForm);
    const selectedRating = metricAverage ?? Number(householdReviewForm.rating || 0);

    return (
      <div className="household-dashboard-star-rating" id={labelId} role="radiogroup" aria-label="Rate worker">
        {[1, 2, 3, 4, 5].map((ratingValue) => (
          <button
            aria-checked={Math.round(selectedRating) === ratingValue}
            aria-label={`${ratingValue} star${ratingValue > 1 ? "s" : ""}`}
            className={`household-dashboard-star-button ${Math.round(selectedRating) >= ratingValue ? "selected" : ""}`}
            key={ratingValue}
            disabled={metricAverage != null}
            onClick={() => setHouseholdReviewForm((prev) => ({ ...prev, rating: String(ratingValue) }))}
            role="radio"
            type="button"
          />
        ))}
        <span>
          {metricAverage != null
            ? `${metricAverage.toFixed(1)}/5 · average of the metrics below`
            : selectedRating
              ? `${selectedRating}/5`
              : "Tap a star to rate"}
        </span>
      </div>
    );
  };
  // Shared by both places a household reviews a worker (My Jobs job detail and
  // the dashboard job panel) so the same metrics are collected either way.
  const renderHouseholdReviewMetricInputs = () => (
    <div className="mt-4 pt-3 border-top household-metric-ratings">
      <p className="small text-muted mb-3">Rate worker on specific metrics (optional):</p>
      {[
        ["quality_of_work", "Quality of Work"],
        ["punctuality", "Punctuality"],
        ["communication", "Communication"],
        ["professionalism", "Professionalism"],
      ].map(([field, label]) => {
        const selectedValue = Number(householdReviewForm[field] || 0);
        return (
          <div className="household-metric-row" key={field}>
            <label className="form-label mb-0">{label}</label>
            <div className="household-metric-stars" role="radiogroup" aria-label={label}>
              {[1, 2, 3, 4, 5].map((val) => (
                <button
                  key={val}
                  type="button"
                  aria-checked={selectedValue === val}
                  aria-label={`${val} star${val > 1 ? "s" : ""}`}
                  role="radio"
                  className={`household-metric-star-button ${selectedValue >= val ? "selected" : ""}`}
                  onClick={() => setHouseholdReviewForm((prev) => ({ ...prev, [field]: val }))}
                />
              ))}
            </div>
          </div>
        );
      })}
    </div>
  );
  // Dashboard modals. Both act on whichever job the card belongs to, so the
  // job is put into selectedJobId first and the modal reads from selectedJob.
  const openDashboardApplicantsModal = (job) => {
    setSelectedJobId(job.id);
    setSelectedWorkerId(null);
    setDashboardModal({ type: "applicants", jobId: job.id });
  };
  // The workers hired on a finished job, one clickable row each: a row opens
  // that worker's rating, and one already rated shows its score instead.
  const renderHiredWorkerPicks = (job) => {
    const entries = getHiredWorkersForJob(job);
    if (entries.length === 0) {
      return (
        <div className="household-process-worker-row empty">
          <div className="household-process-mini-avatar">?</div>
          <div>
            <span>Worker record unavailable</span>
          </div>
        </div>
      );
    }
    return (
      <ul className="household-process-worker-list">
        {entries.map((entry) => {
          const name = getDisplayName(entry.worker.firstName, entry.worker.lastName, entry.worker.username);
          const score = entry.review ? reviewScore(entry.review) : null;
          return (
            <li key={entry.key}>
              <button
                type="button"
                className={`household-process-worker-pick ${entry.canReview ? "" : "rated"}`}
                disabled={!entry.canReview}
                aria-label={entry.canReview ? `Rate ${name}` : `${name}, already rated`}
                onClick={() => openDashboardRateModal(job, entry.worker)}
              >
                <span className="household-process-mini-avatar">{String(name).slice(0, 2).toUpperCase()}</span>
                <span className="household-process-worker-pick-text">
                  <strong>{name}</strong>
                  <small>{entry.worker.verification || "Verified"}</small>
                </span>
                <span className="household-process-worker-pick-state">
                  {entry.canReview ? "Rate" : score != null ? `★ ${score.toFixed(1)} · Rated` : "Rated"}
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    );
  };
  const openDashboardRateModal = (job, worker) => {
    setSelectedJobId(job.id);
    if (worker) {
      setSelectedWorkerId(worker);
    }
    // Start clean so a previous job's half-filled rating never carries over.
    setHouseholdReviewForm(EMPTY_HOUSEHOLD_REVIEW_FORM);
    setDashboardModal({ type: "rate", jobId: job.id });
  };
  const openDashboardReportModal = (job) => {
    setSelectedJobId(job.id);
    setShowComplaintModal(true);
  };
  const closeDashboardModal = () => setDashboardModal(null);
  // handleHireWorker reads selectedWorker from the render it was created in, so
  // firing it in the same tick as setSelectedWorkerId would hire the previously
  // selected worker. Park the id instead and let the effect below run it once
  // selectedWorker has actually caught up.
  const requestDashboardHire = (worker) => {
    setSelectedWorkerId(worker);
    setPendingHireWorkerId(worker?.id ?? null);
  };
  // What a match card's request button can do for this worker (fourth scan,
  // 2026-11-01). It used to offer "Send a Request" to workers who can't be
  // invited (not verified, already invited) and only then refuse.
  // A household closes out a finished hire (marked done and rated) before it
  // posts another job (2026-11-02).
  const postingStatus = usePostingStatus(view === "household-post-job" && currentUser?.role === "household");
  const postingBlocked = postingStatus?.can_post === false;
  const getMatchInviteState = (worker) => {
    const status = selectedJob ? findJobApplicationForWorker(selectedJob, worker)?.status : "";
    if (status === "Hired" || status === "Completed") return { label: "Hired", disabled: true };
    if (status === "Hire Request") return { label: "Request sent", disabled: true };
    if (status === "Withdrawn") return { label: "Withdrew from this job", disabled: true };
    if (status === "Rejected" || status === "Closed") return { label: "Not available", disabled: true };
    if (String(worker?.verification || "").toLowerCase() !== "verified") {
      return { label: "Not verified yet", disabled: true };
    }
    if (status === "Pending") return { label: "Accept application", disabled: false, applicant: true };
    return { label: "Send a Request to Worker", disabled: false };
  };
  const confirmMatchInvite = async (worker) => {
    const state = getMatchInviteState(worker);
    if (state.disabled || pendingHireWorkerId != null) return;
    const workerName = getDisplayName(worker.firstName, worker.lastName, worker.username);
    const confirmed = await confirmDialog(
      state.applicant
        ? {
            title: `Accept ${workerName}?`,
            message: "They applied, so they will be hired and the job moves to In progress.",
            confirmLabel: "Accept",
          }
        : {
            title: `Send a hire request to ${workerName}?`,
            message: `They will be asked to accept or decline ${selectedJob?.jobTitle || selectedJob?.title || "this job"}.`,
            confirmLabel: "Send request",
          },
    );
    if (confirmed) requestDashboardHire(worker);
  };
  useEffect(() => {
    if (pendingHireWorkerId == null) {
      return;
    }
    if (String(selectedWorker?.id ?? "") !== String(pendingHireWorkerId)) {
      return;
    }
    setPendingHireWorkerId(null);
    setDashboardModal(null);
    handleHireWorker();
  }, [pendingHireWorkerId, selectedWorker?.id]);
  const handleHouseholdProfileEditSubmit = (event) => {
    if (!householdProfileEditing) {
      event.preventDefault();
      setHouseholdProfileNotice(null);
      setHouseholdProfileEditing(true);
      return;
    }
    // Editing ends only once the server took it: a refused save used to
    // close the form with the unsaved values still showing.
    setHouseholdProfileNotice(null);
    Promise.resolve(handleHouseholdProfileSave(event)).then((result) => {
      if (result === false) return; // a save already in flight
      if (result?.ok) {
        setHouseholdProfileEditing(false);
        // The password was for this change only.
        handleHouseholdProfileChange({ target: { name: "currentPassword", value: "" } });
      }
      setHouseholdProfileNotice(result || null);
    });
  };
  // Back out of editing: the saved details come back.
  const cancelHouseholdProfileEdit = () => {
    openHouseholdProfile();
    setHouseholdProfileNotice(null);
    setHouseholdProfileEditing(false);
  };

  return (
    <div className="app-shell">
      {!["home", "login", "register-worker", "register-household"].includes(view) && (
        <MobileDashboardTopbar resetKey={view} />
      )}
      <main>
        {(view === "home" || view === "login") && (
          <HomeView
            dashboardMetrics={dashboardMetrics}
            isAdminPortal={isAdminPortalPath}
            initialShowLogin={view === "login"}
            loginError={loginError}
            loginForm={loginForm}
            onLoginChange={handleLoginChange}
            onLoginSubmit={handleLoginSubmit}
            onOpenForgotPassword={openForgotPassword}
            onOpenHouseholdRegister={openHouseholdRegister}
            onOpenWorkerRegister={openWorkerRegister}
          />
        )}
        {view === "register-worker" && (
          <section className="login-section register-page py-5">
            <div className="container login-page-wrap">
              <div className="login-shell shadow-sm">
                <div className="login-topbar d-flex align-items-center px-3">
                  <span className="badge rounded-pill text-bg-light text-primary me-2">GG</span>
                  <span className="small fw-semibold">GawaGo Community Platform</span>
                </div>
                <div className="register-card mx-auto my-4">
                  <div className="register-card-head">
                    <h2 className="h5 mb-0">Register as Worker</h2>
                  </div>
                  <form className="p-3 p-md-4" onSubmit={handleWorkerRegisterSubmit}>
                    <div className="register-form-intro">
                      <h3>Register as Worker</h3>
                      <p>Set up your worker profile to start applying for jobs near you.</p>
                    </div>
                    <div className="row g-3">
                      <div className="col-12">
                        <div className="register-section-label">Personal Information</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">First Name <RequiredMark filled={hasAnswer(workerForm.firstName)} /></label>
                        <input
                          type="text"
                          name="firstName"
                          className={`form-control${registerErrors?.firstName ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.firstName ? "true" : undefined}
                          aria-describedby={registerErrors?.firstName ? "register-error-firstName" : undefined}
                          placeholder="Juan"
                          value={workerForm.firstName}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.firstName && (
                          <div className="invalid-feedback d-block" id="register-error-firstName">{registerErrors.firstName}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Last Name <RequiredMark filled={hasAnswer(workerForm.lastName)} /></label>
                        <input
                          type="text"
                          name="lastName"
                          className={`form-control${registerErrors?.lastName ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.lastName ? "true" : undefined}
                          aria-describedby={registerErrors?.lastName ? "register-error-lastName" : undefined}
                          placeholder="dela Cruz"
                          value={workerForm.lastName}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.lastName && (
                          <div className="invalid-feedback d-block" id="register-error-lastName">{registerErrors.lastName}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Username <RequiredMark filled={hasAnswer(workerForm.username)} /></label>
                        <input
                          type="text"
                          name="username"
                          className={`form-control${registerErrors?.username ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.username ? "true" : undefined}
                          aria-describedby={registerErrors?.username ? "register-error-username" : undefined}
                          placeholder="juandc"
                          value={workerForm.username}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.username && (
                          <div className="invalid-feedback d-block" id="register-error-username">{registerErrors.username}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Email <RequiredMark filled={hasAnswer(workerForm.email)} /></label>
                        <input
                          type="email"
                          name="email"
                          className={`form-control${registerErrors?.email ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.email ? "true" : undefined}
                          aria-describedby={registerErrors?.email ? "register-error-email" : undefined}
                          placeholder="juan@email.com"
                          value={workerForm.email}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.email && (
                          <div className="invalid-feedback d-block" id="register-error-email">{registerErrors.email}</div>
                        )}
                        <RegisterEmailNote
                          email={workerForm.email}
                          role="worker"
                          status={emailRoleStatus}
                          onStatus={setEmailRoleStatus}
                        />
                      </div>
                      <div className="col-12">
                        <div className="register-section-label">Contact & Location</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Phone Number <RequiredMark filled={hasAnswer(workerForm.phone)} /></label>
                        <div className="input-group">
                          <span className="input-group-text">+63</span>
                          <input
                            type="tel"
                            name="phone"
                            className={`form-control${registerErrors?.phone ? " is-invalid" : ""}`}
                            aria-invalid={registerErrors?.phone ? "true" : undefined}
                            aria-describedby={registerErrors?.phone ? "register-error-phone" : undefined}
                            placeholder="9XXXXXXXXX"
                            inputMode="numeric"
                            maxLength={10}
                            value={workerForm.phone}
                            onChange={handleWorkerChange}
                          />
                        </div>
                        {registerErrors?.phone && (
                          <div className="invalid-feedback d-block" id="register-error-phone">{registerErrors.phone}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Barangay <RequiredMark filled={hasAnswer(workerForm.barangay)} /></label>
                        <select
                          name="barangay"
                          className={`form-select${registerErrors?.barangay ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.barangay ? "true" : undefined}
                          aria-describedby={registerErrors?.barangay ? "register-error-barangay" : undefined}
                          value={workerForm.barangay}
                          onChange={handleWorkerChange}
                        >
                          <option value="">--- Select Barangay ---</option>
                          {renderBarangayOptions()}
                        </select>
                        {registerErrors?.barangay && (
                          <div className="invalid-feedback d-block" id="register-error-barangay">{registerErrors.barangay}</div>
                        )}
                      </div>
                      <div className="col-12">
                        <label className="form-label fw-semibold">Street / House No. <RequiredMark filled={hasAnswer(workerForm.streetAddress)} /></label>
                        <input
                          type="text"
                          name="streetAddress"
                          className={`form-control${registerErrors?.streetAddress ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.streetAddress ? "true" : undefined}
                          aria-describedby={registerErrors?.streetAddress ? "register-error-streetAddress" : undefined}
                          placeholder="e.g. 45 Mabini St."
                          value={workerForm.streetAddress}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.streetAddress && (
                          <div className="invalid-feedback d-block" id="register-error-streetAddress">{registerErrors.streetAddress}</div>
                        )}
                        <p className="form-text mb-0">Location coverage: Tayabas City, Quezon only.</p>
                      </div>
                      <div className="col-12">
                        <WorkerLocationPicker
                          form={workerForm}
                          setForm={setWorkerForm}
                          loadLeafletAssets={loadLeafletAssets}
                          error={workerForm.latitude == null ? registerErrors?.location : ""}
                        />
                      </div>
                      <div className="col-12">
                        <div className="register-section-label">Worker Profile</div>
                      </div>
                      <div className="col-12">
                        <label className="form-label fw-semibold">Bio / About Me</label>
                        <textarea
                          name="bio"
                          className="form-control"
                          rows="3"
                          placeholder="Tell households about yourself and your experience..."
                          value={workerForm.bio}
                          onChange={handleWorkerChange}
                        />
                      </div>
                      <div className="col-md-4">
                        <label className="form-label fw-semibold">Hourly Rate (PHP)</label>
                        <input
                          type="number"
                          min="0"
                          step="0.01"
                          name="hourlyRate"
                          className={`form-control${registerErrors?.hourlyRate ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.hourlyRate ? "true" : undefined}
                          aria-describedby={registerErrors?.hourlyRate ? "register-error-hourlyRate" : undefined}
                          placeholder="0.00"
                          value={workerForm.hourlyRate}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.hourlyRate && (
                          <div className="invalid-feedback d-block" id="register-error-hourlyRate">{registerErrors.hourlyRate}</div>
                        )}
                      </div>
                      <div className="col-md-4">
                        <label className="form-label fw-semibold">Daily Rate (PHP)</label>
                        <input
                          type="number"
                          min="0"
                          step="0.01"
                          name="dailyRate"
                          className={`form-control${registerErrors?.dailyRate ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.dailyRate ? "true" : undefined}
                          aria-describedby={registerErrors?.dailyRate ? "register-error-dailyRate" : undefined}
                          placeholder="0.00"
                          value={workerForm.dailyRate}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.dailyRate && (
                          <div className="invalid-feedback d-block" id="register-error-dailyRate">{registerErrors.dailyRate}</div>
                        )}
                      </div>
                      <div className="col-md-4">
                        <label className="form-label fw-semibold">Years of Experience</label>
                        <input
                          type="number"
                          min="0"
                          max="60"
                          name="yearsExperience"
                          className={`form-control${registerErrors?.yearsExperience ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.yearsExperience ? "true" : undefined}
                          aria-describedby={registerErrors?.yearsExperience ? "register-error-yearsExperience" : undefined}
                          placeholder="0"
                          value={workerForm.yearsExperience}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.yearsExperience && (
                          <div className="invalid-feedback d-block" id="register-error-yearsExperience">{registerErrors.yearsExperience}</div>
                        )}
                      </div>
                      <div className="col-12">
                        <div className="register-section-label">
                          Skills <RequiredMark filled={hasAnswer(workerForm.skills)} />{" "}
                          <span>(choose up to {MAX_WORKER_SKILLS})</span>
                        </div>
                        <div
                          className={`skills-grid${registerErrors?.skills ? " is-invalid" : ""}`}
                          role="group"
                          aria-label="Skills"
                          aria-describedby={registerErrors?.skills ? "register-error-skills" : undefined}
                        >
                          {SIGNUP_SKILLS.map((skill, index) => (
                            <label key={skill} className="form-check">
                              <input
                                type="checkbox"
                                className="form-check-input"
                                name={index === 0 ? "skills" : undefined}
                                checked={workerForm.skills.includes(skill)}
                                onChange={() => toggleSkill(skill)}
                              />
                              <span className="form-check-label">{skill === OTHER_SKILL ? "Other (type it below)" : skill}</span>
                            </label>
                          ))}
                        </div>
                        <p className="form-text mb-0">
                          More skills, like Childcare, Driving or Plumbing, can be added on My Profile after you sign up.
                          Or tick Other and type yours.
                        </p>
                        {registerErrors?.skills && (
                          <div className="invalid-feedback d-block" id="register-error-skills">{registerErrors.skills}</div>
                        )}
                      </div>
                      {workerForm.skills.includes(OTHER_SKILL) && (
                        <div className="col-12">
                          <label className="form-label fw-semibold" htmlFor="register-custom-skill">
                            Your other skill <RequiredMark filled={hasAnswer(workerForm.customSkill)} />
                          </label>
                          <input
                            id="register-custom-skill"
                            type="text"
                            name="customSkill"
                            maxLength={120}
                            className={`form-control${registerErrors?.customSkill ? " is-invalid" : ""}`}
                            aria-invalid={registerErrors?.customSkill ? "true" : undefined}
                            aria-describedby={registerErrors?.customSkill ? "register-error-customSkill" : undefined}
                            placeholder="e.g. Masonry"
                            value={workerForm.customSkill}
                            onChange={handleWorkerChange}
                          />
                          {registerErrors?.customSkill && (
                            <div className="invalid-feedback d-block" id="register-error-customSkill">{registerErrors.customSkill}</div>
                          )}
                        </div>
                      )}
                      <div className="col-12">
                        <div className="register-section-label">Security</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Password <RequiredMark filled={hasAnswer(workerForm.password)} /></label>
                        <input
                          type="password"
                          name="password"
                          className={`form-control${registerErrors?.password ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.password ? "true" : undefined}
                          aria-describedby={registerErrors?.password ? "register-error-password" : undefined}
                          placeholder="••••••••"
                          value={workerForm.password}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.password && (
                          <div className="invalid-feedback d-block" id="register-error-password">{registerErrors.password}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Confirm Password <RequiredMark filled={hasAnswer(workerForm.password)} /></label>
                        <input
                          type="password"
                          name="confirmPassword"
                          className={`form-control${registerErrors?.confirmPassword ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.confirmPassword ? "true" : undefined}
                          aria-describedby={registerErrors?.confirmPassword ? "register-error-confirmPassword" : undefined}
                          placeholder="••••••••"
                          value={workerForm.confirmPassword}
                          onChange={handleWorkerChange}
                        />
                        {registerErrors?.confirmPassword && (
                          <div className="invalid-feedback d-block" id="register-error-confirmPassword">{registerErrors.confirmPassword}</div>
                        )}
                      </div>
                      <div className="col-12">
                        <button
                          type="submit"
                          className="btn btn-primary w-100"
                          disabled={isRoleBlocked(emailRoleStatus, workerForm.email, "worker")}
                        >
                          {" "}
                          Create Worker Account{" "}
                        </button>
                      </div>
                    </div>
                  </form>
                  <div className="login-card-foot text-center p-3">
                    <p className="small mb-0">
                      {" "}
                      Already have an account?{" "}
                      <button type="button" className="btn btn-link btn-sm align-baseline p-0" onClick={openLogin}>
                        Login here
                      </button>
                    </p>
                  </div>
                </div>
              </div>
            </div>
          </section>
        )}
        {view === "register-household" && (
          <section className="login-section register-page py-5">
            <div className="container login-page-wrap">
              <div className="login-shell shadow-sm">
                <div className="login-topbar d-flex align-items-center px-3">
                  <span className="badge rounded-pill text-bg-light text-primary me-2">GG</span>
                  <span className="small fw-semibold">GawaGo Community Platform</span>
                </div>
                <div className="register-card register-card-sm mx-auto my-4">
                  <div className="register-card-head">
                    <h2 className="h5 mb-0">Register as Household</h2>
                  </div>
                  <form className="p-3 p-md-4" onSubmit={handleHouseholdRegisterSubmit}>
                    <div className="register-form-intro">
                      <h3>Register as Household</h3>
                      <p>Create your account to start finding trusted workers near you.</p>
                    </div>
                    <div className="row g-3">
                      <div className="col-12">
                        <div className="register-section-label">Personal Information</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">First Name <RequiredMark filled={hasAnswer(householdForm.firstName)} /></label>
                        <input
                          type="text"
                          name="firstName"
                          className={`form-control${registerErrors?.firstName ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.firstName ? "true" : undefined}
                          aria-describedby={registerErrors?.firstName ? "register-error-firstName" : undefined}
                          placeholder="Juan"
                          value={householdForm.firstName}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.firstName && (
                          <div className="invalid-feedback d-block" id="register-error-firstName">{registerErrors.firstName}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Last Name <RequiredMark filled={hasAnswer(householdForm.lastName)} /></label>
                        <input
                          type="text"
                          name="lastName"
                          className={`form-control${registerErrors?.lastName ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.lastName ? "true" : undefined}
                          aria-describedby={registerErrors?.lastName ? "register-error-lastName" : undefined}
                          placeholder="dela Cruz"
                          value={householdForm.lastName}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.lastName && (
                          <div className="invalid-feedback d-block" id="register-error-lastName">{registerErrors.lastName}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Username <RequiredMark filled={hasAnswer(householdForm.username)} /></label>
                        <input
                          type="text"
                          name="username"
                          className={`form-control${registerErrors?.username ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.username ? "true" : undefined}
                          aria-describedby={registerErrors?.username ? "register-error-username" : undefined}
                          placeholder="juandc"
                          value={householdForm.username}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.username && (
                          <div className="invalid-feedback d-block" id="register-error-username">{registerErrors.username}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Email <RequiredMark filled={hasAnswer(householdForm.email)} /></label>
                        <input
                          type="email"
                          name="email"
                          className={`form-control${registerErrors?.email ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.email ? "true" : undefined}
                          aria-describedby={registerErrors?.email ? "register-error-email" : undefined}
                          placeholder="juan@email.com"
                          value={householdForm.email}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.email && (
                          <div className="invalid-feedback d-block" id="register-error-email">{registerErrors.email}</div>
                        )}
                        <RegisterEmailNote
                          email={householdForm.email}
                          role="household"
                          status={emailRoleStatus}
                          onStatus={setEmailRoleStatus}
                        />
                      </div>
                      <div className="col-12">
                        <div className="register-section-label">Contact & Location</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Phone Number <RequiredMark filled={hasAnswer(householdForm.phone)} /></label>
                        <div className="input-group">
                          <span className="input-group-text">+63</span>
                          <input
                            type="tel"
                            name="phone"
                            className={`form-control${registerErrors?.phone ? " is-invalid" : ""}`}
                            aria-invalid={registerErrors?.phone ? "true" : undefined}
                            aria-describedby={registerErrors?.phone ? "register-error-phone" : undefined}
                            placeholder="9XXXXXXXXX"
                            inputMode="numeric"
                            maxLength={10}
                            value={householdForm.phone}
                            onChange={handleHouseholdChange}
                          />
                        </div>
                        {registerErrors?.phone && (
                          <div className="invalid-feedback d-block" id="register-error-phone">{registerErrors.phone}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Barangay <RequiredMark filled={hasAnswer(householdForm.barangay)} /></label>
                        <select
                          name="barangay"
                          className={`form-select${registerErrors?.barangay ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.barangay ? "true" : undefined}
                          aria-describedby={registerErrors?.barangay ? "register-error-barangay" : undefined}
                          value={householdForm.barangay}
                          onChange={handleHouseholdChange}
                        >
                          <option value="">--- Select Barangay ---</option>
                          {renderBarangayOptions()}
                        </select>
                        {registerErrors?.barangay && (
                          <div className="invalid-feedback d-block" id="register-error-barangay">{registerErrors.barangay}</div>
                        )}
                      </div>
                      <div className="col-12">
                        <label className="form-label fw-semibold">Street / House No. <RequiredMark filled={hasAnswer(householdForm.streetAddress)} /></label>
                        <input
                          type="text"
                          name="streetAddress"
                          className={`form-control${registerErrors?.streetAddress ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.streetAddress ? "true" : undefined}
                          aria-describedby={registerErrors?.streetAddress ? "register-error-streetAddress" : undefined}
                          placeholder="e.g. 45 Mabini St."
                          value={householdForm.streetAddress}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.streetAddress && (
                          <div className="invalid-feedback d-block" id="register-error-streetAddress">{registerErrors.streetAddress}</div>
                        )}
                        <p className="form-text mb-0">Location coverage: Tayabas City, Quezon only.</p>
                      </div>
                      <div className="col-12">
                        <div className="register-section-label">Security</div>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Password <RequiredMark filled={hasAnswer(householdForm.password)} /></label>
                        <input
                          type="password"
                          name="password"
                          className={`form-control${registerErrors?.password ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.password ? "true" : undefined}
                          aria-describedby={registerErrors?.password ? "register-error-password" : undefined}
                          placeholder="••••••••"
                          value={householdForm.password}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.password && (
                          <div className="invalid-feedback d-block" id="register-error-password">{registerErrors.password}</div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold">Confirm Password <RequiredMark filled={hasAnswer(householdForm.password)} /></label>
                        <input
                          type="password"
                          name="confirmPassword"
                          className={`form-control${registerErrors?.confirmPassword ? " is-invalid" : ""}`}
                          aria-invalid={registerErrors?.confirmPassword ? "true" : undefined}
                          aria-describedby={registerErrors?.confirmPassword ? "register-error-confirmPassword" : undefined}
                          placeholder="••••••••"
                          value={householdForm.confirmPassword}
                          onChange={handleHouseholdChange}
                        />
                        {registerErrors?.confirmPassword && (
                          <div className="invalid-feedback d-block" id="register-error-confirmPassword">{registerErrors.confirmPassword}</div>
                        )}
                      </div>
                      <div className="col-12">
                        <button
                          type="submit"
                          className="btn btn-primary w-100"
                          disabled={isRoleBlocked(emailRoleStatus, householdForm.email, "household")}
                        >
                          {" "}
                          Create Household Account{" "}
                        </button>
                      </div>
                    </div>
                  </form>
                  <div className="login-card-foot text-center p-3">
                    <p className="small mb-0">
                      {" "}
                      Already have an account?{" "}
                      <button type="button" className="btn btn-link btn-sm align-baseline p-0" onClick={openLogin}>
                        Login here
                      </button>
                    </p>
                  </div>
                </div>
              </div>
            </div>
          </section>
        )}
        {view === "worker-dashboard" && (
          <section className="worker-dashboard worker-dashboard-home">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item active">{navIcon("dashboard")}
                    <span>Dashboard</span></button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                    {workerApplicationUnreadCount > 0 && (
                      <span className="nav-count-badge">{workerApplicationUnreadCount}</span>
                    )}
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="worker-dashboard-welcome-strip">
                  Welcome, {currentUser?.displayName || "Worker"}
                </div>

                <div className="worker-dashboard-stats">
                  <div className="metric-card">
                    <p className="metric-label mb-1">Open Jobs</p>
                    <p className="metric-value mb-0">{workerVisibleJobs.filter((job) => job.canApply).length}</p>
                  </div>
                  <div className="metric-card">
                    <p className="metric-label mb-1">Skill Matches</p>
                    <p className="metric-value mb-0">{workerMatchedJobs.filter((job) => job.canApply).length}</p>
                  </div>
                  <div className="metric-card">
                    <p className="metric-label mb-1">Your Rating</p>
                    {Number.isFinite(Number(currentWorker?.rating)) ? (
                      <p className="metric-value mb-0">
                        {currentWorker.rating} <span className="worker-rating-star" aria-hidden="true">&#9733;</span>
                      </p>
                    ) : (
                      <p className="metric-value worker-rating-value mb-0">No ratings yet</p>
                    )}
                  </div>
                  <div className="metric-card">
                    <p className="metric-label mb-1">Verification</p>
                    <span
                      className={`badge ${currentWorker?.verification === "Verified" ? "text-bg-success" : "text-bg-warning"}`}
                    >
                      {currentWorker?.verification || "Pending"}
                    </span>
                  </div>
                </div>

                <section className={`worker-market-panel ${workerMarketExpanded ? "is-expanded" : ""}`}>
                  <div className="worker-market-head">
                    <h2>Job Market Overview</h2>
                    <input
                      className="form-control worker-market-search"
                      type="search"
                      placeholder="Search work category..."
                      value={workerMarketSearch}
                      onChange={(event) => setWorkerMarketSearch(event.target.value)}
                    />
                  </div>
                  <div className="worker-market-grid">
                    {workerMarketList.categories.length > 0 ? (
                      workerMarketList.categories.map((category) => (
                      <article
                        className={`worker-market-card ${category.matchesWorkerSkills ? "worker-market-card-match" : ""} ${
                          category.folded ? "worker-market-card-folded" : ""
                        }`}
                        key={category.serviceType}
                      >
                        <div>
                          <h3>{category.serviceType}</h3>
                          <p>
                            {category.openJobs} open {category.openJobs === 1 ? "job" : "jobs"}
                          </p>
                        </div>
                        <div className="worker-market-card-actions">
                          <span className={`badge ${category.matchesWorkerSkills ? "worker-skill-match" : "worker-skill-neutral"}`}>
                            {category.matchesWorkerSkills ? "Matches your skills" : "Does not match skills"}
                          </span>
                          <button
                            className="btn btn-outline-secondary btn-sm"
                            type="button"
                            onClick={() => openWorkerFindJobsForCategory(category.serviceType)}
                          >
                            View All
                          </button>
                        </div>
                      </article>
                      ))
                    ) : (
                      <article className="worker-market-card worker-market-empty">
                        <div>
                          <h3>No categories found</h3>
                          <p>Try searching another work category.</p>
                        </div>
                      </article>
                    )}
                  </div>
                  {workerMarketList.foldedCount > 0 && (
                    <button
                      className="worker-market-toggle"
                      type="button"
                      aria-expanded={workerMarketExpanded}
                      onClick={() => setWorkerMarketExpanded((expanded) => !expanded)}
                    >
                      {workerMarketExpanded
                        ? "Show fewer categories"
                        : `Show ${workerMarketList.foldedCount} more ${
                            workerMarketList.foldedCount === 1 ? "category" : "categories"
                          }`}
                    </button>
                  )}
                </section>
              </div>
            </div>
          </section>
        )}
        {view === "worker-find-jobs" && (
          <section className="worker-dashboard">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item active">{navIcon("search")}
                    <span>Find Jobs</span></button>
                  <button className="worker-nav-item" onClick={openWorkerProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                {aiModeActive && !aiRecommendationsLoading ? (
                  <div className="worker-topbar d-flex justify-content-between align-items-center flex-wrap gap-2">
                    <h1 className="h4 mb-0">
                      {" "}
                      Smart Matched Jobs{" "}
                      <span className="badge text-bg-primary">{(aiRecommendedJobs || []).length}</span>
                    </h1>
                    <button className="btn btn-outline-secondary btn-sm" type="button" onClick={exitAiJobRecommendations}>
                      Back to Browsing
                    </button>
                  </div>
                ) : (
                  <div className="worker-ai-hero">
                    <div className="worker-ai-hero-decor worker-ai-hero-decor-1" />
                    <div className="worker-ai-hero-decor worker-ai-hero-decor-2" />
                    <div className="worker-ai-hero-inner">
                      <div className="worker-ai-hero-top">
                        <div className="worker-ai-hero-left">
                          <div className="worker-ai-hero-eyebrow">FIND JOBS</div>
                          <h1 className="worker-ai-hero-title">Let Smart Matching find your next job</h1>
                          <p className="worker-ai-hero-desc">
                            Smart Matching ranks open jobs near you by your skills, distance, rating, rate fit, certificates and work history, so you spend less time scrolling and more time earning.
                          </p>
                        </div>
                        <div className="worker-ai-hero-stat">
                          {(() => {
                            // Applied and held-from jobs stay listed, but only the ones
                            // the worker can still apply to count as open to them.
                            const openToApply = filteredWorkerVisibleJobs.filter((job) => job.canApply).length;
                            const applied = filteredWorkerVisibleJobs.filter((job) => job.applicationStatus === "Pending").length;
                            return (
                              <>
                                <div className="worker-ai-hero-stat-num">{openToApply}</div>
                                <div className="worker-ai-hero-stat-label">
                                  {openToApply === 1 ? "job you can apply to" : "jobs you can apply to"}
                                  {applied > 0 && <span className="worker-ai-hero-stat-sub">{applied} already applied</span>}
                                </div>
                              </>
                            );
                          })()}
                        </div>
                      </div>
                      {aiRecommendationsLoading ? (
                        <div className="worker-ai-scan-wrap">
                          <div className="worker-ai-scan-stage">
                            {scatterTags.map((tag) => (
                              <span
                                key={tag.id}
                                className="worker-ai-scan-tag"
                                style={{
                                  left: `${tag.left}%`,
                                  top: `${tag.top}%`,
                                  transform: `rotate(${tag.rotate}deg)`,
                                }}
                              >
                                {tag.label}
                              </span>
                            ))}
                          </div>
                          <p className="worker-ai-scan-status">{AI_SCAN_STATUS_PHASES[scatterStatusIndex]}</p>
                        </div>
                      ) : (
                        <div className="worker-ai-hero-bottom">
                          <button className="worker-ai-find-btn" type="button" onClick={runAiJobRecommendations}>
                            <span className="worker-ai-find-btn-icon">✨</span>
                            Find Jobs for Me
                          </button>
                          <span className="worker-ai-manual-link">or browse manually below</span>
                        </div>
                      )}
                    </div>
                  </div>
                )}
                {!aiModeActive && (
                  <div className="jobs-filter-panel mt-3">
                    <div className="row g-2 align-items-end">
                      <div className="col-md-5">
                        <label className="form-label fw-semibold mb-1">Filter by Job Type</label>
                        <select
                          className="form-select"
                          value={workerJobTypeFilter}
                          onChange={(event) => setWorkerJobTypeFilter(event.target.value)}
                        >
                          <option>All Types</option>
                          {workerMarketCategories.map((category) => (
                            <option key={category.serviceType}>{category.serviceType}</option>
                          ))}
                        </select>
                      </div>
                      <div className="col-md-5">
                        <label className="form-label fw-semibold mb-1">Barangay</label>
                        <input
                          className="form-control"
                          placeholder="e.g. Lita"
                          value={workerBarangayFilter}
                          onChange={(event) => setWorkerBarangayFilter(event.target.value)}
                        />
                      </div>
                      <div className="col-md-2">
                        {/* Filters apply as you type; this resets them. A
                            "Filter" button here used to do nothing at all. */}
                        <button
                          className="btn btn-outline-secondary w-100"
                          type="button"
                          disabled={workerJobTypeFilter === "All Types" && !workerBarangayFilter.trim()}
                          onClick={() => {
                            setWorkerJobTypeFilter("All Types");
                            setWorkerBarangayFilter("");
                          }}
                        >
                          Clear
                        </button>
                      </div>
                    </div>
                  </div>
                )}
                {aiModeActive && !aiRecommendationsLoading ? (
                  <p className="small worker-skill-hint fw-semibold mt-3 mb-2">
                    Ranked for you by Smart Matching: skill fit, distance, rating, rate fit, certificates and work history. Higher score = better fit.
                  </p>
                ) : !aiModeActive ? (
                  <div className="worker-find-jobs-viewbar mt-3 mb-2">
                    <p className="small worker-skill-hint fw-semibold mb-0">
                      {workerFindJobsView === "map"
                        ? "Every open job is pinned, near or far, until you pick a search radius. Match and Non-match show or hide jobs by your skills. Tap a pin to see who's hiring."
                        : "Green labels match your skills. Neutral labels are other available jobs."}
                    </p>
                    <div className="worker-find-jobs-toggle" role="group" aria-label="Job view">
                      {[
                        ["list", "List View"],
                        ["map", "Map View"],
                      ].map(([value, label]) => (
                        <button
                          key={value}
                          type="button"
                          className={workerFindJobsView === value ? "active" : ""}
                          aria-pressed={workerFindJobsView === value}
                          onClick={() => setWorkerFindJobsView(value)}
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </div>
                ) : null}
                {aiModeActive && !aiRecommendationsLoading && aiRecommendationsError && (
                  <div className="alert alert-warning py-2 small mb-2">{aiRecommendationsError}</div>
                )}
                {!aiModeActive && !aiRecommendationsLoading && workerFindJobsView === "map" && (
                  <WorkerJobsMap
                    jobs={filteredWorkerVisibleJobs}
                    worker={currentWorker}
                    getDistanceLabel={getWorkerJobDistanceLabel}
                    onViewDetails={openWorkerJobDetail}
                    onApply={handleApplyToJob}
                  />
                )}
                {!aiRecommendationsLoading && (aiModeActive || workerFindJobsView === "list") && (
                <div className="row g-3">
                  {(aiModeActive ? aiRecommendedJobs || [] : filteredWorkerVisibleJobs).length > 0 ? (
                    (aiModeActive ? aiRecommendedJobs : filteredWorkerVisibleJobs).map((job) => (
                      <div className="col-lg-6" key={job.id}>
                        <article className="worker-jobcard">
                          <div className="worker-jobcard-head">
                            <div className="worker-jobcard-head-top">
                              {job.householdVerificationStatus === "verified" ? (
                                <span className="worker-jobcard-verified">✓ Verified</span>
                              ) : (
                                <span />
                              )}
                              {aiModeActive ? (
                                <span className="worker-jobcard-pill is-match">
                                  {Math.round((job.aiScore || 0) * 100)}% match
                                </span>
                              ) : (
                                <span
                                  className={`worker-jobcard-pill ${job.matchesSkill ? "is-match" : "is-other"}`}
                                >
                                  {job.matchesSkill ? "Matches Skills" : "Other Job"}
                                </span>
                              )}
                            </div>
                            <div className="worker-jobcard-monogram">
                              {getHouseholdInitials(job.householdName)}
                            </div>
                            <div className="worker-jobcard-household">{job.householdName}</div>
                          </div>
                          <div className="worker-jobcard-body">
                            <div className="worker-jobcard-title-row">
                              <h2 className="worker-jobcard-title">{job.jobTitle || job.serviceType}</h2>
                              <p className="worker-jobcard-rate">
                                <strong>{formatCurrency(job.offeredRate)}</strong>
                                <span> / {rateUnit(job.rateType)}</span>
                              </p>
                            </div>
                            <p className="worker-jobcard-location">
                              {formatLocation(job.barangay, job.streetAddress)}
                            </p>
                            {/* One line for when and how far: the start date
                                used to show here and again in the period
                                line below it. */}
                            <p className="worker-jobcard-when">
                              <span aria-hidden="true">🗓</span>
                              <span>
                                {!job.jobStartDate && !job.jobEndDate
                                  ? "Schedule not set"
                                  : `${formatJobDate(job.jobStartDate) || "Start not set"}${
                                      job.jobEndDate && job.jobEndDate !== job.jobStartDate
                                        ? ` to ${formatJobDate(job.jobEndDate)}`
                                        : ""
                                    }`}
                                {workingDaysText(job.jobStartDate, job.jobEndDate, job.estimatedWorkingDays)
                                  ? ` (${workingDaysText(job.jobStartDate, job.jobEndDate, job.estimatedWorkingDays)})`
                                  : ""}
                              </span>
                              {getWorkerJobDistanceLabel(job) && (
                                <span className="worker-jobcard-distance">
                                  · {getWorkerJobDistanceLabel(job)}
                                </span>
                              )}
                            </p>
                            {aiModeActive && renderAiMatchBreakdown(job)}
                            <div className="worker-jobcard-chips">
                              {job.serviceType && (
                                <span
                                  className={`worker-jobcard-chip ${
                                    job.matchesSkill || job.aiExactSkillMatch ? "is-match" : ""
                                  }`}
                                >
                                  {job.serviceType}
                                </span>
                              )}
                              {job.scheduleType && (
                                <span className="worker-jobcard-chip">
                                  {formatScheduleLabel(job.scheduleType)}
                                </span>
                              )}
                              {/* A job needing several workers says how many
                                  are still wanted. */}
                              {getWorkersNeeded(job) > 1 && (
                                <span className="worker-jobcard-chip">
                                  {Math.max(getWorkersNeeded(job) - getHiredWorkerCount(job), 0)} of{" "}
                                  {getWorkersNeeded(job)} spots open
                                </span>
                              )}
                            </div>
                            <div className="worker-jobcard-actions">
                              <button
                                className="worker-jobcard-btn is-ghost"
                                type="button"
                                onClick={() => openWorkerJobDetail(job.id)}
                              >
                                View Details
                              </button>
                              <button
                                className="worker-jobcard-btn is-primary"
                                type="button"
                                disabled={!job.canApply}
                                onClick={() => handleApplyToJob(job.id)}
                              >
                                {job.canApply ? "Apply Now" : job.applyBlockedReason ? "Not available" : "Applied"}
                              </button>
                            </div>
                            {job.applyBlockedReason ? (
                              <p className="job-blocked-note">
                                <span><strong>{job.applyBlockedTitle || "You can't apply right now."}</strong> {job.applyBlockedReason}</span>
                              </p>
                            ) : (
                              !job.canApply &&
                              !job.applicationStatus && (
                                <p className="worker-jobcard-note">
                                  Applications are unavailable for this job right now.
                                </p>
                              )
                            )}
                          </div>
                        </article>
                      </div>
                    ))
                  ) : aiModeActive && aiRecommendationsError ? null : (
                    // A failed load already shows its warning above; an empty
                    // card under it would blame the radius for an error.
                    <div className="col-12">
                      <div className="profile-card">
                        <div className="p-4 text-center text-muted">
                          {" "}
                          {aiModeActive
                            ? aiEmptyMessage ||
                              "No job that fits your skills is within the distance its household set. Each household chooses how far away its workers can be. Jobs farther off still show when you go back to browsing, and you can apply to them there."
                            : workerJobTypeFilter === "All Types" && !workerBarangayFilter.trim()
                              ? "There are no household job posts available right now."
                              : "No jobs match these filters. Try another job type or barangay."}{" "}
                        </div>
                      </div>
                    </div>
                  )}
                </div>
                )}
              </div>
            </div>
          </section>
        )}

        {view === "worker-profile" && workerProfilePanel === "feedback" && (
          <section className="worker-dashboard household-feedback-all-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item active" onClick={() => setWorkerProfilePanel("profile")}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="household-feedback-all-container">
                  <section className="household-feedback-hero">
                    <div>
                      <h1>All Feedback & Ratings by Households</h1>
                      <p>Household ratings and comments about your completed services.</p>
                    </div>
                    <button
                      className="btn btn-outline-secondary btn-sm"
                      type="button"
                      onClick={() => setWorkerProfilePanel("profile")}
                    >
                      Back
                    </button>
                  </section>

                  <section className="household-feedback-list-panel" aria-label="All household feedback and ratings">
                    <div className="household-feedback-filter">
                      <label className="form-label mb-0" htmlFor="worker-feedback-date">
                        Filter Date
                      </label>
                      <input
                        id="worker-feedback-date"
                        type="date"
                        className="form-control"
                        value={workerFeedbackDateFilter}
                        onChange={(event) => setWorkerFeedbackDateFilter(event.target.value)}
                      />
                      {workerFeedbackDateFilter && (
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => setWorkerFeedbackDateFilter("")}
                        >
                          Clear
                        </button>
                      )}
                    </div>

                    <div className="household-feedback-list">
                      {filteredWorkerHouseholdFeedback.length > 0 ? (
                        filteredWorkerHouseholdFeedback.map((review, index) => {
                          const authorName = review.authorName || review.author || "Household";
                          const initial = authorName.slice(0, 1).toUpperCase() || "H";
                          const draftKey = review.id || `${review.authorUsername}-${review.createdAt}`;
                          const replySent = hasSentHouseholdFeedbackForReview(review);
                          return (
                            <article className="household-feedback-item" key={review.id || `${review.createdAt}-${index}`}>
                              <div className="household-feedback-avatar">{initial}</div>
                              <div className="household-feedback-copy">
                                <div className="household-review-title-row">
                                  <h2>{authorName}</h2>
                                  {review.overallRating != null && <strong>{Number(review.overallRating).toFixed(1)}/5</strong>}
                                  {review.rating != null && review.overallRating == null && <strong>{Number(review.rating).toFixed(1)}/5</strong>}
                                </div>
                                {(review.qualityOfWork || review.punctuality || review.communication || review.professionalism) && (
                                  <div style={{ fontSize: "0.9em", marginBottom: "0.5rem" }}>
                                    <div style={{ display: "flex", gap: "1rem", flexWrap: "wrap", marginBottom: "0.25rem" }}>
                                      {review.qualityOfWork && <span>Quality: <strong>{review.qualityOfWork}⭐</strong></span>}
                                      {review.punctuality && <span>Punctuality: <strong>{review.punctuality}⭐</strong></span>}
                                    </div>
                                    <div style={{ display: "flex", gap: "1rem", flexWrap: "wrap" }}>
                                      {review.communication && <span>Communication: <strong>{review.communication}⭐</strong></span>}
                                      {review.professionalism && <span>Professionalism: <strong>{review.professionalism}⭐</strong></span>}
                                    </div>
                                  </div>
                                )}
                                <p>{review.feedback || review.comment || "No comment provided."}</p>
                                <small>{formatDateTime(review.createdAt || review.date)}</small>
                                {replySent ? (
                                  <p className="small text-muted mb-0 mt-2">Anonymous feedback already sent to household.</p>
                                ) : (
                                  <form
                                    className="d-grid gap-2 mt-3"
                                    onSubmit={(event) => submitHouseholdFeedbackReply(event, review)}
                                  >
                                    <label className="form-label fw-semibold mb-0" htmlFor={`worker-rating-${draftKey}`}>
                                      Rate household
                                    </label>
                                    <select
                                      className="form-select"
                                      id={`worker-rating-${draftKey}`}
                                      value={
                                        typeof workerHouseholdReplyDrafts[draftKey] === "object"
                                          ? workerHouseholdReplyDrafts[draftKey]?.rating || "5"
                                          : "5"
                                      }
                                      onChange={(event) =>
                                        setWorkerHouseholdReplyDrafts((prev) => ({
                                          ...prev,
                                          [draftKey]: {
                                            ...(typeof prev[draftKey] === "object" ? prev[draftKey] : { feedback: prev[draftKey] || "" }),
                                            rating: event.target.value,
                                          },
                                        }))
                                      }
                                    >
                                      <option value="5">5 stars</option>
                                      <option value="4">4 stars</option>
                                      <option value="3">3 stars</option>
                                      <option value="2">2 stars</option>
                                      <option value="1">1 star</option>
                                    </select>
                                    <label className="form-label fw-semibold mb-0" htmlFor={`worker-reply-${draftKey}`}>
                                      Send feedback to household
                                    </label>
                                    <textarea
                                      className="form-control"
                                      id={`worker-reply-${draftKey}`}
                                      rows="3"
                                      placeholder="Write feedback for the household..."
                                      value={
                                        typeof workerHouseholdReplyDrafts[draftKey] === "object"
                                          ? workerHouseholdReplyDrafts[draftKey]?.feedback || ""
                                          : workerHouseholdReplyDrafts[draftKey] || ""
                                      }
                                      onChange={(event) =>
                                        setWorkerHouseholdReplyDrafts((prev) => ({
                                          ...prev,
                                          [draftKey]: {
                                            ...(typeof prev[draftKey] === "object" ? prev[draftKey] : { rating: "5" }),
                                            feedback: event.target.value,
                                          },
                                        }))
                                      }
                                    />
                                    <button className="btn btn-primary btn-sm justify-self-start" type="submit">
                                      Send Feedback
                                    </button>
                                  </form>
                                )}
                              </div>
                            </article>
                          );
                        })
                      ) : (
                        <article className="household-feedback-empty">
                          <h2>No feedback or ratings found</h2>
                          <p>
                            {workerFeedbackDateFilter
                              ? "No household feedback or ratings match the selected date."
                              : "No household feedback or ratings have been submitted for this worker yet."}
                          </p>
                        </article>
                      )}
                    </div>
                  </section>
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "worker-profile" && workerProfilePanel === "ratings" && (
          <section className="worker-dashboard household-feedback-all-page household-reviews-all-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item active" onClick={() => setWorkerProfilePanel("profile")}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="household-feedback-all-container">
                  <section className="household-feedback-hero">
                    <div>
                      <h1>All Ratings by Households</h1>
                      <p>Rating history from households after completed jobs.</p>
                    </div>
                    <button
                      className="btn btn-outline-secondary btn-sm"
                      type="button"
                      onClick={() => setWorkerProfilePanel("profile")}
                    >
                      Back
                    </button>
                  </section>

                  <section className="household-feedback-list-panel" aria-label="All household ratings">
                    <div className="household-feedback-filter">
                      <label className="form-label mb-0" htmlFor="worker-rating-date">
                        Filter Date
                      </label>
                      <input
                        id="worker-rating-date"
                        type="date"
                        className="form-control"
                        value={workerRatingDateFilter}
                        onChange={(event) => setWorkerRatingDateFilter(event.target.value)}
                      />
                      {workerRatingDateFilter && (
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => setWorkerRatingDateFilter("")}
                        >
                          Clear
                        </button>
                      )}
                    </div>

                    <div className="household-feedback-list">
                      {filteredWorkerHouseholdRatings.length > 0 ? (
                        filteredWorkerHouseholdRatings.map((review, index) => {
                          const authorName = review.authorName || review.author || "Household";
                          const initial = authorName.slice(0, 1).toUpperCase() || "H";
                          return (
                            <article className="household-feedback-item" key={review.id || `${review.createdAt}-${index}`}>
                              <div className="household-feedback-avatar">{initial}</div>
                              <div className="household-feedback-copy">
                                <div className="household-review-title-row">
                                  <h2>{authorName}</h2>
                                  <strong>{reviewScore(review) != null ? `${reviewScore(review).toFixed(1)}/5` : "No rating"}</strong>
                                </div>
                                <p>{review.feedback || review.comment || "No comment provided."}</p>
                                <small>{formatDateTime(review.createdAt || review.date)}</small>
                                <details className="household-feedback-more">
                                  <summary>View more</summary>
                                  <p>This rating came from a household after a completed service.</p>
                                </details>
                              </div>
                            </article>
                          );
                        })
                      ) : (
                        <article className="household-feedback-empty">
                          <h2>No ratings found</h2>
                          <p>
                            {workerRatingDateFilter
                              ? "No household ratings match the selected date."
                              : "No household ratings have been submitted for this worker yet."}
                          </p>
                        </article>
                      )}
                    </div>
                  </section>
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "worker-profile" && workerProfilePanel === "profile" && (
          <section className="worker-dashboard profile-page household-profile-page worker-profile-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item active">{navIcon("profile")}
                    <span>My Profile</span></button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <ProfileTabs
                  label="Profile sections"
                  idPrefix="worker-profile"
                  value={workerProfileTab}
                  onChange={setWorkerProfileTab}
                  tabs={[
                    { id: "profile", label: "Profile" },
                    { id: "portfolio", label: "Skills & Portfolio" },
                    { id: "password", label: "Password" },
                  ]}
                />
                {workerProfileTab === "profile" && (
                <div role="tabpanel" id="worker-profile-panel-profile" aria-labelledby="worker-profile-tab-profile">
                <div className="row g-3">
                  <div className="col-lg-4">
                    <div className="profile-card">
                      <div className="profile-card-head">My Profile</div>
                      <div className="p-4 text-center">
                        {showWorkerPhoto ? (
                          <button
                            className="profile-photo-preview-trigger"
                            type="button"
                            onClick={() => setWorkerPhotoModalOpen(true)}
                            aria-label="View profile photo"
                          >
                            <img
                              src={workerMiniPhoto}
                              alt="Worker profile"
                              className="profile-photo-large mb-2"
                              onError={() => setBrokenWorkerPhoto(workerMiniPhoto)}
                            />
                          </button>
                        ) : (
                          <div className="profile-avatar mb-2">
                            {(workerProfileForm.firstName || "W").slice(0, 1).toUpperCase()}
                          </div>
                        )}
                        <h2 className="h5 mb-1">
                          {getDisplayName(
                            workerProfileForm.firstName,
                            workerProfileForm.lastName,
                            workerProfileForm.username,
                          )}
                        </h2>
                        <p className="text-muted mb-2">@{workerProfileForm.username || "worker"}</p>
                        <span className="badge text-bg-primary">Worker</span>
                      </div>
                      <div className="px-4 pb-4">
                        <p className="mb-1 small">
                          <strong>Barangay:</strong> {workerProfileForm.barangay || "Not set"}
                        </p>
                        <p className="mb-1 small">
                          <strong>Phone:</strong> {workerProfileForm.phone ? `+63 ${workerProfileForm.phone}` : "Not set"}
                        </p>
                        <p className="mb-2 small">
                          <strong>Email:</strong> {workerProfileForm.email || "Not set"}
                        </p>
                        <hr className="my-2" />
                        <p className="mb-1 small">
                          <strong>Verification:</strong>
                          <span
                            className={`badge ${
                              workerVerificationLabel === "Verified"
                                ? "text-bg-success"
                                : workerVerificationLabel === "Rejected"
                                  ? "text-bg-danger"
                                  : "text-bg-warning"
                            }`}
                          >
                            {workerVerificationLabel}
                          </span>
                        </p>
                        <p className="mb-1 small">
                          <strong>Rating:</strong> {currentWorker?.rating || "No ratings yet"}
                        </p>
                        <p className="mb-1 small">
                          <strong>Jobs Done:</strong> {currentWorker?.completedJobs ?? 0}
                        </p>
                        <p className="mb-1 small">
                          <strong>Hourly Rate:</strong> {formatWorkerRate(workerProfileForm.hourlyRate)}
                        </p>
                        <p className="mb-2 small">
                          <strong>Daily Rate:</strong> {formatWorkerRate(workerProfileForm.dailyRate)}
                        </p>
                        <div className="d-flex gap-1 flex-wrap">
                          {(workerProfileForm.skills || []).length === 0 ? (
                            <span className="badge text-bg-secondary">No skills selected yet</span>
                          ) : (
                            workerProfileForm.skills.map((skill) => (
                              <span key={skill} className="badge text-bg-primary">
                                {skill}
                              </span>
                            ))
                          )}
                        </div>
                      </div>
                    </div>
                  </div>
                  <div className="col-lg-8">
                    <div className="profile-card">
                      <div className="profile-card-head">
                        <span>Edit Profile Information</span>
                      </div>
                      <form className="p-3" onSubmit={submitWorkerProfileForm} noValidate>
                        <fieldset disabled={!workerProfileEditing} className="worker-profile-edit-fieldset">
                          <h3 className="h6 fw-bold mb-2">Profile Photo</h3>
                          <div className="mb-3">
                            <input
                              type="file"
                              className="form-control"
                              name="profilePhoto"
                              accept="image/*"
                              onChange={handleWorkerProfileChange}
                            />
                            <p className="form-text mb-0">Accepted: JPG, PNG. Clear face photo recommended.</p>
                          </div>
                          <h3 className="h6 fw-bold mb-2">Personal Information</h3>
                          <div className="row g-2 mb-3">
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-first-name">
                                First Name
                              </label>
                              <input
                                id="worker-profile-first-name"
                                name="firstName"
                                className={workerProfileInputClass("firstName")}
                                value={workerProfileForm.firstName}
                                onChange={clearWorkerProfileError}
                                {...workerProfileErrorProps("firstName")}
                              />
                              {renderWorkerProfileError("firstName")}
                            </div>
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-last-name">
                                Last Name
                              </label>
                              <input
                                id="worker-profile-last-name"
                                name="lastName"
                                className={workerProfileInputClass("lastName")}
                                value={workerProfileForm.lastName}
                                onChange={clearWorkerProfileError}
                                {...workerProfileErrorProps("lastName")}
                              />
                              {renderWorkerProfileError("lastName")}
                            </div>
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-email">
                                Email
                              </label>
                              <input
                                id="worker-profile-email"
                                type="email"
                                name="email"
                                className={workerProfileInputClass("email")}
                                value={workerProfileForm.email}
                                onChange={clearWorkerProfileError}
                                {...workerProfileErrorProps("email")}
                              />
                              {renderWorkerProfileError("email")}
                            </div>
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-phone">
                                Phone Number
                              </label>
                              <div className={`input-group${workerProfileErrors.phone ? " has-validation" : ""}`}>
                                <span className="input-group-text">+63</span>
                                <input
                                  id="worker-profile-phone"
                                  type="tel"
                                  name="phone"
                                  className={workerProfileInputClass("phone")}
                                  placeholder="9XXXXXXXXX"
                                  inputMode="numeric"
                                  maxLength={10}
                                  value={workerProfileForm.phone}
                                  onChange={clearWorkerProfileError}
                                  {...workerProfileErrorProps("phone")}
                                />
                              </div>
                              {renderWorkerProfileError("phone")}
                            </div>
                            {/* The backend asks for the password before an
                                email change, and the form never did, so the
                                change always failed. */}
                            {workerProfileEditing && workerEmailChanged && (
                              <div className="col-md-6">
                                <label
                                  className="form-label small fw-semibold mb-1"
                                  htmlFor="worker-profile-email-password"
                                >
                                  Current password
                                </label>
                                <input
                                  id="worker-profile-email-password"
                                  type="password"
                                  name="currentPassword"
                                  className={workerProfileInputClass("currentPassword")}
                                  autoComplete="current-password"
                                  aria-describedby="worker-profile-email-password-hint"
                                  value={workerProfileForm.currentPassword || ""}
                                  onChange={clearWorkerProfileError}
                                  aria-invalid={workerProfileErrors.currentPassword ? true : undefined}
                                />
                                {renderWorkerProfileError("currentPassword")}
                                <div id="worker-profile-email-password-hint" className="form-text">
                                  Needed to change your email.
                                </div>
                              </div>
                            )}
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-barangay">
                                Barangay
                              </label>
                              <select
                                id="worker-profile-barangay"
                                name="barangay"
                                className="form-select"
                                value={workerProfileForm.barangay}
                                onChange={handleWorkerProfileChange}
                              >
                                <option value="">---Select Barangay---</option>
                                {renderBarangayOptions()}
                              </select>
                            </div>
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-street">
                                Street / House No.
                              </label>
                              <input
                                id="worker-profile-street"
                                name="streetAddress"
                                className="form-control"
                                value={workerProfileForm.streetAddress}
                                onChange={handleWorkerProfileChange}
                              />
                            </div>
                            <div className="col-12">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-bio">
                                Bio / About Me
                              </label>
                              <textarea
                                id="worker-profile-bio"
                                name="bio"
                                className="form-control"
                                rows={4}
                                placeholder="Tell households about your work and experience."
                                aria-describedby="worker-profile-bio-hint"
                                value={workerProfileForm.bio || ""}
                                onChange={handleWorkerProfileChange}
                              />
                              <div id="worker-profile-bio-hint" className="form-text">
                                Households read this on your profile before they hire you.
                              </div>
                            </div>
                            <div className="col-12">
                              <WorkerLocationPicker
                                form={workerProfileForm}
                                setForm={setWorkerProfileForm}
                                loadLeafletAssets={loadLeafletAssets}
                                compact
                              />
                            </div>
                          </div>
                          <h3 className="h6 fw-bold mb-2">Service Rates</h3>
                          <p className="form-text mt-0 mb-2">
                            Households see these before hiring. Give at least one; leave the other blank if you
                            don't charge that way.
                          </p>
                          <div className="row g-2 mb-3">
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-hourly-rate">
                                Hourly Rate (PHP)
                              </label>
                              <input
                                id="worker-profile-hourly-rate"
                                type="number"
                                min="0"
                                step="0.01"
                                name="hourlyRate"
                                className={workerProfileInputClass("hourlyRate")}
                                placeholder="Not disclosed"
                                value={workerProfileForm.hourlyRate ?? ""}
                                onChange={clearWorkerProfileError}
                                {...workerProfileErrorProps("hourlyRate")}
                              />
                              {renderWorkerProfileError("hourlyRate")}
                            </div>
                            <div className="col-md-6">
                              <label className="form-label small fw-semibold mb-1" htmlFor="worker-profile-daily-rate">
                                Daily Rate (PHP)
                              </label>
                              <input
                                id="worker-profile-daily-rate"
                                type="number"
                                min="0"
                                step="0.01"
                                name="dailyRate"
                                className={workerProfileInputClass("dailyRate")}
                                placeholder="Not disclosed"
                                value={workerProfileForm.dailyRate ?? ""}
                                onChange={clearWorkerProfileError}
                                {...workerProfileErrorProps("dailyRate")}
                              />
                              {renderWorkerProfileError("dailyRate")}
                            </div>
                          </div>
                        </fieldset>
                        <div className="d-flex justify-content-end">
                          <button
                            className="btn btn-primary"
                            type={workerProfileEditing ? "submit" : "button"}
                            onClick={(event) => {
                              if (!workerProfileEditing) {
                                event.preventDefault();
                                setWorkerProfileEditing(true);
                              }
                            }}
                          >
                            {" "}
                            {workerProfileEditing ? "Save Changes" : "Edit Profile"}{" "}
                          </button>
                        </div>
                      </form>
                    </div>
                  </div>
                </div>
                </div>
                )}
                {workerProfileTab === "portfolio" && (
                <div role="tabpanel" id="worker-profile-panel-portfolio" aria-labelledby="worker-profile-tab-portfolio">
                <div className="profile-tab-toolbar">
                  <span>
                    {workerPortfolioEditing
                      ? "Changes here save as soon as you add, edit or delete an item."
                      : "Turn on editing to add or change your skills, certificates and work samples."}
                  </span>
                  <button
                    className={workerPortfolioEditing ? "btn btn-outline-secondary" : "btn btn-primary"}
                    type="button"
                    onClick={() => setWorkerPortfolioEditing((editing) => !editing)}
                  >
                    {workerPortfolioEditing ? "Done" : "Edit Skills & Portfolio"}
                  </button>
                </div>
                <div className="row g-3">
                  <div className="col-12">
                    <div className="card border-0 shadow-sm">
                      <div className="card-header bg-success text-white fw-bold d-flex justify-content-between align-items-center">
                        <span>Skills & Expertise</span>
                        {workerPortfolioEditing && (
                          <button
                            type="button"
                            className="btn btn-sm btn-light"
                            style={{ color: '#4CAF50' }}
                            onClick={() => setShowSkillModal(true)}
                          >
                            Edit Skills
                          </button>
                        )}
                      </div>
                      <div className="card-body">
                        {(workerProfileForm.skills || []).length > 0 ? (
                          <div className="pf-grid">
                            {workerProfileForm.skills.map((skill) => {
                              const entry = (workerProfileForm.portfolioSkills || []).find(
                                (item) => item.name.toLowerCase() === String(skill).toLowerCase(),
                              );
                              return (
                                <SkillCard
                                  key={skill}
                                  name={skill}
                                  proficiency={entry?.proficiency || ""}
                                  averageRating={entry?.averageRating ?? null}
                                  ratingCount={entry?.ratingCount || 0}
                                >
                                  {workerPortfolioEditing && (
                                    <>
                                      {entry && (
                                        <select
                                          className="form-select form-select-sm"
                                          aria-label={`Proficiency in ${skill}`}
                                          value={entry.proficiency}
                                          onChange={(event) => handleSetSkillProficiency(entry.id, event.target.value)}
                                        >
                                          <option value="">Level not set</option>
                                          <option value="beginner">Beginner</option>
                                          <option value="intermediate">Intermediate</option>
                                          <option value="expert">Expert</option>
                                        </select>
                                      )}
                                      <button
                                        type="button"
                                        className="btn btn-sm btn-outline-danger align-self-start"
                                        aria-label={`Remove ${skill}`}
                                        onClick={async () => {
                                          // Saved straight away, like the Add Skills dialog, so
                                          // ask first: its proficiency and ratings go with it.
                                          const confirmed = await confirmDialog({
                                            title: `Remove ${skill}?`,
                                            message: "Matching stops using it, and its level is cleared.",
                                            confirmLabel: "Remove",
                                            tone: "danger",
                                          });
                                          if (!confirmed) return;
                                          handleSaveWorkerSkills(
                                            (workerProfileForm.skills || []).filter((item) => item !== skill),
                                          ).catch((error) => window.alert(error.message));
                                        }}
                                      >
                                        Remove
                                      </button>
                                    </>
                                  )}
                                </SkillCard>
                              );
                            })}
                          </div>
                        ) : (
                          <p className="text-muted mb-0">
                            No skills added yet. {workerPortfolioEditing && "Click Edit Skills to add one."}
                          </p>
                        )}
                      </div>
                    </div>
                  </div>
                  <div className="col-12">
                    <div className="card border-0 shadow-sm">
                      <div className="card-header bg-success text-white fw-bold d-flex justify-content-between align-items-center">
                        <span>Certifications</span>
                        {workerPortfolioEditing && (
                          <button type="button" className="btn btn-sm btn-light" style={{ color: '#4CAF50' }} onClick={handleOpenCertificationModal}>+ Add Certificate</button>
                        )}
                      </div>
                      <div className="card-body">
                        {(workerProfileForm.certifications || []).length > 0 ? (
                          <div className="pf-cert-list">
                            {workerProfileForm.certifications.map((cert, index) => (
                              <CertificateCard
                                key={cert.id || index}
                                cert={cert}
                                actions={
                                  workerPortfolioEditing && (
                                    <>
                                      <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => handleEditCertification(index)}>Edit</button>
                                      <button type="button" className="btn btn-sm btn-outline-danger" onClick={() => handleDeleteCertification(index)}>Delete</button>
                                    </>
                                  )
                                }
                              />
                            ))}
                          </div>
                        ) : (
                          <p className="text-muted mb-0">
                            No certifications added yet. {workerPortfolioEditing ? "Click Add Certificate to add one." : "Turn on editing to add a TESDA certificate or license."}
                          </p>
                        )}
                      </div>
                    </div>
                  </div>
                  <div className="col-12">
                    <div className="card border-0 shadow-sm">
                      <div className="card-header bg-success text-white fw-bold d-flex justify-content-between align-items-center">
                        <span>Work Samples</span>
                        <div className="d-flex gap-2">
                          {(workerProfileForm.workSamples || []).length > 0 && (
                            <button type="button" className="btn btn-sm btn-light" style={{ color: '#4CAF50' }} onClick={() => setPortfolioGalleryOpen(true)}>View More</button>
                          )}
                          {workerPortfolioEditing && (
                            <button type="button" className="btn btn-sm btn-light" style={{ color: '#4CAF50' }} onClick={handleOpenWorkSampleModal}>+ Add Sample</button>
                          )}
                        </div>
                      </div>
                      <div className="card-body">
                        {(workerProfileForm.workSamples || []).length > 0 ? (
                          <div className="pf-sample-list">
                            {workerProfileForm.workSamples.map((sample, index) => (
                              <WorkSampleCard
                                key={sample.id || index}
                                sample={sample}
                                onOpen={() => setViewingWorkSampleIndex(index)}
                                actions={
                                  workerPortfolioEditing && (
                                    <>
                                      <button type="button" className="btn btn-sm btn-outline-secondary" onClick={() => handleEditWorkSample(index)}>Edit</button>
                                      <button type="button" className="btn btn-sm btn-outline-danger" onClick={() => handleDeleteWorkSample(index)}>Delete</button>
                                    </>
                                  )
                                }
                              />
                            ))}
                          </div>
                        ) : (
                          <p className="text-muted mb-0">
                            No work samples uploaded yet. {workerPortfolioEditing ? "Click Add Sample to add one." : "Turn on editing to add before-and-after photos of your work."}
                          </p>
                        )}
                      </div>
                    </div>
                  </div>
                </div>
                <div className="row g-3 mt-2">
                  <div className="col-12">
                    <div className="card border-0 shadow-sm">
                      <div className="card-header bg-success text-white fw-bold">Employment History</div>
                      <div className="card-body">
                        {(employmentHistory || []).length > 0 ? (
                          <EmploymentHistoryList jobs={employmentHistory} />
                        ) : (
                          <p className="text-muted mb-0">No completed jobs yet.</p>
                        )}
                      </div>
                    </div>
                  </div>
                </div>
                </div>
                )}
                {workerProfileTab === "password" && (
                  <div
                    role="tabpanel"
                    id="worker-profile-panel-password"
                    aria-labelledby="worker-profile-tab-password"
                    className="profile-password-panel"
                  >
                    <ChangePasswordCard className="card border-0 shadow-sm" headClassName="card-header bg-success text-white fw-bold" />
                  </div>
                )}
                {workerPhotoModalOpen && workerMiniPhoto && (
                  <div
                    className="profile-photo-modal-backdrop"
                    role="dialog"
                    aria-modal="true"
                    aria-label="Profile photo preview"
                    onClick={() => setWorkerPhotoModalOpen(false)}
                  >
                    <button
                      className="profile-photo-modal-close"
                      type="button"
                      onClick={() => setWorkerPhotoModalOpen(false)}
                      aria-label="Close profile photo preview"
                    >
                      Close
                    </button>
                    <img
                      src={workerMiniPhoto}
                      alt="Worker profile enlarged"
                      className="profile-photo-modal-image"
                      onClick={(event) => event.stopPropagation()}
                    />
                  </div>
                )}
                {showSkillModal && (
                  <WorkerSkillsDialog
                    savedSkills={workerProfileForm.skills || []}
                    onSave={handleSaveWorkerSkills}
                    onClose={() => setShowSkillModal(false)}
                  />
                )}
                {showCertificationModal && (
                  <div className="modal d-block" style={{ backgroundColor: 'rgba(0,0,0,0.5)' }} onClick={() => setShowCertificationModal(false)}>
                    <div className="modal-dialog modal-dialog-centered" onClick={(e) => e.stopPropagation()}>
                      <div className="modal-content">
                        <div className="modal-header bg-success text-white">
                          <h5 className="modal-title">{editingCertificationIndex !== null ? "Edit Certificate" : "Add Certificate"}</h5>
                          <button type="button" className="btn-close btn-close-white" onClick={() => setShowCertificationModal(false)}></button>
                        </div>
                        <div className="modal-body">
                          <div className="mb-3">
                            <label className="form-label">Certificate Type *</label>
                            <select
                              className="form-select"
                              value={certificationForm.certificateType || ""}
                              onChange={(e) => setCertificationForm({ ...certificationForm, certificateType: e.target.value })}
                            >
                              <option value="">Select type...</option>
                              <option value="tesda">TESDA Certificate</option>
                              <option value="license">Professional License</option>
                              <option value="credential">Professional Credential</option>
                              <option value="certification">Professional Certification</option>
                              <option value="other">Other</option>
                            </select>
                          </div>
                          <div className="mb-3">
                            <label className="form-label">Certificate Name *</label>
                            <input
                              type="text"
                              className="form-control"
                              value={certificationForm.name}
                              onChange={(e) => setCertificationForm({ ...certificationForm, name: e.target.value })}
                              placeholder="e.g., Housekeeping NC II"
                            />
                          </div>
                          <div className="mb-3">
                            <label className="form-label">Issued by</label>
                            <input
                              type="text"
                              className="form-control"
                              value={certificationForm.issuer || ""}
                              onChange={(e) => setCertificationForm({ ...certificationForm, issuer: e.target.value })}
                              placeholder="e.g., TESDA"
                            />
                          </div>
                          <div className="row g-3 mb-3">
                            <div className="col-6">
                              <label className="form-label">Date issued</label>
                              <input
                                type="date"
                                className="form-control"
                                max={todayIsoDate}
                                value={certificationForm.issueDate || ""}
                                onChange={(e) => setCertificationForm({ ...certificationForm, issueDate: e.target.value })}
                              />
                            </div>
                            <div className="col-6">
                              <label className="form-label">Expiry date</label>
                              <input
                                type="date"
                                className="form-control"
                                value={certificationForm.expiryDate || ""}
                                min={certificationForm.issueDate || undefined}
                                onChange={(e) => setCertificationForm({ ...certificationForm, expiryDate: e.target.value })}
                              />
                            </div>
                          </div>
                          <div className="mb-3">
                            <label className="form-label">Certificate Image *</label>
                            <input
                              type="file"
                              className="form-control"
                              accept="image/*"
                              onChange={(e) => {
                                if (e.target.files && e.target.files[0]) {
                                  const file = e.target.files[0];
                                  const reader = new FileReader();
                                  reader.onload = (event) => {
                                    setCertificationForm({
                                      ...certificationForm,
                                      certificateImage: file,
                                      certificatePreview: event.target.result,
                                    });
                                  };
                                  reader.readAsDataURL(file);
                                }
                              }}
                            />
                          </div>
                          {certificationForm.certificatePreview && (
                            <div className="mb-3">
                              <CertificateThumb cert={certificationForm} height="200px" />
                            </div>
                          )}
                        </div>
                        <div className="modal-footer">
                          <button type="button" className="btn btn-secondary" onClick={() => setShowCertificationModal(false)}>Cancel</button>
                          <button type="button" className="btn btn-success" disabled={portfolioSaving} onClick={handleAddCertification}>{portfolioSaving ? "Saving…" : "Save Certificate"}</button>
                        </div>
                      </div>
                    </div>
                  </div>
                )}
                {showWorkSampleModal && (
                  <div className="modal d-block" style={{ backgroundColor: 'rgba(0,0,0,0.5)' }} onClick={() => setShowWorkSampleModal(false)}>
                    <div className="modal-dialog modal-lg modal-dialog-centered" onClick={(e) => e.stopPropagation()}>
                      <div className="modal-content">
                        <div className="modal-header bg-success text-white">
                          <h5 className="modal-title">{editingWorkSampleIndex !== null ? "Edit Work Sample" : "Add Work Sample"}</h5>
                          <button type="button" className="btn-close btn-close-white" onClick={() => setShowWorkSampleModal(false)}></button>
                        </div>
                        <div className="modal-body">
                          <div className="mb-3">
                            <label className="form-label">Project Title *</label>
                            <input
                              type="text"
                              className="form-control"
                              value={workSampleForm.title}
                              onChange={(e) => setWorkSampleForm({ ...workSampleForm, title: e.target.value })}
                              placeholder="e.g., House Deep Cleaning"
                            />
                          </div>
                          <div className="row">
                            <div className="col-md-6 mb-3">
                              <label className="form-label">Before Image *</label>
                              <input
                                type="file"
                                className="form-control"
                                accept="image/*"
                                onChange={(e) => {
                                  if (e.target.files && e.target.files[0]) {
                                    const file = e.target.files[0];
                                    const reader = new FileReader();
                                    reader.onload = (event) => {
                                      setWorkSampleForm({
                                        ...workSampleForm,
                                        beforeImage: file,
                                        beforePreview: event.target.result,
                                      });
                                    };
                                    reader.readAsDataURL(file);
                                  }
                                }}
                              />
                              {workSampleForm.beforePreview && (
                                <img src={workSampleForm.beforePreview} alt="Before" className="img-fluid rounded mt-2" style={{ maxHeight: '150px', objectFit: 'cover', width: '100%' }} />
                              )}
                            </div>
                            <div className="col-md-6 mb-3">
                              <label className="form-label">After Image *</label>
                              <input
                                type="file"
                                className="form-control"
                                accept="image/*"
                                onChange={(e) => {
                                  if (e.target.files && e.target.files[0]) {
                                    const file = e.target.files[0];
                                    const reader = new FileReader();
                                    reader.onload = (event) => {
                                      setWorkSampleForm({
                                        ...workSampleForm,
                                        afterImage: file,
                                        afterPreview: event.target.result,
                                      });
                                    };
                                    reader.readAsDataURL(file);
                                  }
                                }}
                              />
                              {workSampleForm.afterPreview && (
                                <img src={workSampleForm.afterPreview} alt="After" className="img-fluid rounded mt-2" style={{ maxHeight: '150px', objectFit: 'cover', width: '100%' }} />
                              )}
                            </div>
                          </div>
                        </div>
                        <div className="modal-footer">
                          <button type="button" className="btn btn-secondary" onClick={() => setShowWorkSampleModal(false)}>Cancel</button>
                          <button type="button" className="btn btn-success" disabled={portfolioSaving} onClick={handleAddWorkSample}>{portfolioSaving ? "Saving…" : "Save Sample"}</button>
                        </div>
                      </div>
                    </div>
                  </div>
                )}
                {viewingWorkSampleIndex !== null && (workerProfileForm.workSamples || [])[viewingWorkSampleIndex] && (
                  <div className="modal d-block" style={{ backgroundColor: 'rgba(0,0,0,0.7)' }} onClick={() => setViewingWorkSampleIndex(null)}>
                    <div className="modal-dialog modal-xl modal-dialog-centered" onClick={(e) => e.stopPropagation()}>
                      <div className="modal-content">
                        <div className="modal-header bg-success text-white">
                          <h5 className="modal-title">{(workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.title}</h5>
                          <button type="button" className="btn-close btn-close-white" onClick={() => setViewingWorkSampleIndex(null)}></button>
                        </div>
                        <div className="modal-body p-4">
                          {!((workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.beforePreview && (workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.afterPreview) ? (
                            <img
                              src={(workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.beforePreview || (workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.afterPreview}
                              alt={(workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.title || "Work sample"}
                              className="img-fluid rounded d-block mx-auto"
                              style={{ maxHeight: '70vh', objectFit: 'contain' }}
                            />
                          ) : (
                          <div className="row g-4">
                            <div className="col-md-6">
                              <div className="position-relative">
                                <img src={(workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.beforePreview} alt="Before" className="img-fluid rounded" style={{ width: '100%', maxHeight: '400px', objectFit: 'cover' }} />
                                <div className="position-absolute top-50 start-50 translate-middle">
                                  <span className="bg-dark text-white px-4 py-3 rounded fw-bold" style={{ fontSize: '18px' }}>Before</span>
                                </div>
                              </div>
                            </div>
                            <div className="col-md-6">
                              <div className="position-relative">
                                <img src={(workerProfileForm.workSamples || [])[viewingWorkSampleIndex]?.afterPreview} alt="After" className="img-fluid rounded" style={{ width: '100%', maxHeight: '400px', objectFit: 'cover' }} />
                                <div className="position-absolute top-50 start-50 translate-middle">
                                  <span className="bg-success text-white px-4 py-3 rounded fw-bold" style={{ fontSize: '18px' }}>After</span>
                                </div>
                              </div>
                            </div>
                          </div>
                          )}
                        </div>
                        <div className="modal-footer">
                          <button type="button" className="btn btn-secondary" onClick={() => setViewingWorkSampleIndex(null)}>Close</button>
                        </div>
                      </div>
                    </div>
                  </div>
                )}
                {portfolioGalleryOpen && (
                  <section className="worker-dashboard" style={{ position: 'fixed', top: 0, left: 0, width: '100%', height: '100%', zIndex: 1000, backgroundColor: '#f8f9fa', overflowY: 'auto' }}>
                    <div className="container-fluid p-4">
                      <div className="d-flex justify-content-between align-items-center mb-4">
                        <h2>Portfolio Gallery</h2>
                        <button type="button" className="btn btn-secondary" onClick={() => setPortfolioGalleryOpen(false)}>Close</button>
                      </div>

                      <div className="mb-5">
                        <h4 className="mb-3 fw-bold text-dark">Certifications</h4>
                        {(workerProfileForm.certifications || []).length > 0 ? (
                          <div className="pf-cert-list">
                            {workerProfileForm.certifications.map((cert, index) => (
                              <CertificateCard key={cert.id || index} cert={cert} />
                            ))}
                          </div>
                        ) : (
                          <p className="text-muted">No certifications added yet.</p>
                        )}
                      </div>

                      <div>
                        <h4 className="mb-4 fw-bold text-dark">Work Samples</h4>
                        {(workerProfileForm.workSamples || []).length > 0 ? (
                          <div className="pf-sample-list pf-sample-list-large">
                            {workerProfileForm.workSamples.map((sample, index) => (
                              <WorkSampleCard key={sample.id || index} sample={sample} onOpen={() => setViewingWorkSampleIndex(index)} />
                            ))}
                          </div>
                        ) : (
                          <p className="text-muted">No work samples added yet.</p>
                        )}
                      </div>
                    </div>
                  </section>
                )}
              </div>
            </div>
          </section>
        )}
        {view === "worker-my-jobs" && (
          <section className="worker-dashboard">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                    {workerApplicationUnreadCount > 0 && (
                      <span className="nav-count-badge">{workerApplicationUnreadCount}</span>
                    )}
                  </button>
                  <button className="worker-nav-item active">
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="profile-card p-3 p-md-4">
                  <h1 className="h4 mb-1">My Jobs</h1>
                  <p className="text-muted mb-0">
                    The work you were hired for, and everything you have finished.
                  </p>
                  <JobHistoryDownload label="Download my job history" />
                </div>

                {/* "Current", not "In progress": a job past its last day is
                    still here, waiting to be marked done. */}
                <p className="household-process-section-label">
                  Current jobs &middot; {workerInProgressJobs.length}
                </p>
                {workerInProgressJobs.length === 0 ? (
                  <div className="profile-card p-4 text-center text-muted">
                    No active jobs right now.{" "}
                    <button type="button" className="btn btn-link p-0 align-baseline" onClick={openAllWorkerFindJobs}>
                      Find work
                    </button>{" "}
                    to get started.
                  </div>
                ) : (
                  <div className="household-process-grid">
                    {workerInProgressJobs.map((job) => {
                      return (
                        <article className="household-process-card" key={`worker-job-${job.id}`}>
                          <div className="household-process-card-top">
                            <div className="household-process-status-icon assigned">{navIcon("jobs")}</div>
                            <div className="household-process-card-top-text">
                              <h3>{job.jobTitle || job.serviceType}</h3>
                              <span className="household-process-status-line assigned">
                                <i aria-hidden="true" />
                                {getWorkerApplicationDisplayStatus(job)}
                              </span>
                            </div>
                          </div>
                          <div className="household-process-worker-row">
                            <div className="household-process-mini-avatar">
                              {String(job.householdName || job.householdUsername || "H").slice(0, 2).toUpperCase()}
                            </div>
                            <div>
                              <span>{job.householdName || job.householdUsername || "Household"}</span>
                              <small>{formatLocation(job.barangay, job.streetAddress)}</small>
                            </div>
                          </div>
                          <p className="household-process-meta">{formatRate(job.offeredRate, job.rateType)}</p>
                          <JobScheduleBox
                            startDate={job.jobStartDate}
                            endDate={job.jobEndDate}
                            workingDays={job.estimatedWorkingDays}
                            startTime={job.startTime}
                            endTime={job.endTime}
                          />
                          {/* The household marks a job done (AGENTS.md I.A). Past the
                              last day the card says so, and for a full-time job when
                              the worker is free of it anyway. */}
                          <div className="household-process-note">
                            {job.applicationStatusStage === "awaiting_mark_done" ? (
                              <>
                                The last day was {formatJobDate(job.jobEndDate || job.jobStartDate)}.{" "}
                                {job.householdName || job.householdUsername || "The household"} still needs to mark this
                                job done.
                                {job.applicationHoldFreeFrom
                                  ? ` If they haven't, you can take other jobs again from ${formatJobDate(job.applicationHoldFreeFrom)}.`
                                  : ""}
                              </>
                            ) : (
                              <>
                                {job.householdName || job.householdUsername || "The household"} will mark this job as
                                done when the work is finished.
                              </>
                            )}
                          </div>
                          {job.workerConfirmedAt && (
                            <CompletionProofs
                              self
                              confirmedAt={job.workerConfirmedAt}
                              note={job.completionNote}
                              proofs={job.completionProofs}
                              formatDateTime={formatDateTime}
                            />
                          )}
                          {job.canConfirmCompletion && handleConfirmWorkFinished && (
                            <button
                              type="button"
                              className="btn btn-success btn-sm household-process-view-job"
                              onClick={() => setConfirmingFinishedJob(job)}
                            >
                              {job.workerConfirmedAt ? "Add proof" : "Confirm work finished"}
                            </button>
                          )}
                          <button
                            type="button"
                            className="btn btn-outline-secondary btn-sm household-process-view-job"
                            onClick={() => openWorkerJobDetail(job.id, "my-jobs")}
                          >
                            View job
                          </button>
                          {job.canBackOut && (
                            <button
                              type="button"
                              className="household-process-cancel-link"
                              disabled={isActionPending(`withdraw-${job.applicationId}`)}
                              onClick={() => handleWorkerWithdraw(job)}
                            >
                              Back out of this job
                            </button>
                          )}
                        </article>
                      );
                    })}
                  </div>
                )}

                <p className="household-process-section-label">
                  Completed &middot; {workerCompletedJobs.length}
                </p>
                {workerCompletedJobs.length === 0 ? (
                  <div className="profile-card p-4 text-center text-muted">
                    Your finished jobs will appear here.
                  </div>
                ) : (
                  <div className="household-process-grid">
                    {workerCompletedJobs.map((job) => {
                      const review = getWorkerReviewForJob(job.id);
                      return (
                        <article className="household-process-card" key={`worker-done-${job.id}`}>
                          <div className="household-process-card-top">
                            <div className="household-process-status-icon review">{navIcon("jobs")}</div>
                            <div className="household-process-card-top-text">
                              <h3>{job.jobTitle || job.serviceType}</h3>
                              <span className="household-process-status-line review">
                                <i aria-hidden="true" />
                                {/* The date alone keeps it on one line beside the dot. */}
                                {job.completedAt ? `Completed ${formatJobDate(String(job.completedAt).slice(0, 10))}` : "Completed"}
                              </span>
                            </div>
                          </div>
                          <div className="household-process-worker-row">
                            <div className="household-process-mini-avatar">
                              {String(job.householdName || job.householdUsername || "H").slice(0, 2).toUpperCase()}
                            </div>
                            <div>
                              <span>{job.householdName || job.householdUsername || "Household"}</span>
                              <small>{formatLocation(job.barangay, job.streetAddress)}</small>
                            </div>
                          </div>
                          {/* Same order as a current job: who and where, then the rate. */}
                          <p className="household-process-meta">{formatRate(job.offeredRate, job.rateType)}</p>
                          <p className="household-process-meta">
                            {!review
                              ? "No rating yet"
                              : review.isAutomatic
                                ? `Automatic rating: ${Number(review.overallRating ?? review.rating).toFixed(1)} / 5 (the household didn't rate in time)`
                                : `Rating received: ${Number(review.overallRating ?? review.rating).toFixed(1)} / 5`}
                          </p>
                          <JobScheduleBox
                            startDate={job.jobStartDate}
                            endDate={job.jobEndDate}
                            workingDays={job.estimatedWorkingDays}
                            startTime={job.startTime}
                            endTime={job.endTime}
                            finished
                          />
                          <button
                            type="button"
                            className="btn btn-outline-secondary btn-sm household-process-view-job"
                            onClick={() => openWorkerJobDetail(job.id, "my-jobs")}
                          >
                            View job
                          </button>
                          {hasRatedHouseholdForJob(job.id) ? (
                            <div className="household-process-note">You rated this household.</div>
                          ) : (
                            <button
                              type="button"
                              className="btn btn-success household-process-cta"
                              onClick={() => {
                                setWorkerRateHouseholdDraft({ rating: "", feedback: "" });
                                setWorkerRateHouseholdJob(job);
                              }}
                            >
                              Rate household
                            </button>
                          )}
                        </article>
                      );
                    })}
                  </div>
                )}
              </div>
            </div>
            {confirmingFinishedJob && (
              <ConfirmFinishedDialog
                job={confirmingFinishedJob}
                onSend={(details) => handleConfirmWorkFinished(confirmingFinishedJob.applicationId, details)}
                onClose={() => setConfirmingFinishedJob(null)}
              />
            )}
            {workerRateHouseholdJob && (
              <div
                className="gg-modal-backdrop"
                role="dialog"
                aria-modal="true"
                aria-labelledby="worker-rate-household-title"
                onClick={() => setWorkerRateHouseholdJob(null)}
              >
                <form
                  className="gg-modal-panel"
                  onClick={(event) => event.stopPropagation()}
                  onSubmit={async (event) => {
                    event.preventDefault();
                    const sent = await handleWorkerRateHousehold(
                      workerRateHouseholdJob,
                      workerRateHouseholdDraft.rating,
                      workerRateHouseholdDraft.feedback,
                    );
                    if (sent) {
                      setWorkerRateHouseholdJob(null);
                    }
                  }}
                >
                  <div className="gg-modal-head">
                    <div>
                      <p className="gg-modal-kicker">Rate household</p>
                      <h2 id="worker-rate-household-title">
                        {workerRateHouseholdJob.householdName || workerRateHouseholdJob.householdUsername || "Household"}
                      </h2>
                    </div>
                  </div>
                  <div className="gg-modal-body">
                    <p className="small text-muted">
                      For {workerRateHouseholdJob.jobTitle || workerRateHouseholdJob.serviceType}. The household sees
                      your rating without your name.
                    </p>
                    <p className="form-label fw-semibold mb-1" id="worker-rate-household-stars">
                      Rating
                    </p>
                    <div
                      className="household-dashboard-star-rating mb-3"
                      role="radiogroup"
                      aria-labelledby="worker-rate-household-stars"
                    >
                      {[1, 2, 3, 4, 5].map((ratingValue) => (
                        <button
                          aria-checked={Number(workerRateHouseholdDraft.rating) === ratingValue}
                          aria-label={`${ratingValue} star${ratingValue > 1 ? "s" : ""}`}
                          className={`household-dashboard-star-button ${
                            Number(workerRateHouseholdDraft.rating || 0) >= ratingValue ? "selected" : ""
                          }`}
                          key={ratingValue}
                          onClick={() => setWorkerRateHouseholdDraft((prev) => ({ ...prev, rating: String(ratingValue) }))}
                          role="radio"
                          type="button"
                        />
                      ))}
                      <span>
                        {workerRateHouseholdDraft.rating ? `${workerRateHouseholdDraft.rating}/5` : "Tap a star to rate"}
                      </span>
                    </div>
                    <label className="form-label fw-semibold" htmlFor="worker-rate-household-feedback">
                      Feedback (optional)
                    </label>
                    <textarea
                      id="worker-rate-household-feedback"
                      className="form-control"
                      rows="3"
                      maxLength={1000}
                      placeholder="How was working for this household?"
                      value={workerRateHouseholdDraft.feedback}
                      onChange={(event) =>
                        setWorkerRateHouseholdDraft((prev) => ({ ...prev, feedback: event.target.value }))
                      }
                    />
                  </div>
                  <div className="gg-modal-foot">
                    <button type="button" className="gg-modal-foot-btn" onClick={() => setWorkerRateHouseholdJob(null)}>
                      Cancel
                    </button>
                    <button
                      type="submit"
                      className="btn btn-success"
                      disabled={
                        !workerRateHouseholdDraft.rating ||
                        isActionPending?.(`worker-rate-household-${workerRateHouseholdJob.id}`)
                      }
                    >
                      Send rating
                    </button>
                  </div>
                </form>
              </div>
            )}
          </section>
        )}
        {view === "worker-applications" && (
          <section className="worker-dashboard">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item active">
                    {navIcon("applications")}
                    <span>My Applications</span>
                    {workerApplicationUnreadCount > 0 && (
                      <span className="nav-count-badge">{workerApplicationUnreadCount}</span>
                    )}
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="worker-topbar">
                  <h1 className="h4 mb-0">My Applications</h1>
                </div>
                <div className="applications-filter mt-3">
                  <div className="row g-2 align-items-center">
                    <div className="col-md-4">
                      <label className="visually-hidden" htmlFor="worker-application-status-filter">
                        Filter by status
                      </label>
                      <select
                        id="worker-application-status-filter"
                        className="form-select"
                        value={workerApplicationStatusFilter}
                        onChange={(event) => setWorkerApplicationStatusFilter(event.target.value)}
                      >
                        <option value="All">All Status</option>
                        {workerApplicationStatusOptions.map((status) => (
                          <option key={status} value={status}>
                            {status}
                          </option>
                        ))}
                      </select>
                    </div>
                    <div className="col-md-8 small text-muted">
                      Showing {visibleWorkerApplications.length} of {workerApplications.length}
                    </div>
                  </div>
                </div>
                <div className="card border-0 shadow-sm mt-3">
                  {visibleWorkerApplications.length === 0 ? (
                    // Outside the table on purpose: inside a horizontally
                    // scrolling table on a phone, this message was cut off.
                    <p className="text-center text-muted py-4 px-3 mb-0">
                      {workerApplications.length === 0
                        ? "No applications yet."
                        : "No applications with this status."}
                    </p>
                  ) : (
                  <div className="table-responsive gg-stack-wrap">
                    <table className="table align-middle mb-0 worker-applications-table gg-stack-table">
                      <thead>
                        <tr>
                          <th>Job</th>
                          <th>Household</th>
                          <th>Schedule</th>
                          <th>Location</th>
                          <th>Rate</th>
                          <th>Status</th>
                          <th>Applied / Invited</th>
                        </tr>
                      </thead>
                      <tbody>
                        {visibleWorkerApplications.map((job) => {
                          // A line repeating the one above it is left out: a job whose
                          // title, service and description were the same text showed
                          // it three times.
                          const title = job.jobTitle || job.serviceType;
                          const sameText = (a, b) =>
                            String(a || "").trim().toLowerCase() === String(b || "").trim().toLowerCase();
                          const showService = job.serviceType && !sameText(job.serviceType, title);
                          const showDescription =
                            job.description && !sameText(job.description, title) && !sameText(job.description, job.serviceType);
                          return (
                            <tr key={`${job.id}-${job.appliedAt}`}>
                              <td>
                                <div className="fw-semibold">{title}</div>
                                {showService && <div className="small text-muted">{job.serviceType}</div>}
                                {showDescription && (
                                  <div className="small text-muted worker-application-description">
                                    {job.description.length > 90 ? `${job.description.slice(0, 90)}...` : job.description}
                                  </div>
                                )}
                                {/* The list had no way to the job's details. */}
                                <button
                                  type="button"
                                  className="btn btn-link btn-sm p-0 worker-application-view"
                                  onClick={() => openWorkerJobDetail(job.id, "applications")}
                                >
                                  View job
                                </button>
                              </td>
                              <td data-label="Household">{job.householdName || "Household"}</td>
                              <td data-label="Schedule">
                                {(() => {
                                  const label = formatScheduleLabel(job.scheduleType) || "";
                                  return (
                                    <JobScheduleLines
                                      startDate={job.jobStartDate}
                                      endDate={job.jobEndDate}
                                      workingDays={job.estimatedWorkingDays}
                                      startTime={job.startTime}
                                      endTime={job.endTime}
                                      finished={job.status === "Completed" || job.applicationStatus === "Completed"}
                                      cancelled={job.status === "Cancelled"}
                                      // An old schedule written as a date would repeat the dates above.
                                      scheduleLabel={/^\d{4}-\d{2}-\d{2}/.test(label) ? "" : label}
                                    />
                                  );
                                })()}
                              </td>
                              <td data-label="Location">{formatLocation(job.barangay, job.streetAddress)}</td>
                              <td data-label="Rate">{formatRate(job.offeredRate, job.rateType)}</td>
                              <td data-label="Status">
                                {/* One wrapper, so the stacked card keeps the action beside its label. */}
                                <div>
                                  <div>{getWorkerApplicationDisplayStatus(job)}</div>
                                  {job.counterOffer && (
                                    <CounterOfferNote
                                      offer={job.counterOffer}
                                      rateType={job.rateType}
                                      formatDate={formatJobDate}
                                    />
                                  )}
                                  {job.canCounterOffer && handleProposeCounterOffer && (
                                    <button
                                      type="button"
                                      className="btn btn-link btn-sm p-0 me-2"
                                      onClick={() => setCounterOfferJob(job)}
                                    >
                                      {job.counterOffer?.status === "pending" ? "Change offer" : "Propose different terms"}
                                    </button>
                                  )}
                                  {(job.canWithdraw || job.canBackOut) && (
                                    <button
                                      type="button"
                                      className="btn btn-link btn-sm p-0 text-danger worker-application-withdraw"
                                      disabled={isActionPending(`withdraw-${job.applicationId}`)}
                                      onClick={() => handleWorkerWithdraw(job)}
                                    >
                                      {job.canBackOut ? "Back out" : "Withdraw"}
                                    </button>
                                  )}
                                </div>
                              </td>
                              <td data-label={job.applicationInvited ? "Invited" : "Applied"}>
                                {/* One wrapper, so the stacked card keeps the date beside its
                                    label; there the label already says "Invited". */}
                                <div>
                                  {job.applicationInvited && (
                                    <div className="small fw-semibold worker-application-invited">Invited</div>
                                  )}
                                  {formatDateTime(job.appliedAt)}
                                </div>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                  )}
                </div>
              </div>
            </div>
            {counterOfferJob && (
              <CounterOfferDialog
                job={counterOfferJob}
                todayIsoDate={todayIsoDate}
                onSend={(details) => handleProposeCounterOffer(counterOfferJob.applicationId, details)}
                onClose={() => setCounterOfferJob(null)}
              />
            )}
          </section>
        )}
        {(view === "worker-get-verified" || view === "household-get-verified") && (
          <section className="worker-dashboard worker-get-verified-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  {/* Same items and order as every other page of each role. */}
                  {isHouseholdVerification ? (
                    <>
                      <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                        {navIcon("dashboard")}
                        <span>Dashboard</span>
                      </button>
                      <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                        {navIcon("post-job")}
                        <span>Post a Job</span>
                      </button>
                      <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                        {navIcon("jobs")}
                        <span>My Jobs</span>
                      </button>
                      <button className="worker-nav-item" onClick={openMyComplaints}>
                        {navIcon("flag")}
                        <span>My Complaints</span>
                      </button>
                      <span className="worker-nav-section">Account</span>
                      <button className="worker-nav-item" onClick={openHouseholdProfile}>
                        {navIcon("profile")}
                        <span>My Profile</span>
                      </button>
                    </>
                  ) : (
                    <>
                      <button className="worker-nav-item" onClick={openWorkerDashboard}>
                        {navIcon("dashboard")}
                        <span>Dashboard</span>
                      </button>
                      <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                        {navIcon("search")}
                        <span>Find Jobs</span>
                      </button>
                      <button className="worker-nav-item" onClick={openWorkerProfile}>
                        {navIcon("profile")}
                        <span>My Profile</span>
                      </button>
                      <button className="worker-nav-item" onClick={openWorkerApplications}>
                        {navIcon("applications")}
                        <span>My Applications</span>
                        {workerApplicationUnreadCount > 0 && (
                          <span className="nav-count-badge">{workerApplicationUnreadCount}</span>
                        )}
                      </button>
                      <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                        {navIcon("jobs")}
                        <span>My Jobs</span>
                      </button>
                      <button className="worker-nav-item" onClick={openMyComplaints}>
                        {navIcon("flag")}
                        <span>My Complaints</span>
                      </button>
                      <span className="worker-nav-section">Account</span>
                    </>
                  )}
                  <button className="worker-nav-item active">{navIcon("verified")}
                    <span>{verificationNavLabel}</span></button>
                  <button
                    className="worker-nav-item"
                    onClick={isHouseholdVerification ? openHouseholdNotifications : openWorkerNotifications}
                  >
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {(isHouseholdVerification ? householdUnreadCount : workerUnreadCount) > 0 && (
                      <span className="nav-count-badge">
                        {isHouseholdVerification ? householdUnreadCount : workerUnreadCount}
                      </span>
                    )}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                {verificationAccount?.verification === "Verified" ? (
                  (() => {
                    // When it was approved, as the rest of the app writes dates; the
                    // timestamp is already in Philippine time, so its date part is
                    // the local day.
                    const approvedAt =
                      verificationAccount.verificationSubmission?.reviewedAt || verificationAccount.verificationReviewedAt || "";
                    const approvedOn = approvedAt ? formatJobDate(String(approvedAt).slice(0, 10)) : "";
                    return (
                  <div className="verification-wrap verification-approved-wrap">
                    <div className="verification-card verification-approved-card">
                      <div className="verification-card-head">Verification</div>
                      <div className="verification-approved-body">
                        <section className="verification-approved-banner">
                          <h2>You're verified</h2>
                          <p>
                            {approvedOn ? `Approved on ${approvedOn}. ` : ""}
                            Your documents were approved. There's nothing else you need to do.
                          </p>
                        </section>

                        <div className="verification-approved-grid">
                          <article className="verification-approved-box">
                            <p className="verification-approved-label">Primary ID</p>
                            <p className="verification-approved-value">
                              {verificationAccount.verificationSubmission?.primaryIdName || "Primary ID"}
                            </p>
                            {verificationAccount.verificationSubmission?.primaryIdPreview ? (
                              <button
                                type="button"
                                className="verification-file-button"
                                onClick={() => openFilePreview(verificationAccount.verificationSubmission.primaryIdPreview)}
                              >
                                View Primary ID
                              </button>
                            ) : (
                              <span className="verification-file-button disabled">Primary ID</span>
                            )}
                          </article>

                          <article className="verification-approved-box">
                            <p className="verification-approved-label">Supporting Document</p>
                            <p className="verification-approved-value">
                              {verificationAccount.verificationSubmission?.secondaryDocName || "Supporting document"}
                            </p>
                            {verificationAccount.verificationSubmission?.secondaryDocPreview ? (
                              <button
                                type="button"
                                className="verification-file-button"
                                onClick={() => openFilePreview(verificationAccount.verificationSubmission.secondaryDocPreview)}
                              >
                                View Supporting Document
                              </button>
                            ) : (
                              <span className="verification-file-button disabled">Supporting Document</span>
                            )}
                          </article>
                        </div>

                        <section className="verification-approved-box verification-approved-note">
                          <p className="verification-approved-label">Admin Note</p>
                          {/* Without a typed note this used to read "Verified by
                              <admin username> on <raw timestamp>". */}
                          <p className="verification-approved-value mb-0">
                            {verificationAccount.verificationSubmission?.reviewNote ||
                              (approvedOn ? `Approved by the admin team on ${approvedOn}.` : "Approved by the admin team.")}
                          </p>
                        </section>
                      </div>
                    </div>
                  </div>
                    );
                  })()
                ) : pendingVerificationSubmission ? (
                  <div className="verification-wrap verification-approved-wrap">
                    <div className="verification-card verification-approved-card">
                      <div className="verification-card-head">Verification Under Review</div>
                      <div className="verification-approved-body">
                        <section className="verification-approved-banner verification-pending-banner">
                          <span className="gg-status-badge gg-status-pending">Under Review</span>
                          <h2>Your documents have been submitted</h2>
                          <p>
                            The verification form is locked while an admin reviews your documents.
                            You will receive a notification after a decision is made.
                          </p>
                        </section>

                        <div className="verification-approved-grid">
                          <article className="verification-approved-box">
                            <p className="verification-approved-label">Primary ID</p>
                            <p className="verification-approved-value">
                              {verificationAccount.verificationSubmission.primaryIdName || "Primary ID submitted"}
                            </p>
                          </article>
                          <article className="verification-approved-box">
                            <p className="verification-approved-label">Supporting Document</p>
                            <p className="verification-approved-value">
                              {verificationAccount.verificationSubmission.secondaryDocName ||
                                "Supporting document submitted"}
                            </p>
                          </article>
                        </div>

                        <section className="verification-approved-box verification-approved-note">
                          <p className="verification-approved-label">Submission Status</p>
                          <p className="verification-approved-value mb-0">
                            Submitted {formatTimestamp(verificationAccount.verificationSubmission.submittedAt, "for admin review")}.
                            You can submit new documents only if this request is rejected.
                          </p>
                        </section>
                      </div>
                    </div>
                  </div>
                ) : (
                  <div className="verification-wrap">
                    <div className="verification-card">
                      <div className="verification-card-head">Submit Verification Documents</div>
                      <form className="p-3 p-md-4" onSubmit={handleVerificationSubmit}>
                        {verificationAccount?.verificationSubmission?.status === "Rejected" && (
                          <div className="verification-rejected-note mb-3" role="status">
                            <strong>Your last submission was rejected.</strong>{" "}
                            {verificationAccount.verificationSubmission.reviewNote
                              ? `Reason: \u201c${verificationAccount.verificationSubmission.reviewNote}\u201d `
                              : ""}
                            Fix this and submit again; an admin will review it.
                          </div>
                        )}
                        <div className="verification-note mb-3">
                          <p className="mb-0 small">
                            <strong>Why get verified?</strong>{" "}
                            {isHouseholdVerification
                              ? "Verification helps workers trust that job postings come from a reviewed household account."
                              : "Verified workers appear higher in smart matching and help households trust your profile faster."}
                          </p>
                        </div>
                        <div className="mb-3">
                          <label className="form-label fw-semibold" htmlFor="primaryIdType">
                            Which government ID are you uploading?
                          </label>
                          <select
                            id="primaryIdType"
                            name="primaryIdType"
                            className="form-select"
                            value={verificationForm.primaryIdType || ""}
                            onChange={handleVerificationChange}
                          >
                            <option value="">---Select ID Type---</option>
                            {GOVERNMENT_ID_TYPES.map(({ value, label }) => (
                              <option key={value} value={value}>
                                {label}
                              </option>
                            ))}
                          </select>
                          {verificationForm.primaryIdType === "other" && (
                            <div className="mt-2">
                              <label className="form-label fw-semibold" htmlFor="primaryIdOtherName">
                                Name the ID
                              </label>
                              <input
                                id="primaryIdOtherName"
                                type="text"
                                name="primaryIdOtherName"
                                className="form-control"
                                placeholder="e.g. PRC Professional ID"
                                maxLength={255}
                                value={verificationForm.primaryIdOtherName || ""}
                                onChange={handleVerificationChange}
                              />
                            </div>
                          )}
                        </div>
                        <div className="mb-3">
                          <label className="form-label fw-semibold" htmlFor="primaryIdNumber">
                            ID number
                          </label>
                          <input
                            id="primaryIdNumber"
                            type="text"
                            name="primaryIdNumber"
                            className="form-control"
                            placeholder="e.g. N01-23-456789"
                            maxLength={64}
                            autoComplete="off"
                            required
                            value={verificationForm.primaryIdNumber || ""}
                            onChange={handleVerificationChange}
                            aria-describedby="primaryIdNumberHelp"
                          />
                          <p className="form-text mb-0" id="primaryIdNumberHelp">
                            Type it exactly as printed on the ID. Only admins see it.
                          </p>
                        </div>
                        <div className="mb-3">
                          <label className="form-label fw-semibold">Primary ID Document</label>
                          <input
                            type="file"
                            className="form-control"
                            name="primaryId"
                            onChange={handleVerificationChange}
                          />
                          <p className="form-text mb-0">Upload a clear photo or scan of the ID you chose above.</p>
                          {verificationForm.primaryIdName && (
                            <p className="small text-muted mt-1 mb-0">Selected: {verificationForm.primaryIdName}</p>
                          )}
                        </div>
                        <div className="mb-3">
                          <label className="form-label fw-semibold">Supporting Document</label>
                          <input
                            type="file"
                            className="form-control"
                            name="secondaryDoc"
                            onChange={handleVerificationChange}
                          />
                          <p className="form-text mb-0">
                            {" "}
                            Accepted: Barangay clearance, NBI clearance, certificate of employment, etc.{" "}
                          </p>
                          {verificationForm.secondaryDocName && (
                            <p className="small text-muted mt-1 mb-0">Selected: {verificationForm.secondaryDocName}</p>
                          )}
                        </div>
                        <div className="mb-3">
                          <label className="form-label fw-semibold">Additional Notes (Optional)</label>
                          <textarea
                            className="form-control"
                            rows="3"
                            name="notes"
                            placeholder="Add any notes about your submitted documents..."
                            value={verificationForm.notes}
                            onChange={handleVerificationChange}
                          />
                        </div>
                        <div className="d-flex gap-2">
                          <button type="submit" className="btn btn-primary">
                            {" "}
                            Submit Documents{" "}
                          </button>
                          <button
                            type="button"
                            className="btn btn-outline-secondary"
                            onClick={isHouseholdVerification ? openHouseholdDashboard : openWorkerDashboard}
                          >
                            {" "}
                            Cancel{" "}
                          </button>
                        </div>
                      </form>
                    </div>
                  </div>
                )}
              </div>
            </div>
          </section>
        )}
        {view === "worker-notifications" && (
          <section className="worker-dashboard worker-notifications-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openWorkerDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openAllWorkerFindJobs}>
                    {navIcon("search")}
                    <span>Find Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerApplications}>
                    {navIcon("applications")}
                    <span>My Applications</span>
                    {workerApplicationUnreadCount > 0 && (
                      <span className="nav-count-badge">{workerApplicationUnreadCount}</span>
                    )}
                  </button>
                  <button className="worker-nav-item" onClick={openWorkerMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openWorkerGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item active">
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {workerUnreadCount > 0 && <span className="nav-count-badge">{workerUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="worker-notifications-header">
                  <div>
                    <h1>Notifications</h1>
                    <p className="worker-notifications-count mb-0">
                      {workerUnreadCount > 0 ? `${workerUnreadCount} unread` : "You're all caught up."}
                    </p>
                  </div>
                  <button
                    className="btn btn-outline-secondary worker-mark-read-button"
                    type="button"
                    disabled={workerUnreadCount === 0}
                    onClick={() => markAllNotificationsRead(workerNotificationsWithReadState)}
                  >
                    Mark all as read
                  </button>
                </div>
                {currentWorker?.verification !== "Verified" && (
                  <div className="alert alert-warning mt-3 mb-0 py-2">
                    Your account is not verified yet. Please complete verification to become eligible for hiring and
                    priority matching.
                  </div>
                )}
                <div className="worker-notifications-list">
                  {workerHireRequestCards.map((job) => (
                    <article
                      className={`notification-card worker-hire-request-card is-clickable ${job.unread ? "unread" : ""}`}
                      key={`hire-request-${job.applicationId || job.notificationId || job.id}`}
                      role="button"
                      tabIndex={0}
                      aria-label={`Hire request${job.unread ? ", unread" : ""}: open details`}
                      onClick={() => {
                        if (job.notificationId) {
                          markNotificationRead(job.notificationId);
                        }
                        setWorkerHireRequestPreview(job);
                      }}
                      onKeyDown={(event) => {
                        if (event.target !== event.currentTarget) return;
                        if (event.key === "Enter" || event.key === " ") {
                          event.preventDefault();
                          event.currentTarget.click();
                        }
                      }}
                    >
                      <div className="worker-hire-request-head">
                        <div>
                          <p className="small text-muted mb-1">
                            {formatNotificationTime(job.updatedAt || job.appliedAt)}
                          </p>
                          <h2 className="h6 mb-1">Hire request</h2>
                          <p className="mb-0">
                            {job.notificationMessage || (
                              <>
                                {job.householdName || "A household"} wants to hire you for{" "}
                                <strong>{job.jobTitle || job.serviceType}</strong>.
                              </>
                            )}
                          </p>
                        </div>
                        <div className="worker-notification-head-actions">
                          <span className="badge text-bg-warning">Needs your response</span>
                          <div
                            className="household-notification-menu-wrap"
                            onClick={(event) => event.stopPropagation()}
                          >
                            <button
                              aria-expanded={
                                workerNotificationMenuId ===
                                (job.notificationId || `hire-request-${job.applicationId || job.id}`)
                              }
                              aria-haspopup="menu"
                              aria-label="Actions for hire request"
                              className="household-notification-menu-button"
                              disabled={
                                workerNotificationDeletingId ===
                                (job.notificationId || `hire-request-${job.applicationId || job.id}`)
                              }
                              type="button"
                              onClick={(event) => {
                                event.stopPropagation();
                                const menuId = job.notificationId || `hire-request-${job.applicationId || job.id}`;
                                setWorkerNotificationMenuId((currentId) =>
                                  currentId === menuId ? null : menuId,
                                );
                              }}
                            >
                              <span aria-hidden="true">⋮</span>
                            </button>
                            {workerNotificationMenuId ===
                              (job.notificationId || `hire-request-${job.applicationId || job.id}`) && (
                              <div className="household-notification-menu" role="menu">
                                <button
                                  role="menuitem"
                                  type="button"
                                  onClick={() => {
                                    setWorkerNotificationMenuId(null);
                                    if (job.notificationId) {
                                      markNotificationRead(job.notificationId);
                                    }
                                    setWorkerHireRequestPreview(job);
                                  }}
                                >
                                  View details
                                </button>
                                <button
                                  className="danger"
                                  role="menuitem"
                                  type="button"
                                  onClick={() => deleteWorkerNotification(job)}
                                >
                                  Delete
                                </button>
                              </div>
                            )}
                          </div>
                        </div>
                      </div>
                      <div className="worker-hire-request-details">
                        <div>
                          <span>Job type</span>
                          <strong>{job.serviceType || "Service"}</strong>
                        </div>
                        <div>
                          <span>Schedule</span>
                          <strong>{formatJobDate(job.jobStartDate) || job.scheduleType || "Not set"}</strong>
                        </div>
                        <div>
                          <span>Location</span>
                          <strong>{formatLocation(job.barangay, job.streetAddress) || "Not set"}</strong>
                        </div>
                        <div>
                          <span>Distance</span>
                          <strong>{getWorkerJobDistanceLabel(job) || "Not available"}</strong>
                        </div>
                        <div>
                          <span>Rate</span>
                          <strong>{formatRate(job.offeredRate, job.rateType)}</strong>
                        </div>
                        <div>
                          <span>Household</span>
                          <strong>{job.householdName || job.householdUsername || "Household"}</strong>
                        </div>
                      </div>
                      {job.description && (
                        <div className="worker-hire-request-description">
                          <span>Description</span>
                          <p>{job.description}</p>
                        </div>
                      )}
                    </article>
                  ))}
                  {workerNotificationGroups.map((group) => (
                    <React.Fragment key={group.label}>
                      <h2 className="worker-notifications-group">{group.label}</h2>
                  {group.items.map((item) => (
                    <article
                      className={`notification-card worker-notification-item is-clickable ${item.unread ? "unread" : ""}`}
                      key={item.id}
                      role="button"
                      tabIndex={0}
                      aria-label={`${item.title}${item.unread ? ", unread" : ""}: open`}
                      onClick={() => openWorkerNotification(item)}
                      onKeyDown={(event) => {
                        if (event.target !== event.currentTarget) return;
                        if (event.key === "Enter" || event.key === " ") {
                          event.preventDefault();
                          openWorkerNotification(item);
                        }
                      }}
                    >
                      <div className="worker-notification-copy">
                        <p className="small text-muted mb-1">
                          {item.unread && <span className="worker-notification-new">New</span>}
                          {formatNotificationTime(item.date, { timeOnly: group.label !== "Earlier" })}
                        </p>
                        <h2 className="h6 mb-1">{item.title}</h2>
                        <p className="mb-0">{item.message}</p>
                      </div>
                      <div
                        className="household-notification-menu-wrap"
                        onClick={(event) => event.stopPropagation()}
                      >
                        <button
                          aria-expanded={workerNotificationMenuId === item.id}
                          aria-haspopup="menu"
                          aria-label={`Actions for ${item.title}`}
                          title="Notification actions"
                          className="household-notification-menu-button"
                          disabled={workerNotificationDeletingId === item.id}
                          type="button"
                          onClick={(event) => {
                            event.stopPropagation();
                            setWorkerNotificationMenuId((currentId) =>
                              currentId === item.id ? null : item.id,
                            );
                          }}
                        >
                          <span aria-hidden="true">⋮</span>
                        </button>
                        {workerNotificationMenuId === item.id && (
                          <div className="household-notification-menu" role="menu">
                            <button
                              role="menuitem"
                              type="button"
                              onClick={() => openWorkerNotificationPreview(item)}
                            >
                              View details
                            </button>
                            <button
                              className="danger"
                              role="menuitem"
                              type="button"
                              onClick={() => deleteWorkerNotification(item)}
                            >
                              Delete
                            </button>
                          </div>
                        )}
                      </div>
                    </article>
                  ))}
                    </React.Fragment>
                  ))}
                  {workerHireRequestCards.length === 0 && workerGeneralNotifications.length === 0 && (
                    <article className="notification-card">
                      <h2 className="h6 mb-1">No notifications yet</h2>
                      <p className="mb-0 text-muted">Hire requests and job updates will appear here.</p>
                    </article>
                  )}
                </div>
                {workerNotificationPreview && (
                  <div
                    className="worker-hire-request-modal-backdrop"
                    role="presentation"
                    onClick={() => setWorkerNotificationPreview(null)}
                  >
                    <section
                      className="worker-hire-request-modal worker-notification-modal"
                      role="dialog"
                      aria-modal="true"
                      aria-labelledby="worker-notification-modal-title"
                      onClick={(event) => event.stopPropagation()}
                    >
                      <div className="worker-hire-request-modal-head">
                        <div>
                          <p className="small text-muted mb-1">
                            {formatNotificationTime(workerNotificationPreview.date)}
                          </p>
                          <h2 id="worker-notification-modal-title">
                            {workerNotificationPreview.title || "Notification"}
                          </h2>
                        </div>
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => setWorkerNotificationPreview(null)}
                        >
                          Close
                        </button>
                      </div>
                      <p className="worker-notification-modal-message">{workerNotificationPreview.message}</p>
                      {workerNotificationDestination(workerNotificationPreview) && (
                        <div className="worker-hire-request-actions">
                          <button
                            className="btn btn-outline-secondary btn-sm"
                            type="button"
                            onClick={() => {
                              const destination = workerNotificationDestination(workerNotificationPreview);
                              setWorkerNotificationPreview(null);
                              destination.open();
                            }}
                          >
                            {workerNotificationDestination(workerNotificationPreview).label}
                          </button>
                        </div>
                      )}
                    </section>
                  </div>
                )}
                {workerHireRequestPreviewJob && (
                  <div
                    className="worker-hire-request-modal-backdrop"
                    role="presentation"
                    onClick={() => setWorkerHireRequestPreview(null)}
                  >
                    <section
                      className="worker-hire-request-modal"
                      role="dialog"
                      aria-modal="true"
                      aria-labelledby="worker-hire-request-modal-title"
                      onClick={(event) => event.stopPropagation()}
                    >
                      <div className="worker-hire-request-modal-head">
                        <div>
                          <p className="small text-muted mb-1">
                            {formatDateTime(
                              workerHireRequestPreviewJob.updatedAt || workerHireRequestPreviewJob.appliedAt,
                            )}
                          </p>
                          <h2 id="worker-hire-request-modal-title">Hire request details</h2>
                          <p>
                            {workerHireRequestPreviewJob.householdName || "A household"} wants to hire you for{" "}
                            <strong>{workerHireRequestPreviewJob.jobTitle || workerHireRequestPreviewJob.serviceType}</strong>.
                          </p>
                        </div>
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => setWorkerHireRequestPreview(null)}
                        >
                          Close
                        </button>
                      </div>
                      <div className="worker-hire-request-details">
                        <div>
                          <span>Job title</span>
                          <strong>{workerHireRequestPreviewJob.jobTitle || "Job request"}</strong>
                        </div>
                        <div>
                          <span>Job type</span>
                          <strong>{workerHireRequestPreviewJob.serviceType || "Service"}</strong>
                        </div>
                        <div>
                          <span>Schedule</span>
                          <strong>
                            {formatJobDate(workerHireRequestPreviewJob.jobStartDate) || workerHireRequestPreviewJob.scheduleType || "Not set"}
                          </strong>
                        </div>
                        <div>
                          <span>Location</span>
                          <strong>
                            {formatLocation(workerHireRequestPreviewJob.barangay, workerHireRequestPreviewJob.streetAddress) ||
                              "Not set"}
                          </strong>
                        </div>
                        <div>
                          <span>Distance</span>
                          <strong>{getWorkerJobDistanceLabel(workerHireRequestPreviewJob) || "Not available"}</strong>
                        </div>
                        <div>
                          <span>Rate</span>
                          <strong>{formatRate(workerHireRequestPreviewJob.offeredRate, workerHireRequestPreviewJob.rateType)}</strong>
                        </div>
                        <div>
                          <span>Household</span>
                          <strong>
                            {workerHireRequestPreviewJob.householdName ||
                              workerHireRequestPreviewJob.householdUsername ||
                              "Household"}
                          </strong>
                        </div>
                      </div>
                      {workerHireRequestPreviewJob.description && (
                        <div className="worker-hire-request-description">
                          <span>Description</span>
                          <p>{workerHireRequestPreviewJob.description}</p>
                        </div>
                      )}
                      <div className="worker-hire-request-description">
                        <span>Reference images</span>
                        <div className="worker-hire-request-images">
                          {renderWorkerJobImages(workerHireRequestPreviewJob)}
                        </div>
                      </div>
                      <div className="worker-hire-request-actions">
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => {
                            const jobId = workerHireRequestPreviewJob.id;
                            setWorkerHireRequestPreview(null);
                            openWorkerJobDetail(jobId);
                          }}
                        >
                          View Details
                        </button>
                        {/* Answer it here: the popup only offered Close and View
                            Details, so accepting took an extra page (full audit,
                            2026-11-16). Only while the request still waits. */}
                        {workerHireRequestPreviewIsOpen && (
                          <>
                            <button
                              className="btn btn-outline-danger btn-sm"
                              type="button"
                              onClick={async () => {
                                const applicationId = workerHireRequestPreviewJob.applicationId;
                                const confirmed = await confirmDialog({
                                  title: "Reject this hire request?",
                                  message: "The household is told you declined. This can't be undone.",
                                  confirmLabel: "Reject request",
                                  tone: "danger",
                                });
                                if (confirmed) {
                                  setWorkerHireRequestPreview(null);
                                  handleWorkerHireDecision(applicationId, "reject");
                                }
                              }}
                            >
                              Reject Request
                            </button>
                            <button
                              className="btn btn-success btn-sm"
                              type="button"
                              onClick={() => {
                                const applicationId = workerHireRequestPreviewJob.applicationId;
                                setWorkerHireRequestPreview(null);
                                handleWorkerHireDecision(applicationId, "accept");
                              }}
                            >
                              Accept Request
                            </button>
                          </>
                        )}
                      </div>
                    </section>
                  </div>
                )}
              </div>
            </div>
          </section>
        )}
        {view === "admin-dashboard" && (
          <section className="worker-dashboard admin-dashboard-page">
            <div className="worker-layout">
              <DashboardSidebar
                brand="Admin Panel"
                items={buildAdminNavItems({
                  adminSection,
                  openAdminDashboard,
                  openAdminCredentials,
                  openAdminWorkersHistory,
                  openAdminAccount,
                })}
                footerAction={{ label: "Log Out", onClick: handleLogout }}
              />
              <div className="worker-content">
                <div className="worker-topbar">
                  <h1 className="h4 mb-0">
                    {adminSection === "history"
                      ? "Workers History"
                      : adminSection === "account"
                        ? "My Account"
                        : adminSection === "credentials"
                          ? "Worker Credentials"
                          : "Verification Dashboard"}
                  </h1>
                  <div className="worker-user-meta d-flex align-items-center gap-2">
                    <span className="badge text-bg-dark">Admin</span>
                    <button className="btn btn-outline-secondary btn-sm" type="button" onClick={goBack}>
                      {" "}
                      Back{" "}
                    </button>
                    <button className="btn btn-outline-secondary btn-sm" type="button" onClick={handleLogout}>
                      {" "}
                      Log Out{" "}
                    </button>
                  </div>
                </div>
                {adminSection === "credentials" ? (
                  <div className="mt-3">
                    <AdminCredentialsQueue />
                  </div>
                ) : adminSection === "account" ? (
                  <div className="mt-3" style={{ maxWidth: 520 }}>
                    <ChangePasswordCard className="card border-0 shadow-sm" headClassName="card-header fw-bold" />
                  </div>
                ) : adminSection === "verification" ? (
                  <React.Fragment>
                    <div className="row g-3 mt-1">
                      <div className="col-md-6 col-xl-3">
                        <div className="metric-card">
                          <p className="metric-label mb-1">Pending</p>
                          <p className="metric-value mb-0">{pendingVerificationRequests.length}</p>
                        </div>
                      </div>
                      <div className="col-md-6 col-xl-3">
                        <div className="metric-card">
                          <p className="metric-label mb-1">Under Review</p>
                          <p className="metric-value mb-0">
                            {verificationRequests.filter((item) => item.status === "Under Review").length}
                          </p>
                        </div>
                      </div>
                      <div className="col-md-6 col-xl-3">
                        <div className="metric-card">
                          <p className="metric-label mb-1">Approved</p>
                          <p className="metric-value mb-0">{approvedVerificationRequests.length}</p>
                        </div>
                      </div>
                      <div className="col-md-6 col-xl-3">
                        <div className="metric-card">
                          <p className="metric-label mb-1">Rejected</p>
                          <p className="metric-value mb-0">{rejectedVerificationRequests.length}</p>
                        </div>
                      </div>
                    </div>
                    <div className="card border-0 shadow-sm mt-4">
                      <div className="card-header bg-white d-flex justify-content-between align-items-center">
                        <h2 className="h6 mb-0 fw-bold">Account Verification Requests</h2>
                        <span className="small text-muted">{verificationRequests.length} total</span>
                      </div>
                      <div className="px-3 pt-3">
                        <VerificationRoleTabs
                          requests={verificationRequests}
                          value={adminVerificationRoleFilter}
                          onChange={setAdminVerificationRoleFilter}
                        />
                      </div>
                      <div className="p-3 d-grid gap-3">
                        {visibleAdminVerificationRequests.length > 0 ? (
                          visibleAdminVerificationRequests.map((request) => (
                            <article
                              className={`verification-admin-card ${selectedVerificationRequestId === request.id ? "selected" : ""}`}
                              key={request.id}
                              role="button"
                              tabIndex={0}
                              onClick={() => openVerificationRequest(request.id)}
                              onKeyDown={(event) => {
                                if (event.key === "Enter" || event.key === " ") {
                                  openVerificationRequest(request.id);
                                }
                              }}
                            >
                              <div className="d-flex justify-content-between align-items-start gap-3 flex-wrap">
                                <div>
                                  <h3 className="h6 mb-1">{request.workerName}</h3>
                                  <p className="small text-muted mb-1">@{request.workerUsername}</p>
                                  <p className="small mb-1 text-capitalize">
                                    <strong>Account:</strong> {request.accountRole}
                                  </p>
                                  <p className="small mb-1">
                                    <strong>Status:</strong> {request.status}
                                  </p>
                                  <p className="small mb-1">
                                    <strong>Submitted:</strong> {formatTimestamp(request.submittedAt)}
                                  </p>
                                  {request.reviewedAt && (
                                    <p className="small mb-1">
                                      <strong>Reviewed:</strong> {formatTimestamp(request.reviewedAt)}
                                    </p>
                                  )}
                                  {request.reviewNote && (
                                    <p className="small mb-0">
                                      <strong>Admin Note:</strong> {request.reviewNote}
                                    </p>
                                  )}
                                  <div className="mt-2">
                                    <VerificationBanFlag request={request} />
                                  </div>
                                </div>
                                <span
                                  className={`badge ${request.status === "Approved" ? "text-bg-success" : request.status === "Rejected" ? "text-bg-danger" : "text-bg-warning"}`}
                                >
                                  {request.status}
                                </span>
                              </div>
                              <div className="row g-2 mt-2">
                                <div className="col-md-4">
                                  <div className="verification-note h-100">
                                    <p className="small fw-semibold mb-1">Primary ID</p>
                                    <p className="mb-0 small">{request.primaryIdName}</p>
                                    {request.primaryIdNumber && (
                                      <p className="mb-0 small">No. {request.primaryIdNumber}</p>
                                    )}
                                    {request.primaryIdPreview && (
                                      <button
                                        type="button"
                                        className="btn btn-outline-primary btn-sm mt-2"
                                        onClick={(event) => {
                                          event.stopPropagation();
                                          openFilePreview(request.primaryIdPreview);
                                        }}
                                      >
                                        Open Primary ID
                                      </button>
                                    )}
                                  </div>
                                </div>
                                <div className="col-md-4">
                                  <div className="verification-note h-100">
                                    <p className="small fw-semibold mb-1">Supporting Doc</p>
                                    <p className="mb-0 small">{request.secondaryDocName}</p>
                                    {request.secondaryDocPreview && (
                                      <button
                                        type="button"
                                        className="btn btn-outline-primary btn-sm mt-2"
                                        onClick={(event) => {
                                          event.stopPropagation();
                                          openFilePreview(request.secondaryDocPreview);
                                        }}
                                      >
                                        Open Supporting Document
                                      </button>
                                    )}
                                  </div>
                                </div>
                                <div className="col-md-4">
                                  <div className="verification-note h-100">
                                    <p className="small fw-semibold mb-1">Notes</p>
                                    <p className="mb-0 small">{request.notes || "No additional notes provided."}</p>
                                  </div>
                                </div>
                              </div>
                              {request.status === "Pending" || request.status === "Under Review" ? (
                                <div className="d-flex gap-2 mt-3 flex-wrap">
                                  <button
                                    type="button"
                                    className="btn btn-success btn-sm"
                                    onClick={() => handleAdminApproveVerification(request.id)}
                                  >
                                    {" "}
                                    Approve{" "}
                                  </button>
                                  <button
                                    type="button"
                                    className="btn btn-outline-danger btn-sm"
                                    onClick={() => handleAdminRejectVerification(request.id)}
                                  >
                                    {" "}
                                    Reject{" "}
                                  </button>
                                </div>
                              ) : null}
                            </article>
                          ))
                        ) : (
                          <div className="text-center text-muted py-4">
                            {verificationRequests.length > 0
                              ? `No ${adminVerificationRoleFilter === "household" ? "household" : "worker"} verification requests.`
                              : "No verification requests yet."}
                          </div>
                        )}
                      </div>
                    </div>
                  </React.Fragment>
                ) : (
                  <div className="card border-0 shadow-sm mt-4">
                    <div className="card-header bg-white d-flex justify-content-between align-items-center">
                      <h2 className="h6 mb-0 fw-bold">Workers History</h2>
                      <span className="small text-muted">Verified and submitted workers</span>
                    </div>
                    <div className="table-responsive">
                      <table className="table align-middle mb-0">
                        <thead>
                          <tr>
                            <th>Worker</th>
                            <th>Verification</th>
                            <th>Submitted</th>
                            <th>Reviewed By</th>
                          </tr>
                        </thead>
                        <tbody>
                          {adminVisibleWorkers.length > 0 ? (
                            adminVisibleWorkers.map((worker) => (
                              <tr key={worker.id}>
                                <td>{getDisplayName(worker.firstName, worker.lastName, worker.username)}</td>
                                <td>
                                  <span
                                    className={`badge ${worker.verification === "Verified" ? "text-bg-success" : worker.verification === "Under Review" ? "text-bg-warning" : "text-bg-secondary"}`}
                                  >
                                    {worker.verification || "Not Yet Verified"}
                                  </span>
                                </td>
                                <td>{formatTimestamp(worker.verificationSubmission?.submittedAt, "None")}</td>
                                <td>{worker.verificationReviewedBy || "Not reviewed yet"}</td>
                              </tr>
                            ))
                          ) : (
                            <tr>
                              <td colSpan="4" className="text-center text-muted py-4">
                                {" "}
                                No verified or registered workers to display.{" "}
                              </td>
                            </tr>
                          )}
                        </tbody>
                      </table>
                    </div>
                  </div>
                )}
              </div>
            </div>
          </section>
        )}
        {view === "household-post-job" && (
          <section className="worker-dashboard household-post-job-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item active">{navIcon("post-job")}
                    <span>Post a Job</span></button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="profile-card household-post-job-card">
                  <h1 className="household-post-job-title">Post a New Job</h1>
                  {postingBlocked && (
                    <div className="household-post-blocked" role="alert">
                      <p>
                        <strong>
                          {postingStatus.kind === "rate" ? "Rate your worker first." : "Finish your last job first."}
                        </strong>{" "}
                        {postingStatus.message}
                      </p>
                      <button
                        type="button"
                        className="btn btn-sm btn-success"
                        onClick={postingStatus.kind === "rate" ? openHouseholdMyJobs : openHouseholdDashboard}
                      >
                        {postingStatus.kind === "rate" ? "Go to My Jobs" : "Go to the job"}
                      </button>
                    </div>
                  )}
                  {!householdCanPostJobs && (
                    <div className="household-post-blocked" role="alert">
                      <p>
                        <strong>
                          {currentHousehold?.verificationStage === "pending_review"
                            ? "Your verification is being reviewed."
                            : "Verify your household account first."}
                        </strong>{" "}
                        {currentHousehold?.verificationStage === "pending_review"
                          ? "You can post a job once the admin team approves it."
                          : "Only verified households can post jobs, so workers know the job is real."}
                      </p>
                      <button type="button" className="btn btn-sm btn-success" onClick={openHouseholdGetVerified}>
                        {currentHousehold?.verificationStage === "pending_review" ? "See verification" : "Get verified"}
                      </button>
                    </div>
                  )}
                  <form className="p-3 p-md-4 household-job-form-shell" noValidate onSubmit={handleHouseholdJobSubmit}>
                    <div className="row g-3 household-job-fields">
                      <p className="col-12 household-job-required-note small text-muted">
                        Fields marked <span className="required-mark" aria-hidden="true">*</span> are required.
                      </p>
                      <div className="col-12">
                        <label className="form-label fw-semibold" htmlFor="household-job-title">
                          Job Title <span className="form-optional">Optional</span>
                        </label>
                        <input
                          id="household-job-title"
                          type="text"
                          name="jobTitle"
                          className="form-control"
                          placeholder="e.g. House Cleaning - 3 Bedroom"
                          value={householdJobForm.jobTitle}
                          onChange={handleHouseholdJobChange}
                        />
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-service">
                          Service Type <RequiredMark filled={hasAnswer(householdJobForm.serviceType)} />
                        </label>
                        <select
                          id="household-job-service"
                          name="serviceType"
                          className={`form-select ${householdJobErrors.serviceType ? "is-invalid" : ""}`}
                          value={householdJobForm.serviceType}
                          onChange={handleHouseholdJobChange}
                          aria-required="true"
                        >
                          <option value="">---Select Service---</option>
                          {SKILLS.map((skill) => (
                            <option key={skill} value={skill}>
                              {skill}
                            </option>
                          ))}
                        </select>
                        {householdJobErrors.serviceType && (
                          <div className="invalid-feedback d-block">{householdJobErrors.serviceType}</div>
                        )}
                        {householdJobForm.serviceType === "Other" && (
                          <div className="mt-2">
                            <label className="form-label fw-semibold" htmlFor="customServiceType">
                              Specify Service Type <RequiredMark filled={hasAnswer(householdJobForm.customServiceType)} />
                            </label>
                            <input
                              id="customServiceType"
                              type="text"
                              name="customServiceType"
                              className={`form-control ${householdJobErrors.customServiceType ? "is-invalid" : ""}`}
                              placeholder="e.g. Pet Grooming, Massage, etc."
                              maxLength={100}
                              required
                              value={householdJobForm.customServiceType || ""}
                              onChange={handleHouseholdJobChange}
                            />
                            {householdJobErrors.customServiceType && (
                              <div className="invalid-feedback d-block">{householdJobErrors.customServiceType}</div>
                            )}
                            <div className="form-text text-end">
                              {(householdJobForm.customServiceType || "").length}/100
                            </div>
                          </div>
                        )}
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-schedule">
                          Schedule Type
                        </label>
                        <select
                          id="household-job-schedule"
                          name="scheduleType"
                          className="form-select"
                          value={householdJobForm.scheduleType}
                          onChange={handleHouseholdJobChange}
                        >
                          <option>One-Time</option>
                          <option>Part-Time</option>
                          <option>Full-Time</option>
                        </select>
                      </div>
                      <div className="col-12">
                        <label className="form-label fw-semibold" htmlFor="household-job-description">
                          Job Description <span className="form-optional">Optional</span>
                        </label>
                        <textarea
                          id="household-job-description"
                          name="description"
                          className="form-control"
                          rows="3"
                          placeholder="Describe the job in detail..."
                          value={householdJobForm.description}
                          onChange={handleHouseholdJobChange}
                        />
                      </div>
                      <div className="col-12">
                        <label className="form-label fw-semibold" htmlFor="household-job-requirements">
                          Qualifications / Requirements <span className="form-optional">Optional</span>
                        </label>
                        <textarea
                          id="household-job-requirements"
                          name="requirements"
                          className="form-control"
                          rows="2"
                          maxLength={1000}
                          placeholder="What should the worker have or be able to do? One per line (e.g. 2 years of cooking experience, own tools)"
                          value={householdJobForm.requirements}
                          onChange={handleHouseholdJobChange}
                        />
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-barangay">
                          Barangay
                        </label>
                        <select
                          id="household-job-barangay"
                          name="barangay"
                          className="form-select"
                          value={householdJobForm.barangay}
                          onChange={handleHouseholdJobChange}
                        >
                          <option value="">---Select Barangay---</option>
                          {renderBarangayOptions()}
                        </select>
                      </div>
                      <div className="col-md-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-street">
                          Street / House No.
                        </label>
                        <input
                          id="household-job-street"
                          type="text"
                          name="streetAddress"
                          className="form-control"
                          value={householdJobForm.streetAddress}
                          onChange={handleHouseholdJobChange}
                        />
                      </div>
                      <div className="col-md-4">
                        <label className="form-label fw-semibold" htmlFor="household-job-workers">
                          Workers Needed <RequiredMark filled={hasAnswer(householdJobForm.workersNeeded)} />
                        </label>
                        <input
                          id="household-job-workers"
                          type="number"
                          min="1"
                          max={MAX_WORKERS_NEEDED}
                          step="1"
                          name="workersNeeded"
                          className={`form-control ${householdJobErrors.workersNeeded ? "is-invalid" : ""}`}
                          value={householdJobForm.workersNeeded}
                          onChange={handleHouseholdJobChange}
                          aria-required="true"
                        />
                        {householdJobErrors.workersNeeded && (
                          <div className="invalid-feedback d-block">{householdJobErrors.workersNeeded}</div>
                        )}
                      </div>
                      {/* The rate and what it is per, side by side; Rate
                          Type used to sit a row below, under Workers Needed. */}
                      <div className="col-md-4 col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-rate">
                          Offered Rate <RequiredMark filled={hasAnswer(householdJobForm.offeredRate)} />
                        </label>
                        <input
                          id="household-job-rate"
                          type="number"
                          min="1"
                          step="0.01"
                          name="offeredRate"
                          placeholder="e.g. 600"
                          className={`form-control ${
                            householdJobErrors.offeredRate ||
                            (householdJobForm.offeredRate !== "" && Number(householdJobForm.offeredRate) < 1)
                              ? "is-invalid"
                              : ""
                          }`}
                          value={householdJobForm.offeredRate}
                          onChange={handleHouseholdJobChange}
                          aria-required="true"
                        />
                        {(householdJobErrors.offeredRate ||
                          (householdJobForm.offeredRate !== "" && Number(householdJobForm.offeredRate) < 1)) && (
                          <div className="invalid-feedback d-block">
                            {householdJobErrors.offeredRate || "Enter a rate of at least PHP 1.00."}
                          </div>
                        )}
                      </div>
                      <div className="col-md-4 col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-rate-type">
                          Rate Type
                        </label>
                        <select
                          id="household-job-rate-type"
                          name="rateType"
                          className="form-select"
                          value={householdJobForm.rateType}
                          onChange={handleHouseholdJobChange}
                        >
                          <option>Per Day</option>
                          <option>Per Hour</option>
                          <option>Fixed Rate</option>
                        </select>
                      </div>
                      <div className="col-12">
                        <RateGuideHint
                          skill={
                            householdJobForm.serviceType === "Other"
                              ? householdJobForm.customServiceType
                              : householdJobForm.serviceType
                          }
                          rateType={householdJobForm.rateType}
                        />
                      </div>
                      <div className="col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-start">
                          Job Start Date <RequiredMark filled={hasAnswer(householdJobForm.jobStartDate)} />
                        </label>
                        <input
                          id="household-job-start"
                          type="date"
                          min={todayIsoDate}
                          name="jobStartDate"
                          className={`form-control ${householdJobErrors.jobStartDate ? "is-invalid" : ""}`}
                          aria-required="true"
                          value={householdJobForm.jobStartDate || ""}
                          onChange={handleHouseholdJobChange}
                        />
                        {householdJobErrors.jobStartDate && (
                          <div className="invalid-feedback d-block">{householdJobErrors.jobStartDate}</div>
                        )}
                      </div>
                      <div className="col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-end">
                          Job End Date <span className="form-optional">Optional</span>
                        </label>
                        {/* Can't be before the start: the calendar only kept
                            out past days, so an earlier end could be picked. */}
                        <input
                          id="household-job-end"
                          type="date"
                          min={householdJobForm.jobStartDate || todayIsoDate}
                          name="jobEndDate"
                          className={`form-control ${householdJobEndBeforeStart || householdJobErrors.jobEndDate ? "is-invalid" : ""}`}
                          value={householdJobForm.jobEndDate || ""}
                          onChange={handleHouseholdJobChange}
                        />
                        {(householdJobEndBeforeStart || householdJobErrors.jobEndDate) && (
                          <div className="invalid-feedback d-block">The end date can't be before the start date.</div>
                        )}
                      </div>
                      <div className="col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-start-time">
                          Start Time <span className="form-optional">Optional</span>
                        </label>
                        <input
                          id="household-job-start-time"
                          type="time"
                          name="startTime"
                          className={`form-control ${householdJobErrors.endTime ? "is-invalid" : ""}`}
                          value={householdJobForm.startTime || ""}
                          onChange={handleHouseholdJobChange}
                        />
                      </div>
                      <div className="col-6">
                        <label className="form-label fw-semibold" htmlFor="household-job-end-time">
                          End Time <span className="form-optional">Optional</span>
                        </label>
                        <input
                          id="household-job-end-time"
                          type="time"
                          name="endTime"
                          className={`form-control ${householdJobErrors.endTime ? "is-invalid" : ""}`}
                          value={householdJobForm.endTime || ""}
                          onChange={handleHouseholdJobChange}
                        />
                        {householdJobErrors.endTime && (
                          <div className="invalid-feedback d-block">{householdJobErrors.endTime}</div>
                        )}
                      </div>
                      <p className="col-12 small text-muted mb-0" id="household-job-days-hint">
                        {describeJobSpan(householdJobForm.jobStartDate, householdJobForm.jobEndDate)} Matching looks for
                        workers within 1 km of the job; you can widen this later from Edit Job.
                      </p>
                    </div>
                    <HouseholdJobMapPanel
                      captureHouseholdJobLocation={captureHouseholdJobLocation}
                      householdJobCoordinates={householdJobCoordinates}
                      householdJobLocationPreview={householdJobLocationPreview}
                      householdJobMapMode={householdJobMapMode}
                      householdJobMapRef={householdJobMapRef}
                      householdJobMapViewRef={householdJobMapViewRef}
                      loadLeafletAssets={loadLeafletAssets}
                      placeHouseholdJobPin={placeHouseholdJobPin}
                      setHouseholdJobMapMode={setHouseholdJobMapMode}
                      pinError={householdJobErrors.pin || ""}
                    />
                    <div className="household-reference-images">
                      <label className="form-label fw-semibold">
                        Reference Images <span className="form-optional">Optional</span>
                      </label>
                      <JobImageUpload maxImages={5} maxFileSize={5 * 1024 * 1024} onImagesChange={householdJobImages.onChange} />
                    </div>
                    <div className="household-post-actions-area">
                    {householdJobSubmitError && (
                      <div className="alert alert-danger household-job-submit-error" role="alert">
                        {householdJobSubmitError}
                      </div>
                    )}
                    {householdJobShowErrors && Object.keys(householdJobErrors).length > 0 && (
                      <p className="household-job-error-summary" role="alert">
                        Fix the fields marked in red, then press Post Job again.
                      </p>
                    )}
                    <div className="household-post-actions">
                      <button
                        type="submit"
                        className="btn btn-primary"
                        disabled={isSubmittingJob || postingBlocked || !householdCanPostJobs}
                      >
                        {isSubmittingJob ? "Posting..." : "Post Job"}
                      </button>
                      <button
                        type="button"
                        className="btn btn-outline-secondary"
                        onClick={openHouseholdDashboard}
                        disabled={isSubmittingJob}
                      >
                        Cancel
                      </button>
                    </div>
                    </div>
                  </form>
                </div>
              </div>
            </div>
          </section>
        )}
        {view === "household-profile" && (
          <section className="worker-dashboard profile-page household-profile-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item active">{navIcon("profile")}
                    <span>My Profile</span></button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="profile-container" aria-labelledby="household-profile-title">
                  <h1 className="household-profile-page-title">My Profile</h1>
                  <ProfileTabs
                    label="Profile sections"
                    idPrefix="household-profile"
                    value={householdProfileTab}
                    onChange={setHouseholdProfileTab}
                    tabs={[
                      { id: "profile", label: "Profile" },
                      { id: "feedback", label: "Feedback & Reviews" },
                      { id: "password", label: "Password" },
                    ]}
                  />
                  {householdProfileTab === "profile" && (
                  <div
                    className="profile-row"
                    role="tabpanel"
                    id="household-profile-panel-profile"
                    aria-labelledby="household-profile-tab-profile"
                  >
                  <section className="profile-column" aria-labelledby="household-profile-title">
                    <div className="profile-card profile-summary-card">
                      <header className="profile-card-header" id="household-profile-title">My Profile</header>
                      <div className="profile-summary-body text-center">
                        {householdProfileForm.profilePhotoPreview ? (
                          <img
                            src={householdProfileForm.profilePhotoPreview}
                            alt="Household profile"
                            className="profile-photo-large mb-2"
                          />
                        ) : (
                          <div className="profile-avatar mb-2">
                            {(householdProfileForm.firstName || "H").slice(0, 1).toUpperCase()}
                          </div>
                        )}
                        <h2 className="h5 mb-1">
                          {getDisplayName(
                            householdProfileForm.firstName,
                            householdProfileForm.lastName,
                            householdProfileForm.username,
                          )}
                        </h2>
                        <p className="text-muted mb-2">@{householdProfileForm.username || "household"}</p>
                        <div className="d-flex justify-content-center gap-2 flex-wrap">
                          <span className="badge text-bg-primary">Household</span>
                          <span
                            className={`badge ${currentHousehold?.verification === "Verified" ? "text-bg-success" : currentHousehold?.verification === "Rejected" ? "text-bg-danger" : "text-bg-warning"}`}
                          >
                            {currentHousehold?.verification || "Not Yet Verified"}
                          </span>
                        </div>
                      </div>
                      <div className="profile-summary-list">
                        <p><strong>Account Type:</strong> Household</p>
                        <p><strong>Barangay:</strong> {householdProfileForm.barangay || "Not set"}</p>
                        <p>
                          <strong>Phone Number:</strong>{" "}
                          {householdProfileForm.phone ? `+63 ${householdProfileForm.phone}` : "Not set"}
                        </p>
                        <p><strong>Email:</strong> {householdProfileForm.email || "Not set"}</p>
                      </div>
                    </div>
                  </section>
                  <section className="profile-edit-card" aria-labelledby="household-edit-profile-title">
                    <header className="profile-card-header" id="household-edit-profile-title">Edit Profile Information</header>
                      <form
                        className={`profile-edit-form ${householdProfileEditing ? "is-editing" : "is-locked"}`}
                        onSubmit={handleHouseholdProfileEditSubmit}
                      >
                        {!householdProfileEditing && (
                          <p className="household-profile-locked-note">
                            Press Edit Profile to change these details.
                          </p>
                        )}
                        <div className="profile-form-field profile-form-field-full">
                          <label className="form-label fw-semibold" htmlFor="household-profile-photo">Profile Photo</label>
                          <input
                            id="household-profile-photo"
                            type="file"
                            className="form-control"
                            name="profilePhoto"
                            accept="image/*"
                            disabled={!householdProfileEditing}
                            onChange={handleHouseholdProfileChange}
                          />
                          <p className="form-text mb-0">Accepted: JPG, PNG. Use a clear profile photo.</p>
                        </div>
                        <div className="profile-form-grid">
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-first-name">First Name</label>
                            <input
                              id="household-first-name"
                              type="text"
                              name="firstName"
                              className="form-control"
                              value={householdProfileForm.firstName}
                              disabled={!householdProfileEditing}
                              onChange={handleHouseholdProfileChange}
                            />
                          </div>
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-last-name">Last Name</label>
                            <input
                              id="household-last-name"
                              type="text"
                              name="lastName"
                              className="form-control"
                              value={householdProfileForm.lastName}
                              disabled={!householdProfileEditing}
                              onChange={handleHouseholdProfileChange}
                            />
                          </div>
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-username">Username</label>
                            <input
                              id="household-username"
                              type="text"
                              name="username"
                              className="form-control"
                              value={householdProfileForm.username}
                              disabled
                            />
                          </div>
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-email">Email</label>
                            <input
                              id="household-email"
                              type="email"
                              name="email"
                              className="form-control"
                              value={householdProfileForm.email}
                              disabled={!householdProfileEditing}
                              onChange={handleHouseholdProfileChange}
                            />
                          </div>
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-phone">Phone Number</label>
                            {/* The ten digits after +63, as at sign-up and on the
                                worker profile; it showed "9248273643". */}
                            <div className="input-group">
                              <span className="input-group-text">+63</span>
                              <input
                                id="household-phone"
                                type="tel"
                                name="phone"
                                className="form-control"
                                placeholder="9XXXXXXXXX"
                                inputMode="numeric"
                                maxLength={10}
                                value={householdProfileForm.phone}
                                disabled={!householdProfileEditing}
                                onChange={handleHouseholdProfileChange}
                              />
                            </div>
                          </div>
                          {householdProfileEditing && householdEmailChanged && (
                            <div className="profile-form-field">
                              <label className="form-label fw-semibold" htmlFor="household-email-password">
                                Current password
                              </label>
                              <input
                                id="household-email-password"
                                type="password"
                                name="currentPassword"
                                className="form-control"
                                autoComplete="current-password"
                                aria-describedby="household-email-password-hint"
                                value={householdProfileForm.currentPassword || ""}
                                onChange={handleHouseholdProfileChange}
                              />
                              <div id="household-email-password-hint" className="form-text">
                                Needed to change your email.
                              </div>
                            </div>
                          )}
                          <div className="profile-form-field">
                            <label className="form-label fw-semibold" htmlFor="household-barangay">Barangay</label>
                            <select
                              id="household-barangay"
                              name="barangay"
                              className="form-select"
                              value={householdProfileForm.barangay}
                              disabled={!householdProfileEditing}
                              onChange={handleHouseholdProfileChange}
                            >
                              <option value="">---Select Barangay---</option>
                              {renderBarangayOptions()}
                            </select>
                          </div>
                          <div className="profile-form-field profile-form-field-full">
                            <label className="form-label fw-semibold" htmlFor="household-street">Street / House No.</label>
                            <input
                              id="household-street"
                              type="text"
                              name="streetAddress"
                              className="form-control"
                              value={householdProfileForm.streetAddress}
                              disabled={!householdProfileEditing}
                              onChange={handleHouseholdProfileChange}
                            />
                          </div>
                        </div>
                        {householdProfileNotice && (
                          <p
                            className={`household-profile-notice ${householdProfileNotice.ok ? "is-ok" : "is-error"}`}
                            role={householdProfileNotice.ok ? "status" : "alert"}
                          >
                            {householdProfileNotice.message}
                          </p>
                        )}
                        <div className="profile-form-actions">
                          {householdProfileEditing && (
                            <button
                              type="button"
                              className="btn btn-outline-secondary"
                              onClick={cancelHouseholdProfileEdit}
                              disabled={isActionPending("household-profile-save")}
                            >
                              Cancel
                            </button>
                          )}
                          <button
                            className="btn btn-primary profile-save-button"
                            type="submit"
                            disabled={isActionPending("household-profile-save")}
                          >
                            {isActionPending("household-profile-save")
                              ? "Saving..."
                              : householdProfileEditing
                                ? "Save Changes"
                                : "Edit Profile"}
                          </button>
                        </div>
                      </form>
                  </section>
                  </div>
                  )}
                {householdProfileTab === "feedback" && (
                <section
                  className="profile-footer"
                  role="tabpanel"
                  id="household-profile-panel-feedback"
                  aria-labelledby="household-profile-tab-feedback"
                >
                  <h2 className="household-profile-feedback-title" id="household-profile-feedback-title">Feedback & Rating</h2>
                  {/* Finished jobs whose worker the household hasn't rated,
                      including those an automatic 3.5 stands in for: that
                      placeholder can still be replaced with a real rating. */}
                  {pendingHouseholdReviewJobs.length > 0 && (
                    <article className="profile-feedback-card household-rating-waiting">
                      <header className="profile-card-header feedback-header">
                        <span>Waiting for your rating</span>
                      </header>
                      <div className="p-3 d-grid gap-2">
                        {pendingHouseholdReviewJobs.flatMap((job) => {
                          // One line per hired worker still owed a rating.
                          const owed = getHiredWorkersForJob(job).filter((entry) => entry.canReview);
                          return (owed.length > 0 ? owed : [{ key: "unavailable", worker: null, review: null }]).map((entry) => {
                          const worker = entry.worker;
                          const workerName = worker
                            ? getDisplayName(worker.firstName, worker.lastName, worker.username)
                            : "Your worker";
                          const standIn = entry.review;
                          return (
                            <div className="review-item household-rating-waiting-item" key={`${job.id}-${entry.key}`}>
                              <div>
                                <p className="mb-1 fw-semibold">{workerName}</p>
                                <p className="mb-1 small text-muted">{job.jobTitle || job.serviceType}</p>
                                <p className="mb-0 small text-muted">
                                  {standIn?.isAutomatic
                                    ? "An automatic 3.5 stands in because the job wasn’t rated in time. Your rating replaces it."
                                    : "Not rated yet."}
                                </p>
                              </div>
                              <button
                                type="button"
                                className="btn btn-success btn-sm"
                                disabled={!worker}
                                onClick={() => openDashboardRateModal(job, worker)}
                              >
                                Rate now
                              </button>
                            </div>
                          );
                          });
                        })}
                      </div>
                    </article>
                  )}
                  <div className="profile-feedback-grid">
                    <article className="profile-feedback-card">
                      <header className="profile-card-header feedback-header">
                        <span>Feedback from Workers</span>
                        <button
                          type="button"
                          className="btn btn-light btn-sm rounded-pill"
                          onClick={openHouseholdFeedbackAll}
                        >
                          View All
                        </button>
                      </header>
                      <div className="p-3 d-grid gap-2">
                        {(currentHousehold?.receivedFeedback || []).slice(0, 2).length > 0 ? (
                          (currentHousehold?.receivedFeedback || []).slice(0, 2).map((review) => (
                            <div className="review-item" key={review.id || `${review.authorName}-${review.createdAt}`}>
                              <div className="d-flex justify-content-between gap-2">
                                <div>
                                  <p className="mb-1 fw-semibold">{review.authorName || "Masked Worker"}</p>
                                  <p className="mb-1 small text-muted">{review.feedback || review.comment || "No comment provided."}</p>
                                  <p className="mb-0 small text-muted">{reviewDay(review.createdAt || review.date)}</p>
                                </div>
                                <strong>{reviewScore(review) != null ? `${reviewScore(review).toFixed(1)}/5` : "Feedback"}</strong>
                              </div>
                            </div>
                          ))
                        ) : (
                          <div className="review-item">
                            <p className="mb-0 text-muted">No worker feedback yet.</p>
                          </div>
                        )}
                      </div>
                    </article>
                    <article className="profile-feedback-card">
                      <header className="profile-card-header feedback-header">
                        <span>Reviews You Submitted</span>
                        <button
                          type="button"
                          className="btn btn-light btn-sm rounded-pill"
                          onClick={openHouseholdReviewsAll}
                        >
                          View All
                        </button>
                      </header>
                      <div className="p-3 d-grid gap-2">
                        {householdWrittenReviews.slice(0, 2).length > 0 ? (
                          householdWrittenReviews.slice(0, 2).map((review) => (
                            <div className="review-item" key={review.id || `${review.targetName}-${review.createdAt}`}>
                              <div className="d-flex justify-content-between gap-2">
                                <div>
                                  <p className="mb-1 fw-semibold">{review.targetName || review.target || "Worker"}</p>
                                  {/* Which job: a worker hired twice had two
                                      reviews that couldn't be told apart. */}
                                  {review.jobTitle && <p className="mb-1 small fw-semibold">For {review.jobTitle}</p>}
                                  <p className="mb-1 small text-muted">{review.feedback || review.comment || "No comment provided."}</p>
                                  <p className="mb-0 small text-muted">{reviewDay(review.createdAt || review.date)}</p>
                                </div>
                                <strong>{reviewScore(review) != null ? `${reviewScore(review).toFixed(1)}/5` : "Feedback"}</strong>
                              </div>
                            </div>
                          ))
                        ) : (
                          <div className="review-item">
                            <p className="mb-0 text-muted">No submitted reviews yet.</p>
                          </div>
                        )}
                      </div>
                    </article>
                  </div>
                </section>
                )}
                {householdProfileTab === "password" && (
                  <div
                    role="tabpanel"
                    id="household-profile-panel-password"
                    aria-labelledby="household-profile-tab-password"
                    className="profile-password-panel"
                  >
                    <ChangePasswordCard className="profile-card household-change-password" headClassName="profile-card-header" />
                  </div>
                )}
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "household-feedback-all" && (
          <section className="worker-dashboard household-feedback-all-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item active" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="household-feedback-all-container">
                  <p className="household-feedback-eyebrow">All Household Feedback</p>
                  <section className="household-feedback-hero">
                    <div>
                      <h1>All Feedback by Workers</h1>
                      <p>Worker names are partially masked for privacy.</p>
                    </div>
                    <button className="btn btn-outline-secondary btn-sm" type="button" onClick={openHouseholdProfile}>
                      Back
                    </button>
                  </section>

                  <section className="household-feedback-list-panel" aria-label="All worker feedback">
                    <div className="household-feedback-filter">
                      <label className="form-label mb-0" htmlFor="household-feedback-date">
                        Filter Date
                      </label>
                      <input
                        id="household-feedback-date"
                        type="date"
                        className="form-control"
                        value={householdFeedbackDateFilter}
                        onChange={(event) => setHouseholdFeedbackDateFilter(event.target.value)}
                      />
                      {householdFeedbackDateFilter && (
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => setHouseholdFeedbackDateFilter("")}
                        >
                          Clear
                        </button>
                      )}
                    </div>

                    <div className="household-feedback-list">
                      {filteredHouseholdWorkerFeedback.length > 0 ? (
                        filteredHouseholdWorkerFeedback.map((review, index) => {
                          const maskedAuthorName = review.authorName || "Masked Worker";
                          return (
                          <article className="household-feedback-item" key={review.id || `${review.createdAt}-${index}`}>
                            <div className="household-feedback-avatar">
                              {maskedAuthorName.slice(0, 1).toUpperCase()}
                            </div>
                            <div className="household-feedback-copy">
                              <div className="household-review-title-row">
                                <h2>{maskedAuthorName}</h2>
                                {reviewScore(review) != null && <strong>{reviewScore(review).toFixed(1)}/5</strong>}
                              </div>
                              <p>{review.feedback || review.comment || "No comment provided."}</p>
                              <small>{reviewDay(review.createdAt || review.date)}</small>
                              <details className="household-feedback-more">
                                <summary>View more</summary>
                                <p>
                                  This feedback was submitted by a worker after a household interaction. Most letters in
                                  the worker's name are hidden to protect their privacy.
                                </p>
                              </details>
                            </div>
                          </article>
                          );
                        })
                      ) : (
                        <article className="household-feedback-empty">
                          <h2>No feedback found</h2>
                          <p>
                            {householdFeedbackDateFilter
                              ? "No worker feedback matches the selected date."
                              : "No worker feedback has been submitted for this household yet."}
                          </p>
                        </article>
                      )}
                    </div>
                  </section>
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "household-reviews-all" && (
          <section className="worker-dashboard household-feedback-all-page household-reviews-all-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item active" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="household-feedback-all-container">
                  <p className="household-feedback-eyebrow">Your reviews</p>
                  <section className="household-feedback-hero">
                    <div>
                      <h1>All Reviews you Submitted</h1>
                      <p>Review history for workers you rated through GawaGo.</p>
                    </div>
                    <button className="btn btn-outline-secondary btn-sm" type="button" onClick={openHouseholdProfile}>
                      Back
                    </button>
                  </section>

                  <section className="household-feedback-list-panel" aria-label="All submitted reviews">
                    <div className="household-feedback-filter household-reviews-filter">
                      <label className="form-label mb-0" htmlFor="household-review-date">
                        Filter Date
                      </label>
                      <input
                        id="household-review-date"
                        type="date"
                        className="form-control"
                        value={householdReviewDateFilter}
                        onChange={(event) => setHouseholdReviewDateFilter(event.target.value)}
                      />
                      <label className="form-label mb-0" htmlFor="household-review-rating">
                        Rating
                      </label>
                      <select
                        id="household-review-rating"
                        className="form-select"
                        value={householdReviewRatingFilter}
                        onChange={(event) => setHouseholdReviewRatingFilter(event.target.value)}
                      >
                        <option value="">All ratings</option>
                        <option value="5">5 stars</option>
                        <option value="4">4 stars</option>
                        <option value="3">3 stars</option>
                        <option value="2">2 stars</option>
                        <option value="1">1 star</option>
                      </select>
                      {(householdReviewDateFilter || householdReviewRatingFilter) && (
                        <button
                          className="btn btn-outline-secondary btn-sm"
                          type="button"
                          onClick={() => {
                            setHouseholdReviewDateFilter("");
                            setHouseholdReviewRatingFilter("");
                          }}
                        >
                          Clear
                        </button>
                      )}
                    </div>

                    <div className="household-feedback-list">
                      {filteredHouseholdSubmittedReviews.length > 0 ? (
                        filteredHouseholdSubmittedReviews.map((review, index) => {
                          const targetName = review.targetName || review.target || "Worker";
                          const initial = targetName.slice(0, 1).toUpperCase() || "W";
                          return (
                            <article className="household-feedback-item" key={review.id || `${review.createdAt}-${index}`}>
                              <div className="household-feedback-avatar">{initial}</div>
                              <div className="household-feedback-copy">
                                <div className="household-review-title-row">
                                  <h2>{targetName}</h2>
                                  <strong>{reviewScore(review) != null ? `${reviewScore(review).toFixed(1)}/5` : "No rating"}</strong>
                                </div>
                                {review.jobTitle && <p className="household-review-job">For {review.jobTitle}</p>}
                                <p>{review.feedback || review.comment || "No comment provided."}</p>
                                <small>{reviewDay(review.createdAt || review.date)}</small>
                                <details className="household-feedback-more">
                                  <summary>View more</summary>
                                  <p>
                                    This is the review you submitted for {targetName}. It remains visible in your review
                                    history for transparency and follow-up reference.
                                  </p>
                                </details>
                              </div>
                            </article>
                          );
                        })
                      ) : (
                        <article className="household-feedback-empty">
                          <h2>No reviews found</h2>
                          <p>
                            {householdReviewDateFilter || householdReviewRatingFilter
                              ? "No submitted reviews match the selected filters."
                              : "You have not submitted any worker reviews yet."}
                          </p>
                        </article>
                      )}
                    </div>
                  </section>
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "household-job-matches" && (
          <section className="worker-dashboard household-job-matches-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item active" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                {householdScanActive ? (
                  <div className="worker-ai-hero">
                    <div className="worker-ai-hero-decor worker-ai-hero-decor-1" />
                    <div className="worker-ai-hero-decor worker-ai-hero-decor-2" />
                    <div className="worker-ai-hero-inner">
                      <div className="worker-ai-hero-top">
                        <div className="worker-ai-hero-left">
                          <div className="worker-ai-hero-eyebrow">JOB POSTED</div>
                          <h1 className="worker-ai-hero-title">Finding workers for your job</h1>
                          <p className="worker-ai-hero-desc">
                            {selectedJob?.jobTitle || "Your job"} is live. We&apos;re matching it to available
                            workers nearby by skills, distance, rating, rate fit, certificates and work history.
                          </p>
                        </div>
                        <div className="worker-ai-hero-stat">
                          <div className="worker-ai-hero-stat-num">{selectedJob?.workersNeeded || 1}</div>
                          <div className="worker-ai-hero-stat-label">
                            {(selectedJob?.workersNeeded || 1) === 1 ? "worker needed" : "workers needed"}
                          </div>
                        </div>
                      </div>
                      <div className="worker-ai-scan-wrap">
                        <div className="worker-ai-scan-stage">
                          {householdScatterTags.map((tag) => (
                            <span
                              key={tag.id}
                              className="worker-ai-scan-tag"
                              style={{
                                left: `${tag.left}%`,
                                top: `${tag.top}%`,
                                transform: `rotate(${tag.rotate}deg)`,
                              }}
                            >
                              {tag.label}
                            </span>
                          ))}
                        </div>
                        <p className="worker-ai-scan-status">
                          {HOUSEHOLD_SCAN_STATUS_PHASES[householdScanStatusIndex]}
                        </p>
                      </div>
                    </div>
                  </div>
                ) : (
                  <>
                <div className="gg-matches-topbar">
                  <button type="button" className="gg-matches-back" onClick={openHouseholdDashboard}>
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                      <polyline points="15 18 9 12 15 6" />
                    </svg>
                    Back to Dashboard
                  </button>
                  <div className="gg-matches-heading">
                    <div>
                      <p className="gg-matches-eyebrow">Smart Matched Workers</p>
                      <h1>{selectedJob?.jobTitle || "Your job is live"}</h1>
                      <p className="gg-matches-sub">
                        Matching skill first, then verified workers, then the Smart Matching score &mdash; skill fit (
                        {SMART_MATCH_WEIGHTS.skill}%), distance ({SMART_MATCH_WEIGHTS.distance}%), rating (
                        {SMART_MATCH_WEIGHTS.rating}%), rate fit ({SMART_MATCH_WEIGHTS.rate}%), certificates (
                        {SMART_MATCH_WEIGHTS.certificates}%) and employment history ({SMART_MATCH_WEIGHTS.history}%).
                      </p>
                    </div>
                    <span className="gg-matches-live">
                      <i aria-hidden="true" />
                      Live matches
                    </span>
                  </div>
                  <div className="worker-find-jobs-viewbar mt-3 mb-0">
                    <p className="small worker-skill-hint fw-semibold mb-0">
                      {householdMatchesView === "map"
                        ? "Every matched worker is pinned by their general area. Tap a pin to see who's available there."
                        : "Best matches first. Open a profile to compare rates, ratings and experience before you decide."}
                    </p>
                    <div className="worker-find-jobs-toggle" role="group" aria-label="Matched worker view">
                      {[
                        ["list", "List View"],
                        ["map", "Map View"],
                      ].map(([value, label]) => (
                        <button
                          key={value}
                          type="button"
                          className={householdMatchesView === value ? "active" : ""}
                          aria-pressed={householdMatchesView === value}
                          onClick={() => setHouseholdMatchesView(value)}
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </div>
                </div>

                <section className="gg-matches-body">
                  {householdMatchesView === "map" && (
                    <HouseholdWorkersMap
                      workers={visibleMatchedWorkers}
                      job={selectedJob}
                      onViewProfile={(worker) => openMatchedWorkerProfile(worker, selectedJob.id)}
                      onHire={confirmMatchInvite}
                      getInviteState={getMatchInviteState}
                      radius={selectedJob?.geographicBoundary || "1km"}
                      radiusSaving={matchRadiusSaving}
                      onRadiusChange={changeMatchRadius}
                      showMatch={matchShow.match}
                      showOther={matchShow.other}
                      onToggleMatch={() => toggleMatchShow("match")}
                      onToggleOther={() => toggleMatchShow("other")}
                    />
                  )}
                  {householdMatchesView === "list" && (
                  <>
                  <MatchFilterBar
                    matchCount={matchedSkillCount}
                    otherCount={visibleMatchedWorkers.length - matchedSkillCount}
                    showMatch={matchShow.match}
                    showOther={matchShow.other}
                    onToggleMatch={() => toggleMatchShow("match")}
                    onToggleOther={() => toggleMatchShow("other")}
                    radius={selectedJob?.geographicBoundary || "1km"}
                    radiusSaving={matchRadiusSaving}
                    onRadiusChange={changeMatchRadius}
                  />
                  {visibleMatchedWorkers.length > 0 && shownMatchedWorkers.length === 0 && (
                    <div className="household-applicant-empty">
                      {matchShow.match
                        ? "No worker with this job's skill is inside the search radius. Switch on Non-match or choose a wider search radius."
                        : "No worker with a different skill is inside the search radius. Switch on Match or choose a wider search radius."}
                    </div>
                  )}
                  {visibleMatchedWorkers.length > 0 ? (
                    <>
                      {[
                        {
                          key: "match",
                          title: "Matches your job's skill",
                          workers: shownMatchedWorkers.filter((worker) => worker.matchesSkill),
                        },
                        {
                          key: "other",
                          title: "Also available — different skill",
                          workers: shownMatchedWorkers.filter((worker) => !worker.matchesSkill),
                        },
                      ]
                        .filter((group) => group.workers.length > 0)
                        .map((group) => (
                          <section className={`gg-match-group is-${group.key}`} key={group.key}>
                            <h2 className="gg-match-group-title">
                              <i aria-hidden="true" />
                              {group.title}
                              <span>{group.workers.length}</span>
                            </h2>
                            <div className="gg-match-grid">
                              {group.workers.map((worker) => {
                        const workerName = getDisplayName(worker.firstName, worker.lastName, worker.username);
                        const extraSkills = Math.max(0, (worker.skills || []).length - 2);
                        const inviteState = getMatchInviteState(worker);
                        return (
                          <article className={`gg-match-card ${worker.matchesSkill ? "" : "is-other"}`} key={worker.username || worker.id}>
                            <div className="gg-match-photo">
                              {renderWorkerPhoto(worker, workerName, "gg-match-photo-img")}
                              <span className="gg-match-photo-shade" aria-hidden="true" />
                              {worker.verification === "Verified" && (
                                <span className="gg-match-verified">&#10003; Verified</span>
                              )}
                              <span className="gg-match-ring-slot">{renderMatchRing(worker.aiScore)}</span>
                              <div className="gg-match-photo-ident">
                                <h3>{workerName}</h3>
                                <p>{worker.barangay || "Location not set"}</p>
                              </div>
                              <span className="gg-match-rate">{formatWorkerRate(worker.dailyRate, "/day")}</span>
                            </div>
                            <div className="gg-match-info">
                              <div className="gg-match-meta">
                                {renderStarRow(worker.rating, worker.reviewsDone)}
                                <span>&middot; {worker.distanceLabel || formatDistance(worker.distanceKm)}</span>
                                <span>
                                  &middot; {worker.completedJobs || 0}{" "}
                                  {(worker.completedJobs || 0) === 1 ? "job" : "jobs"}
                                </span>
                              </div>
                              {(() => {
                                const whyKey = worker.username || worker.id;
                                const whyOpen = matchWhyOpen.has(whyKey);
                                const breakdown = renderAiMatchBreakdown(worker);
                                if (!breakdown) return null;
                                return (
                                  <div className={`gg-match-why ${whyOpen ? "is-open" : ""}`}>
                                    {breakdown}
                                    <button
                                      type="button"
                                      className="gg-match-why-toggle"
                                      aria-expanded={whyOpen}
                                      onClick={() => toggleMatchWhy(whyKey)}
                                    >
                                      {whyOpen ? "Hide details" : "Why this match?"}
                                    </button>
                                  </div>
                                );
                              })()}
                              <div className="gg-match-skills">
                                {!worker.matchesSkill && <span className="other">Different skill</span>}
                                {(worker.skills || []).slice(0, 2).map((skill) => (
                                  <span key={`${worker.id}-${skill}`}>{skill}</span>
                                ))}
                                {extraSkills > 0 && <span className="muted">+{extraSkills}</span>}
                              </div>
                              {worker.bio && <p className="gg-match-bio">{worker.bio}</p>}
                              <div className="gg-match-actions">
                                <button
                                  type="button"
                                  className="gg-match-profile"
                                  onClick={() => openMatchedWorkerProfile(worker, selectedJob.id)}
                                >
                                  View Profile
                                </button>
                                <button
                                  type="button"
                                  className="gg-match-hire"
                                  disabled={inviteState.disabled}
                                  onClick={() => confirmMatchInvite(worker)}
                                >
                                  {inviteState.label}
                                </button>
                              </div>
                            </div>
                          </article>
                        );
                              })}
                            </div>
                          </section>
                        ))}
                    </>
                  ) : (
                    <div className="household-applicant-empty">
                      {selectedMatchedApplicantCount > 0
                        ? `Every worker who fits this job has already applied or been invited (${selectedMatchedApplicantCount}). You'll find them under View Applicants.`
                        : selectedJobHasNoRadius
                          ? "No workers are available for this job right now."
                          : "No workers are available inside this job's search radius yet. Choose a wider search radius above."}
                      {aiMatchedWorkersForSelectedJob.length === 0 && selectedMatchedApplicantCount > 0 && (
                        <div className="mt-2">
                          <button
                            type="button"
                            className="btn btn-outline-secondary btn-sm"
                            onClick={() => openDashboardApplicantsModal(selectedJob)}
                          >
                            View Applicants
                          </button>
                        </div>
                      )}
                    </div>
                  )}
                  </>
                  )}
                  <div className="d-flex gap-2 flex-wrap mt-3">
                    <button type="button" className="btn btn-outline-secondary" onClick={openHouseholdMyJobs}>
                      Go to My Jobs
                    </button>
                  </div>
                </section>
                  </>
                )}
              </div>
            </div>
          </section>
        )}
        {view === "household-my-jobs" && (
          <section className="worker-dashboard household-my-jobs-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item active">{navIcon("jobs")}
                    <span>My Jobs</span></button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <div className="household-history-topline">
                  <h1 className="household-my-jobs-title">My Jobs</h1>
                  <p>Your complete job history &mdash; every completed and cancelled job in one place.</p>
                  <JobHistoryDownload label="Download my employer record" isHousehold />
                </div>

                <div className="household-history-stats">
                  <div className="household-history-stat completed">
                    <div className="household-history-stat-icon">
                      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                        <polyline points="20 6 9 17 4 12"></polyline>
                      </svg>
                    </div>
                    <div>
                      <strong>{historyCompletedJobs.length}</strong>
                      <span>Jobs Completed</span>
                    </div>
                  </div>
                  <div className="household-history-stat spent">
                    <div className="household-history-stat-icon">
                      <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                        {/* Peso sign: a P with two bars through its bowl. */}
                        <path d="M8 21V3h5a4.5 4.5 0 010 9H8"></path>
                        <line x1="5" y1="6.5" x2="19.5" y2="6.5"></line>
                        <line x1="5" y1="9" x2="19.5" y2="9"></line>
                      </svg>
                    </div>
                    <div>
                      <strong>{formatCurrency(householdTotalSpent)}</strong>
                      <span>Estimated Spend</span>
                      <small className="household-history-stat-note">
                        {householdHourlyJobsLeftOut > 0
                          ? `At the agreed rates; ${householdHourlyJobsLeftOut} hourly job${householdHourlyJobsLeftOut === 1 ? "" : "s"} not counted`
                          : "At the agreed rates"}
                      </small>
                    </div>
                  </div>
                  <div className="household-history-stat rating">
                    <div className="household-history-stat-icon">
                      <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                        <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
                      </svg>
                    </div>
                    <div>
                      <strong>{householdRatingsGiven.length ? householdAvgRatingGiven.toFixed(1) : "—"}</strong>
                      <span>Avg Rating Given</span>
                    </div>
                  </div>
                </div>

                {historyHouseholdJobs.length === 0 ? (
                  <div className="profile-card p-4 text-center text-muted mt-3">
                    No finished jobs yet. Once a job is completed or cancelled, it&rsquo;ll show up here. Still-active
                    jobs live on your{" "}
                    <button type="button" className="btn btn-link p-0 align-baseline" onClick={openHouseholdDashboard}>
                      Dashboard
                    </button>
                    .
                  </div>
                ) : (
                  <>
                    <div className="household-history-tabs">
                      {[
                        ["all", "All Jobs", historyHouseholdJobs.length],
                        ["completed", "Completed", historyCompletedJobs.length],
                        ["cancelled", "Cancelled", historyCancelledJobs.length],
                      ].map(([key, label, count]) => (
                        <button
                          type="button"
                          key={key}
                          className={`household-history-tab ${myJobsFilter === key ? "active" : ""}`}
                          onClick={() => setMyJobsFilter(key)}
                        >
                          {label}
                          {count > 0 && <span className="household-history-tab-count">{count}</span>}
                        </button>
                      ))}
                    </div>

                    <div className="household-history-list">
                      {(myJobsFilter === "completed"
                        ? historyCompletedJobs
                        : myJobsFilter === "cancelled"
                          ? historyCancelledJobs
                          : historyHouseholdJobs
                      ).map((job) => {
                        const isCancelled = job.status === "Cancelled";
                        // Every worker hired on the job gets their own block, so
                        // each can be rated (and their rating read) from here.
                        const hiredEntries = isCancelled ? [] : getHiredWorkersForJob(job);
                        return (
                          <article key={job.id} className={`household-history-card ${isCancelled ? "cancelled" : ""}`}>
                            <div className="household-history-top">
                              <h3>{job.jobTitle || job.serviceType}</h3>
                              <span className={`household-history-pill ${isCancelled ? "cancelled" : "completed"}`}>
                                {job.statusLabel || job.status}
                              </span>
                            </div>
                            <p className="household-history-meta">
                              {job.serviceType} &middot; {job.barangay || "Location not set"}
                            </p>
                            <JobScheduleBox
                              startDate={job.jobStartDate}
                              endDate={job.jobEndDate}
                              workingDays={job.estimatedWorkingDays}
                              startTime={job.startTime}
                              endTime={job.endTime}
                              finished={job.status === "Completed"}
                              cancelled={isCancelled}
                            />

                            {isCancelled ? (
                              <div className="household-history-cancelled-note">
                                <span className="household-history-x">&times;</span>
                                <div>
                                  {/* Every cancelled job said nobody was hired,
                                      even one called off after hiring. */}
                                  {(() => {
                                    const bookedNames = (job.applications || [])
                                      .filter((application) => ["Hired", "Completed"].includes(application.status))
                                      .map((application) => application.workerName || application.workerUsername || "A worker");
                                    return bookedNames.length > 0 ? (
                                      <>
                                        <strong>Cancelled after hiring {bookedNames.join(", ")}</strong>
                                        <p>
                                          {job.cancelReason
                                            ? `Your reason: “${job.cancelReason}”`
                                            : "No reason was recorded."}
                                        </p>
                                      </>
                                    ) : (
                                      <>
                                        <strong>No worker was hired</strong>
                                        <p>
                                          Job was cancelled before a worker was hired.
                                          {job.cancelReason ? ` Your reason: “${job.cancelReason}”` : ""}
                                        </p>
                                      </>
                                    );
                                  })()}
                                  {handleRepostJob && (
                                    <button
                                      type="button"
                                      className="btn btn-outline-secondary btn-sm mt-2"
                                      onClick={() => setRepostingJob(job)}
                                    >
                                      Post again
                                    </button>
                                  )}
                                  {(job.complaintRespondentIds || []).length > 0 && (
                                    <button
                                      type="button"
                                      className="household-history-report-link"
                                      onClick={() => openDashboardReportModal(job)}
                                    >
                                      File a Complaint
                                    </button>
                                  )}
                                </div>
                              </div>
                            ) : (
                              (hiredEntries.length > 0
                                ? hiredEntries
                                : [{ key: "unavailable", worker: null, review: null, canReview: false }]
                              ).map((entry) => {
                              const worker = entry.worker;
                              const workerName = worker
                                ? getDisplayName(worker.firstName, worker.lastName, worker.username)
                                : null;
                              const review = entry.review;
                              const starRating = Math.round((review && reviewScore(review)) || 0);
                              return (
                              <div className="household-history-body" key={entry.key}>
                                <div className="household-history-worker">
                                  <div className="household-history-worker-avatar">
                                    {worker ? String(workerName).slice(0, 2).toUpperCase() : "?"}
                                  </div>
                                  <div className="household-history-worker-info">
                                    <p className="household-history-worker-name">
                                      {worker ? workerName : "Worker record unavailable"}
                                      {worker?.verification === "Verified" && <span className="household-history-check">&#10003;</span>}
                                    </p>
                                    {worker && (
                                      <p className="household-history-worker-rating">
                                        <svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                                          <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
                                        </svg>
                                        {Number.parseFloat(worker.rating) ? Number.parseFloat(worker.rating).toFixed(1) : "New"}
                                        {" · "}
                                        {worker.reviewsDone || 0} {Number(worker.reviewsDone) === 1 ? "review" : "reviews"}
                                      </p>
                                    )}
                                    {worker && (
                                      <div className="household-history-worker-tags">
                                        {(worker.skills || []).slice(0, 1).map((skill) => (
                                          <span key={skill}>{skill}</span>
                                        ))}
                                        <span className="verified">{worker.verification || "Not Yet Verified"}</span>
                                      </div>
                                    )}
                                  </div>
                                </div>

                                <div className="household-history-side">
                                  <div className="household-history-rate-block">
                                    <span className="household-history-rate">{formatRate(job.offeredRate, job.rateType)}</span>
                                  </div>
                                  {review ? (
                                    <div className="household-history-review">
                                      <p className="household-history-review-label">
                                        {review.isAutomatic ? "Automatic rating" : "Your Rating"}
                                      </p>
                                      <div className="household-history-stars">
                                        {[1, 2, 3, 4, 5].map((starValue) => (
                                          <svg
                                            key={starValue}
                                            width="13"
                                            height="13"
                                            viewBox="0 0 24 24"
                                            fill="currentColor"
                                            className={starValue > starRating ? "empty" : ""}
                                            aria-hidden="true"
                                          >
                                            <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
                                          </svg>
                                        ))}
                                        <strong>{(reviewScore(review) || 0).toFixed(1)}/5</strong>
                                      </div>
                                      {review.isAutomatic && (
                                        <p className="household-history-review-note">
                                          Given automatically because the job wasn&rsquo;t rated in time.
                                        </p>
                                      )}
                                      {/* The automatic 3.5 hid the Rate button,
                                          though a real rating still replaces it. */}
                                      {review.isAutomatic && entry.canReview && (
                                        <button
                                          type="button"
                                          className="household-history-rate-btn mt-2"
                                          disabled={!worker}
                                          onClick={() => openDashboardRateModal(job, worker)}
                                        >
                                          Rate now
                                        </button>
                                      )}
                                      {review.feedback && (
                                        <p className="household-history-quote">&ldquo;{review.feedback}&rdquo;</p>
                                      )}
                                      <button
                                        type="button"
                                        className="household-history-report-link mt-2"
                                        onClick={() => openDashboardReportModal(job)}
                                      >
                                        <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                          <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"></path>
                                          <line x1="4" y1="22" x2="4" y2="15"></line>
                                        </svg>
                                        File a Complaint
                                      </button>
                                    </div>
                                  ) : (
                                    <div className="household-history-actions">
                                      <button
                                        type="button"
                                        className="household-history-rate-btn"
                                        disabled={!worker}
                                        onClick={() => openDashboardRateModal(job, worker)}
                                      >
                                        <svg width="13" height="13" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                                          <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
                                        </svg>
                                        Rate Worker
                                      </button>
                                      <button
                                        type="button"
                                        className="household-history-report-link"
                                        onClick={() => openDashboardReportModal(job)}
                                      >
                                        <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                          <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"></path>
                                          <line x1="4" y1="22" x2="4" y2="15"></line>
                                        </svg>
                                        File a Complaint
                                      </button>
                                    </div>
                                  )}
                                </div>
                              </div>
                              );
                              })
                            )}
                          </article>
                        );
                      })}
                    </div>
                  </>
                )}
              </div>
            </div>
            {repostingJob && (
              <RepostJobDialog
                job={repostingJob}
                todayIsoDate={todayIsoDate}
                onRepost={(dates) => handleRepostJob(repostingJob, dates)}
                onClose={() => setRepostingJob(null)}
              />
            )}
          </section>
        )}
        {view === "household-worker-profile" && !selectedWorker && (
          <section className="worker-dashboard">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item active" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
              </aside>
              <div className="worker-content">
                <div className="profile-card p-4">
                  <div className="profile-card-head">Worker Profile</div>
                  <div className="p-3">
                    <p className="mb-3 text-muted">
                      Worker profile is not available yet. Please go back to the job details and try again.
                    </p>
                    <button className="btn btn-outline-secondary" type="button" onClick={openHouseholdDashboard}>
                      Go Back
                    </button>
                  </div>
                </div>
              </div>
            </div>
          </section>
        )}
        {view === "household-worker-profile" && selectedWorker && (
          <section className="worker-dashboard household-smart-match-profile">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item active" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
	                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
	                    {navIcon("profile")}
	                    <span>My Profile</span>
	                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
	                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
              </aside>
              <div className="worker-content">
                <div className="row g-3">
                  <div className="col-lg-4">
                    <div className="profile-card">
                      <div className="p-3 text-center">
                        {selectedWorkerPhoto ? (
                          <img
                            className="profile-photo-large mb-2"
                            src={selectedWorkerPhoto}
                            alt={`${getDisplayName(selectedWorker.firstName, selectedWorker.lastName, selectedWorker.username)} profile`}
                          />
                        ) : (
                          <div className="profile-avatar mb-2">
                            {(selectedWorker.avatar || selectedWorker.firstName || "W").slice(0, 1).toUpperCase()}
                          </div>
                        )}
                        <h2 className="h5 mb-1">
                          {getDisplayName(selectedWorker.firstName, selectedWorker.lastName, selectedWorker.username)}
                        </h2>
                        <p className="small text-muted mb-2">{selectedWorkerLocationLabel}</p>
                        <div className="mb-2">
                          <span
                            className={`badge ${selectedWorker.verification === "Verified" ? "text-bg-success" : "text-bg-warning"}`}
                          >
                            {selectedWorker.verification || "Not Yet Verified"}
                          </span>
                          {selectedWorker.reputationTier && (
                            <span className="badge text-bg-info ms-1">
                              {selectedWorker.reputationTier === "elite" && "⭐ Elite"}
                              {selectedWorker.reputationTier === "trusted" && "✓ Trusted"}
                              {selectedWorker.reputationTier === "established" && "◆ Established"}
                              {selectedWorker.reputationTier === "new" && "◇ New"}
                            </span>
                          )}
                          {selectedWorker.ratingTrend && selectedWorker.ratingTrend !== "neutral" && (
                            <span className={`badge ms-1 ${selectedWorker.ratingTrend === "improving" ? "text-bg-success" : "text-bg-warning"}`}>
                              {selectedWorker.ratingTrend === "improving" && "📈 Improving"}
                              {selectedWorker.ratingTrend === "declining" && "📉 Declining"}
                            </span>
                          )}
                        </div>
                      </div>
                      <div className="px-3 pb-3">
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Rating</span>
                          <strong>{selectedWorker.rating || "No ratings yet"}</strong>
                        </p>
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Jobs Done</span>
                          <strong>{selectedWorker.reviewsDone || 0}</strong>
                        </p>
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Experience</span>
                          <strong>{formatExperience(selectedWorker.yearsExperience)}</strong>
                        </p>
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Status</span>
                          <strong>{selectedWorker.status || "Available"}</strong>
                        </p>
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Driving Distance</span>
                          <strong>{selectedWorkerDistanceLabel || "Distance unavailable"}</strong>
                        </p>
                        <p className="mb-1 small d-flex justify-content-between">
                          <span>Hourly Rate</span>
                          <strong>{formatWorkerRate(selectedWorker.hourlyRate)}</strong>
                        </p>
                        <p className="mb-3 small d-flex justify-content-between">
                          <span>Daily Rate</span>
                          <strong>{formatWorkerRate(selectedWorker.dailyRate)}</strong>
                        </p>
                        {selectedWorkerHireLocked ? (
                          <>
                            <button
                              className="btn w-100 mb-1 hire-button-locked"
                              type="button"
                              disabled
                              aria-describedby="hire-button-locked-note"
                            >
                              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <rect x="5" y="11" width="14" height="10" rx="2"></rect>
                                <path d="M8 11V7a4 4 0 0 1 8 0v4"></path>
                              </svg>
                              Not verified yet
                            </button>
                            <p id="hire-button-locked-note" className="hire-button-locked-note">
                              You can send a hire request once this worker&apos;s ID is approved.
                            </p>
                          </>
                        ) : (
                          <button
                            className="btn btn-primary w-100 mb-2"
                            type="button"
                            disabled={selectedWorkerHireButtonDisabled}
                            onClick={handleHireWorker}
                          >
                            {selectedWorkerHireButtonLabel}
                          </button>
                        )}
                        {canRejectSelectedWorkerApplication && (
                          <button
                            className="btn btn-outline-danger w-100 mb-2"
                            type="button"
                            onClick={async () => {
                              const confirmed = await confirmDialog({
                                title: "Reject this application?",
                                message: "The worker is told it was rejected. This can't be undone.",
                                confirmLabel: "Reject",
                                tone: "danger",
                              });
                              if (confirmed) {
                                handleRejectApplication(selectedWorker.id, selectedJob.id);
                              }
                            }}
                          >
                            Reject Application
                          </button>
                        )}
                        <button className="btn btn-outline-secondary w-100" type="button" onClick={openHouseholdDashboard}>
                          {" "}
                          Go Back{" "}
                        </button>
                      </div>
                    </div>
                  </div>
                  <div className="col-lg-8">
                    <div className="profile-card mb-3">
                      <div className="profile-card-head">About</div>
                      <div className="p-3">
                        <p className="mb-0">{selectedWorker.bio || "No description provided yet."}</p>
                      </div>
                    </div>
                    <div className="profile-card mb-3" data-distance-location-map="true">
                      <div className="profile-card-head d-flex justify-content-between align-items-center gap-3">
                        <span>Distance & Location</span>
                        <span className="badge text-bg-light">
                          {selectedWorkerDistanceLabel || "Distance unavailable"}
                        </span>
                      </div>
                      <div className="p-3">
                        {selectedWorkerLocationShared ? (
                          <LocationDistanceMap
                            userLatitude={selectedWorkerJobLatitude}
                            userLongitude={selectedWorkerJobLongitude}
                            targetLatitude={selectedWorkerPoint.latitude}
                            targetLongitude={selectedWorkerPoint.longitude}
                            userLocation={selectedWorkerJobLocationLabel}
                            targetLocation={selectedWorkerLocationLabel}
                            distanceKm={selectedWorkerDistanceKm}
                            routePoints={selectedWorker.routePoints || []}
                            approximateTarget={selectedWorkerPointIsApproximate}
                            formatDistanceFn={formatDistance}
                            onRouteDistanceChange={setSelectedWorkerRouteDistanceKm}
                          />
                        ) : (
                          <div className="worker-location-private" data-testid="worker-location-private">
                            <strong>{selectedWorkerDistanceLabel}</strong>
                            <span>
                              {selectedWorkerDistanceLabel === "Road distance unavailable"
                                ? "Road distance from your job site could not be calculated."
                                : "Road distance from your job site."}{" "}
                              This worker hasn&apos;t pinned a location on their profile yet, so there&apos;s nothing to show on the map.
                            </span>
                          </div>
                        )}
                      </div>
                    </div>
                    {/* No verification details here: a worker's ID type, documents and notes
                        are for the worker and the admins only. The Verified badge is what a
                        household needs (2026-12-03). */}
                  </div>
                </div>
                <div className="row g-3">
                  <div className="col-12">
                    <WorkerPortfolioViewPublic
                      workerId={selectedWorker.id}
                      workerName={getDisplayName(selectedWorker.firstName, selectedWorker.lastName, selectedWorker.username)}
                      currentUser={currentUser}
                    />
                  </div>
                </div>
              </div>
            </div>
          </section>
        )}
        {view === "household-notifications" && (
          <section className="worker-dashboard household-notifications-page">
            <div className="worker-layout">
              <aside className="worker-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item active" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="worker-content">
                <main className="household-notifications-container">
                  <h1 className="household-notifications-title">
                    Notifications
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </h1>

                  <section className="household-notifications-panel">
                    <div className="household-notifications-toolbar">
                      <div className="household-notifications-filter">
                        <label className="form-label mb-0" htmlFor="household-notification-date">
                          Filter Date
                        </label>
                        <input
                          id="household-notification-date"
                          type="date"
                          className="form-control"
                          value={householdNotificationDateFilter}
                          onChange={(event) => setHouseholdNotificationDateFilter(event.target.value)}
                        />
                        {householdNotificationDateFilter && (
                          <button
                            className="btn btn-outline-secondary btn-sm"
                            type="button"
                            onClick={() => setHouseholdNotificationDateFilter("")}
                          >
                            Clear
                          </button>
                        )}
                      </div>
                      <button
                        className="btn btn-outline-secondary household-notifications-read-button"
                        type="button"
                        disabled={householdUnreadCount === 0}
                        onClick={() => markAllNotificationsRead(householdNotificationsWithReadState)}
                      >
                        Mark all as read
                      </button>
                    </div>

                    <div className="household-notifications-list">
                      {filteredHouseholdNotifications.length > 0 ? (
                        householdNotificationGroups.map((group) => (
                          <React.Fragment key={group.label}>
                            <h2 className="household-notifications-group">{group.label}</h2>
                        {group.items.map((item) => (
                          <article
                            className={`notification-card household-notification-item is-clickable ${item.unread ? "unread" : ""}`}
                            key={item.id}
                            role="button"
                            tabIndex={0}
                            aria-label={`${item.title}${item.unread ? ", unread" : ""}: open`}
                            onClick={() => openHouseholdNotification(item)}
                            onKeyDown={(event) => {
                              if (event.target !== event.currentTarget) return;
                              if (event.key === "Enter" || event.key === " ") {
                                event.preventDefault();
                                openHouseholdNotification(item);
                              }
                            }}
	                          >
	                            <div className="household-notification-copy">
	                              <p className="small text-muted mb-1">
                                {item.unread && <span className="worker-notification-new">New</span>}
                                {formatNotificationTime(item.date || item.createdAt, { timeOnly: group.label !== "Earlier" })}
                              </p>
	                              <h2 className="h6 mb-1">{item.title}</h2>
	                              <p className="mb-0">{item.message}</p>
	                            </div>
                              <div
                                className="household-notification-menu-wrap"
                                onClick={(event) => event.stopPropagation()}
                              >
                                <button
                                  aria-expanded={householdNotificationMenuId === item.id}
                                  aria-haspopup="menu"
                                  aria-label={`Actions for ${item.title}`}
                                  title="Notification actions"
                                  className="household-notification-menu-button"
                                  disabled={householdNotificationDeletingId === item.id}
                                  type="button"
                                  onClick={(event) => {
                                    event.stopPropagation();
                                    setHouseholdNotificationMenuId((currentId) =>
                                      currentId === item.id ? null : item.id,
                                    );
                                  }}
                                >
                                  <span aria-hidden="true">⋮</span>
                                </button>
                                {householdNotificationMenuId === item.id && (
                                  <div className="household-notification-menu" role="menu">
                                    {item.unread && (
                                      <button
                                        role="menuitem"
                                        type="button"
                                        onClick={() => {
                                          setHouseholdNotificationMenuId(null);
                                          markNotificationRead(item.id);
                                        }}
                                      >
                                        Mark as read
                                      </button>
                                    )}
                                    <button
                                      className="danger"
                                      role="menuitem"
                                      type="button"
                                      onClick={() => deleteHouseholdNotification(item)}
                                    >
                                      Delete
                                    </button>
                                  </div>
                                )}
                              </div>
	                          </article>
                        ))}
                          </React.Fragment>
                        ))
                      ) : (
                        <article className="notification-card household-notification-item household-notification-empty">
                          <div>
                            <h2 className="h6 mb-1">No notifications found</h2>
                            <p className="mb-0">
                              {householdNotificationDateFilter
                                ? "No household notifications match the selected date."
                                : "There are no applications or updates for this household account yet."}
                            </p>
                          </div>
                        </article>
                      )}
                    </div>
                  </section>
                </main>
              </div>
            </div>
          </section>
        )}
        {view === "household-dashboard" && (
          <section className="worker-dashboard household-dashboard-wireframe">
            <div className="household-dashboard-shell">
              <aside className="worker-sidebar household-dashboard-sidebar">
                <div className="worker-sidebar-head">
                  <div className="worker-logo">GG</div>
                  <p className="worker-brand mb-0">GawaGo Community Platform</p>
                </div>
                <nav className="worker-nav">
                  <button className="worker-nav-item active" onClick={openHouseholdDashboard}>
                    {navIcon("dashboard")}
                    <span>Dashboard</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdPostJob}>
                    {navIcon("post-job")}
                    <span>Post a Job</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdMyJobs}>
                    {navIcon("jobs")}
                    <span>My Jobs</span>
                  </button>
                  <button className="worker-nav-item" onClick={openMyComplaints}>
                    {navIcon("flag")}
                    <span>My Complaints</span>
                  </button>
                  <span className="worker-nav-section">Account</span>
                  <button className="worker-nav-item" onClick={openHouseholdProfile}>
                    {navIcon("profile")}
                    <span>My Profile</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdGetVerified}>
                    {navIcon("verified")}
                    <span>{verificationNavLabel}</span>
                  </button>
                  <button className="worker-nav-item" onClick={openHouseholdNotifications}>
                    {navIcon("notifications")}
                    <span>Notifications</span>
                    {householdUnreadCount > 0 && <span className="nav-count-badge">{householdUnreadCount}</span>}
                  </button>
                </nav>
                <div className="worker-sidebar-footer">
                  <button className="worker-sidebar-logout" type="button" onClick={handleLogout}>
                    {navIcon("logout")}
                    <span>Log Out</span>
                  </button>
                </div>
              </aside>
              <div className="household-dashboard-main">
                <div className="household-process-topline">
                  <div>
                    <h1>Welcome, {currentUser?.displayName || "Household"}</h1>
                    <p>Jobs that are still in motion &mdash; waiting on applicants, in progress, or waiting on you.</p>
                  </div>
                  <button type="button" className="btn btn-primary household-process-post-btn" onClick={openHouseholdPostJob}>
                    + Post a New Job
                  </button>
                </div>

                <p className="household-process-section-label">In Process &middot; {inProcessHouseholdJobs.length}</p>

                {inProcessHouseholdJobs.length === 0 ? (
                  <div className="profile-card p-4 text-center text-muted">
                    No jobs in process right now.{" "}
                    <button type="button" className="btn btn-link p-0 align-baseline" onClick={openHouseholdPostJob}>
                      Post a new job
                    </button>{" "}
                    to get started.
                  </div>
                ) : (
                  <div className="household-process-grid">
                    {inProcessHouseholdJobs.map((job) => {
                      const worker = getAssignedWorkerForJob(job);
                      const workerName = worker
                        ? getDisplayName(worker.firstName, worker.lastName, worker.username)
                        : null;
                      const pendingCount = getPendingApplicationCount(job);
                      // A sent hire request is still an open thread on this job:
                      // without its own state the card would claim nobody applied
                      // the moment the household asked someone.
                      const requestedCount = (job.applications || []).filter(
                        (application) => application.status === "Hire Request",
                      ).length;
                      // In progress, including jobs a worker marked done
                      // before the household took over marking jobs done.
                      const isAssigned =
                        job.status === "Already found a worker" || job.status === "Waiting for Household Confirmation";
                      // A job needing several workers keeps taking applicants
                      // after its first hire, so they stay visible here until
                      // every opening is filled (the backend closes the rest then).
                      const hasApplicants = pendingCount > 0;
                      const awaitingReply = !hasApplicants && requestedCount > 0;
                      // The backend's note when the job's day passed with nobody
                      // hired: workers no longer see it until the dates change.
                      const expired = !isAssigned && Boolean(job.expiredNote);
                      const hiredApplications = (job.applications || []).filter((application) =>
                        ["Hired", "Completed"].includes(application.status),
                      );
                      const hiredNames = hiredApplications.map(
                        (application) => application.workerName || application.workerUsername || "Worker",
                      );
                      const workersNeeded = getWorkersNeeded(job);
                      const progressText = [
                        job.statusLabel || "In progress",
                        workersNeeded > 1 ? `${getHiredWorkerCount(job)} of ${workersNeeded} hired` : "",
                        hasApplicants ? `${pendingCount} applicant${pendingCount === 1 ? "" : "s"} waiting` : "",
                        awaitingReply ? `${requestedCount} request${requestedCount === 1 ? "" : "s"} sent` : "",
                      ]
                        .filter(Boolean)
                        .join(" · ");
                      const toneClass = expired
                        ? "expired"
                        : isAssigned
                        ? "assigned"
                        : hasApplicants
                          ? "applicants"
                          : awaitingReply
                            ? "assigned"
                            : "open";
                      return (
                        <article key={job.id} className="household-process-card">
                          <div className="household-process-card-top">
                            <div className={`household-process-status-icon ${toneClass}`}>
                              {isAssigned || awaitingReply ? (
                                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                  <circle cx="12" cy="12" r="10"></circle>
                                  <polyline points="12 6 12 12 16 14"></polyline>
                                </svg>
                              ) : hasApplicants ? (
                                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                  <path d="M17 21v-2a4 4 0 00-4-4H5a4 4 0 00-4 4v2"></path>
                                  <circle cx="9" cy="7" r="4"></circle>
                                  <path d="M23 21v-2a4 4 0 00-3-3.87"></path>
                                  <path d="M16 3.13a4 4 0 010 7.75"></path>
                                </svg>
                              ) : (
                                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                  <circle cx="11" cy="11" r="8"></circle>
                                  <line x1="21" y1="21" x2="16.65" y2="16.65"></line>
                                </svg>
                              )}
                            </div>
                            <div className="household-process-card-top-text">
                              <h3>{job.jobTitle || job.serviceType}</h3>
                              <span className={`household-process-status-line ${toneClass}`}>
                                <i aria-hidden="true" />
                                {expired
                                    ? "Start date passed — nobody was hired"
                                    : isAssigned
                                    ? progressText
                                    : hasApplicants
                                      ? `${pendingCount} applicant${pendingCount === 1 ? "" : "s"} waiting`
                                      : awaitingReply
                                        ? `${requestedCount} request${requestedCount === 1 ? "" : "s"} sent — waiting for a reply`
                                        : "Just posted — no applicants yet"}
                              </span>
                            </div>
                          </div>
                          {hiredNames.length > 1 ? (
                            <div className="household-process-worker-row">
                              <div className="household-process-avatar-stack">
                                {hiredNames.slice(0, 3).map((name) => (
                                  <div key={name} className="household-process-mini-avatar">
                                    {String(name).slice(0, 2).toUpperCase()}
                                  </div>
                                ))}
                              </div>
                              <div>
                                <span>{hiredNames.join(", ")}</span>
                                <small>
                                  {hiredNames.length} of {workersNeeded} hired
                                </small>
                              </div>
                            </div>
                          ) : (
                            <div className={`household-process-worker-row ${worker ? "" : "empty"}`}>
                              <div className="household-process-mini-avatar">
                                {worker ? String(workerName).slice(0, 2).toUpperCase() : "?"}
                              </div>
                              <div>
                                <span>{worker ? workerName : "No worker hired yet"}</span>
                                {worker && (
                                  <small className={worker.unavailable ? "is-unavailable" : ""}>
                                    {worker.unavailable ? "Not available right now" : worker.verification || "Verified"}
                                  </small>
                                )}
                              </div>
                            </div>
                          )}
                          <p className="household-process-meta">
                            {formatRate(job.offeredRate, job.rateType)} &middot; {job.barangay || "Location not set"}
                          </p>
                          <JobScheduleBox
                            startDate={job.jobStartDate}
                            endDate={job.jobEndDate}
                            workingDays={job.estimatedWorkingDays}
                            startTime={job.startTime}
                            endTime={job.endTime}
                            finished={expired}
                          />
                          {expired && <div className="household-process-note is-expired">{job.expiredNote}</div>}
                          {isAssigned && (
                            <button
                              type="button"
                              className="btn btn-success household-process-cta"
                              disabled={!job.canMarkDone || isActionPending(`complete-${job.id}`)}
                              onClick={async () => {
                                if (isActionPending(`complete-${job.id}`)) {
                                  return;
                                }
                                const confirmed = await confirmDialog({
                                  title: "Mark this job as done?",
                                  message: `${hiredNames.length > 1 ? hiredNames.join(", ") : workerName || "The worker"} will be notified and you can both leave a review. This can't be undone.`,
                                  confirmLabel: "Mark as done",
                                });
                                if (confirmed) {
                                  handleConfirmJobCompleted(job.id);
                                }
                              }}
                            >
                              Mark as done
                            </button>
                          )}
                          {isAssigned && job.markDoneNote && (
                            <div className="household-process-note">{job.markDoneNote}</div>
                          )}
                          {isAssigned &&
                            hiredApplications
                              .filter((application) => application.workerConfirmedAt)
                              .map((application) => (
                                <CompletionProofs
                                  key={application.id}
                                  workerName={application.workerName || application.workerUsername}
                                  confirmedAt={application.workerConfirmedAt}
                                  note={application.completionNote}
                                  proofs={application.completionProofs}
                                  formatDateTime={formatDateTime}
                                />
                              ))}
                          {worker && isAssigned && !worker.fromHireOnly && (
                            <button
                              type="button"
                              className="household-process-outline-cta"
                              onClick={() => openMatchedWorkerProfile(worker, job.id)}
                            >
                              View Worker &amp; Route
                            </button>
                          )}
                          {(hasApplicants || awaitingReply) && (
                            <button
                              type="button"
                              className="household-process-outline-cta"
                              onClick={() => openDashboardApplicantsModal(job)}
                            >
                              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <path d="M17 21v-2a4 4 0 00-4-4H5a4 4 0 00-4 4v2"></path>
                                <circle cx="9" cy="7" r="4"></circle>
                                <path d="M23 21v-2a4 4 0 00-3-3.87"></path>
                              </svg>
                              {isAssigned ? `View Applicants (${pendingCount || requestedCount})` : "View Applicants"}
                            </button>
                          )}
                          {!isAssigned && !expired && (
                            <button
                              type="button"
                              className="household-process-outline-cta"
                              onClick={() => openHouseholdJobMatches(job.id)}
                            >
                              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <circle cx="11" cy="11" r="8"></circle>
                                <line x1="21" y1="21" x2="16.65" y2="16.65"></line>
                              </svg>
                              Browse Workers
                            </button>
                          )}
                          {!isAssigned && !expired && pendingCount === 0 && (
                            <div className="household-process-note">
                              {awaitingReply
                                ? "We’ll let you know as soon as they accept or decline."
                                : "We’ll notify you as soon as a worker applies."}
                            </div>
                          )}
                          {job.status === "Open" && (
                            <button
                              type="button"
                              className="household-process-outline-cta"
                              onClick={() => setEditingJob(job)}
                            >
                              Edit Job
                            </button>
                          )}
                          {(job.canCancel ?? !isAssigned) && (
                            <button
                              type="button"
                              className="household-process-cancel-link"
                              disabled={isActionPending(`cancel-job-${job.id}`)}
                              onClick={() => handleCancelJob(job.id)}
                            >
                              Cancel Job
                            </button>
                          )}
                          {(job.complaintRespondentIds || []).length > 0 && (
                            <button
                              type="button"
                              className="household-history-report-link household-process-report-link"
                              onClick={() => openDashboardReportModal(job)}
                            >
                              <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"></path>
                                <line x1="4" y1="22" x2="4" y2="15"></line>
                              </svg>
                              File a Complaint
                            </button>
                          )}
                        </article>
                      );
                    })}
                  </div>
                )}

                {pendingHouseholdReviewJobs.length > 0 && (
                  <>
                    <p className="household-process-section-label household-process-section-label-spaced">
                      Completed &middot; {pendingHouseholdReviewJobs.length}
                    </p>
                    <div className="household-process-grid">
                      {pendingHouseholdReviewJobs.map((job) => {
                        const worker = getWorkerToReviewForJob(job);
                        const hiredEntries = getHiredWorkersForJob(job);
                        const ratedCount = hiredEntries.filter((entry) => !entry.canReview).length;
                        return (
                          <article key={job.id} className="household-process-card">
                            <div className="household-process-card-top">
                              <div className="household-process-status-icon review">
                                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                  <polyline points="20 6 9 17 4 12"></polyline>
                                </svg>
                              </div>
                              <div className="household-process-card-top-text">
                                <h3>{job.jobTitle || job.serviceType}</h3>
                                <span className="household-process-status-line review">
                                  <i aria-hidden="true" />
                                  {hiredEntries.length > 1
                                    ? `Completed · ${ratedCount} of ${hiredEntries.length} rated`
                                    : "Completed · Rate your worker"}
                                </span>
                              </div>
                            </div>
                            {renderHiredWorkerPicks(job)}
                            <p className="household-process-meta">
                              {formatRate(job.offeredRate, job.rateType)} &middot; {job.barangay || "Location not set"}
                            </p>
                            <div className="household-process-card-actions">
                              <button
                                type="button"
                                className="household-process-rate-btn"
                                disabled={!worker}
                                onClick={() => openDashboardRateModal(job, worker)}
                              >
                                <svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
                                  <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
                                </svg>
                                Rate &amp; Review
                              </button>
                              <button
                                type="button"
                                className="household-process-report-btn"
                                onClick={() => openDashboardReportModal(job)}
                              >
                                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                  <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"></path>
                                  <line x1="4" y1="22" x2="4" y2="15"></line>
                                </svg>
                                Report
                              </button>
                            </div>
                          </article>
                        );
                      })}
                    </div>
                  </>
                )}

              </div>
            </div>
          </section>
        )}

        {/* Rendered outside any single view so it can be triggered from the
            Dashboard's cards and from My Jobs' cards alike. */}
        {dashboardModal?.type === "applicants" && selectedJob && (
          <div className="gg-modal-backdrop" role="dialog" aria-modal="true" onClick={closeDashboardModal}>
            <div className="gg-modal-panel applicants" onClick={(event) => event.stopPropagation()}>
              <div className="gg-modal-head">
                <div>
                  <p className="gg-modal-kicker">Applicants</p>
                  <h2>{selectedJob.jobTitle || selectedJob.serviceType}</h2>
                  <p className="gg-modal-sub">
                    {/* Hired workers stay listed here, so count only those still waiting. */}
                    {[
                      getPendingApplicationCount(selectedJob) > 0
                        ? `${getPendingApplicationCount(selectedJob)} applicant${getPendingApplicationCount(selectedJob) === 1 ? "" : "s"} waiting`
                        : "",
                      getWorkersNeeded(selectedJob) > 1
                        ? `${getHiredWorkerCount(selectedJob)} of ${getWorkersNeeded(selectedJob)} hired`
                        : "",
                      "review and respond below",
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </p>
                </div>
                <button type="button" className="gg-modal-close" aria-label="Close" onClick={closeDashboardModal}>
                  &times;
                </button>
              </div>
              {selectedJobApplicantWorkers.length > 0 && (
                <div className="gg-applicant-strip">
                  {selectedJobApplicantWorkers.map((applicant, index) => {
                    const stripName = getDisplayName(applicant.firstName, applicant.lastName, applicant.username);
                    return (
                      <span className="gg-applicant-strip-item" key={`strip-${applicant.id || applicant.username}`}>
                        {index > 0 && <i className="gg-applicant-strip-dot" aria-hidden="true" />}
                        {renderWorkerPhoto(applicant, stripName, "gg-applicant-strip-photo")}
                        <span className="gg-applicant-strip-name">{stripName}</span>
                      </span>
                    );
                  })}
                </div>
              )}
              <div className="gg-modal-body">
                {selectedJobApplicantWorkers.length === 0 ? (
                  <p className="text-muted mb-0">No workers have applied to this job yet.</p>
                ) : (
                  selectedJobApplicantWorkers.map((applicant) => {
                    const applicantName = getDisplayName(
                      applicant.firstName,
                      applicant.lastName,
                      applicant.username,
                    );
                    const isHired = ["Hired", "Completed"].includes(applicant.applicationStatus);
                    const isRequested = applicant.applicationStatus === "Hire Request";
                    // Suspended: shown as unavailable, never why (AGENTS.md II.D).
                    const isUnavailable = !isHired && !applicant.workerAvailable;
                    const extraSkills = Math.max(0, (applicant.skills || []).length - 3);
                    return (
                      <article className="gg-applicant-card" key={applicant.id || applicant.username}>
                        <div className="gg-applicant-head">
                          {renderWorkerPhoto(applicant, applicantName, "gg-applicant-avatar")}
                          <div className="gg-applicant-ident">
                            <h3>{applicantName}</h3>
                            <p>{applicant.locationLabel || applicant.barangay || "Location not set"}</p>
                          </div>
                          {applicant.aiScore != null && (
                            <span className="gg-applicant-ring">
                              {renderMatchRing(applicant.aiScore, 58)}
                              <small>match</small>
                            </span>
                          )}
                        </div>
                        <div className="gg-applicant-stats">
                          {applicant.verification === "Verified" && (
                            <span className="gg-applicant-check" title="Verified worker">
                              <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                                <polyline points="20 6 9 17 4 12" />
                              </svg>
                            </span>
                          )}
                          {renderStarRow(applicant.rating, applicant.reviewsDone)}
                          <span className="gg-applicant-rate">{formatWorkerRate(applicant.dailyRate, "/day")}</span>
                          <span className="gg-applicant-jobs">
                            {applicant.completedJobs || 0}{" "}
                            {(applicant.completedJobs || 0) === 1 ? "job" : "jobs"}
                          </span>
                        </div>
                        <div className="gg-applicant-tags">
                          {(applicant.skills || []).slice(0, 3).map((skill) => (
                            <span key={`${applicant.id}-${skill}`}>{skill}</span>
                          ))}
                          {extraSkills > 0 && <span className="muted">+{extraSkills}</span>}
                        </div>
                        {applicant.bio && <p className="gg-applicant-bio">{applicant.bio}</p>}
                        {applicant.counterOffer && (
                          <CounterOfferNote
                            offer={applicant.counterOffer}
                            rateType={selectedJob.rateType}
                            formatDate={formatJobDate}
                            workerName={applicantName}
                            canDecide={applicant.canDecideCounterOffer}
                            busy={isActionPending(`counter-offer-${applicant.counterOffer.id}`)}
                            onDecide={(decision) => handleDecideCounterOffer(applicant.counterOffer.id, decision)}
                          />
                        )}
                        {applicant.agreedRate != null && (
                          <p className="small text-muted mb-1">
                            Agreed rate: PHP {Number(applicant.agreedRate).toFixed(2)}{" "}
                            {String(selectedJob.rateType || "Per Day").toLowerCase()}
                          </p>
                        )}
                        <div className="gg-applicant-footnote">
                          <span>{applicant.appliedAt ? `Applied ${formatTimeAgo(applicant.appliedAt)}` : "Applied"}</span>
                          {(isUnavailable || applicant.applicationStatusLabel) && (
                            <span className="gg-applicant-stage">
                              {isUnavailable ? "Not available right now" : applicant.applicationStatusLabel}
                            </span>
                          )}
                          {topApplicantKey &&
                            String(applicant.id || applicant.username) === topApplicantKey && (
                              <span className="gg-applicant-top" title="Highest Smart Matching score among these applicants">Top match</span>
                            )}
                        </div>
                        <div className="gg-applicant-actions">
                          {!isHired && (
                            <button
                              type="button"
                              className="gg-applicant-decline"
                              onClick={async () => {
                                // An invited worker never applied: this takes the
                                // invitation back (full audit, 2026-11-16).
                                const confirmed = await confirmDialog(
                                  isRequested
                                    ? {
                                        title: `Withdraw your invitation to ${applicantName}?`,
                                        message: "They're told you withdrew it. This can't be undone.",
                                        confirmLabel: "Withdraw invitation",
                                        tone: "danger",
                                      }
                                    : {
                                        title: "Decline this application?",
                                        message: "The worker is told it was declined. This can't be undone.",
                                        confirmLabel: "Decline",
                                        tone: "danger",
                                      },
                                );
                                if (!confirmed) {
                                  return;
                                }
                                closeDashboardModal();
                                handleRejectApplication(applicant.id, selectedJob.id);
                              }}
                            >
                              {isRequested ? "Withdraw invite" : "Decline"}
                            </button>
                          )}
                          <button
                            type="button"
                            className="gg-applicant-portfolio"
                            onClick={() => {
                              closeDashboardModal();
                              openMatchedWorkerProfile(applicant, selectedJob.id);
                            }}
                          >
                            View Profile
                          </button>
                          <button
                            type="button"
                            className="gg-applicant-hire"
                            disabled={isHired || isRequested || isUnavailable || isActionPending(`hire-${selectedJob?.id}-${applicant.id}`)}
                            onClick={async () => {
                              if (pendingHireWorkerId != null || isActionPending(`hire-${selectedJob?.id}-${applicant.id}`)) {
                                return;
                              }
                              const confirmed = await confirmDialog({
                                title: `Accept ${applicantName}?`,
                                message: "They will be hired and the job moves to In progress.",
                                confirmLabel: "Accept",
                              });
                              if (!confirmed) {
                                return;
                              }
                              requestDashboardHire(applicant);
                            }}
                          >
                            {isHired ? "Hired" : isRequested ? "Waiting for worker" : isUnavailable ? "Not available" : "Accept"}
                          </button>
                        </div>
                      </article>
                    );
                  })
                )}
              </div>
              <div className="gg-modal-foot">
                <button type="button" className="gg-modal-foot-btn" onClick={closeDashboardModal}>
                  Close
                </button>
              </div>
            </div>
          </div>
        )}

        {dashboardModal?.type === "rate" && selectedJob && selectedWorker && (
          <div className="gg-modal-backdrop" role="dialog" aria-modal="true" onClick={closeDashboardModal}>
            <div className="gg-modal-panel rate" onClick={(event) => event.stopPropagation()}>
              <aside className="gg-rate-aside">
                <button
                  type="button"
                  className="gg-rate-close"
                  aria-label="Close"
                  onClick={closeDashboardModal}
                >
                  &times;
                </button>
                <div className="gg-rate-avatar">
                  {String(
                    getDisplayName(selectedWorker.firstName, selectedWorker.lastName, selectedWorker.username),
                  )
                    .slice(0, 2)
                    .toUpperCase()}
                </div>
                <h3>
                  {getDisplayName(selectedWorker.firstName, selectedWorker.lastName, selectedWorker.username)}
                </h3>
                <p className="gg-rate-verified">
                  {selectedWorker.verification === "Verified" ? "✓ Verified" : selectedWorker.verification || "Not Yet Verified"}
                </p>
                <div className="gg-rate-score">
                  <strong>{Number.parseFloat(selectedWorker.rating) ? Number.parseFloat(selectedWorker.rating).toFixed(2) : "—"}</strong>
                  <span>
                    {Number.parseFloat(selectedWorker.rating)
                      ? `${selectedWorker.reviewsDone || 0} ${Number(selectedWorker.reviewsDone) === 1 ? "review" : "reviews"}`
                      : "No ratings yet"}
                  </span>
                </div>
                <dl className="gg-rate-facts">
                  <div>
                    <dt>Skills</dt>
                    <dd>{(selectedWorker.skills || []).join(", ") || selectedJob.serviceType}</dd>
                  </div>
                  <div>
                    <dt>Location</dt>
                    <dd>{selectedWorker.barangay || "Not set"}</dd>
                  </div>
                  <div>
                    <dt>Rate</dt>
                    <dd>{formatWorkerRate(selectedWorker.dailyRate, " / Per Day")}</dd>
                  </div>
                  <div>
                    <dt>Job</dt>
                    <dd>{selectedJob.jobTitle || selectedJob.serviceType}</dd>
                  </div>
                </dl>
              </aside>
              <div className="gg-rate-main">
                <p className="gg-modal-kicker">Rate &amp; Review</p>
                <h2>How was your experience?</h2>
                <form
                  className="gg-rate-form"
                  onSubmit={async (event) => {
                    const submitted = await handleHouseholdReviewSubmit(event);
                    if (submitted) {
                      closeDashboardModal();
                    }
                  }}
                >
                  <label className="form-label fw-semibold" htmlFor="dashboard-rate-stars">
                    Overall Rating
                  </label>
                  {renderHouseholdStarRatingInput("dashboard-rate-stars")}
                  {renderHouseholdReviewMetricInputs()}
                  <label className="form-label fw-semibold mt-3">Feedback (optional)</label>
                  <textarea
                    className="form-control"
                    rows="4"
                    placeholder="Share details about the worker's performance..."
                    value={householdReviewForm.feedback}
                    onChange={(event) =>
                      setHouseholdReviewForm((prev) => ({ ...prev, feedback: event.target.value }))
                    }
                  />
                  <div className="gg-rate-actions">
                    <button
                      className="btn btn-success gg-rate-submit"
                      type="submit"
                      disabled={getReviewMetricAverage(householdReviewForm) == null && !householdReviewForm.rating}
                    >
                      Submit Rating
                    </button>
                    <button
                      className="btn btn-link gg-rate-cancel"
                      type="button"
                      onClick={closeDashboardModal}
                    >
                      Cancel
                    </button>
                  </div>
                </form>
              </div>
            </div>
          </div>
        )}

        {editingJob && (
          <EditJobDialog
            job={editingJob}
            todayIsoDate={todayIsoDate}
            onSave={(form) => handleUpdateJob(editingJob, form)}
            onClose={() => setEditingJob(null)}
          />
        )}

        {showComplaintModal && selectedJob && (
          <ComplaintModal
            isOpen={showComplaintModal}
            onClose={() => setShowComplaintModal(false)}
            onSubmitted={() => addToast("Complaint submitted. Our admin team will review it.", "success")}
            job={selectedJob}
            role="household"
            // Only the workers a complaint may name: hired on this job, which
            // has started (the backend's complaint_respondent_ids).
            applicants={(selectedJob.applications || [])
              .filter((application) => (selectedJob.complaintRespondentIds || []).includes(Number(application.workerId)))
              .map((application) => ({
                id: application.workerId,
                username: application.workerUsername,
                name: application.workerName,
              }))}
          />
        )}
      </main>
    </div>
  );
}
