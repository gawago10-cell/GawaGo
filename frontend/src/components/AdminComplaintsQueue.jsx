import React, { useEffect, useMemo, useState } from "react";

import {
  downloadComplaintsCsv,
  fetchAdminComplaints,
  setComplaintRespondentBlocked,
  warnComplaintRespondent,
  updateComplaintAdmin,
} from "../services/backendDataService";
import { formatJobDate } from "../utils/formatters";
import { parseLocationLabel } from "../utils/locationUtils";
import AdminUserHistorySection from "./AdminUserHistorySection";
import AuthImage from "./AuthImage";
import SuspendAccountDialog from "./SuspendAccountDialog";

// "1 rating", "3 ratings".
const ratingCountLabel = (count) => {
  const value = Number(count) || 0;
  return `${value} ${value === 1 ? "rating" : "ratings"}`;
};

const STATUS_OPTIONS = [
  { value: "", label: "All Statuses" },
  { value: "submitted", label: "Submitted" },
  { value: "under_review", label: "Under Review" },
  { value: "resolved", label: "Resolved" },
  { value: "closed", label: "Closed" },
];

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

const STATUS_META = {
  submitted: { label: "Submitted", tone: "submitted" },
  under_review: { label: "Under Review", tone: "review" },
  resolved: { label: "Resolved", tone: "resolved" },
  closed: { label: "Closed", tone: "closed" },
};

const STATUS_ORDER = ["submitted", "under_review", "resolved", "closed"];

// Mirrors ALLOWED_COMPLAINT_TRANSITIONS in backend/apps/complaints/views.py:
// forward only, and nothing is settled before it has been under review.
const NEXT_STATUSES = {
  submitted: ["under_review"],
  under_review: ["resolved", "closed"],
  resolved: ["closed"],
  closed: [],
};

function canMoveTo(complaint, nextStatus) {
  return (NEXT_STATUSES[complaint?.status] || []).includes(nextStatus);
}

const ROLE_LABELS = {
  household: "Household",
  worker: "Worker",
};

function reportCode(id) {
  return `CMP-${String(id).padStart(3, "0")}`;
}

function initials(name) {
  const trimmed = String(name || "").trim();
  if (!trimmed) return "?";
  return trimmed
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part[0])
    .join("")
    .toUpperCase();
}

function StatusPill({ status }) {
  const meta = STATUS_META[status] || { label: status, tone: "submitted" };
  return <span className={`admin-report-status-pill ${meta.tone}`}>{meta.label}</span>;
}

function PartyCell({ username, detail }) {
  const label = detail?.displayName || username || "—";
  return (
    <div className="admin-report-party-cell">
      <span className="admin-report-party-avatar">{initials(label)}</span>
      <span>{username || label}</span>
    </div>
  );
}

function AccountCard({ tone, kicker, roleLabel, detail, username, onOpenProfile }) {
  const displayName = detail?.displayName || username || "Unknown user";
  const barangay = detail?.locationLabel ? parseLocationLabel(detail.locationLabel).barangay : "";
  const canOpen = Boolean(username && onOpenProfile);
  return (
    <button
      type="button"
      className={`admin-report-account-card ${tone} ${canOpen ? "clickable" : ""}`}
      onClick={
        canOpen
          ? () => onOpenProfile(username, detail, detail?.role || (tone === "reporter" ? "household" : "worker"))
          : undefined
      }
      disabled={!canOpen}
    >
      <div className="admin-report-account-head">
        <span>{kicker}</span>
        <span className="admin-report-account-role-badge">{roleLabel}</span>
      </div>
      <div className="admin-report-account-body">
        <div className="admin-report-account-ident">
          <span className="admin-report-account-avatar">{initials(displayName)}</span>
          <div>
            <h4>{displayName}</h4>
            <p>@{username || "unknown"}</p>
          </div>
        </div>
        {detail && (
          <p className="admin-report-account-rating">
            <span className="admin-report-account-stars" aria-hidden="true">
              {"★".repeat(Math.round(detail.averageRating || 0)).padEnd(5, "☆")}
            </span>
            <strong>{detail.averageRating != null ? detail.averageRating.toFixed(1) : "No rating"}</strong>
            {/* It counts ratings received, not jobs (mobile admin audit, 2026-11-22). */}
            <span className="text-muted">({ratingCountLabel(detail.ratingCount)})</span>
          </p>
        )}
        <div className="admin-report-account-facts">
          <div>
            <span>Barangay</span>
            <strong>{barangay || "Not set"}</strong>
          </div>
          <div>
            <span>Member Since</span>
            <strong>{detail?.memberSince ? formatJobDate(detail.memberSince) : "—"}</strong>
          </div>
          <div>
            <span>Phone</span>
            <strong>{detail?.phone || "Not provided"}</strong>
          </div>
          <div>
            <span>Email</span>
            <strong>{detail?.email || "Not provided"}</strong>
          </div>
        </div>
        {canOpen && <p className="admin-report-account-cta">View profile &amp; history →</p>}
      </div>
    </button>
  );
}

