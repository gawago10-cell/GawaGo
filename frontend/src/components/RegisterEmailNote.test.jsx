import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";

vi.mock("../services/backendDataService", () => ({ checkEmailRoles: vi.fn() }));

import { checkEmailRoles } from "../services/backendDataService";
import RegisterEmailNote, { isRoleBlocked } from "./RegisterEmailNote";

const WORKER_TAKEN = {
  email: "jojo@gmail.com",
  taken: ["worker"],
  available: ["household"],
  message: "This email already has a Worker account. You can still create 1 Household account.",
};

describe("isRoleBlocked", () => {
  it("blocks only the role that is taken, only for the email that was checked", () => {
    expect(isRoleBlocked(WORKER_TAKEN, "JoJo@Gmail.com", "worker")).toBe(true);
    expect(isRoleBlocked(WORKER_TAKEN, "jojo@gmail.com", "household")).toBe(false);
    // A status for another email says nothing about this one.
    expect(isRoleBlocked(WORKER_TAKEN, "someone@else.com", "worker")).toBe(false);
    expect(isRoleBlocked(null, "jojo@gmail.com", "worker")).toBe(false);
  });

  it("blocks both roles when the email has both, or can take none", () => {
    const both = { email: "a@b.co", taken: ["worker", "household"], available: [], message: "x" };
    expect(isRoleBlocked(both, "a@b.co", "worker")).toBe(true);
    expect(isRoleBlocked(both, "a@b.co", "household")).toBe(true);
  });
});

describe("RegisterEmailNote", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.clearAllMocks();
  });
  afterEach(() => vi.useRealTimers());

  it("asks once the email looks complete and reports the status upward", async () => {
    checkEmailRoles.mockResolvedValue({ taken: ["worker"], available: ["household"], message: WORKER_TAKEN.message });
    const onStatus = vi.fn();
    render(<RegisterEmailNote email="Jojo@Gmail.com" role="household" status={null} onStatus={onStatus} />);
    await act(async () => vi.advanceTimersByTime(500));
    expect(checkEmailRoles).toHaveBeenCalledWith("jojo@gmail.com");
    expect(onStatus).toHaveBeenCalledWith(WORKER_TAKEN);
  });

  it("does not ask for half an address", async () => {
    render(<RegisterEmailNote email="jojo@gmail" role="worker" status={null} onStatus={vi.fn()} />);
    await act(async () => vi.advanceTimersByTime(1000));
    expect(checkEmailRoles).not.toHaveBeenCalled();
  });

  it("shows the note as information for the free role and as an alert for the taken one", () => {
    const { rerender } = render(<RegisterEmailNote email="jojo@gmail.com" role="household" status={WORKER_TAKEN} />);
    expect(screen.getByRole("status").textContent).toContain("You can still create 1 Household account.");
    rerender(<RegisterEmailNote email="jojo@gmail.com" role="worker" status={WORKER_TAKEN} />);
    expect(screen.getByRole("alert").textContent).toContain("already has a Worker account");
  });

  it("says nothing when the email is free", () => {
    const free = { email: "jojo@gmail.com", taken: [], available: ["worker", "household"], message: "" };
    const { container } = render(<RegisterEmailNote email="jojo@gmail.com" role="worker" status={free} />);
    expect(container.textContent).toBe("");
  });
});
