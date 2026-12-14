import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";

import CompletionProofs from "./CompletionProofs";
import ConfirmFinishedDialog from "./ConfirmFinishedDialog";
import CounterOfferDialog from "./CounterOfferDialog";
import CounterOfferNote from "./CounterOfferNote";
import RepostJobDialog from "./RepostJobDialog";
import { dedupeNotifications, normalizeBackendJob } from "../utils/normalizers";

// Panel feedback, 2026-12-07.
describe("counter offers", () => {
  it("shows what was proposed and lets the household answer an open offer", () => {
    const onDecide = vi.fn();
    render(
      <CounterOfferNote
        offer={{ id: 3, proposedRate: "650.00", proposedStartDate: "", message: "Includes groceries", status: "pending" }}
        rateType="Per Day"
        workerName="Ben"
        canDecide
        onDecide={onDecide}
      />,
    );
    expect(screen.getByText(/PHP 650.00 per day/)).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Accept offer" }));
    expect(onDecide).toHaveBeenCalledWith("accept");
    fireEvent.click(screen.getByRole("button", { name: "Decline" }));
    expect(onDecide).toHaveBeenCalledWith("decline");
  });

  it("offers no buttons once the offer is answered, and hides a replaced offer", () => {
    const { rerender, container } = render(
      <CounterOfferNote offer={{ id: 3, proposedRate: "650", status: "declined" }} rateType="Per Day" canDecide />,
    );
    expect(screen.queryByRole("button")).toBeNull();
    expect(screen.getByText(/Declined/)).toBeTruthy();
    rerender(<CounterOfferNote offer={{ id: 3, proposedRate: "650", status: "withdrawn" }} rateType="Per Day" />);
    expect(container.textContent).toBe("");
  });

  it("asks the worker to change something before sending", async () => {
    const onSend = vi.fn();
    render(<CounterOfferDialog job={{ jobTitle: "Cook", rateType: "Per Day" }} todayIsoDate="2026-12-13" onSend={onSend} onClose={() => {}} />);
    fireEvent.click(screen.getByRole("button", { name: "Send offer" }));
    expect(await screen.findByRole("alert")).toHaveProperty("textContent", "Propose a different rate or start date.");
    expect(onSend).not.toHaveBeenCalled();
    fireEvent.change(screen.getByLabelText(/Your rate/), { target: { value: "700" } });
    fireEvent.click(screen.getByRole("button", { name: "Send offer" }));
    await waitFor(() => expect(onSend).toHaveBeenCalledWith({ rate: "700", startDate: "", message: "" }));
  });
});

describe("completion confirmation and repost dialogs", () => {
  it("keeps the dialog open and shows the reason when the server refuses", async () => {
    const onSend = vi.fn().mockRejectedValue(new Error("This job isn't in progress."));
    const onClose = vi.fn();
    render(<ConfirmFinishedDialog job={{ jobTitle: "Clean" }} onSend={onSend} onClose={onClose} />);
    fireEvent.change(screen.getByLabelText(/Note/), { target: { value: "Done" } });
    fireEvent.click(screen.getByRole("button", { name: "Send confirmation" }));
    expect((await screen.findByRole("alert")).textContent).toBe("This job isn't in progress.");
    expect(onClose).not.toHaveBeenCalled();
    expect(onSend).toHaveBeenCalledWith({ note: "Done", photos: [], video: null });
  });

  it("refuses an oversized video before uploading", () => {
    render(<ConfirmFinishedDialog job={{ jobTitle: "Clean" }} onSend={vi.fn()} onClose={() => {}} />);
    const big = new File([new Uint8Array(11 * 1024 * 1024)], "clip.mp4", { type: "video/mp4" });
    fireEvent.change(screen.getByLabelText(/Short video/), { target: { files: [big] } });
    expect(screen.getByRole("alert").textContent).toMatch(/over 10 MB/);
  });

  it("needs a start date to post a job again", async () => {
    const onRepost = vi.fn();
    render(<RepostJobDialog job={{ jobTitle: "Cook" }} todayIsoDate="2026-12-13" onRepost={onRepost} onClose={() => {}} />);
    fireEvent.click(screen.getByRole("button", { name: "Post job again" }));
    expect((await screen.findByRole("alert")).textContent).toBe("Choose the day the job starts.");
    fireEvent.change(screen.getByLabelText("Start date"), { target: { value: "2026-12-20" } });
    fireEvent.click(screen.getByRole("button", { name: "Post job again" }));
    await waitFor(() => expect(onRepost).toHaveBeenCalledWith({ jobStartDate: "2026-12-20", jobEndDate: "" }));
  });
});

describe("sweep fixes, 2026-12-13", () => {
  it("words the job's start date, not the ISO date", () => {
    render(
      <CounterOfferDialog
        job={{ jobTitle: "Cook", rateType: "Per Day", offeredRate: "700", jobStartDate: "2026-12-18" }}
        todayIsoDate="2026-12-13"
        onSend={vi.fn()}
        onClose={() => {}}
      />,
    );
    expect(screen.getByText(/starting Dec 18, 2026\./)).toBeTruthy();
  });

  it("tells the worker 'You said', and the household who says it", () => {
    const { container, rerender } = render(<CompletionProofs self confirmedAt="2026-12-13T09:00:00Z" />);
    expect(container.textContent).toMatch(/^You said the work is finished/);
    rerender(<CompletionProofs workerName="Maria Santos" confirmedAt="2026-12-13T09:00:00Z" />);
    expect(container.textContent).toMatch(/^Maria Santos says the work is finished/);
  });

  it("keeps a counter offer and a work-finished notice beside the application notice", () => {
    const base = { notificationType: "application", jobId: 4, workerId: 7 };
    const kept = dedupeNotifications([
      { ...base, id: 1, title: "Counter offer received" },
      { ...base, id: 2, title: "Worker says the job is finished" },
      { ...base, id: 3, title: "New worker application" },
      { ...base, id: 4, title: "New worker application" },
    ]);
    expect(kept.map((notification) => notification.id)).toEqual([1, 2, 3]);
  });

  it("reads who a complaint about the job could name", () => {
    expect(normalizeBackendJob({ id: 1, complaint_respondent_ids: ["7", 9] }).complaintRespondentIds).toEqual([7, 9]);
    expect(normalizeBackendJob({ id: 2 }).complaintRespondentIds).toEqual([]);
  });
});
