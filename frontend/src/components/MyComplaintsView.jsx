import React, { useEffect, useMemo, useState } from "react";
import { getVerificationNavLabel } from "../utils/normalizers";
import { formatJobDate } from "../utils/formatters";

import { addComplaintEvidence, fetchMyComplaints } from "../services/backendDataService";
import AuthImage from "./AuthImage";
import AuthVideo from "./AuthVideo";
import ComplaintJobPicker from "./ComplaintJobPicker";
import ComplaintModal from "./ComplaintModal";
import { getUserRole, ROLES } from "../utils/roles";
import { DashboardSidebar, MobileDashboardTopbar } from "./DashboardLayout";

const STATUS_LABELS = {
  submitted: "Submitted",
  under_review: "Under Review",
  resolved: "Resolved",
  closed: "Closed",
};

const STATUS_FILTERS = ["all", "submitted", "under_review", "resolved", "closed"];

const TYPE_LABELS = {
  payment_issue: "Payment Issue",
  quality_of_work: "Quality of Work",
  no_show: "No Show",
  safety_concern: "Safety Concern",
  behavior: "Inappropriate Behavior",
  property_damage: "Damage or Theft",
  job_misrepresented: "Job Not as Described",
  unsafe_conditions: "Unsafe Working Conditions",
  other: "Other",
};

function TypeIcon({ type }) {
  const commonProps = {
    width: 19,
    height: 19,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    strokeWidth: 2,
    strokeLinecap: "round",
    strokeLinejoin: "round",
    "aria-hidden": "true",
  };
  switch (type) {
    case "payment_issue":
      return (
        <svg {...commonProps}>
          <rect x="1" y="4" width="22" height="16" rx="2" />
          <line x1="1" y1="10" x2="23" y2="10" />
        </svg>
      );
    case "quality_of_work":
      return (
        <svg {...commonProps}>
          <polygon points="12 2 15 8.5 22 9.5 17 14.5 18.3 21.5 12 18 5.7 21.5 7 14.5 2 9.5 9 8.5 12 2" />
        </svg>
      );
    case "no_show":
      return (
        <svg {...commonProps}>
          <circle cx="12" cy="12" r="10" />
          <polyline points="12 6 12 12 16 14" />
        </svg>
      );
    case "safety_concern":
      return (
        <svg {...commonProps}>
          <path d="M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z" />
          <line x1="12" y1="9" x2="12" y2="13" />
          <line x1="12" y1="17" x2="12.01" y2="17" />
        </svg>
      );
    case "behavior":
      return (
        <svg {...commonProps}>
          <path d="M21 11.5a8.38 8.38 0 01-.9 3.8 8.5 8.5 0 01-7.6 4.7 8.38 8.38 0 01-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 01-.9-3.8 8.5 8.5 0 014.7-7.6 8.38 8.38 0 013.8-.9h.5a8.48 8.48 0 018 8v.5z" />
        </svg>
      );
    default:
      return (
        <svg {...commonProps}>
          <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z" />
          <line x1="4" y1="22" x2="4" y2="15" />
        </svg>
      );
  }
}

function ResolutionIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="10" />
      <polyline points="9 12 11 14 15 10" />
    </svg>
  );
}

function EvidenceIcon() {
  return (
    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M23 19a2 2 0 01-2 2H3a2 2 0 01-2-2V8a2 2 0 012-2h4l2-3h6l2 3h4a2 2 0 012 2z" />
      <circle cx="12" cy="13" r="4" />
    </svg>
  );
}

function buildHouseholdNavItems({
  openHouseholdDashboard,
  openHouseholdPostJob,
  openHouseholdMyJobs,
  openHouseholdProfile,
  openHouseholdGetVerified,
  openHouseholdNotifications,
  householdUnreadCount,
  verificationNavLabel,
}) {
  return [
    { id: "dashboard", label: "Dashboard", onClick: openHouseholdDashboard },
    { id: "post-job", label: "Post a Job", onClick: openHouseholdPostJob },
    { id: "jobs", label: "My Jobs", onClick: openHouseholdMyJobs },
    { id: "flag", label: "My Complaints", active: true },
    { id: "profile", label: "My Profile", section: "Account", onClick: openHouseholdProfile },
    { id: "verified", label: verificationNavLabel, onClick: openHouseholdGetVerified },
    { id: "notifications", label: "Notifications", count: householdUnreadCount, onClick: openHouseholdNotifications },
  ];
}

