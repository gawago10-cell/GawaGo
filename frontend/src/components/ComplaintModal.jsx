import React, { useEffect, useState } from "react";

import { createComplaint, fetchMyComplaints } from "../services/backendDataService";
import { formatJobDate } from "../utils/formatters";

// What each side can complain about (the backend refuses a type that isn't
// on its side's list): a household reports a worker, a worker reports a
// household, so the two lists, and the wording around them, differ.
const OTHER_TYPE_MAX_LENGTH = 60;
const COMPLAINT_TYPES = {
  household: [
    { value: "quality_of_work", label: "Quality of Work" },
    { value: "no_show", label: "No Show" },
    { value: "safety_concern", label: "Safety Concern" },
    { value: "behavior", label: "Inappropriate Behavior" },
    { value: "property_damage", label: "Damage or Theft" },
    { value: "other", label: "Other" },
  ],
  worker: [
    { value: "payment_issue", label: "Payment Issue" },
    { value: "job_misrepresented", label: "Job Not as Described" },
    { value: "unsafe_conditions", label: "Unsafe Working Conditions" },
    { value: "behavior", label: "Inappropriate Behavior" },
    { value: "other", label: "Other" },
  ],
};
const WORDING = {
  household: {
    about: "the worker",
    placeholder: "Tell us what the worker did or didn't do...",
    hint: "Include the dates and times, and anything that shows what happened on the job.",
  },
  worker: {
    about: "the household",
    placeholder: "Tell us what happened with the household...",
    hint: "Include the dates, what was agreed for the job and what you were given or told.",
  },
};

/**
 * "File a Complaint" -- an incident filed against a specific job's other
 * party, reviewed by admin. Always tied to one job: a household reports
 * one of that job's applicants, a worker's report always targets the
 * job's household (unambiguous, so no picker is shown).
 */
const MAX_EVIDENCE = 5;

