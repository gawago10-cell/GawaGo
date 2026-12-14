import React from "react";
import AuthImage from "./AuthImage";
import AuthVideo from "./AuthVideo";

/**
 * What the worker sent when they said the work was finished: their note and
 * photos / video. Shown to the household on the job and to the worker on their
 * own job (panel feedback, 2026-12-07).
 */
export default function CompletionProofs({ workerName, self = false, confirmedAt, note, proofs = [], formatDateTime }) {
  if (!confirmedAt) return null;
  const photos = proofs.filter((proof) => proof.kind === "photo");
  const videos = proofs.filter((proof) => proof.kind === "video");
  return (
    <div className="household-process-note completion-proofs" data-testid="completion-proofs">
      {/* The worker reads their own confirmation as "You said ..." */}
      <strong>{self ? "You" : workerName || "The worker"}</strong> {self ? "said" : "says"} the work is finished
      {confirmedAt && formatDateTime ? ` (${formatDateTime(confirmedAt)})` : ""}.
      {note && <p className="mb-1 mt-1">&ldquo;{note}&rdquo;</p>}
      {photos.length > 0 && (
        <div className="d-flex flex-wrap gap-2 mt-2">
          {photos.map((proof) => (
            <AuthImage key={proof.id} src={proof.url} alt="Work proof" className="completion-proof-thumb" />
          ))}
        </div>
      )}
      {videos.map((proof) => (
        <div className="mt-2" key={proof.id}>
          <AuthVideo src={proof.url} />
        </div>
      ))}
    </div>
  );
}