function buildWorkerNavItems({
  openWorkerDashboard,
  openWorkerFindJobs,
  openWorkerProfile,
  openWorkerApplications,
  openWorkerMyJobs,
  openWorkerGetVerified,
  openWorkerNotifications,
  workerApplicationUnreadCount,
  workerUnreadCount,
  verificationNavLabel,
}) {
  return [
    { id: "dashboard", label: "Dashboard", onClick: openWorkerDashboard },
    { id: "search", label: "Find Jobs", onClick: openWorkerFindJobs },
    { id: "profile", label: "My Profile", onClick: openWorkerProfile },
    { id: "applications", label: "My Applications", count: workerApplicationUnreadCount, onClick: openWorkerApplications },
    { id: "jobs", label: "My Jobs", onClick: openWorkerMyJobs },
    { id: "flag", label: "My Complaints", active: true },
    { id: "verified", label: verificationNavLabel, section: "Account", onClick: openWorkerGetVerified },
    { id: "notifications", label: "Notifications", count: workerUnreadCount, onClick: openWorkerNotifications },
  ];
}

/**
 * "My Complaints" -- issues the signed-in user has filed. Reports about the
 * user are never shown: a report stays confidential from the person it
 * names, and the API only returns reports the caller filed.
 */
export default function MyComplaintsView({
  currentUser,
  currentHousehold,
  currentWorker,
  handleLogout,
  openHouseholdDashboard,
  openHouseholdPostJob,
  openHouseholdMyJobs,
  openHouseholdProfile,
  openHouseholdGetVerified,
  openHouseholdNotifications,
  openWorkerDashboard,
  openWorkerFindJobs,
  openWorkerProfile,
  openWorkerApplications,
  openWorkerMyJobs,
  openWorkerGetVerified,
  openWorkerNotifications,
  openWorkerJobDetail,
  workerApplicationUnreadCount,
  workerUnreadCount = 0,
  householdUnreadCount = 0,
}) {
  const [complaints, setComplaints] = useState(null);
  const [status, setStatus] = useState("loading");
  const [statusFilter, setStatusFilter] = useState("all");
  // "File a Complaint" from this page: pick the job, then fill the form.
  const [picking, setPicking] = useState(false);
  const [filingJob, setFilingJob] = useState(null);
  const [filedNotice, setFiledNotice] = useState(false);
  const [reloadCount, setReloadCount] = useState(0);
  const [addingProofFor, setAddingProofFor] = useState(null);
  const [proofError, setProofError] = useState(null);

  // Photos and one video go to the complaint while it is still being reviewed.
  async function handleAddProof(complaint, event) {
    const files = Array.from(event.target.files || []);
    event.target.value = "";
    if (files.length === 0) return;
    const photos = files.filter((file) => file.type.startsWith("image/"));
    const videos = files.filter((file) => file.type.startsWith("video/"));
    setProofError(null);
    if (videos.length > 1) {
      setProofError({ id: complaint.id, message: "Add one video at most." });
      return;
    }
    if (videos[0] && videos[0].size > 10 * 1024 * 1024) {
      setProofError({ id: complaint.id, message: "The video is over 10 MB. Record a shorter clip." });
      return;
    }
    setAddingProofFor(complaint.id);
    try {
      await addComplaintEvidence(complaint.id, { photos, video: videos[0] || null });
      setReloadCount((count) => count + 1);
    } catch (error) {
      setProofError({ id: complaint.id, message: error.message || "Unable to add this proof." });
    } finally {
      setAddingProofFor(null);
    }
  }

  useEffect(() => {
    let cancelled = false;
    // A reload after filing keeps the list on screen rather than blanking it.
    if (reloadCount === 0) setStatus("loading");
    fetchMyComplaints().then((data) => {
      if (cancelled) return;
      if (data === null) {
        setStatus("error");
        return;
      }
      setComplaints(data);
      setStatus("ready");
    });
    return () => {
      cancelled = true;
    };
  }, [reloadCount]);

  // Households and workers only (the App-level role guard keeps admins out);
  // an unknown role gets no menu rather than falling back to the worker one.
  const role = getUserRole(currentUser);
  const isHousehold = role === ROLES.HOUSEHOLD;
  const verificationAccount = isHousehold ? currentHousehold : currentWorker;
  const verificationNavLabel = getVerificationNavLabel(verificationAccount);

  const navItems = isHousehold
    ? buildHouseholdNavItems({
        openHouseholdDashboard,
        openHouseholdPostJob,
        openHouseholdMyJobs,
        openHouseholdProfile,
        openHouseholdGetVerified,
        openHouseholdNotifications,
        householdUnreadCount,
        verificationNavLabel,
      })
    : role === ROLES.WORKER
      ? buildWorkerNavItems({
          openWorkerDashboard,
          openWorkerFindJobs,
          openWorkerProfile,
          openWorkerApplications,
          openWorkerMyJobs,
          openWorkerGetVerified,
          openWorkerNotifications,
          workerApplicationUnreadCount,
          workerUnreadCount,
          verificationNavLabel,
        })
      : [];

  const visibleComplaints = useMemo(() => {
    if (!complaints) return [];
    if (statusFilter === "all") return complaints;
    return complaints.filter((complaint) => complaint.status === statusFilter);
  }, [complaints, statusFilter]);
  // Only statuses the list has, each with its count; empty ones led nowhere.
  const statusCounts = useMemo(() => {
    const counts = {};
    (complaints || []).forEach((complaint) => {
      counts[complaint.status] = (counts[complaint.status] || 0) + 1;
    });
    return counts;
  }, [complaints]);
  const filterOptions = STATUS_FILTERS.filter(
    (value) => value === "all" || statusCounts[value] || value === statusFilter,
  );
  // "2026-11-12T09:15:00+08:00" is already in Philippine time, so the date
  // part is the local day; written the way the rest of the app writes dates.
  const shortDate = (value) => formatJobDate(String(value || "").slice(0, 10));

  return (
    <>
    <MobileDashboardTopbar resetKey="my-reports" />
    <section className="worker-dashboard my-reports-page">
      <div className="worker-layout">
        <DashboardSidebar
          items={navItems}
          footerAction={{ label: "Log Out", onClick: handleLogout }}
        />
        <div className="worker-content">
          <div className="profile-card p-3 p-md-4 my-reports-header">
            <div className="my-reports-header-icon">
              <TypeIcon type="other" />
            </div>
            <div className="my-reports-header-text">
              <h1 className="h4 mb-1">My Complaints</h1>
              <p className="text-muted small mb-0">
                Complaints you have filed. Our admin team reviews each one confidentially and updates its status
                here.
              </p>
            </div>
            <button
              type="button"
              className="btn btn-success my-reports-file-btn"
              onClick={() => {
                setFiledNotice(false);
                setPicking(true);
              }}
            >
              File a Complaint
            </button>
          </div>

          {filedNotice && (
            <div className="alert alert-success mt-3 mb-0" role="status">
              Complaint submitted. Our admin team will review it, and you can follow its status below.
            </div>
          )}

          {status === "ready" && complaints.length > 0 && (
            <div className="my-reports-filters">
              {filterOptions.map((filterValue) => (
                <button
                  type="button"
                  key={filterValue}
                  className={`my-reports-filter ${statusFilter === filterValue ? "active" : ""}`}
                  onClick={() => setStatusFilter(filterValue)}
                >
                  {filterValue === "all"
                    ? `All (${complaints.length})`
                    : `${STATUS_LABELS[filterValue]} (${statusCounts[filterValue] || 0})`}
                </button>
              ))}
            </div>
          )}

          {status === "loading" && (
            <div className="profile-card p-4 mt-3 text-center">
              <div className="spinner-border text-success" role="status" aria-label="Loading complaints" />
            </div>
          )}

          {status === "error" && (
            <div className="alert alert-warning mt-3">Unable to load your complaints right now.</div>
          )}

          {status === "ready" && complaints.length === 0 && (
            <div className="profile-card p-4 mt-3 text-center text-muted my-reports-empty">
              <p className="mb-0">
                You haven&apos;t filed any complaints. Choose File a Complaint to report a problem with a job.
              </p>
            </div>
          )}

          {status === "ready" && complaints.length > 0 && visibleComplaints.length === 0 && (
            <div className="profile-card p-4 text-center text-muted">No complaints match this filter.</div>
          )}

          {status === "ready" && visibleComplaints.length > 0 && (
            <div className="my-reports-list">
              {visibleComplaints.map((complaint) => {
                return (
                  <article className="profile-card p-3 p-md-4" key={complaint.id}>
                    <div className="my-report-card-top">
                      <div className="my-report-type">
                        <div className="my-report-type-icon">
                          <TypeIcon type={complaint.complaintType} />
                        </div>
                        <div className="my-report-type-title">
                          <span className="my-report-type-name">
                            {complaint.complaintTypeLabel || TYPE_LABELS[complaint.complaintType] || complaint.complaintType}
                          </span>
                          {(complaint.respondentName || complaint.respondentUsername) && (
                            <span className="my-report-direction by-you">
                              About {complaint.respondentName || complaint.respondentUsername}
                            </span>
                          )}
                        </div>
                      </div>
                      <span className={`my-report-status ${complaint.status}`}>
                        <span className="dot" />
                        {STATUS_LABELS[complaint.status] || complaint.status}
                      </span>
                    </div>

                    <p className="my-report-meta">
                      {complaint.jobTitle || "Job complaint"} &middot; Filed {shortDate(complaint.createdAt)}
                      {/* When the admin team last moved it on. */}
                      {complaint.status !== "submitted" &&
                      complaint.updatedAt &&
                      shortDate(complaint.updatedAt) !== shortDate(complaint.createdAt)
                        ? ` · Updated ${shortDate(complaint.updatedAt)}`
                        : ""}
                      {!isHousehold && complaint.jobId && openWorkerJobDetail && (
                        <>
                          {" "}&middot;{" "}
                          <button
                            type="button"
                            className="btn btn-link btn-sm p-0 align-baseline my-report-view-job"
                            onClick={() => openWorkerJobDetail(complaint.jobId, "complaints")}
                          >
                            View job
                          </button>
                        </>
                      )}
                    </p>

                    {complaint.description && <p className="my-report-desc">{complaint.description}</p>}

                    {/* Evidence and the add button share one strip at the
                        bottom of the card, instead of a label, a lone tile and
                        a button stacked under each other. */}
                    {(complaint.evidence.length > 0 || ["submitted", "under_review"].includes(complaint.status)) && (
                    <div className="my-report-proof">
                    {complaint.evidence.length > 0 && (
                      <div className="my-report-evidence">
                        <span className="my-report-evidence-label">
                          <EvidenceIcon />
                          Evidence ({complaint.evidence.length})
                        </span>
                        {complaint.evidence.map((item) =>
                          item.kind === "video" ? (
                            <AuthVideo key={item.id} src={item.imageUrl} className="my-report-video" />
                          ) : (
                            <AuthImage
                              key={item.id}
                              className="my-report-thumb"
                              src={item.imageUrl}
                              alt={`Evidence for complaint ${complaint.id}`}
                              unavailableLabel="Photo no longer available"
                            />
                          ),
                        )}
                      </div>
                    )}
                    {["submitted", "under_review"].includes(complaint.status) && (
                      <div className="my-report-add-proof">
                        <label className="my-report-add-btn mb-0">
                          <span aria-hidden="true">+</span>
                          {addingProofFor === complaint.id ? "Adding..." : "Add photo or video"}
                          <input
                            type="file"
                            hidden
                            multiple
                            accept="image/*,video/mp4,video/quicktime,video/webm"
                            disabled={addingProofFor === complaint.id}
                            onChange={(event) => handleAddProof(complaint, event)}
                          />
                        </label>
                        {proofError?.id === complaint.id && (
                          <div className="invalid-feedback d-block" role="alert">
                            {proofError.message}
                          </div>
                        )}
                      </div>
                    )}
                    </div>
                    )}

                    {complaint.resolution && (
                      <div className="my-report-resolution">
                        <ResolutionIcon />
                        <div>
                          <p className="my-report-resolution-label">Resolution</p>
                          <p className="my-report-resolution-text">{complaint.resolution}</p>
                        </div>
                      </div>
                    )}
                  </article>
                );
              })}
            </div>
          )}
        </div>
      </div>
    </section>
    {picking && (
      <ComplaintJobPicker
        role={isHousehold ? "household" : "worker"}
        onClose={() => setPicking(false)}
        onPick={(job) => {
          setPicking(false);
          setFilingJob(job);
        }}
      />
    )}
    {filingJob && (
      <ComplaintModal
        isOpen
        role={isHousehold ? "household" : "worker"}
        job={{ id: filingJob.id, jobTitle: filingJob.title, serviceType: filingJob.jobType }}
        applicants={filingJob.people}
        onClose={() => setFilingJob(null)}
        onSubmitted={() => {
          setFiledNotice(true);
          setStatusFilter("all");
          setReloadCount((count) => count + 1);
        }}
      />
    )}
    </>
  );
}
