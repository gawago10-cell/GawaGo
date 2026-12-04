import React, { useEffect, useState } from "react";

import { fetchFileableJobs } from "../services/backendDataService";

/**
 * Step one of "File a Complaint" from My Complaints: which job is it about?
 * A complaint is always tied to one job, so the household or worker picks it
 * here instead of hunting for it on My Jobs. The list comes from the backend
 * (the same rule the create endpoint enforces), and the picked job, with who
 * the complaint could name, goes to the complaint form.
 */
export default function ComplaintJobPicker({ role, onPick, onClose }) {
  const [jobs, setJobs] = useState(null);
  const [failed, setFailed] = useState(false);
  const [selectedId, setSelectedId] = useState("");
  const [error, setError] = useState("");
  const isHousehold = role === "household";

  useEffect(() => {
    let cancelled = false;
    fetchFileableJobs()
      .then((rows) => {
        if (cancelled) return;
        if (rows === null) {
          setFailed(true);
          return;
        }
        setJobs(rows);
        // One job needs no choosing.
        if (rows.length === 1) setSelectedId(String(rows[0].id));
      })
      .catch(() => {
        if (!cancelled) setFailed(true);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  const optionLabel = (job) =>
    [job.title, job.locationLabel, job.statusLabel].filter(Boolean).join(" · ");

  function handleContinue() {
    const job = (jobs || []).find((item) => String(item.id) === String(selectedId));
    if (!job) {
      setError("Choose the job this complaint is about.");
      return;
    }
    onPick(job);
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
            {jobs === null && !failed && (
              <div className="text-center py-3">
                <div className="spinner-border text-success" role="status" aria-label="Loading your jobs" />
              </div>
            )}
            {failed && <div className="alert alert-warning mb-0">Unable to load your jobs right now. Try again.</div>}
            {jobs && jobs.length === 0 && (
              <p className="mb-0 text-muted">
                {isHousehold
                  ? "A complaint is about a job where someone applied. None of your jobs has an applicant yet."
                  : "A complaint is about a job you applied to. You haven't applied to any job yet."}
              </p>
            )}
            {jobs && jobs.length > 0 && (
              <>
                <p className="small text-muted mb-3">
                  A complaint is always about one job. Choose the job, then tell us what happened.
                </p>
                <label className="form-label fw-bold" htmlFor="complaint-job-picker">
                  Which job is this about? *
                </label>
                <select
                  id="complaint-job-picker"
                  className="form-select"
                  value={selectedId}
                  onChange={(event) => {
                    setSelectedId(event.target.value);
                    setError("");
                  }}
                >
                  <option value="">Select a job...</option>
                  {jobs.map((job) => (
                    <option key={job.id} value={job.id}>
                      {optionLabel(job)}
                    </option>
                  ))}
                </select>
                {error && <div className="invalid-feedback d-block">{error}</div>}
              </>
            )}
          </div>
          <div className="modal-footer">
            <button type="button" className="btn btn-outline-secondary gg-complaint-cancel" onClick={onClose}>
              Cancel
            </button>
            {jobs && jobs.length > 0 && (
              <button type="button" className="btn btn-success gg-complaint-submit" onClick={handleContinue}>
                Continue
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
