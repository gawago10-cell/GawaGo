import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

const fileable = vi.hoisted(() => vi.fn());
vi.mock("../services/backendDataService", () => ({
  fetchFileableJobs: fileable,
}));

import ComplaintJobPicker from "./ComplaintJobPicker";

const JOBS = [
  {
    id: 7,
    title: "Cook for a party",
    locationLabel: "Calumpang",
    statusLabel: "Completed",
    people: [{ id: 3, username: "hazel", name: "Hazel Detera" }],
  },
  { id: 8, title: "Fix the sink", locationLabel: "Isabang", statusLabel: "Open", people: [] },
];

describe("ComplaintJobPicker", () => {
  it("lists the jobs and hands the chosen one on", async () => {
    fileable.mockResolvedValue(JOBS);
    const onPick = vi.fn();
    render(<ComplaintJobPicker role="household" onPick={onPick} onClose={() => {}} />);

    const select = await screen.findByLabelText("Which job is this about? *");
    expect([...select.querySelectorAll("option")].map((o) => o.textContent)).toEqual([
      "Select a job...",
      "Cook for a party · Calumpang · Completed",
      "Fix the sink · Isabang · Open",
    ]);

    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(screen.getByText("Choose the job this complaint is about.")).toBeTruthy();
    expect(onPick).not.toHaveBeenCalled();

    fireEvent.change(select, { target: { value: "7" } });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(onPick).toHaveBeenCalledWith(JOBS[0]);
  });

  it("preselects the only job", async () => {
    fileable.mockResolvedValue([JOBS[0]]);
    render(<ComplaintJobPicker role="worker" onPick={() => {}} onClose={() => {}} />);
    const select = await screen.findByLabelText("Which job is this about? *");
    expect(select.value).toBe("7");
  });

  it("says why there is nothing to pick, per side", async () => {
    fileable.mockResolvedValue([]);
    const { unmount } = render(<ComplaintJobPicker role="worker" onPick={() => {}} onClose={() => {}} />);
    expect(await screen.findByText(/You haven't applied to any job yet/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Continue" })).toBeNull();
    unmount();

    render(<ComplaintJobPicker role="household" onPick={() => {}} onClose={() => {}} />);
    expect(await screen.findByText(/None of your jobs has an applicant yet/)).toBeTruthy();
  });

  it("says so when the jobs can't be loaded", async () => {
    fileable.mockResolvedValue(null);
    render(<ComplaintJobPicker role="worker" onPick={() => {}} onClose={() => {}} />);
    expect(await screen.findByText(/Unable to load your jobs/)).toBeTruthy();
  });
});
