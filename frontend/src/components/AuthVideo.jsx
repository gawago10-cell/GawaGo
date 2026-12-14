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
 * A video served by a permission-checked API route (completion proof). Like
 * AuthImage, the bytes are fetched with the bearer token and played from a
 * blob: URL, since a plain <video src> can't send it.
 */
export default function AuthVideo({ src, className = "" }) {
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
    return <span className="auth-image-unavailable">The video can&apos;t be opened right now.</span>;
  }
  if (!objectUrl) {
    return <span className={`auth-image-placeholder ${className}`.trim()} aria-label="Loading video" />;
  }
  return <video className={className} src={objectUrl} controls preload="metadata" style={{ maxWidth: "100%" }} />;
}
