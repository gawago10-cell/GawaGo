import React from "react";

import { TAYABAS_CITY_BOUNDARY } from "../data/tayabasCityBoundary";

const WIDTH = 360;
const PAD = 12;

// The city's boundary drawn once as an SVG path (equirectangular, scaled by
// cos(latitude) so the shape isn't stretched).
function buildOutline() {
  const meanLat = TAYABAS_CITY_BOUNDARY.reduce((sum, [lat]) => sum + lat, 0) / TAYABAS_CITY_BOUNDARY.length;
  const k = Math.cos((meanLat * Math.PI) / 180);
  const xs = TAYABAS_CITY_BOUNDARY.map(([, lng]) => lng * k);
  const ys = TAYABAS_CITY_BOUNDARY.map(([lat]) => -lat);
  const minX = Math.min(...xs);
  const minY = Math.min(...ys);
  const scale = (WIDTH - PAD * 2) / (Math.max(...xs) - minX);
  const height = Math.round((Math.max(...ys) - minY) * scale + PAD * 2);
  const path = `M${xs
    .map((x, i) => `${((x - minX) * scale + PAD).toFixed(1)},${((ys[i] - minY) * scale + PAD).toFixed(1)}`)
    .join(" L")}Z`;
  return { path, height };
}

const OUTLINE = buildOutline();

/**
 * The Tayabas City boundary (OpenStreetMap data), for the About Us page.
 * `children` are drawn on top, in the same 360-wide coordinates.
 */
export default function TayabasOutline({ tone = "light", label = "Map of the Tayabas City boundary", children = null }) {
  return (
    <svg
      className={`tayabas-outline is-${tone}`}
      viewBox={`0 0 ${WIDTH} ${OUTLINE.height}`}
      role="img"
      aria-label={label}
    >
      <path d={OUTLINE.path} />
      {children && (
        <>
          <clipPath id="tayabas-outline-clip">
            <path d={OUTLINE.path} />
          </clipPath>
          {/* Whatever is drawn on the map stays inside the city. */}
          <g clipPath="url(#tayabas-outline-clip)">{children}</g>
        </>
      )}
    </svg>
  );
}
