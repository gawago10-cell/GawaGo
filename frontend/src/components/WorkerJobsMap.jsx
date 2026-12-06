import React, { useEffect, useMemo, useRef, useState } from "react";

import { formatCurrency, getHouseholdInitials, rateUnit } from "../utils/formatters";
import { haversineDistanceKm } from "../utils/locationServices";
import { loadLeafletAssets } from "../utils/mapAssets";
import { applyTwoFingerPan } from "../utils/mapGestures";
import { frameMapToTayabas } from "../utils/tayabasMapFrame";
import { RADIUS_OPTIONS } from "./HouseholdWorkersMap";

const TAYABAS_CENTER = [14.0269, 121.5926];
const DEFAULT_ZOOM = 13;

// How far a job is from the worker, for the search radius: the road distance
// when the backend sent one, else the straight line from the worker's pin to
// the job (never longer than the road, so it can only keep a borderline job).
// null when either end has no location.
export function jobDistanceKm(job, workerPoint) {
  const road = job.routeDistanceKm ?? job.distanceKm;
  if (road !== null && road !== undefined && road !== "" && Number.isFinite(Number(road))) {
    return Number(road);
  }
  const jobPoint = toPoint(job.latitude, job.longitude) || toPoint(job.approximateLatitude, job.approximateLongitude);
  if (!workerPoint || !jobPoint) {
    return null;
  }
  return haversineDistanceKm(workerPoint[0], workerPoint[1], jobPoint[0], jobPoint[1]);
}

// "5km" -> 5; "unlimited" -> no limit.
export function radiusLimitKm(radius) {
  const match = /^(\d+(?:\.\d+)?)km$/.exec(radius);
  return match ? Number(match[1]) : null;
}

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (character) => `&#${character.charCodeAt(0)};`);
}

function toPoint(latitude, longitude) {
  const lat = Number(latitude);
  const lng = Number(longitude);
  if (latitude == null || longitude == null || !Number.isFinite(lat) || !Number.isFinite(lng)) {
    return null;
  }
  return [lat, lng];
}

// A job is pinned where its household put it. Jobs at the same spot (one
// household's several jobs) share a pin that lists every job there. The
// grid-snapped point is only a fallback for a job that arrives without an
// exact one.
function groupJobsByArea(jobs) {
  const groups = new Map();
  const unmapped = [];
  jobs.forEach((job) => {
    const point = toPoint(job.latitude, job.longitude) || toPoint(job.approximateLatitude, job.approximateLongitude);
    if (!point) {
      unmapped.push(job);
      return;
    }
    const key = point.join(",");
    if (!groups.has(key)) {
      groups.set(key, { key, point, jobs: [] });
    }
    groups.get(key).jobs.push(job);
  });
  return { groups: [...groups.values()], unmapped };
}

function pinLabel(group) {
  const households = new Set(group.jobs.map((job) => job.householdUsername || job.householdName));
  return households.size === 1 && group.jobs.length === 1
    ? getHouseholdInitials(group.jobs[0].householdName)
    : String(group.jobs.length);
}

function jobPinIcon(L, group) {
  const matches = group.jobs.some((job) => job.matchesSkill);
  const classes = ["worker-jobs-map-pin", matches ? "is-match" : "is-other"].join(" ");
  return L.divIcon({
    className: "worker-jobs-map-pin-wrap",
    html: `<div class="${classes}"><span>${escapeHtml(pinLabel(group))}</span></div>`,
    iconSize: [44, 44],
    iconAnchor: [22, 44],
  });
}

function workerPinIcon(L) {
  return L.divIcon({
    className: "worker-jobs-map-pin-wrap",
    html: '<div class="worker-jobs-map-you">You</div>',
    iconSize: [46, 24],
    iconAnchor: [23, 12],
  });
}

