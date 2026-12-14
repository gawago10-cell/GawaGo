import React, { useEffect, useState } from "react";
import { apiRequest, getApiBaseUrl } from "../api/apiClient";

function toApiPath(url) {
  const value = String(url || "");
  const base = getApiBaseUrl();
  if (value.startsWith(base)) return value.slice(base.length).replace(/^\/+/, "");
  const apiIndex = value.indexOf("/api/");
  return apiIndex === -1 ? value : value.slice(apiIndex + "/api/".length);
}

/**
 * An image served by a permission-checked API route (e.g. complaint
 * evidence). A plain <img src> can't send the bearer token, so the bytes are
 * fetched with it and shown from a blob: URL. Clicking opens the full image.
 */
export default function AuthImage({ src, alt, className = "", unavailableLabel = "" }) {
  const [objectUrl, setObjectUrl] = useState("");
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let cancelled = false;
    let created = "";
    setObjectUrl("");
    setFailed(false);
    (async () => {
      const response = await apiRequest(toApiPath(src), { auth: true, suppressUnauthorized: true });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      created = URL.createObjectURL(await response.blob());
      if (cancelled) {
        URL.revokeObjectURL(created);
      } else {
        setObjectUrl(created);
      }
    })().catch(() => {
      if (!cancelled) setFailed(true);
    });
    return () => {
      cancelled = true;
      if (created) URL.revokeObjectURL(created);
    };
  }, [src]);

  if (failed) {
    // With a label the reason is written out; a bare "!" in an empty tile
    // read as nothing at all (My Complaints audit, 2026-11-12).
    if (unavailableLabel) {
      return <span className="auth-image-unavailable">{unavailableLabel}</span>;
    }
    return <span className={`auth-image-placeholder ${className}`.trim()} title="Image unavailable">!</span>;
  }
  if (!objectUrl) {
    // A camera mark while the file loads: a bare tile read as a broken photo.
    return (
      <span className={`auth-image-placeholder is-loading ${className}`.trim()} role="img" aria-label="Loading image">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M4 8h3l2-3h6l2 3h3v11H4z" />
          <circle cx="12" cy="13" r="3.5" />
        </svg>
      </span>
    );
  }
  return (
    <a href={objectUrl} target="_blank" rel="noreferrer">
      <img className={className} src={objectUrl} alt={alt} />
    </a>
  );
}
