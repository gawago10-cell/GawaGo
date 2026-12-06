import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";

vi.mock("../services/backendDataService", () => ({
  findSignupAccount: vi.fn(),
  sendSignupCode: vi.fn(),
  verifySignupCode: vi.fn(async () => ({ detail: "ok" })),
  fetchTerms: vi.fn(),
  acceptTerms: vi.fn(),
}));

import {
  acceptTerms,
  fetchTerms,
  findSignupAccount,
  sendSignupCode,
  verifySignupCode,
} from "../services/backendDataService";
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

  describe("Terms & Agreements after the code", () => {
    const TERMS = {
      version: "2026-12-06",
      title: "Terms & Agreements",
      agreement_label: "I have read and agree to the Terms and Agreements",
      sections: [
        { heading: "About GawaGo", paragraphs: ["GawaGo is a platform, not an employer."] },
        { heading: "Your account", bullets: ["GawaGo serves Tayabas City only."] },
      ],
    };

    async function enterRightCode(props) {
      sendSignupCode.mockResolvedValueOnce(sentReply());
      verifySignupCode.mockResolvedValueOnce({ terms_required: true, terms_token: "tok-1", terms_version: TERMS.version });
      fetchTerms.mockResolvedValueOnce(TERMS);
      const view = renderView(props);
      fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
      const submit = await screen.findByRole("button", { name: "Confirm Account" });
      fireEvent.paste(view.container.querySelectorAll("input")[0], { clipboardData: { getData: () => "123456" } });
      await waitFor(() => expect(submit.disabled).toBe(false));
      fireEvent.click(submit);
      return view;
    }

    it("shows the terms after the right code and does not confirm yet", async () => {
      const onConfirmed = vi.fn();
      await enterRightCode({ onConfirmed });

      expect(await screen.findByRole("dialog")).toBeTruthy();
      expect(screen.getByText("Terms & Agreements")).toBeTruthy();
      expect(screen.getByText("About GawaGo")).toBeTruthy();
      expect(screen.getByText("GawaGo serves Tayabas City only.")).toBeTruthy();
      expect(onConfirmed).not.toHaveBeenCalled();
    });

    it("keeps Accept & Create Account off until the box is ticked, then confirms with the token and version", async () => {
      const onConfirmed = vi.fn();
      acceptTerms.mockResolvedValueOnce({ detail: "Account confirmed." });
      await enterRightCode({ onConfirmed });
      const accept = await screen.findByRole("button", { name: "Accept & Create Account" });
      expect(accept.disabled).toBe(true);

      fireEvent.click(screen.getByLabelText("I have read and agree to the Terms and Agreements"));
      expect(accept.disabled).toBe(false);
      fireEvent.click(accept);

      await waitFor(() => expect(acceptTerms).toHaveBeenCalledWith("tok-1", "2026-12-06"));
      await waitFor(() => expect(onConfirmed).toHaveBeenCalled());
    });

    it("accepts nothing when cancelled and says the terms are needed", async () => {
      const onConfirmed = vi.fn();
      await enterRightCode({ onConfirmed });
      fireEvent.click(await screen.findByRole("button", { name: "Cancel" }));

      expect(screen.queryByRole("dialog")).toBeNull();
      expect((await screen.findByRole("alert")).textContent).toMatch(/accept the Terms & Agreements/);
      expect(acceptTerms).not.toHaveBeenCalled();
      expect(onConfirmed).not.toHaveBeenCalled();
    });

    it("reloads the text when it changed while the dialog was open", async () => {
      const changed = Object.assign(new Error("updated"), { code: "terms_changed" });
      acceptTerms.mockRejectedValueOnce(changed);
      await enterRightCode();
      fetchTerms.mockResolvedValueOnce({ ...TERMS, version: "2027-01-01" });
      fireEvent.click(await screen.findByLabelText("I have read and agree to the Terms and Agreements"));
      fireEvent.click(screen.getByRole("button", { name: "Accept & Create Account" }));

      expect(await screen.findByText(/were updated\. Please read them again/)).toBeTruthy();
      // The person must tick the box again for the new text.
      await waitFor(() =>
        expect(screen.getByRole("button", { name: "Accept & Create Account" }).disabled).toBe(true),
      );
    });

    it("goes back to the code when the page timed out", async () => {
      const expired = Object.assign(new Error("timed out"), { code: "terms_expired" });
      acceptTerms.mockRejectedValueOnce(expired);
      await enterRightCode();
      fireEvent.click(await screen.findByLabelText("I have read and agree to the Terms and Agreements"));
      fireEvent.click(screen.getByRole("button", { name: "Accept & Create Account" }));

      expect(await screen.findByText(/Enter your code again/)).toBeTruthy();
      expect(screen.queryByRole("dialog")).toBeNull();
    });

    it("says so when the terms can't be loaded and shows no dialog", async () => {
      sendSignupCode.mockResolvedValueOnce(sentReply());
      verifySignupCode.mockResolvedValueOnce({ terms_required: true, terms_token: "tok-1", terms_version: "x" });
      fetchTerms.mockRejectedValueOnce(new Error("We couldn't load the Terms & Agreements."));
      const { container } = renderView();
      fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
      const submit = await screen.findByRole("button", { name: "Confirm Account" });
      fireEvent.paste(container.querySelectorAll("input")[0], { clipboardData: { getData: () => "123456" } });
      await waitFor(() => expect(submit.disabled).toBe(false));
      fireEvent.click(submit);

      expect((await screen.findByRole("alert")).textContent).toMatch(/couldn't load the Terms/);
      expect(screen.queryByRole("dialog")).toBeNull();
    });
  });
});
