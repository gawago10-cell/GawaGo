import React, { useState } from "react";

/**
 * Posts a cancelled job again with its details: the household only chooses
 * the new dates (panel feedback, 2026-12-07). Everything else, including the
 * job site, is copied.
 */
export default function RepostJobDialog({ job, todayIsoDate, onRepost, onClose }) {
  const [start, setStart] = useState("");
  const [end, setEnd] = useState("");
  const [error, setError] = useState("");
  const [sending, setSending] = useState(false);

  const submit = async (event) => {
    event.preventDefault();
    if (sending) return;
    if (!start) {
      setError("Choose the day the job starts.");
      return;
    }
    if (start < todayIsoDate) {
      setError("Choose today or a later date.");
      return;
    }
    if (end && end < start) {
      setError("The end date can't be before the start date.");
      return;
    }
    setSending(true);
    setError("");
    try {
      await onRepost({ jobStartDate: start, jobEndDate: end });
      onClose();
    } catch (failure) {
      setError(failure.message || "Unable to post this job again.");
      setSending(false);
    }
  };

  return (
    <div className="gg-modal-backdrop" role="presentation" onClick={sending ? undefined : onClose}>
      <form
        className="gg-modal-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="repost-job-title"
        onClick={(event) => event.stopPropagation()}
        onSubmit={submit}
        noValidate
      >
        <div className="gg-modal-head">
          <div>
            <p className="gg-modal-kicker">Post again</p>
            <h2 id="repost-job-title">{job.jobTitle || job.serviceType}</h2>
          </div>
        </div>
        <div className="gg-modal-body">
          <p className="small text-muted">
            A new job is posted with the same details, rate and job site. Pick when it should start. Leave the end date empty to keep the job as long as it was.
          </p>
          <div className="row g-2">
            <div className="col-6">
              <label className="form-label fw-semibold" htmlFor="repost-start">Start date</label>
              <input
                id="repost-start"
                type="date"
                className="form-control"
                min={todayIsoDate}
                value={start}
                onChange={(event) => {
                  setStart(event.target.value);
                  setError("");
                }}
              />
            </div>
            <div className="col-6">
              <label className="form-label fw-semibold" htmlFor="repost-end">End date (optional)</label>
              <input
                id="repost-end"
                type="date"
                className="form-control"
                min={start || todayIsoDate}
                value={end}
                onChange={(event) => {
                  setEnd(event.target.value);
                  setError("");
                }}
              />
            </div>
          </div>
          {error && (
            <div className="invalid-feedback d-block mt-2" role="alert">
              {error}
            </div>
          )}
        </div>
        <div className="gg-modal-foot">
          <button type="button" className="gg-modal-foot-btn" onClick={onClose} disabled={sending}>
            Cancel
          </button>
          <button type="submit" className="btn btn-success" disabled={sending}>
            {sending ? "Posting..." : "Post job again"}
          </button>
        </div>
      </form>
    </div>
  );
}
