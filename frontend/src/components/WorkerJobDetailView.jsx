import React, { useEffect, useState } from "react";
import { describeJobHours } from "./JobScheduleBox";
import ComplaintModal from "./ComplaintModal";
import { DashboardSidebar, DashboardTopbar } from "./DashboardLayout";
import JobImageGallery from "./JobImageGallery";
import LocationDistanceMap from "./LocationDistanceMap";
import {
  formatDateTime,
  formatDistance,
  formatJobPeriod,
  formatLocation,
  formatRate,
  getDisplayName,
  getHouseholdPhoto,
} from "../utils/formatters";
import { getVerificationNavLabel } from "../utils/normalizers";
import { confirmDialog } from "./AppDialogs";
import {
  getApplicationStatusLabel,
  getHiringProgressLabel,
  getJobStatusBadgeClass,
  getJobStatusText,
} from "../utils/jobUtils";

export default function WorkerJobDetailView({
  currentWorker,
  currentWorkerJobDetail,
  currentWorkerJobHousehold,
  handleApplyToJob,
  handleLogout,
  handleWorkerHireDecision,
  handleWorkerWithdraw,
  handleConfirmWorkFinished,
  openWorkerApplications,
  openWorkerDashboard,
  openWorkerFindJobs,
  openWorkerGetVerified,
  openWorkerMyJobs,
  openMyComplaints,
  openWorkerNotifications,
  openWorkerProfile,
  workerApplicationUnreadCount,
  workerUnreadCount,
  addToast,
  origin = "find-jobs",
}) {
  // The list that opened this page: highlighted in the sidebar, and where
  // Back returns.
  const origins = {
    "find-jobs": { navId: "find-jobs", label: "Back to Find Jobs", open: openWorkerFindJobs },
    applications: { navId: "applications", label: "Back to My Applications", open: openWorkerApplications },
    "my-jobs": { navId: "jobs", label: "Back to My Jobs", open: openWorkerMyJobs },
    complaints: { navId: "flag", label: "Back to My Complaints", open: openMyComplaints },
    notifications: { navId: "notifications", label: "Back to Notifications", open: openWorkerNotifications },
  };
  const from = origins[origin] || origins["find-jobs"];
  const backToList = from.open;
  const backToListLabel = from.label;
  const job = currentWorkerJobDetail;
  const household = currentWorkerJobHousehold;
  const householdName = getDisplayName(
    household?.firstName,
    household?.lastName,
    job?.householdName || job?.householdUsername || "Household",
  );
  const householdPhoto = getHouseholdPhoto(household);
  const currentWorkerApplication = job?.currentWorkerApplication || null;
  const hasApplication = Boolean(currentWorkerApplication);
  const jobLatitude = job?.latitude ?? household?.latitude ?? null;
  const jobLongitude = job?.longitude ?? household?.longitude ?? null;
  const workerLatitude = currentWorker?.latitude ?? null;
  const workerLongitude = currentWorker?.longitude ?? null;
  const jobDistanceKm = job?.routeDistanceKm ?? null;
  const [routeDistanceKm, setRouteDistanceKm] = useState(null);
  // Prefer the backend's own wording, but only while showing the job's own
  // distance -- once a fresher live route comes back (routeDistanceKm),
  // format that value instead rather than showing a label computed from a
  // now-stale number.
  const distanceLabel =
    routeDistanceKm === null && job?.distanceLabel
      ? job.distanceLabel
      : formatDistance(routeDistanceKm ?? jobDistanceKm);
  const currentWorkerApplicationStatus = job?.applicationStatus || currentWorkerApplication?.status || "";
  const currentWorkerApplicationId = job?.applicationId || currentWorkerApplication?.id || null;
  const hasRejectedHireRequest = currentWorkerApplicationStatus === "Rejected";
  // A worker who withdrew, or was closed out when the job filled, may apply
  // again while the job takes applicants (the backend's canApply says so).
  const hasWithdrawn =
    currentWorkerApplicationStatus === "Withdrawn" ||
    (currentWorkerApplicationStatus === "Closed" && Boolean(job?.canApply));
  const alreadyApplied = hasApplication && !hasWithdrawn;
  const canWithdraw = Boolean(job?.canWithdraw ?? currentWorkerApplication?.canWithdraw);
  const canBackOut = Boolean(job?.canBackOut ?? currentWorkerApplication?.canBackOut);
  const isAssignedWorker = ["Hired", "Completed"].includes(currentWorkerApplicationStatus);
  const verificationNavLabel = getVerificationNavLabel(currentWorker);
  const isCompletedJob = job?.status === "Completed";
  const canApply = Boolean(job?.canApply);
  const canAcceptHireRequest = Boolean(job?.canAcceptHireRequest);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [showComplaintModal, setShowComplaintModal] = useState(false);
  useEffect(() => {
    setRouteDistanceKm(null);
  }, [job?.id, currentWorker?.id, currentWorker?.username]);
  useEffect(() => {
    document.body.classList.toggle("gawago-mobile-menu-open", mobileMenuOpen);
    return () => document.body.classList.remove("gawago-mobile-menu-open");
  }, [mobileMenuOpen]);
  useEffect(() => {
    if (!mobileMenuOpen) return undefined;
    const closeOnNavigate = (event) => {
      if (event.target.closest(".worker-nav-item, .worker-sidebar-logout")) {
        setMobileMenuOpen(false);
      }
    };
    document.addEventListener("click", closeOnNavigate);
    return () => document.removeEventListener("click", closeOnNavigate);
  }, [mobileMenuOpen]);
  return (
    <div className="app-shell">
      <div className="mobile-sidebar-overlay" onClick={() => setMobileMenuOpen(false)} />
      <header className="mobile-dashboard-topbar">
        <button
          type="button"
          className={`mobile-burger-button ${mobileMenuOpen ? "open" : ""}`}
          aria-label="Toggle navigation"
          aria-expanded={mobileMenuOpen}
          onClick={() => setMobileMenuOpen((open) => !open)}
        >
          <span />
          <span />
          <span />
        </button>
        <span className="mobile-dashboard-title">GawaGo</span>
      </header>
      <main>
        <section className="worker-dashboard worker-job-detail-page">
          <div className="worker-layout">
            <DashboardSidebar
              items={[
                {
                  id: "dashboard",
                  label: "Dashboard",
                  onClick: openWorkerDashboard,
                },
                {
                  id: "find-jobs",
                  label: "Find Jobs",
                  active: from.navId === "find-jobs",
                  onClick: openWorkerFindJobs,
                },
                {
                  id: "profile",
                  label: "My Profile",
                  onClick: openWorkerProfile,
                },
                {
                  id: "applications",
                  label: "My Applications",
                  active: from.navId === "applications",
                  count: workerApplicationUnreadCount,
                  onClick: openWorkerApplications,
                },
                {
                  id: "jobs",
                  label: "My Jobs",
                  active: from.navId === "jobs",
                  onClick: openWorkerMyJobs,
                },
                {
                  id: "flag",
                  label: "My Complaints",
                  active: from.navId === "flag",
                  onClick: openMyComplaints,
                },
                {
                  id: "verified",
                  label: verificationNavLabel,
                  section: "Account",
                  onClick: openWorkerGetVerified,
                },
                {
                  id: "notifications",
                  label: "Notifications",
                  active: from.navId === "notifications",
                  count: workerUnreadCount,
                  onClick: openWorkerNotifications,
                },
              ]}
              footerAction={{
                label: "Log Out",
                onClick: handleLogout,
              }}
            />
            <div className="worker-content">
              <DashboardTopbar title="Job Details" />
              {!job ? (
                <div className="profile-card mt-3">
                  <div className="profile-card-head">Job not found</div>
                  <div className="p-3">
                    <p className="mb-3 text-muted">This job is no longer available or could not be loaded.</p>
                    <button className="btn btn-primary" type="button" onClick={backToList}>
                      {backToListLabel}
                    </button>
                  </div>
                </div>
              ) : (
                <div className="worker-job-detail-shell">
                  <div className="worker-job-detail-main">
                    <div className="profile-card worker-job-household-card" data-household-profile-preview="true">
                      <div className="profile-card-head">Household Profile</div>
                      <div className="worker-job-household-body">
                        {householdPhoto ? (
                          <img src={householdPhoto} alt={`${householdName} profile`} className="household-profile-photo" />
                        ) : (
                          <div className="household-profile-fallback">
                            {(householdName || "H").slice(0, 1).toUpperCase()}
                          </div>
                        )}
                        <div>
                          <p className="mb-1 fw-semibold">{householdName}</p>
                          <p className="mb-1 small text-muted">
                            {formatLocation(household?.barangay || job.barangay, household?.streetAddress || job.streetAddress)}
                          </p>
                          <p className="mb-0 small text-muted">
                            {isAssignedWorker
                              ? [job?.householdPhone ? `+63${job.householdPhone}` : "", job?.householdEmail || ""]
                                  .filter(Boolean)
                                  .join(" | ") || "Contact details not provided"
                              : "Contact details become available after you are hired."}
                          </p>
                        </div>
                      </div>
                    </div>

                    <div className="profile-card worker-job-info-card">
                      <div className="profile-card-head d-flex justify-content-between align-items-center gap-3">
                        <span>{job.jobTitle || job.serviceType}</span>
                        {/* A hired worker sees their own status, the same words as My
                            Applications ("Waiting to be marked done" once the last day
                            has passed), not the job's. */}
                        <span className={`badge ${getJobStatusBadgeClass(job.status)}`}>
                          {(isAssignedWorker && currentWorkerApplication?.statusLabel) || getJobStatusText(job)}
                        </span>
                      </div>
                      <div className="worker-job-info-body">
                        <dl className="worker-job-detail-list">
                          <div>
                            <dt>Service</dt>
                            <dd>{job.serviceType || "Not set"}</dd>
                          </div>
                          <div>
                            <dt>Schedule</dt>
                            <dd>{job.scheduleType || "Not set"}</dd>
                          </div>
                          {(job.jobStartDate || job.jobEndDate) && (
                            <div>
                              <dt>Job Period</dt>
                              <dd>{formatJobPeriod(job.jobStartDate, job.jobEndDate)}</dd>
                            </div>
                          )}
                          {describeJobHours(job.startTime, job.endTime) ? (
                            <div>
                              <dt>Hours</dt>
                              <dd>{describeJobHours(job.startTime, job.endTime)}</dd>
                            </div>
                          ) : null}
                          {job.estimatedWorkingDays ? (
                            <div>
                              <dt>Working Days</dt>
                              <dd>
                                {job.estimatedWorkingDays} day
                                {Number(job.estimatedWorkingDays) === 1 ? "" : "s"}
                              </dd>
                            </div>
                          ) : null}
                          <div>
                            <dt>Needed</dt>
                            <dd>{getHiringProgressLabel(job)} hired</dd>
                          </div>
                          <div>
                            <dt>Rate</dt>
                            <dd>{formatRate(job.offeredRate, job.rateType)}</dd>
                          </div>
                          <div>
                            <dt>Location</dt>
                            <dd>{formatLocation(household?.barangay || job.barangay, household?.streetAddress || job.streetAddress)}</dd>
                          </div>
                        </dl>
                        <div className="worker-job-description">
                          <p className="small text-muted fw-semibold mb-1">Description</p>
                          <p className="mb-0">{job.description || "No description provided."}</p>
                        </div>
                        {job.requirements ? (
                          <div className="worker-job-description">
                            <p className="small text-muted fw-semibold mb-1">Qualifications / Requirements</p>
                            <p className="mb-0" style={{ whiteSpace: "pre-line" }}>{job.requirements}</p>
                          </div>
                        ) : null}
                        {isAssignedWorker && (
                          <div className="worker-completion-request-card">
                            <div>
                              <p className="small text-muted fw-semibold mb-1">Job Completion</p>
                              <p className="mb-0">
                                {isCompletedJob
                                  ? "The household marked this job as done."
                                  : "The household will mark this job as done when the work is finished. You'll get a notification when they do."}
                              </p>
                            </div>
                          </div>
                        )}
                        {job.applyBlockedReason && (
                          <p className="job-blocked-note">
                            <span><strong>{job.applyBlockedTitle || "You can't apply right now."}</strong> {job.applyBlockedReason}</span>
                          </p>
                        )}
                        <div className="worker-job-actions">
                          <button
                            className="btn btn-outline-secondary btn-sm"
                            type="button"
                            onClick={canAcceptHireRequest ? openWorkerNotifications : backToList}
                          >
                            {canAcceptHireRequest ? "Back to Notifications" : backToListLabel}
                          </button>
                          {canAcceptHireRequest ? (
                            <>
                              <button
                                className="btn btn-success btn-sm"
                                type="button"
                                disabled={!currentWorkerApplicationId}
                                onClick={() => handleWorkerHireDecision(currentWorkerApplicationId, "accept")}
                              >
                                Accept Request
                              </button>
                              <button
                                className="btn btn-outline-danger btn-sm"
                                type="button"
                                disabled={!currentWorkerApplicationId}
                                onClick={async () => {
                                  const confirmed = await confirmDialog({
                                    title: "Reject this hire request?",
                                    message: "The household is told you declined. This can't be undone.",
                                    confirmLabel: "Reject request",
                                    tone: "danger",
                                  });
                                  if (confirmed) {
                                    handleWorkerHireDecision(currentWorkerApplicationId, "reject");
                                  }
                                }}
                              >
                                Reject Request
                              </button>
                            </>
                          ) : (
                            <button
                              className="btn btn-primary btn-sm"
                              type="button"
                              disabled={!canApply}
                              onClick={() => handleApplyToJob(job.id)}
                            >
                              {alreadyApplied
                                ? isAssignedWorker
                                  ? currentWorkerApplicationStatus === "Completed"
                                    ? "Completed"
                                    : "Hired"
                                  : hasRejectedHireRequest
                                    ? "Request Rejected"
                                    : "Already Applied"
                                : job.applyBlockedReason
                                  ? "Not available"
                                  : hasWithdrawn
                                    ? canApply
                                      ? "Apply Again"
                                      : "Withdrawn"
                                    : "Apply Now"}
                            </button>
                          )}
                          {(canWithdraw || canBackOut) && handleWorkerWithdraw && (
                            <button
                              className="btn btn-outline-danger btn-sm"
                              type="button"
                              onClick={() =>
                                handleWorkerWithdraw({
                                  ...job,
                                  applicationId: currentWorkerApplicationId,
                                  canWithdraw,
                                  canBackOut,
                                  householdName,
                                })
                              }
                            >
                              {canBackOut ? "Back Out of Job" : "Withdraw Application"}
                            </button>
                          )}
                        </div>
                        {canBackOut && (
                          <p className="small text-muted mt-2 mb-0">
                            You can back out until the job starts. The household is told why and can hire someone else.
                          </p>
                        )}
                        {canAcceptHireRequest && (
                          <div className="alert alert-info mt-3 mb-0 py-2">
                            This household sent you a hire request. Review the job details before accepting or rejecting.
                          </div>
                        )}
                        {!canApply && !alreadyApplied && !canAcceptHireRequest && !job.applyBlockedReason && (
                          <div className="alert alert-warning mt-3 mb-0 py-2">
                            Applications are unavailable for this job right now.
                          </div>
                        )}
                        {/* Only once the job has started: before that a
                            complaint is refused (the backend's
                            complaint_respondent_ids is empty). */}
                        {isAssignedWorker && (job?.complaintRespondentIds || []).length > 0 && (
                          <div style={{ marginTop: "1rem", paddingTop: "1rem", borderTop: "1px solid #e0e0e0" }}>
                            <button
                              type="button"
                              className="btn btn-outline-danger btn-sm"
                              onClick={() => setShowComplaintModal(true)}
                            >
                              🚩 File a Complaint
                            </button>
                          </div>
                        )}
                      </div>
                    </div>
                  </div>

                  <div className="profile-card worker-job-map-card" data-worker-job-distance-map="true">
                    <div className="profile-card-head d-flex justify-content-between align-items-center gap-3">
                      <span>Distance & Locations</span>
                      <span className="badge text-bg-light">{distanceLabel}</span>
                    </div>
                    <div className="worker-job-map-body">
                      <LocationDistanceMap
                        userLatitude={workerLatitude}
                        userLongitude={workerLongitude}
                        targetLatitude={jobLatitude}
                        targetLongitude={jobLongitude}
                        userLocation={formatLocation(currentWorker?.barangay, currentWorker?.streetAddress)}
                        targetLocation={formatLocation(
                          household?.barangay || job.barangay,
                          household?.streetAddress || job.streetAddress,
                        )}
                        userMarkerType="worker"
                        targetMarkerType="household"
                        distanceKm={jobDistanceKm}
                        routePoints={job.routePoints || []}
                        formatDistanceFn={formatDistance}
                        onRouteDistanceChange={setRouteDistanceKm}
                      />
                    </div>
                  </div>

                  <div className="profile-card worker-job-photos-card">
                    <div className="profile-card-head">Photos of Work Area</div>
                    <div className="worker-job-photos-body">
                      <p className="small text-muted mb-3">These photos help workers see the area before applying.</p>
                      <JobImageGallery images={job.images || []} />
                    </div>
                  </div>
                </div>
              )}
              {job && showComplaintModal && (
                <ComplaintModal
                  isOpen={showComplaintModal}
                  onClose={() => setShowComplaintModal(false)}
                  onSubmitted={() => addToast?.("Complaint submitted. Our admin team will review it.", "success")}
                  job={job}
                  role="worker"
                />
              )}
            </div>
          </div>
        </section>
      </main>
    </div>
  );
}