export default function ComplaintModal({ isOpen, onClose, onSubmitted, job, role, applicants = [] }) {
  const isHousehold = role === "household";
  const types = COMPLAINT_TYPES[isHousehold ? "household" : "worker"];
  const wording = WORDING[isHousehold ? "household" : "worker"];
  const [complaintType, setComplaintType] = useState("");
  const [otherType, setOtherType] = useState("");
  const [respondentId, setRespondentId] = useState("");
  const [description, setDescription] = useState("");
  const [evidence, setEvidence] = useState([]);
  const [video, setVideo] = useState(null);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState("");
  const [openComplaints, setOpenComplaints] = useState([]);

  useEffect(() => {
    if (!isOpen) return;
    setComplaintType("");
    setOtherType("");
    setRespondentId("");
    setDescription("");
    setEvidence([]);
    setVideo(null);
    setError("");
    // A complaint about this job that's still being reviewed: the backend
    // refuses a second one, so say so before the form is filled in.
    let cancelled = false;
    fetchMyComplaints()
      .then((complaints) => {
        if (cancelled || !complaints) return;
        setOpenComplaints(
          complaints.filter(
            (complaint) =>
              String(complaint.jobId) === String(job?.id) && ["submitted", "under_review"].includes(complaint.status),
          ),
        );
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [isOpen, job?.id]);

  const selectedApplicant = applicants.find((applicant) => String(applicant.id) === String(respondentId));
  const alreadyOpen = openComplaints.find((complaint) =>
    isHousehold
      ? selectedApplicant && complaint.respondentUsername === selectedApplicant.username
      : true,
  );

  if (!isOpen) return null;

  async function handleSubmit() {
    if (!complaintType) {
      setError("Please select a complaint type.");
      return;
    }
    if (complaintType === "other" && !otherType.trim()) {
      setError("Tell us what kind of complaint this is.");
      return;
    }
    if (!description.trim()) {
      setError("Please describe what happened.");
      return;
    }
    if (isHousehold && !respondentId) {
      setError("Select which worker this complaint is about.");
      return;
    }

    setSubmitting(true);
    setError("");
    try {
      await createComplaint({
        jobId: job.id,
        respondentId: isHousehold ? Number(respondentId) : undefined,
        complaintType,
        otherType: complaintType === "other" ? otherType.trim() : "",
        description: description.trim(),
        evidence,
        video,
      });
      onSubmitted?.();
      onClose();
    } catch (submitError) {
      setError(submitError.message || "Unable to submit this complaint.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div className="modal d-block" style={{ backgroundColor: "rgba(0,0,0,0.5)" }}>
      <div className="modal-dialog modal-dialog-centered">
        <div className="modal-content">
          <div className="modal-header">
            <h5 className="modal-title">File a Complaint</h5>
            <button type="button" className="btn-close" aria-label="Close" onClick={onClose} />
          </div>
          <div className="modal-body">
            <p className="small text-muted mb-3">
              About <strong>{job?.jobTitle || job?.serviceType || "this job"}</strong>. Your complaint about{" "}
              {wording.about} goes directly to our admin team for review.
            </p>
            {alreadyOpen && (
              <div className="gg-complaint-open-note" role="status">
                <strong>You already filed a complaint about this job.</strong> CMP-
                {String(alreadyOpen.id).padStart(3, "0")} was sent on {formatJobDate(alreadyOpen.createdAt?.slice(0, 10))}{" "}
                and is still being reviewed. You'll be notified when it's updated.
              </div>
            )}

            {isHousehold && (
              <div className="mb-3">
                <label className="form-label fw-bold">Who is this about? *</label>
                <select
                  className="form-select"
                  value={respondentId}
                  onChange={(event) => setRespondentId(event.target.value)}
                >
                  <option value="">Select a worker...</option>
                  {applicants.map((applicant) => (
                    <option key={applicant.id} value={applicant.id}>
                      {applicant.name || applicant.username}
                    </option>
                  ))}
                </select>
                {applicants.length === 0 && (
                  <small className="text-muted">No workers have applied to this job yet.</small>
                )}
              </div>
            )}

            <div className="mb-3">
              <label className="form-label fw-bold" htmlFor="complaint-type">Complaint Type *</label>
              <select
                id="complaint-type"
                className="form-select"
                value={complaintType}
                onChange={(event) => {
                  setComplaintType(event.target.value);
                  setError("");
                }}
              >
                <option value="">Select a type...</option>
                {types.map((type) => (
                  <option key={type.value} value={type.value}>
                    {type.label}
                  </option>
                ))}
              </select>
              {complaintType === "other" && (
                <div className="mt-2">
                  <label className="form-label fw-bold" htmlFor="complaint-other-type">
                    What kind of complaint is it? *
                  </label>
                  <input
                    id="complaint-other-type"
                    type="text"
                    className="form-control"
                    maxLength={OTHER_TYPE_MAX_LENGTH}
                    placeholder="e.g. Noise at night"
                    value={otherType}
                    onChange={(event) => {
                      setOtherType(event.target.value);
                      setError("");
                    }}
                  />
                </div>
              )}
            </div>

            <div className="mb-3">
              <label className="form-label fw-bold">Description *</label>
              <textarea
                className="form-control"
                rows={5}
                placeholder={wording.placeholder}
                value={description}
                onChange={(event) => setDescription(event.target.value)}
              />
              <small className="text-muted">{wording.hint}</small>
            </div>

            <div className="mb-3">
              <label className="form-label fw-bold">Photo evidence (optional)</label>
              <input
                type="file"
                className="form-control"
                accept="image/*"
                multiple
                onChange={(event) => {
                  const picked = Array.from(event.target.files || []).slice(0, MAX_EVIDENCE);
                  setEvidence(picked);
                  setError("");
                }}
              />
              <small className="text-muted">
                Up to {MAX_EVIDENCE} photos. Attaching a photo helps the admin see what happened.
              </small>
              {evidence.length > 0 && (
                <div className="d-flex gap-2 flex-wrap mt-2">
                  {evidence.map((file, index) => (
                    <div key={`${file.name}-${index}`} className="position-relative">
                      <img
                        src={URL.createObjectURL(file)}
                        alt={file.name}
                        style={{
                          width: 72,
                          height: 72,
                          objectFit: "cover",
                          borderRadius: 6,
                          border: "1px solid var(--gg-border)",
                        }}
                      />
                      <button
                        type="button"
                        className="btn-close position-absolute top-0 end-0 bg-white rounded-circle"
                        style={{ transform: "scale(0.7)" }}
                        aria-label={`Remove ${file.name}`}
                        onClick={() => setEvidence((prev) => prev.filter((_, i) => i !== index))}
                      />
                    </div>
                  ))}
                </div>
              )}
            </div>

            <div className="mb-3">
              <label className="form-label fw-bold" htmlFor="complaint-video">Video evidence (optional)</label>
              <input
                id="complaint-video"
                type="file"
                className="form-control"
                accept="video/mp4,video/quicktime,video/webm"
                onChange={(event) => {
                  const file = (event.target.files || [])[0] || null;
                  if (file && file.size > 10 * 1024 * 1024) {
                    setError("The video is over 10 MB. Record a shorter clip.");
                    event.target.value = "";
                    setVideo(null);
                    return;
                  }
                  setError("");
                  setVideo(file);
                }}
              />
              <small className="text-muted">One short video, up to 10 MB.</small>
            </div>

            {error && <div className="alert alert-danger small py-2 mb-0">{error}</div>}

            <div className="alert alert-info small mt-3 mb-0">
              <strong>Your Privacy:</strong> Complaints are reviewed by our admin team and handled confidentially.
              The person named is not notified that a complaint was filed.
            </div>
          </div>

          <div className="modal-footer">
            <button type="button" className="btn btn-outline-secondary gg-complaint-cancel" onClick={onClose} disabled={submitting}>
              Cancel
            </button>
            <button
              type="button"
              className="btn btn-success gg-complaint-submit"
              onClick={handleSubmit}
              disabled={submitting || Boolean(alreadyOpen)}
            >
              {submitting ? "Submitting..." : "Submit Complaint"}
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
