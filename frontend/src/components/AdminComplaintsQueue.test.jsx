import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";

const api = vi.hoisted(() => ({
  fetchAdminComplaints: vi.fn(),
  updateComplaintAdmin: vi.fn(),
  setComplaintRespondentBlocked: vi.fn(),
  warnComplaintRespondent: vi.fn(),
  downloadComplaintsCsv: vi.fn(),
}));
vi.mock("../services/backendDataService", () => api);

import AdminComplaintsQueue from "./AdminComplaintsQueue";

const COMPLAINT = {
  id: 1,
  complainantUsername: "sabb",
  respondentUsername: "margal",
  respondentName: "Marga Felonia",
  complainantDetail: { username: "sabb", displayName: "S R", role: "worker" },
  respondentDetail: { username: "margal", displayName: "Marga Felonia", role: "household" },
  jobId: 4,
  jobName: "House Cleaning",
  complaintType: "behavior",
  complaintTypeLabel: "Inappropriate Behavior",
  description: "Attitude",
  evidence: [],
  status: "under_review",
  resolution: "",
  adminNotes: "",
  createdAt: "2026-12-04T09:00:00+08:00",
  respondentIsBlocked: false,
  respondentBlockedUntil: null,
  warnings: [],
  respondentWarningCount: 0,
};

async function openComplaint() {
  api.fetchAdminComplaints.mockResolvedValue([COMPLAINT]);
  render(<AdminComplaintsQueue currentUser={{ username: "admin" }} />);
  fireEvent.click(await screen.findByText("CMP-001"));
  return screen.findByRole("dialog");
}

describe("AdminComplaintsQueue complaint modal", () => {
  it("offers a 5-minute and a 7-day suspension, with no Save Staff Notes button", async () => {
    const dialog = await openComplaint();
    expect(within(dialog).getByRole("button", { name: "Suspend margal 5 Minutes" })).toBeTruthy();
    expect(within(dialog).getByRole("button", { name: "Suspend 7 Days" })).toBeTruthy();
    expect(within(dialog).getByRole("button", { name: "Block Permanently" })).toBeTruthy();
    expect(within(dialog).queryByText(/3 Days/)).toBeNull();
    expect(within(dialog).queryByRole("button", { name: "Save Staff Notes" })).toBeNull();
  });

  it("puts the Warning section above Account Action", async () => {
    const dialog = await openComplaint();
    const kickers = [...dialog.querySelectorAll(".admin-report-info-kicker")].map((node) => node.textContent);
    const warning = kickers.findIndex((text) => text.startsWith("Warning"));
    const action = kickers.findIndex((text) => text === "Account Action");
    expect(warning).toBeGreaterThan(-1);
    expect(action).toBeGreaterThan(warning);
  });

  it("suspends for five minutes after asking for a reason", async () => {
    api.setComplaintRespondentBlocked.mockResolvedValue({
      ...COMPLAINT,
      respondentIsBlocked: true,
      respondentBlockedUntil: "2026-12-04T09:05:00+08:00",
    });
    const dialog = await openComplaint();
    fireEvent.click(within(dialog).getByRole("button", { name: "Suspend margal 5 Minutes" }));

    expect(await screen.findByText("Suspend margal for 5 minutes?")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Reason (shown to the user)"), { target: { value: "Cooling off." } });
    fireEvent.click(screen.getByRole("button", { name: "Suspend 5 minutes" }));

    await waitFor(() =>
      expect(api.setComplaintRespondentBlocked).toHaveBeenCalledWith(1, {
        blocked: true,
        reason: "Cooling off.",
        durationDays: null,
        durationMinutes: 5,
      }),
    );
  });

  it("sends a warning, needs its wording, and lists the ones already sent", async () => {
    api.warnComplaintRespondent.mockResolvedValue({
      ...COMPLAINT,
      respondentWarningCount: 1,
      warnings: [{ id: 9, message: "Please be respectful.", issuedByName: "Admin", createdAt: "2026-12-04T09:10:00+08:00" }],
    });
    const dialog = await openComplaint();

    fireEvent.click(within(dialog).getByRole("button", { name: "Send Warning" }));
    expect(within(dialog).getByText("Write the warning the person will read.")).toBeTruthy();
    expect(api.warnComplaintRespondent).not.toHaveBeenCalled();

    fireEvent.change(within(dialog).getByLabelText(/Warning —/), { target: { value: "  Please be   respectful. " } });
    fireEvent.click(within(dialog).getByRole("button", { name: "Send Warning" }));

    await waitFor(() => expect(api.warnComplaintRespondent).toHaveBeenCalledWith(1, "Please be respectful."));
    expect(await within(dialog).findByText("Warning sent.")).toBeTruthy();
    expect(within(dialog).getByText("1 warning sent to this account")).toBeTruthy();
    expect(within(dialog).getAllByText("Please be respectful.").length).toBe(1);
  });

  it("saves staff notes when the box loses focus, and only if they changed", async () => {
    api.updateComplaintAdmin.mockResolvedValue({ ...COMPLAINT, adminNotes: "Called both sides." });
    const dialog = await openComplaint();
    const notes = within(dialog).getByLabelText(/Staff notes/);

    fireEvent.blur(notes);
    expect(api.updateComplaintAdmin).not.toHaveBeenCalled();

    fireEvent.change(notes, { target: { value: "Called both sides." } });
    fireEvent.blur(notes);
    await waitFor(() => expect(api.updateComplaintAdmin).toHaveBeenCalledWith(1, { adminNotes: "Called both sides." }));
  });
});
