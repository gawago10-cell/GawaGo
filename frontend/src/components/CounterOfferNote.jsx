import React from "react";

const STATUS_WORDS = {
  pending: "Waiting for an answer",
  accepted: "Accepted",
  declined: "Declined",
  withdrawn: "Replaced",
};

/** One line describing a counter offer, with Accept / Decline for the
 * household when it is still open. */
export default function CounterOfferNote({
  offer,
  rateType,
  formatDate,
  workerName,
  canDecide = false,
  busy = false,
  onDecide,
}) {
  if (!offer || offer.status === "withdrawn") return null;
  const unit = String(rateType || "Per Day").toLowerCase();
  const parts = [];
  if (offer.proposedRate != null) parts.push(`PHP ${Number(offer.proposedRate).toFixed(2)} ${unit}`);
  if (offer.proposedStartDate) {
    parts.push(`starting ${formatDate ? formatDate(offer.proposedStartDate) : offer.proposedStartDate}`);
  }
  return (
    <div className="household-process-note counter-offer-note" data-testid="counter-offer-note">
      <strong>{workerName ? `${workerName} proposed` : "You proposed"}</strong> {parts.join(" and ")}
      {offer.message ? ` — “${offer.message}”` : ""}. <em>{STATUS_WORDS[offer.status] || offer.status}</em>
      {canDecide && offer.status === "pending" && (
        <div className="d-flex gap-2 mt-2">
          <button type="button" className="btn btn-success btn-sm" disabled={busy} onClick={() => onDecide("accept")}>
            Accept offer
          </button>
          <button type="button" className="btn btn-outline-secondary btn-sm" disabled={busy} onClick={() => onDecide("decline")}>
            Decline
          </button>
        </div>
      )}
    </div>
  );
}
