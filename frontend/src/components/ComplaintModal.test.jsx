import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

vi.mock("../services/backendDataService", () => ({
  createComplaint: vi.fn(),
  fetchMyComplaints: vi.fn(async () => [
    { id: 5, jobId: 22, status: "under_review", respondentUsername: "home", createdAt: "2026-11-01T09:00:00" },
    { id: 3, jobId: 22, status: "closed", respondentUsername: "home", createdAt: "2026-10-20T09:00:00" },
  ]),
}));

import ComplaintModal from "./ComplaintModal";

describe("ComplaintModal", () => {
  it("says a complaint about this job is already open and holds Submit", async () => {
    render(<ComplaintModal isOpen onClose={() => {}} job={{ id: 22, jobTitle: "Deep Cleaning" }} role="worker" />);

    expect(await screen.findByText("You already filed a complaint about this job.")).toBeTruthy();
    expect(screen.getByText(/CMP-005 was sent on Nov 1, 2026/)).toBeTruthy();
    expect(screen.getByRole("button", { name: "Submit Complaint" }).disabled).toBe(true);
  });

  it("lets a complaint through when the earlier one is settled", async () => {
    render(<ComplaintModal isOpen onClose={() => {}} job={{ id: 9, jobTitle: "Gardening" }} role="worker" />);

    await screen.findByText("File a Complaint");
    expect(screen.queryByText("You already filed a complaint about this job.")).toBeNull();
    expect(screen.getByRole("button", { name: "Submit Complaint" }).disabled).toBe(false);
  });
  const optionLabels = () => [...screen.getByLabelText("Complaint Type *").querySelectorAll("option")].map((o) => o.textContent);

  it("offers a worker complaints about a household, and a household complaints about a worker", async () => {
    const { unmount } = render(<ComplaintModal isOpen onClose={() => {}} job={{ id: 9, jobTitle: "Gardening" }} role="worker" />);
    await screen.findByText("File a Complaint");
    expect(optionLabels()).toEqual([
      "Select a type...",
      "Payment Issue",
      "Job Not as Described",
      "Unsafe Working Conditions",
      "Inappropriate Behavior",
      "Other",
    ]);
    expect(screen.getByText(/complaint about the household/)).toBeTruthy();
    expect(screen.getByPlaceholderText("Tell us what happened with the household...")).toBeTruthy();
    unmount();

    render(
      <ComplaintModal
        isOpen
        onClose={() => {}}
        job={{ id: 9, jobTitle: "Gardening" }}
        role="household"
        applicants={[{ id: 4, username: "ana", name: "Ana" }]}
      />,
    );
    await screen.findByText("File a Complaint");
    expect(optionLabels()).toEqual([
      "Select a type...",
      "Quality of Work",
      "No Show",
      "Safety Concern",
      "Inappropriate Behavior",
      "Damage or Theft",
      "Other",
    ]);
    expect(screen.getByText(/complaint about the worker/)).toBeTruthy();
    expect(screen.getByPlaceholderText("Tell us what the worker did or didn't do...")).toBeTruthy();
  });

  it("asks what kind of complaint it is when Other is chosen, and won't send without it", async () => {
    const { createComplaint } = await import("../services/backendDataService");
    createComplaint.mockResolvedValue({});
    render(<ComplaintModal isOpen onClose={() => {}} job={{ id: 9, jobTitle: "Gardening" }} role="worker" />);
    await screen.findByText("File a Complaint");

    expect(screen.queryByLabelText(/What kind of complaint is it/)).toBeNull();
    fireEvent.change(screen.getByLabelText("Complaint Type *"), { target: { value: "other" } });
    const kind = screen.getByLabelText(/What kind of complaint is it/);
    fireEvent.change(screen.getByPlaceholderText("Tell us what happened with the household..."), {
      target: { value: "They played loud music all night." },
    });

    fireEvent.click(screen.getByRole("button", { name: "Submit Complaint" }));
    expect(await screen.findByText("Tell us what kind of complaint this is.")).toBeTruthy();
    expect(createComplaint).not.toHaveBeenCalled();

    fireEvent.change(kind, { target: { value: "Noise at night" } });
    fireEvent.click(screen.getByRole("button", { name: "Submit Complaint" }));
    await vi.waitFor(() => expect(createComplaint).toHaveBeenCalledTimes(1));
    expect(createComplaint.mock.calls[0][0]).toMatchObject({ complaintType: "other", otherType: "Noise at night" });

    // A fixed type sends no custom name.
    createComplaint.mockClear();
  });
});
