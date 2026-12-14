import React, { useState } from "react";
import { formatJobDate } from "../utils/formatters";

/**
 * The worker proposes a different rate and/or start date on their
 * application or invitation. The household accepts or declines; accepting
 * doesn't change the job for anyone else (panel feedback, 2026-12-07).
 */
export default function CounterOfferDialog({ job, todayIsoDate, onSend, onClose }) {
  const [rate, setRate] = useState("");
  const [startDate, setStartDate] = useState("");
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [sending, setSending] = useState(false);
  const unit = String(job.rateType || "Per Day").toLowerCase();

  const submit = async (event) => {
    event.preventDefault();
    if (sending) return;
    if (!rate && !startDate) {
      setError("Propose a different rate or start date.");
      return;
    }
    if (rate && !(Number(rate) >= 1)) {
      setError("Enter a rate of at least PHP 1.00.");
      return;
    }
    if (startDate && startDate < todayIsoDate) {
      setError("Choose today or a later start date.");
      return;
    }
    setSending(true);
    setError("");
    try {
      await onSend({ rate, startDate, message: message.trim() });
      onClose();
    } catch (failure) {
      setError(failure.message || "Unable to send your offer.");
      setSending(false);
    }
  };

  return (
    <div className="gg-modal-backdrop" role="presentation" onClick={sending ? undefined : onClose}>
      <form
        className="gg-modal-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="counter-offer-title"
        onClick={(event) => event.stopPropagation()}
        onSubmit={submit}
        noValidate
      >
        <div className="gg-modal-head">
          <div>
            <p className="gg-modal-kicker">Propose different terms</p>
            <h2 id="counter-offer-title">{job.jobTitle || job.serviceType}</h2>
          </div>
        </div>
        <div className="gg-modal-body">
          <p className="small text-muted">
            The job offers {job.offeredRate ? `PHP ${Number(job.offeredRate).toFixed(2)} ${unit}` : "its posted rate"}
            {job.jobStartDate ? `, starting ${formatJobDate(job.jobStartDate)}` : ""}. Fill in only what you want to change. The
            household accepts or declines; nothing changes for other workers.
          </p>
          <label className="form-label fw-semibold" htmlFor="counter-rate">Your rate (PHP {unit})</label>
          <input
            id="counter-rate"
            type="number"
            min="1"
            step="0.01"
            className="form-control"
            value={rate}
            onChange={(event) => {
              setRate(event.target.value);
              setError("");
            }}
          />
          <label className="form-label fw-semibold mt-3" htmlFor="counter-start">Your start date</label>
          <input
            id="counter-start"
            type="date"
            className="form-control"
            min={todayIsoDate}
            max={job.jobEndDate || undefined}
            value={startDate}
            onChange={(event) => {
              setStartDate(event.target.value);
              setError("");
            }}
          />
          <label className="form-label fw-semibold mt-3" htmlFor="counter-message">Message (optional)</label>
          <textarea
            id="counter-message"
            className="form-control"
            rows="2"
            maxLength={300}
            value={message}
            onChange={(event) => setMessage(event.target.value)}
            placeholder="Why these terms"
          />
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
            {sending ? "Sending..." : "Send offer"}
          </button>
        </div>
      </form>
    </div>
  );
}
