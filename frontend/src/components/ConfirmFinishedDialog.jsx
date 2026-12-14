import React, { useState } from "react";

export const MAX_PROOF_PHOTOS = 5;
export const MAX_PROOF_VIDEO_BYTES = 10 * 1024 * 1024;
const MAX_NOTE = 500;

/**
 * The worker says the work on a job is finished: an optional note, up to five
 * photos and one short video as proof. The household still marks the job done,
 * so this never completes anything (panel feedback, 2026-12-07).
 */
export default function ConfirmFinishedDialog({ job, onSend, onClose }) {
  const [note, setNote] = useState("");
  const [photos, setPhotos] = useState([]);
  const [video, setVideo] = useState(null);
  const [error, setError] = useState("");
  const [sending, setSending] = useState(false);

  const pickPhotos = (event) => {
    setError("");
    const picked = Array.from(event.target.files || []);
    if (picked.length > MAX_PROOF_PHOTOS) {
      setError(`Attach at most ${MAX_PROOF_PHOTOS} photos.`);
    }
    setPhotos(picked.slice(0, MAX_PROOF_PHOTOS));
  };
  const pickVideo = (event) => {
    setError("");
    const file = (event.target.files || [])[0] || null;
    if (file && file.size > MAX_PROOF_VIDEO_BYTES) {
      setError("The video is over 10 MB. Record a shorter clip.");
      event.target.value = "";
      setVideo(null);
      return;
    }
    setVideo(file);
  };

  const submit = async (event) => {
    event.preventDefault();
    if (sending) return;
    setSending(true);
    setError("");
    try {
      await onSend({ note: note.trim(), photos, video });
      onClose();
    } catch (failure) {
      setError(failure.message || "Unable to send your confirmation.");
      setSending(false);
    }
  };

  return (
    <div className="gg-modal-backdrop" role="presentation" onClick={sending ? undefined : onClose}>
      <form
        className="gg-modal-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="confirm-finished-title"
        onClick={(event) => event.stopPropagation()}
        onSubmit={submit}
        noValidate
      >
        <div className="gg-modal-head">
          <div>
            <p className="gg-modal-kicker">Confirm work finished</p>
            <h2 id="confirm-finished-title">{job.jobTitle || job.serviceType}</h2>
          </div>
        </div>
        <div className="gg-modal-body">
          <p className="small text-muted">
            The household is told the work is finished and can check it. They mark the job done themselves, so the job
            stays open until they do. Proof is optional and only they can see it.
          </p>
          <label className="form-label fw-semibold" htmlFor="confirm-finished-note">Note (optional)</label>
          <textarea
            id="confirm-finished-note"
            className="form-control"
            rows="3"
            maxLength={MAX_NOTE}
            value={note}
            onChange={(event) => setNote(event.target.value)}
            placeholder="What was done, anything the household should know"
          />
          <label className="form-label fw-semibold mt-3" htmlFor="confirm-finished-photos">
            Photos (optional, up to {MAX_PROOF_PHOTOS})
          </label>
          <input
            id="confirm-finished-photos"
            type="file"
            className="form-control"
            accept="image/jpeg,image/png,image/webp"
            multiple
            onChange={pickPhotos}
          />
          <label className="form-label fw-semibold mt-3" htmlFor="confirm-finished-video">
            Short video (optional, up to 10 MB)
          </label>
          <input
            id="confirm-finished-video"
            type="file"
            className="form-control"
            accept="video/mp4,video/quicktime,video/webm"
            onChange={pickVideo}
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
            {sending ? "Sending..." : "Send confirmation"}
          </button>
        </div>
      </form>
    </div>
  );
}
