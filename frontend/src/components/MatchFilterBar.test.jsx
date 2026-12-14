import React from "react";
import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { MatchFilterBar } from "./HouseholdWorkersMap";

// The household's List View carries the same Match / Non-match toggles and
// search radius as the map, so the list can be widened without the map.
describe("MatchFilterBar above the matched-workers list", () => {
  const renderBar = (props = {}) => {
    const handlers = { onToggleMatch: vi.fn(), onToggleOther: vi.fn(), onRadiusChange: vi.fn() };
    render(
      <MatchFilterBar
        matchCount={1}
        otherCount={2}
        showMatch
        showOther={false}
        radius="1km"
        {...handlers}
        {...props}
      />,
    );
    return handlers;
  };

  it("shows the counts and which groups are on", () => {
    renderBar();
    const match = screen.getByRole("button", { name: /^Match/ });
    const other = screen.getByRole("button", { name: /^Non-match/ });
    expect(match.textContent).toMatch(/1$/);
    expect(other.textContent).toMatch(/2$/);
    expect(match.getAttribute("aria-pressed")).toBe("true");
    expect(other.getAttribute("aria-pressed")).toBe("false");
  });

  it("passes toggles and a new radius up to the page", () => {
    const handlers = renderBar();
    fireEvent.click(screen.getByRole("button", { name: /^Non-match/ }));
    fireEvent.click(screen.getByRole("button", { name: /^Match/ }));
    fireEvent.change(screen.getByRole("combobox", { name: "Search radius" }), { target: { value: "10km" } });
    expect(handlers.onToggleOther).toHaveBeenCalledTimes(1);
    expect(handlers.onToggleMatch).toHaveBeenCalledTimes(1);
    expect(handlers.onRadiusChange).toHaveBeenCalledWith("10km");
  });

  it("locks the radius while it is being saved", () => {
    renderBar({ radiusSaving: true });
    expect(screen.getByRole("combobox", { name: "Search radius" }).disabled).toBe(true);
    expect(screen.getByText("Updating…")).toBeTruthy();
  });
});