export default function WorkerJobsMap({ jobs: allJobs, worker, getDistanceLabel, onViewDetails, onApply }) {
  const mapNodeRef = useRef(null);
  const mapRef = useRef(null);
  const layerRef = useRef(null);
  const frameRef = useRef(null);
  const markersRef = useRef(new Map());
  const panelRef = useRef(null);
  const [mapReady, setMapReady] = useState(false);
  const [mapError, setMapError] = useState("");
  const [selectedKey, setSelectedKey] = useState(null);
  // The search radius is a view filter for this worker only: it never changes
  // a job (a job's own radius is the household's, AGENTS.md I.B). It starts on
  // "All" so every open job stays pinned until the worker narrows it.
  const [radius, setRadius] = useState("unlimited");
  // Match / Non-match narrow the pins by the worker's skills; both start on,
  // and the last one left on can't be switched off (an empty map would read
  // as "no jobs").
  const [showMatch, setShowMatch] = useState(true);
  const [showOther, setShowOther] = useState(true);
  const workerPoint = toPoint(worker?.latitude, worker?.longitude);
  const limitKm = radiusLimitKm(radius);
  // A job whose distance can't be told is left out of a limited radius, as
  // the household's list leaves out a worker it can't place.
  const inRadiusJobs = allJobs.filter((job) => {
    if (limitKm === null) {
      return true;
    }
    const km = jobDistanceKm(job, workerPoint);
    return km !== null && km <= limitKm;
  });
  const matchCount = inRadiusJobs.filter((job) => job.matchesSkill).length;
  const otherCount = inRadiusJobs.length - matchCount;
  const jobs = inRadiusJobs.filter((job) => (job.matchesSkill ? showMatch : showOther));
  const toggleMatch = () => {
    if (!(showMatch && !showOther)) setShowMatch((on) => !on);
  };
  const toggleOther = () => {
    if (!(showOther && !showMatch)) setShowOther((on) => !on);
  };

  // The panel opens at the top of the map; if the page is scrolled past
  // that, slide just enough to bring it on screen.
  useEffect(() => {
    if (!selectedKey || !panelRef.current) {
      return;
    }
    const reduceMotion = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    panelRef.current.scrollIntoView?.({ block: "nearest", behavior: reduceMotion ? "auto" : "smooth" });
  }, [selectedKey]);

  // The parent recomputes the job list on every render, so keying on the
  // array itself rebuilt every pin (and dropped keyboard focus on one) each
  // background poll. Rebuild only when what the map shows actually changed.
  const jobsSignature = jobs
    .map((job) =>
      [
        job.id,
        job.latitude,
        job.longitude,
        job.approximateLatitude,
        job.approximateLongitude,
        job.jobTitle,
        job.serviceType,
        job.barangay,
        job.householdName,
        job.canApply,
        job.applyBlockedReason,
        job.applyBlockedTitle,
        job.matchesSkill,
        job.applicationStatus,
        job.distanceLabel,
        job.routeDistanceKm ?? job.distanceKm,
      ].join("~"),
    )
    .join("|");
  const jobsRef = useRef(jobs);
  jobsRef.current = jobs;
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const { groups, unmapped } = useMemo(() => groupJobsByArea(jobsRef.current), [jobsSignature]);
  const selectedGroup = groups.find((group) => group.key === selectedKey) || null;

  useEffect(() => {
    let cancelled = false;
    loadLeafletAssets()
      .then((L) => {
        if (cancelled || !L || !mapNodeRef.current || mapRef.current) {
          return;
        }
        // Leaflet focuses the map on mousedown and then restores only the
        // window's scroll; here .worker-content is the scroller, so the page
        // jumped mid-click and the click missed the pin. Keep arrow-key
        // panning but focus without scrolling.
        const container = mapNodeRef.current;
        container.focus = (options) => HTMLElement.prototype.focus.call(container, { ...options, preventScroll: true });
        const map = L.map(container, { zoomControl: true, scrollWheelZoom: true });
        applyTwoFingerPan(map);
        frameRef.current = frameMapToTayabas(map, L);
        L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
          maxZoom: 18,
          attribution: "&copy; OpenStreetMap contributors",
        }).addTo(map);
        map.setView(workerPoint || TAYABAS_CENTER, DEFAULT_ZOOM);
        map.on("click", (event) => {
          if (event.originalEvent?.target?.closest?.(".worker-jobs-map-pin-wrap")) {
            return;
          }
          setSelectedKey(null);
        });
        mapRef.current = map;
        layerRef.current = L.layerGroup().addTo(map);
        setMapReady(true);
      })
      .catch(() => setMapError("The map could not be loaded. Check your connection and try again."));
    return () => {
      cancelled = true;
      if (mapRef.current) {
        mapRef.current.remove();
        mapRef.current = null;
        layerRef.current = null;
      }
    };
    // The map is built once; markers are redrawn by the effect below.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    const L = window.L;
    const layer = layerRef.current;
    if (!mapReady || !L || !layer) {
      return;
    }
    layer.clearLayers();
    markersRef.current = new Map();
    // A pin outside the city (an old address) must stay reachable.
    frameRef.current?.includePoints([...groups.map((group) => group.point), workerPoint]);
    if (workerPoint) {
      L.marker(workerPoint, { icon: workerPinIcon(L), interactive: false, keyboard: false }).addTo(layer);
    }
    groups.forEach((group) => {
      const baseZIndex = group.jobs.some((job) => job.matchesSkill) ? 500 : 0;
      const marker = L.marker(group.point, {
        icon: jobPinIcon(L, group),
        zIndexOffset: baseZIndex,
        baseZIndex,
        title: group.jobs.map((job) => `${job.householdName}: ${job.jobTitle || job.serviceType}`).join("\n"),
      });
      marker.on("click", () => {
        setSelectedKey((current) => (current === group.key ? null : group.key));
      });
      marker.addTo(layer);
      // A mouse press would focus the (keyboard-reachable) pin, and focusing
      // scrolls the page, sliding the pin out from under the cursor before
      // mouseup -- so the click landed on the map and closed the panel.
      marker.getElement()?.addEventListener("mousedown", (event) => event.preventDefault());
      markersRef.current.set(group.key, marker);
    });
    // Markers are rebuilt only when the jobs change; selection just restyles
    // them (below), so a click never removes the pin it landed on.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [groups, mapReady, workerPoint?.[0], workerPoint?.[1]]);

  useEffect(() => {
    markersRef.current.forEach((marker, key) => {
      const selected = key === selectedKey;
      marker.getElement()?.querySelector(".worker-jobs-map-pin")?.classList.toggle("is-selected", selected);
      marker.setZIndexOffset(selected ? 1000 : marker.options.baseZIndex);
    });
  }, [selectedKey, groups, mapReady]);

  useEffect(() => {
    if (selectedKey && !groups.some((group) => group.key === selectedKey)) {
      setSelectedKey(null);
    }
  }, [groups, selectedKey]);

  const showAllJobs = () => {
    const L = window.L;
    const map = mapRef.current;
    if (!L || !map) {
      return;
    }
    const points = groups.map((group) => group.point);
    if (workerPoint) {
      points.push(workerPoint);
    }
    if (points.length === 0) {
      return;
    }
    frameRef.current?.includePoints(points);
    map.fitBounds(L.latLngBounds(points), { padding: [48, 48], maxZoom: 15 });
  };

  const recenter = () => {
    mapRef.current?.setView(workerPoint || TAYABAS_CENTER, DEFAULT_ZOOM);
  };

  return (
    <div className="worker-jobs-map worker-find-jobs-map">
      <div className="worker-jobs-map-frame">
        <div ref={mapNodeRef} className="worker-jobs-map-canvas" role="region" aria-label="Map of open jobs" />
        {mapError && <div className="worker-jobs-map-error">{mapError}</div>}
        <div className="worker-jobs-map-filters" role="group" aria-label="Show jobs">
          <button
            type="button"
            className={`worker-jobs-map-filter is-match ${showMatch ? "is-on" : ""}`}
            aria-pressed={showMatch}
            onClick={toggleMatch}
          >
            <i aria-hidden="true" /> Match <span>{matchCount}</span>
          </button>
          <button
            type="button"
            className={`worker-jobs-map-filter is-other ${showOther ? "is-on" : ""}`}
            aria-pressed={showOther}
            onClick={toggleOther}
          >
            <i aria-hidden="true" /> Non-match <span>{otherCount}</span>
          </button>
        </div>
        <div className="worker-jobs-map-controls">
          <label
            className="worker-jobs-map-radius"
            title={
              workerPoint
                ? "Only jobs within this distance of you are shown."
                : "Pin your location on My Profile to filter jobs by distance."
            }
          >
            <span>Search radius</span>
            <select
              value={radius}
              disabled={!workerPoint}
              onChange={(event) => setRadius(event.target.value)}
              aria-label="Search radius"
            >
              {RADIUS_OPTIONS.map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </label>
          <button type="button" className="worker-jobs-map-control" onClick={showAllJobs} disabled={!mapReady}>
            Show all jobs
          </button>
          <button type="button" className="worker-jobs-map-control" onClick={recenter} disabled={!mapReady}>
            {workerPoint ? "Near me" : "Tayabas City"}
          </button>
        </div>
        {selectedGroup && (
          <div className="worker-jobs-map-panel" role="dialog" aria-label="Jobs posted in this area" ref={panelRef}>
            <div className="worker-jobs-map-panel-head">
              <span>
                {selectedGroup.jobs.length === 1
                  ? "1 job in this area"
                  : `${selectedGroup.jobs.length} jobs in this area`}
              </span>
              <button
                type="button"
                className="worker-jobs-map-panel-close"
                aria-label="Close"
                onClick={() => setSelectedKey(null)}
              >
                ×
              </button>
            </div>
            <div className="worker-jobs-map-panel-list">
              {selectedGroup.jobs.map((job) => (
                <article className="worker-jobs-map-job" key={job.id}>
                  <div className="worker-jobs-map-job-who">
                    <div className="worker-jobs-map-avatar">{getHouseholdInitials(job.householdName)}</div>
                    <div className="worker-jobs-map-job-ident">
                      <strong>{job.householdName}</strong>
                      <span>
                        {job.householdVerificationStatus === "verified" ? "✓ Verified household" : "Unverified household"}
                      </span>
                    </div>
                    <span className={`worker-jobs-map-tag ${job.matchesSkill ? "is-match" : ""}`}>
                      {job.matchesSkill ? "Matches Skills" : "Other Job"}
                    </span>
                  </div>
                  <div className="worker-jobs-map-job-title-row">
                    <h3>{job.jobTitle || job.serviceType}</h3>
                    <p>
                      <strong>{formatCurrency(job.offeredRate)}</strong>
                      <span> / {rateUnit(job.rateType)}</span>
                    </p>
                  </div>
                  <p className="worker-jobs-map-job-meta">
                    {[job.serviceType, job.barangay, getDistanceLabel(job)].filter(Boolean).join(" · ")}
                  </p>
                  <div className="worker-jobs-map-job-actions">
                    <button type="button" className="worker-jobcard-btn is-ghost" onClick={() => onViewDetails(job.id)}>
                      View Details
                    </button>
                    <button
                      type="button"
                      className="worker-jobcard-btn is-primary"
                      disabled={!job.canApply}
                      onClick={() => onApply(job.id)}
                    >
                      {job.canApply
                        ? "Apply Now"
                        : job.applicationStatus
                          ? "Applied"
                          : job.applyBlockedReason
                            ? "Not available"
                            : "Unavailable"}
                    </button>
                  </div>
                  {job.applyBlockedReason && <p className="job-blocked-note"><span><strong>{job.applyBlockedTitle || "You can't apply right now."}</strong> {job.applyBlockedReason}</span></p>}
                </article>
              ))}
            </div>
          </div>
        )}
      </div>
      <div className="worker-jobs-map-legend">
        <span>
          <i className="worker-jobs-map-dot is-match" /> Match: fits your skills
        </span>
        <span>
          <i className="worker-jobs-map-dot is-other" /> Non-match: another skill
        </span>
        {workerPoint && (
          <span>
            <i className="worker-jobs-map-dot is-you" /> Your location
          </span>
        )}
        <span className="worker-jobs-map-note">
          Pins mark where each job is. Open a job to see the route from your place.
        </span>
        {limitKm !== null && inRadiusJobs.length === 0 && allJobs.length > 0 && (
          <span className="worker-jobs-map-note">
            No open job is within {limitKm} km of you. Widen the search radius to see more.
          </span>
        )}
        {unmapped.length > 0 && (
          <span className="worker-jobs-map-note">
            {unmapped.length === 1
              ? "1 job has no map location yet and appears only in List View."
              : `${unmapped.length} jobs have no map location yet and appear only in List View.`}
          </span>
        )}
      </div>
    </div>
  );
}
