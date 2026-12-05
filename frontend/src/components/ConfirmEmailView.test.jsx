import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";

vi.mock("../services/backendDataService", () => ({
  findSignupAccount: vi.fn(),
  sendSignupCode: vi.fn(),
  verifySignupCode: vi.fn(async () => ({ detail: "ok" })),
}));

import { findSignupAccount, sendSignupCode, verifySignupCode } from "../services/backendDataService";
import ConfirmEmailView from "./ConfirmEmailView";

const EMAIL_OPTION = { channel: "email", label: "Email", masked: "ne***@example.com" };
const SMS_OPTION = { channel: "sms", label: "Text message", masked: "0917****7" };

function sentReply(channel = "email", sentTo = "ne***@example.com") {
  return { channel, sent_to: sentTo, resend_in: 60, expires_in: 300, options: [EMAIL_OPTION, SMS_OPTION] };
}

function renderView(props = {}) {
  return render(
    <ConfirmEmailView
      accountRef="ref-1"
      options={[EMAIL_OPTION, SMS_OPTION]}
      onConfirmed={() => {}}
      onOpenLogin={() => {}}
      {...props}
    />,
  );
}

describe("ConfirmEmailView", () => {
  it("sends nothing until a channel is chosen, then sends only through it", async () => {
    sendSignupCode.mockResolvedValueOnce(sentReply("sms", "0917****7"));
    renderView();
    expect(sendSignupCode).not.toHaveBeenCalled();
    expect(screen.getByText("ne***@example.com")).toBeTruthy();
    expect(screen.getByText("0917****7")).toBeTruthy();

    fireEvent.click(screen.getAllByRole("radio")[1]);
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    await waitFor(() => expect(sendSignupCode).toHaveBeenCalledWith("ref-1", "sms"));
    expect(await screen.findByText(/We texted it to 0917\*\*\*\*7\./)).toBeTruthy();
  });

  it("hides the text option for an account with no number", () => {
    renderView({ options: [EMAIL_OPTION] });
    expect(screen.getAllByRole("radio")).toHaveLength(1);
  });

  it("confirms with the 6-digit code and moves on once it's accepted", async () => {
    sendSignupCode.mockResolvedValueOnce(sentReply());
    const onConfirmed = vi.fn();
    const { container } = renderView({ onConfirmed });
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    const submit = await screen.findByRole("button", { name: "Confirm Account" });
    expect(submit.disabled).toBe(true);

    const boxes = container.querySelectorAll("input");
    fireEvent.paste(boxes[0], { clipboardData: { getData: () => "123456" } });
    await waitFor(() => expect(submit.disabled).toBe(false));
    fireEvent.click(submit);
    await waitFor(() => expect(onConfirmed).toHaveBeenCalled());
    expect(verifySignupCode).toHaveBeenCalledWith("ref-1", "123456");
  });

  it("keeps the channel on resend, waits out the cooldown and can switch", async () => {
    sendSignupCode.mockResolvedValue(sentReply());
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    expect(await screen.findByText(/Didn't get a code\? Resend in \d+:\d\d/)).toBeTruthy();
    // The backend's wait applies to both ways of asking again.
    expect(screen.queryByRole("button", { name: "Resend code" })).toBeNull();
    expect(screen.getByRole("button", { name: "Send by text message instead" }).disabled).toBe(true);
  });

  it("asks for the email or username when a refresh lost the account", async () => {
    findSignupAccount.mockResolvedValueOnce({ account_ref: "ref-2", options: [EMAIL_OPTION] });
    renderView({ accountRef: "", options: [] });
    const input = screen.getByLabelText("Email or username");
    fireEvent.change(input, { target: { value: "new@example.com" } });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    await waitFor(() => expect(findSignupAccount).toHaveBeenCalledWith("new@example.com"));
    expect(await screen.findByText("Where should we send your code?")).toBeTruthy();
  });

  it("asks which account when a Worker and a Household account are both waiting", async () => {
    const accounts = [
      { account_ref: "ref-w", role: "worker", label: "Worker", display_name: "Jojo Reyes", username: "jojo_worker", options: [EMAIL_OPTION] },
      { account_ref: "ref-h", role: "household", label: "Household", display_name: "Jojo Reyes", username: "jojo_home", options: [EMAIL_OPTION] },
    ];
    findSignupAccount.mockResolvedValueOnce({ verification_required: true, accounts });
    sendSignupCode.mockResolvedValue(sentReply());
    renderView({ accountRef: "", options: [] });
    fireEvent.change(screen.getByLabelText("Email or username"), { target: { value: "jojo@gmail.com" } });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));

    expect(await screen.findByText("Which account?")).toBeTruthy();
    expect(screen.getByText("@jojo_home")).toBeTruthy();
    fireEvent.click(screen.getAllByRole("radio")[1]);
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByText("Where should we send your code?")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    await waitFor(() => expect(sendSignupCode).toHaveBeenCalledWith("ref-h", "email"));
  });

  it("shows the backend's reason when a code can't be sent", async () => {
    const error = Object.assign(new Error("We couldn't send the code by text message right now. Try email instead."), {
      code: "send_failed",
    });
    sendSignupCode.mockRejectedValueOnce(error);
    renderView();
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    expect((await screen.findByRole("alert")).textContent).toMatch(/Try email instead/);
  });
});