/**
 * Admin's incident-report queue. Distinct from the household/worker
 * activity report: this is a work queue to review and resolve, not a
 * personal summary, so it gets its own tab rather than living under
 * "Reports".
 */
export default function AdminComplaintsQueue({
  currentUser,
  postedJobs = [],
  registeredHouseholds = [],
  registeredWorkers = [],
  refreshProfilesFromBackend,
}) {
  const [complaints, setComplaints] = useState(null);
  const [status, setStatus] = useState("loading");
  const [statusFilter, setStatusFilter] = useState("");
  const [selectedId, setSelectedId] = useState(null);
  // Two different audiences: staff notes stay with superadmins, the
  // resolution is what the person who filed the report reads. One "Notes"
  // box labelled internal used to be sent as the resolution.
  const [staffNotesDraft, setStaffNotesDraft] = useState("");
  const [resolutionDraft, setResolutionDraft] = useState("");
  const [resolutionError, setResolutionError] = useState("");
  const [suspendRequest, setSuspendRequest] = useState(null);
  const [warningDraft, setWarningDraft] = useState("");
  const [warningError, setWarningError] = useState("");
  const [warningSent, setWarningSent] = useState(false);
  const [savingId, setSavingId] = useState(null);
  const [profileTarget, setProfileTarget] = useState(null);
  const [downloading, setDownloading] = useState(false);

  async function handleExport() {
    setDownloading(true);
    try {
      await downloadComplaintsCsv({ status: statusFilter || undefined });
    } catch (error) {
      window.alert(error.message || "Unable to download the complaints.");
    } finally {
      setDownloading(false);
    }
  }

  function load() {
    setStatus("loading");
    fetchAdminComplaints({ status: statusFilter || undefined }).then((data) => {
      if (data === null) {
        setStatus("error");
        return;
      }
      setComplaints(data);
      setStatus("ready");
    });
  }

  useEffect(load, [statusFilter]);

  const selected = complaints?.find((item) => item.id === selectedId) || null;

  function openDetail(complaint) {
    setSelectedId(complaint.id);
    setStaffNotesDraft(complaint.adminNotes || "");
    setResolutionDraft(complaint.resolution || "");
    setResolutionError("");
    setWarningDraft("");
    setWarningError("");
    setWarningSent(false);
  }

  function openUserProfile(username, detail, roleHint) {
    setProfileTarget({ username, detail, role: roleHint });
  }

  const profileFullRecord = useMemo(() => {
    if (!profileTarget?.username) return null;
    const pool = profileTarget.role === "household" ? registeredHouseholds : registeredWorkers;
    return (
      pool.find((item) => item.username?.toLowerCase() === profileTarget.username.toLowerCase()) || null
    );
  }, [profileTarget, registeredHouseholds, registeredWorkers]);


  async function applyStatus(complaint, nextStatus) {
    setSavingId(complaint.id);
    try {
      const updated = await updateComplaintAdmin(complaint.id, { status: nextStatus });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
    } catch (error) {
      window.alert(error.message || "Unable to update this complaint.");
    } finally {
      setSavingId(null);
    }
  }

  // A length is { days } (7), { minutes } (5), or {} for a permanent block.
  function suspendRespondent(complaint, length = {}) {
    setSuspendRequest({ complaint, durationDays: length.days ?? null, durationMinutes: length.minutes ?? null });
  }

  // Throws on failure so the dialog stays open with the server's message.
  // User Management reads the same accounts, so it is refreshed too rather
  // than showing the person as Active until a reload.
  async function confirmSuspend(reason) {
    const { complaint, durationDays, durationMinutes } = suspendRequest;
    setSavingId(complaint.id);
    try {
      const updated = await setComplaintRespondentBlocked(complaint.id, {
        blocked: true,
        reason,
        durationDays,
        durationMinutes,
      });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
      setSuspendRequest(null);
      refreshProfilesFromBackend?.();
    } finally {
      setSavingId(null);
    }
  }

  async function restoreRespondent(complaint) {
    setSavingId(complaint.id);
    try {
      const updated = await setComplaintRespondentBlocked(complaint.id, { blocked: false });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
      refreshProfilesFromBackend?.();
    } catch (error) {
      window.alert(error.message || "Unable to update this account.");
    } finally {
      setSavingId(null);
    }
  }

  // Staff notes save themselves when the box loses focus, so there is no
  // separate Save button to forget; resolving or closing sends them too.
  async function saveNotes(complaint) {
    if (staffNotesDraft.trim() === (complaint.adminNotes || "").trim()) return;
    // No savingId here: it runs on blur, and disabling the buttons between
    // mouse-down and mouse-up would swallow the click that caused the blur
    // (Mark Resolved, Close Complaint).
    try {
      const updated = await updateComplaintAdmin(complaint.id, { adminNotes: staffNotesDraft.trim() });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
    } catch (error) {
      window.alert(error.message || "Unable to save notes.");
    }
  }

  // Resolving or closing answers the filer, so it needs a resolution they
  // can read; the backend refuses an empty one too.
  // Said under the box itself, not only in a toast (full audit, 2026-11-16).
  function resolutionMissing() {
    if (resolutionDraft.trim()) return false;
    setResolutionError("Write the resolution the complainant will see first.");
    document.getElementById("admin-report-resolution")?.focus();
    return true;
  }

  async function sendWarning(complaint) {
    const message = warningDraft.replace(/\s+/g, " ").trim();
    if (!message) {
      setWarningError("Write the warning the person will read.");
      document.getElementById("admin-report-warning")?.focus();
      return;
    }
    setSavingId(complaint.id);
    setWarningError("");
    setWarningSent(false);
    try {
      const updated = await warnComplaintRespondent(complaint.id, message);
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
      setWarningDraft("");
      setWarningSent(true);
    } catch (error) {
      setWarningError(error.message || "Unable to send this warning.");
    } finally {
      setSavingId(null);
    }
  }

  async function markResolved(complaint) {
    if (resolutionMissing()) return;
    setSavingId(complaint.id);
    try {
      const updated = await updateComplaintAdmin(complaint.id, {
        status: "resolved",
        resolution: resolutionDraft.trim(),
        adminNotes: staffNotesDraft.trim(),
      });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
    } catch (error) {
      window.alert(error.message || "Unable to resolve this complaint.");
    } finally {
      setSavingId(null);
    }
  }

  async function closeReport(complaint) {
    if (resolutionMissing()) return;
    setSavingId(complaint.id);
    try {
      const updated = await updateComplaintAdmin(complaint.id, {
        status: "closed",
        resolution: resolutionDraft.trim(),
        adminNotes: staffNotesDraft.trim(),
      });
      setComplaints((prev) => prev.map((item) => (item.id === complaint.id ? updated : item)));
    } catch (error) {
      window.alert(error.message || "Unable to close this complaint.");
    } finally {
      setSavingId(null);
    }
  }

  return (
    <div className="admin-reports-page">
      <div className="admin-reports-header">
        <div>
          <h2>Complaints</h2>
          <p>Review and resolve user-submitted complaints</p>
        </div>
        <div className="admin-reports-header-actions">
          <label className="admin-reports-filter">
            <span>Filter:</span>
            <select value={statusFilter} onChange={(event) => setStatusFilter(event.target.value)}>
              {STATUS_OPTIONS.map((option) => (
                <option key={option.value} value={option.value}>
                  {option.label}
                </option>
              ))}
            </select>
          </label>
          <span className="admin-reports-count-badge">
            {complaints?.length ?? 0} {(complaints?.length ?? 0) === 1 ? "complaint" : "complaints"}
          </span>
          <button
            type="button"
            className="btn btn-success btn-sm"
            disabled={downloading || status !== "ready" || complaints.length === 0}
            onClick={handleExport}
          >
            {downloading ? "Preparing…" : "Export CSV"}
          </button>
        </div>
      </div>

      {status === "loading" && (
        <div className="text-center py-4">
          <div className="spinner-border text-success" role="status" aria-label="Loading complaints" />
        </div>
      )}
      {status === "error" && <div className="alert alert-warning">Unable to load complaints right now.</div>}
      {status === "ready" && complaints.length === 0 && (
        <div className="admin-reports-table-card admin-reports-empty">No complaints match this filter.</div>
      )}

      {status === "ready" && complaints.length > 0 && (
        <div className="admin-reports-table-card">
          <div className="table-responsive gg-stack-wrap">
            <table className="admin-reports-table gg-stack-table gg-stack-wide">
              <thead>
                <tr>
                  <th>Complaint ID</th>
                  <th>Type</th>
                  <th>Complainant</th>
                  <th>Respondent</th>
                  <th>Job</th>
                  <th>Filed</th>
                  <th>Status</th>
                </tr>
              </thead>
              <tbody>
                {complaints.map((complaint) => (
                  <tr key={complaint.id} onClick={() => openDetail(complaint)}>
                    <td className="admin-reports-id">{reportCode(complaint.id)}</td>
                    <td>{complaint.complaintTypeLabel || TYPE_LABELS[complaint.complaintType] || complaint.complaintType}</td>
                    <td>
                      <PartyCell username={complaint.complainantUsername} detail={complaint.complainantDetail} />
                    </td>
                    <td>
                      <PartyCell username={complaint.respondentUsername} detail={complaint.respondentDetail} />
                    </td>
                    <td className="text-muted">{complaint.jobName || complaint.jobTitle || "—"}</td>
                    <td className="text-muted admin-reports-date">{formatJobDate(complaint.createdAt?.slice(0, 10))}</td>
                    <td>
                      <StatusPill status={complaint.status} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {selected && (
        <div className="gg-modal-backdrop" role="presentation" onClick={() => setSelectedId(null)}>
          <div
            className="gg-modal-panel admin-report-modal"
            role="dialog"
            aria-modal="true"
            onClick={(event) => event.stopPropagation()}
          >
            <div className="gg-modal-head admin-report-modal-head">
              <div>
                <p className="gg-modal-kicker">{reportCode(selected.id)}</p>
                <h2>
                  {selected.complaintTypeLabel || TYPE_LABELS[selected.complaintType] || selected.complaintType} —{" "}
                  {selected.jobName || selected.jobTitle || "Complaint"}
                </h2>
              </div>
              <div className="d-flex align-items-center gap-3">
                <StatusPill status={selected.status} />
                <button
                  type="button"
                  className="gg-modal-close"
                  onClick={() => setSelectedId(null)}
                  aria-label="Close"
                >
                  ×
                </button>
              </div>
            </div>

            <div className="gg-modal-body admin-report-modal-body">
              <div className="admin-report-top-grid">
                <div className="admin-report-info-card">
                  <p className="admin-report-info-kicker">Job Details</p>
                  <h3>{selected.jobName || selected.jobTitle || "Job not available"}</h3>
                  <p className="admin-report-info-meta">
                    <span>📍 {selected.jobBarangay || "Location not set"}</span>
                    <span>🗓️ Filed {formatJobDate(selected.createdAt?.slice(0, 10))}</span>
                  </p>
                </div>
                <div className="admin-report-info-card">
                  <p className="admin-report-info-kicker">Update Status</p>
                  <div className="admin-report-status-grid">
                    {STATUS_ORDER.map((option) => (
                      <button
                        key={option}
                        type="button"
                        className={`admin-report-status-btn ${STATUS_META[option].tone} ${
                          selected.status === option ? "active" : ""
                        }`}
                        disabled={savingId === selected.id || !canMoveTo(selected, option)}
                        aria-pressed={selected.status === option}
                        onClick={() => {
                          if (option === "resolved") markResolved(selected);
                          else if (option === "closed") closeReport(selected);
                          else applyStatus(selected, option);
                        }}
                      >
                        <i aria-hidden="true" />
                        {STATUS_META[option].label}
                      </button>
                    ))}
                  </div>
                </div>
              </div>

              <p className="admin-report-section-label">Involved Accounts</p>
              <div className="admin-report-accounts-grid">
                <AccountCard
                  tone="reporter"
                  kicker="Complainant"
                  roleLabel={ROLE_LABELS[selected.complainantDetail?.role] || "Household"}
                  detail={selected.complainantDetail}
                  username={selected.complainantUsername}
                  onOpenProfile={openUserProfile}
                />
                <AccountCard
                  tone="reported"
                  kicker="Respondent"
                  roleLabel={ROLE_LABELS[selected.respondentDetail?.role] || "Worker"}
                  detail={selected.respondentDetail}
                  username={selected.respondentUsername}
                  onOpenProfile={openUserProfile}
                />
              </div>

              <div className="admin-report-info-card">
                <p className="admin-report-info-kicker">Description</p>
                <p className="mb-0">{selected.description}</p>
              </div>

              <div className="admin-report-info-card">
                <p className="admin-report-info-kicker">Photo Evidence</p>
                {selected.evidence?.length > 0 ? (
                  <div className="d-flex gap-2 flex-wrap">
                    {selected.evidence.map((item) => (
                      <AuthImage
                        key={item.id}
                        src={item.imageUrl}
                        alt={`Evidence for complaint ${selected.id}`}
                        className="admin-report-evidence-thumb"
                      />
                    ))}
                  </div>
                ) : (
                  <p className="small text-muted mb-0">No photos were attached to this complaint.</p>
                )}
              </div>

              <div className="admin-report-info-card admin-report-warning-card">
                <label className="admin-report-info-kicker d-block" htmlFor="admin-report-warning">
                  Warning &mdash; a notice before any suspension
                </label>
                <p className="small text-muted">
                  {selected.respondentName || selected.respondentUsername || "The person"} is sent this as a notice
                  and an email. It never says a complaint was filed or who filed it, so leave that out.
                </p>
                <textarea
                  id="admin-report-warning"
                  className={`form-control${warningError ? " is-invalid" : ""}`}
                  rows={3}
                  maxLength={500}
                  value={warningDraft}
                  onChange={(event) => {
                    setWarningDraft(event.target.value);
                    setWarningError("");
                    setWarningSent(false);
                  }}
                  aria-invalid={warningError ? true : undefined}
                  aria-describedby={warningError ? "admin-report-warning-error" : undefined}
                  disabled={!selected.respondentUsername}
                  placeholder="e.g. Please keep a respectful tone with the people you work with."
                />
                {warningError && (
                  <div id="admin-report-warning-error" className="invalid-feedback d-block" role="alert">
                    {warningError}
                  </div>
                )}
                <div className="d-flex align-items-center gap-2 flex-wrap mt-2">
                  <button
                    type="button"
                    className="btn btn-sm btn-outline-warning"
                    disabled={savingId === selected.id || !selected.respondentUsername}
                    onClick={() => sendWarning(selected)}
                  >
                    Send Warning
                  </button>
                  {warningSent && (
                    <span className="small text-success" role="status">
                      Warning sent.
                    </span>
                  )}
                  {selected.respondentWarningCount > 0 && (
                    <span className="badge text-bg-warning">
                      {selected.respondentWarningCount}{" "}
                      {selected.respondentWarningCount === 1 ? "warning" : "warnings"} sent to this account
                    </span>
                  )}
                </div>
                {selected.warnings?.length > 0 && (
                  <ul className="admin-report-warning-history list-unstyled mb-0 mt-3">
                    {selected.warnings.map((warning) => (
                      <li key={warning.id}>
                        <p className="mb-0">{warning.message}</p>
                        <small className="text-muted">
                          {warning.issuedByName ? `${warning.issuedByName} · ` : ""}
                          {warning.createdAt ? new Date(warning.createdAt).toLocaleString() : ""}
                        </small>
                      </li>
                    ))}
                  </ul>
                )}
              </div>

              <div className="admin-report-info-card">
                <p className="admin-report-info-kicker">Account Action</p>
                <div className="d-flex align-items-center gap-2 flex-wrap">
                  {selected.respondentIsBlocked ? (
                    <>
                      <button
                        type="button"
                        className="btn btn-sm btn-outline-success"
                        disabled={savingId === selected.id || !selected.respondentUsername}
                        onClick={() => restoreRespondent(selected)}
                      >
                        Restore {selected.respondentUsername}
                      </button>
                      <span className="badge text-bg-danger">
                        {selected.respondentBlockedUntil
                          ? `Suspended until ${new Date(selected.respondentBlockedUntil).toLocaleString()}`
                          : "Account blocked (permanent)"}
                      </span>
                    </>
                  ) : (
                    <>
                      <button
                        type="button"
                        className="btn btn-sm btn-outline-warning"
                        disabled={savingId === selected.id || !selected.respondentUsername}
                        onClick={() => suspendRespondent(selected, { minutes: 5 })}
                      >
                        Suspend {selected.respondentUsername || "user"} 5 Minutes
                      </button>
                      <button
                        type="button"
                        className="btn btn-sm btn-outline-warning"
                        disabled={savingId === selected.id || !selected.respondentUsername}
                        onClick={() => suspendRespondent(selected, { days: 7 })}
                      >
                        Suspend 7 Days
                      </button>
                      <button
                        type="button"
                        className="btn btn-sm btn-outline-danger"
                        disabled={savingId === selected.id || !selected.respondentUsername}
                        onClick={() => suspendRespondent(selected)}
                      >
                        Block Permanently
                      </button>
                    </>
                  )}
                </div>
              </div>

              <div className="admin-report-info-card">
                <label className="admin-report-info-kicker d-block" htmlFor="admin-report-resolution">
                  Resolution &mdash; the complainant will see this
                </label>
                <textarea
                  id="admin-report-resolution"
                  className={`form-control${resolutionError ? " is-invalid" : ""}`}
                  rows={3}
                  value={resolutionDraft}
                  onChange={(event) => {
                    setResolutionDraft(event.target.value);
                    setResolutionError("");
                  }}
                  aria-invalid={resolutionError ? true : undefined}
                  aria-describedby={resolutionError ? "admin-report-resolution-error" : undefined}
                  placeholder="What was decided, in words the complainant can read..."
                />
                {resolutionError && (
                  <div id="admin-report-resolution-error" className="invalid-feedback d-block">
                    {resolutionError}
                  </div>
                )}
                {selected.status === "submitted" && (
                  <p className="small text-muted mt-2 mb-0">
                    Mark the complaint Under Review before resolving or closing it.
                  </p>
                )}
              </div>

              <div className="admin-report-info-card">
                <label className="admin-report-info-kicker d-block" htmlFor="admin-report-staff-notes">
                  Staff notes &mdash; only superadmins see these (saved automatically)
                </label>
                <textarea
                  id="admin-report-staff-notes"
                  className="form-control"
                  rows={3}
                  value={staffNotesDraft}
                  onChange={(event) => setStaffNotesDraft(event.target.value)}
                  onBlur={() => saveNotes(selected)}
                  placeholder="Internal notes about what action was taken..."
                />
              </div>
            </div>

            <div className="gg-modal-foot admin-report-modal-foot">
              <button type="button" className="btn btn-outline-secondary" onClick={() => setSelectedId(null)}>
                Close
              </button>
              <div className="d-flex gap-2">
                <button
                  type="button"
                  className="btn admin-report-resolve-btn"
                  disabled={savingId === selected.id || !canMoveTo(selected, "resolved")}
                  onClick={() => markResolved(selected)}
                >
                  Mark Resolved
                </button>
                <button
                  type="button"
                  className="btn admin-report-close-btn"
                  disabled={savingId === selected.id || !canMoveTo(selected, "closed")}
                  onClick={() => closeReport(selected)}
                >
                  Close Complaint
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {profileTarget && (
        <div
          className="gg-modal-backdrop admin-profile-modal-backdrop"
          role="presentation"
          onClick={() => setProfileTarget(null)}
        >
          <div
            className="gg-modal-panel admin-report-modal"
            role="dialog"
            aria-modal="true"
            onClick={(event) => event.stopPropagation()}
          >
            <div className="gg-modal-head admin-report-modal-head">
              <div className="d-flex align-items-center gap-3">
                <span className="admin-report-account-avatar admin-profile-modal-avatar">
                  {initials(profileFullRecord?.displayName || profileTarget.detail?.displayName || profileTarget.username)}
                </span>
                <div>
                  <p className="gg-modal-kicker">{ROLE_LABELS[profileTarget.role] || "User"} Profile</p>
                  <h2>{profileFullRecord?.displayName || profileTarget.detail?.displayName || profileTarget.username}</h2>
                </div>
              </div>
              <button
                type="button"
                className="gg-modal-close"
                onClick={() => setProfileTarget(null)}
                aria-label="Close"
              >
                ×
              </button>
            </div>

            <div className="gg-modal-body admin-report-modal-body">
              <div className="admin-report-info-card">
                <p className="admin-report-info-kicker">Profile</p>
                <div className="admin-report-account-facts">
                  <div>
                    <span>Username</span>
                    <strong>@{profileTarget.username}</strong>
                  </div>
                  <div>
                    <span>Verification</span>
                    <strong>{profileFullRecord?.verification || "Unknown"}</strong>
                  </div>
                  <div>
                    <span>Rating</span>
                    <strong>
                      {profileFullRecord?.rating ??
                        (profileTarget.detail?.averageRating != null
                          ? profileTarget.detail.averageRating.toFixed(1)
                          : "No ratings yet")}{" "}
                      ({ratingCountLabel(profileFullRecord?.reviewsDone ?? profileTarget.detail?.ratingCount ?? 0)})
                    </strong>
                  </div>
                  <div>
                    <span>Barangay</span>
                    <strong>
                      {profileFullRecord?.barangay ||
                        (profileTarget.detail?.locationLabel
                          ? parseLocationLabel(profileTarget.detail.locationLabel).barangay
                          : "") ||
                        "Not set"}
                    </strong>
                  </div>
                  <div>
                    <span>Phone</span>
                    <strong>{profileFullRecord?.phone || profileTarget.detail?.phone || "Not provided"}</strong>
                  </div>
                  <div>
                    <span>Email</span>
                    <strong>{profileFullRecord?.email || profileTarget.detail?.email || "Not provided"}</strong>
                  </div>
                </div>
                {profileTarget.role === "worker" && profileFullRecord?.skills?.length > 0 && (
                  <div className="mt-3">
                    <span className="small text-muted d-block mb-1">Skills</span>
                    <div className="d-flex gap-2 flex-wrap">
                      {profileFullRecord.skills.map((skill) => (
                        <span className="badge text-bg-light border text-dark" key={skill}>
                          {skill}
                        </span>
                      ))}
                    </div>
                  </div>
                )}
              </div>

              <AdminUserHistorySection
                role={profileTarget.role}
                fullRecord={profileFullRecord}
                postedJobs={postedJobs}
                currentUser={currentUser}
              />
            </div>

            <div className="gg-modal-foot">
              <button type="button" className="btn btn-outline-secondary" onClick={() => setProfileTarget(null)}>
                Close
              </button>
            </div>
          </div>
        </div>
      )}

      {suspendRequest && (
        <SuspendAccountDialog
          username={suspendRequest.complaint.respondentUsername || "this user"}
          durationDays={suspendRequest.durationDays}
          durationMinutes={suspendRequest.durationMinutes}
          banCredentials={suspendRequest.complaint.respondentDetail}
          onConfirm={confirmSuspend}
          onCancel={() => setSuspendRequest(null)}
        />
      )}
    </div>
  );
}
