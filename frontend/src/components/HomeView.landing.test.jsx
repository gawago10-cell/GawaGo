import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";

import HomeView from "./HomeView";

vi.mock("../services/backendDataService", () => ({
  fetchPublicSummary: vi.fn(() => Promise.resolve(null)),
}));

function renderHome(overrides = {}) {
  const props = {
    dashboardMetrics: { openJobs: 1 },
    loginForm: { username: "", password: "" },
    onLoginChange: vi.fn(),
    onLoginSubmit: vi.fn((event) => event?.preventDefault?.()),
    onOpenForgotPassword: vi.fn(),
    onOpenHouseholdRegister: vi.fn(),
    onOpenWorkerRegister: vi.fn(),
    ...overrides,
  };
  render(<HomeView {...props} />);
  return props;
}

const mainNav = () => screen.getByRole("navigation", { name: "Main" });

describe("landing page header and About Us", () => {
  it("keeps only the menu, Login and Sign Up in the header", () => {
    renderHome();
    const labels = [...mainNav().querySelectorAll(".lh-item")].map((button) => button.textContent.trim());
    expect(labels).toEqual(["About", "How it works", "Services", "Trust & safety"]);
    expect(screen.getAllByRole("button", { name: "Login" }).length).toBeGreaterThan(0);
    expect(screen.getAllByRole("button", { name: "Sign Up" }).length).toBeGreaterThan(0);
  });

  it("opens How it works on a side from its dropdown and switches sides", () => {
    renderHome();
    expect(screen.queryByRole("heading", { name: "How it works" })).toBeNull();
    fireEvent.mouseEnter(within(mainNav()).getByRole("button", { name: "How it works" }).parentElement);
    fireEvent.click(within(mainNav()).getByRole("button", { name: "For workers" }));
    expect(screen.getByRole("heading", { name: "How it works" })).toBeTruthy();
    expect(screen.getByRole("heading", { name: "Finding work, in four steps" })).toBeTruthy();
    expect(screen.getByText("Apply or accept an invitation")).toBeTruthy();
    expect(screen.getByRole("img", { name: "Tayabas City with a search radius around a worker" })).toBeTruthy();
    fireEvent.click(within(screen.getByRole("group", { name: "Choose a side" })).getByRole("button", { name: "For households" }));
    expect(screen.getByRole("heading", { name: "Hiring help, in four steps" })).toBeTruthy();
    expect(screen.getByRole("img", { name: "Tayabas City with a search radius around a household" })).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: /Looking for work\? See the worker's steps/ }));
    expect(screen.getByRole("heading", { name: "Finding work, in four steps" })).toBeTruthy();
  });

  it("opens Trust & safety in one click, with no dropdown", () => {
    renderHome();
    const trust = within(mainNav()).getByRole("button", { name: "Trust & safety" });
    expect(trust.getAttribute("aria-haspopup")).toBeNull();
    fireEvent.click(trust);
    expect(screen.getByRole("heading", { name: "About GawaGo" })).toBeTruthy();
    expect(screen.getByRole("heading", { name: "Trust & safety" })).toBeTruthy();
    expect(screen.getByText(/the person named is never notified/)).toBeTruthy();
  });

  it("opens About in one click and shows the Tayabas map and the contact details", () => {
    renderHome();
    const about = within(mainNav()).getByRole("button", { name: "About" });
    expect(about.getAttribute("aria-haspopup")).toBeNull();
    expect(within(mainNav()).queryByRole("button", { name: "Mission & Vision" })).toBeNull();
    fireEvent.click(about);
    expect(screen.getByRole("heading", { name: "Who we are" })).toBeTruthy();
    expect(screen.getByRole("img", { name: "Map of the Tayabas City boundary" })).toBeTruthy();
    expect(screen.getByRole("link", { name: /gawago10@gmail\.com/ }).getAttribute("href")).toBe("mailto:gawago10@gmail.com");
    expect(screen.getByRole("link", { name: /0999 441 7735/ }).getAttribute("href")).toBe("tel:+639994417735");
  });

  it("describes every service and has no dropdown arrows", () => {
    renderHome();
    expect(mainNav().querySelector("svg")).toBeNull();
    const services = within(mainNav()).getByRole("button", { name: "Services" });
    expect(services.getAttribute("aria-haspopup")).toBeNull();
    expect(within(mainNav()).queryByRole("button", { name: "Plumbing" })).toBeNull();
    fireEvent.click(services);
    expect(screen.getByRole("heading", { name: "Services" })).toBeTruthy();
    expect(screen.getByText(/Fixing leaks, clogged drains/)).toBeTruthy();
    expect(screen.getAllByRole("listitem").filter((li) => li.querySelector("strong") && li.querySelector("span"))).toHaveLength(13);
  });

  it("shows the footer on the landing page too", () => {
    renderHome();
    expect(screen.getByRole("link", { name: /gawago10@gmail\.com/ })).toBeTruthy();
    expect(screen.getByRole("heading", { name: "Built so you can trust who you hire" })).toBeTruthy();
  });
});
