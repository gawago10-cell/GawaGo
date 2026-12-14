import React, { useState } from "react";
import { downloadJobHistory } from "../services/backendDataService";

/**
 * Downloads the person's own record: a worker's job history or a household's
 * employer record, as a spreadsheet (CSV) or a printable PDF (panel feedback,
 * 2026-12-07).
 */
export default function JobHistoryDownload({ label = "Download my record", isHousehold = false }) {
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");

  async function download(format) {
    if (busy) return;
    setBusy(format);
    setError("");
    try {
      await downloadJobHistory(format, { isHousehold });
    } catch (failure) {
      setError(failure.message || "Unable to download your record.");
    } finally {
      setBusy("");
    }
  }

  return (
    <div className="job-history-download d-flex flex-wrap align-items-center gap-2 my-2">
      <span className="small fw-semibold">{label}</span>
      <button
        type="button"
        className="btn btn-outline-secondary btn-sm"
        disabled={Boolean(busy)}
        onClick={() => download("csv")}
      >
        {busy === "csv" ? "Preparing..." : "CSV"}
      </button>
      <button
        type="button"
        className="btn btn-outline-secondary btn-sm"
        disabled={Boolean(busy)}
        onClick={() => download("pdf")}
      >
        {busy === "pdf" ? "Preparing..." : "PDF"}
      </button>
      {error && (
        <span className="text-danger small" role="alert">
          {error}
        </span>
      )}
    </div>
  );
}
