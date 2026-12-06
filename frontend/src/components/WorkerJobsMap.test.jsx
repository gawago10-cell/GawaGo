import React from "react";
import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

// Leaflet comes from a CDN in the app; resolving nothing leaves the map blank
// and lets this test cover the toggles and the search radius above it.
vi.mock("../utils/mapAssets", () => ({ loadLeafletAssets: () => Promise.resolve(null) }));

import WorkerJobsMap, { jobDistanceKm, radiusLimitKm } from "./WorkerJobsMap";

const worker = { latitude: 14.0269, longitude: 121.5926 };

// About 0.1 degree of latitude is 11 km, so 0.027 is ~3 km north.
const jobs = [
  { id: 1, householdName: "Near Match", matchesSkill: true, latitude: 14.0289, longitude: 121.5926, routeDistanceKm: 0.5 },
  { id: 2, householdName: "Three Km Match", matchesSkill: true, latitude: 14.0539, longitude: 121.5926 },
  { id: 3, householdName: "Far Other", matchesSkill: false, latitude: 14.1, longitude: 121.5926 },
  { id: 4, householdName: "Unplaced Other", matchesSkill: false },
];

const renderMap = (props = {}) =>
  render(
    <WorkerJobsMap
      jobs={jobs}
      worker={worker}
      getDistanceLabel={() => ""}
      onViewDetails={() => {}}
      onApply={() => {}}
      {...props}
    />,
  );

const toggle = (name) => screen.getByRole("button", { name: new RegExp(`^${name}`) });

describe("WorkerJobsMap search radius and Match / Non-match", () => {
  it("lists every open job by default, counted by whether it fits the worker's skills", () => {
    renderMap();

    expect(toggle("Match").textContent).toMatch(/2$/);
    expect(toggle("Non-match").textContent).toMatch(/2$/);
    expect(screen.getByLabelText("Search radius").value).toBe("unlimited");
  });

  it("narrows to jobs within the radius, by road distance when known and straight line otherwise", () => {
    renderMap();

    fireEvent.change(screen.getByLabelText("Search radius"), { target: { value: "1km" } });
    expect(toggle("Match").textContent).toMatch(/1$/);
    expect(toggle("Non-match").textContent).toMatch(/0$/);

    fireEvent.change(screen.getByLabelText("Search radius"), { target: { value: "5km" } });
    expect(toggle("Match").textContent).toMatch(/2$/);
    expect(toggle("Non-match").textContent).toMatch(/0$/);

    // The job with no place at all only shows when the radius is All.
    fireEvent.change(screen.getByLabelText("Search radius"), { target: { value: "10km" } });
    expect(toggle("Non-match").textContent).toMatch(/1$/);
    fireEvent.change(screen.getByLabelText("Search radius"), { target: { value: "unlimited" } });
    expect(toggle("Non-match").textContent).toMatch(/2$/);
  });

  it("says so when no job is inside the radius", () => {
    renderMap({ jobs: [jobs[2]] });

    fireEvent.change(screen.getByLabelText("Search radius"), { target: { value: "1km" } });

    expect(screen.getByText(/No open job is within 1 km of you/)).toBeTruthy();
  });

  it("never lets the last Match / Non-match toggle be switched off", () => {
    renderMap();

    fireEvent.click(toggle("Match"));
    expect(toggle("Match").getAttribute("aria-pressed")).toBe("false");
    expect(toggle("Non-match").getAttribute("aria-pressed")).toBe("true");

    fireEvent.click(toggle("Non-match"));
    expect(toggle("Non-match").getAttribute("aria-pressed")).toBe("true");

    fireEvent.click(toggle("Match"));
    expect(toggle("Match").getAttribute("aria-pressed")).toBe("true");
  });

  it("can't filter by distance until the worker has pinned a location", () => {
    renderMap({ worker: { latitude: null, longitude: null } });

    expect(screen.getByLabelText("Search radius").disabled).toBe(true);
  });

  it("reads the radius and a job's distance the way the map filters", () => {
    expect(radiusLimitKm("5km")).toBe(5);
    expect(radiusLimitKm("unlimited")).toBeNull();
    expect(jobDistanceKm({ routeDistanceKm: 0.5 }, null)).toBe(0.5);
    expect(jobDistanceKm({ latitude: 14.0539, longitude: 121.5926 }, [14.0269, 121.5926])).toBeCloseTo(3, 0);
    expect(jobDistanceKm({}, [14.0269, 121.5926])).toBeNull();
  });
});
