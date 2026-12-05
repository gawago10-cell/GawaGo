import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

import ForgotPasswordView from "./ForgotPasswordView";

const EMAIL_OPTION = { channel: "email", label: "Email", masked: "fe***@gmail.com" };
const SMS_OPTION = { channel: "sms", label: "Text message", masked: "0999****1" };

function baseForm(overrides = {}) {
  return {
    email: "worker@example.com",
    token: "",
    newPassword: "",
    confirmPassword: "",
    accounts: [],
    heading: "",
    pickedRef: "",
    accountRef: "ref-1",
    options: [EMAIL_OPTION, SMS_OPTION],
    channel: "email",
    sentTo: "",
    resendAt: 0,
    expiresAt: 0,
    username: "",
    roleLabel: "",
    resetToken: "",
    note: "",
    ...overrides,
  };
}

function renderView(step, { form, ...overrides } = {}) {
  const props = {
    form: baseForm(form),
    step,
    notice: "",
    error: "",
    loading: false,
    onChange: vi.fn(),
    onEmailSubmit: vi.fn((event) => event.preventDefault()),
    onChooseAccount: vi.fn(),
    onPickAccount: vi.fn(),
    onSelectChannel: vi.fn(),
    onSendCode: vi.fn(),
    onVerifyToken: vi.fn(),
    onResetPassword: vi.fn(),
    onOpenLogin: vi.fn(),
    onOpenForgotPassword: vi.fn(),
    ...overrides,
  };
  render(<ForgotPasswordView {...props} />);
  return props;
}

describe("ForgotPasswordView", () => {
  it("reuses the same landing hero shell as the login screen, not a separate card", () => {
    renderView("email");
    // .home-login-card is HomeView's own login panel class -- sharing it
    // (rather than a bespoke password-reset-card) is what keeps this screen
    // visually identical to login/signup instead of a different page.
    expect(document.querySelector(".home-login-card")).toBeTruthy();
    expect(document.querySelector(".hero-section.hero-dark")).toBeTruthy();
    expect(document.querySelector(".home-landing-header")).toBeTruthy();
    expect(document.querySelector(".password-reset-card")).toBeNull();
  });

  it("finds the account by email, username or mobile number and sends nothing yet", () => {
    const props = renderView("email");
    const input = screen.getByLabelText("Email, username or mobile number");
    expect(input.getAttribute("type")).toBe("text");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(props.onEmailSubmit).toHaveBeenCalled();
    expect(props.onSendCode).not.toHaveBeenCalled();
  });

  it("asks 'Which account?' with each account's name, @username and role badge", () => {
    const accounts = [
      { account_ref: "a", label: "Worker", role: "worker", display_name: "Jojo Reyes", username: "jojo_worker", masked_email: "jo***@gmail.com", options: [EMAIL_OPTION] },
      { account_ref: "b", label: "Household", role: "household", display_name: "Jojo Reyes", username: "jojo_home", masked_email: "jo***@gmail.com", options: [EMAIL_OPTION] },
    ];
    const props = renderView("account", {
      form: { accounts, pickedRef: "a", heading: "2 accounts use jo***@gmail.com. Pick the one you want to reset." },
    });
    expect(screen.getByText("Which account?")).toBeTruthy();
    expect(screen.getByText("2 accounts use jo***@gmail.com. Pick the one you want to reset.")).toBeTruthy();
    expect(screen.getByText("@jojo_worker")).toBeTruthy();
    expect(screen.getByText("@jojo_home")).toBeTruthy();
    expect(screen.getByText("Worker")).toBeTruthy();
    expect(screen.getByText("Household")).toBeTruthy();
    const radios = screen.getAllByRole("radio");
    expect(radios[0].checked).toBe(true);
    expect(radios[1].checked).toBe(false);

    // Picking only selects; nothing moves on and nothing is sent until Continue.
    fireEvent.click(radios[1]);
    expect(props.onPickAccount).toHaveBeenCalledWith("b");
    expect(props.onChooseAccount).not.toHaveBeenCalled();
    expect(props.onSendCode).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(props.onChooseAccount).toHaveBeenCalled();
    expect(props.onSendCode).not.toHaveBeenCalled();
  });

  it("shows the neutral notice when nothing matched, never an account list", () => {
    renderView("email", { notice: "If an account exists for that, we'll send a code." });
    expect(screen.getByRole("status").textContent).toMatch(/If an account exists/);
    expect(screen.queryAllByRole("radio")).toHaveLength(0);
  });

  it("offers email and text message as radio cards showing only masked values", () => {
    const props = renderView("channel", { form: { roleLabel: "Worker" } });
    expect(screen.getByText("Send the code to")).toBeTruthy();
    expect(screen.getByText("Resetting the Worker account. Only this account gets a code.")).toBeTruthy();
    const radios = screen.getAllByRole("radio");
    expect(radios).toHaveLength(2);
    expect(screen.getByText("fe***@gmail.com")).toBeTruthy();
    expect(screen.getByText("0999****1")).toBeTruthy();
    expect(radios[0].checked).toBe(true);

    fireEvent.click(radios[1]);
    expect(props.onSelectChannel).toHaveBeenCalledWith("sms");
    fireEvent.click(screen.getByRole("button", { name: "Send Code" }));
    expect(props.onSendCode).toHaveBeenCalledWith("email");
  });

  it("hides the text option when the account has no number on file", () => {
    renderView("channel", { form: { options: [EMAIL_OPTION] } });
    expect(screen.getAllByRole("radio")).toHaveLength(1);
    expect(screen.queryByText("Text message")).toBeNull();
  });

  it("says plainly when an account has nowhere to send a code", () => {
    renderView("channel", { form: { options: [], channel: "" } });
    expect(screen.queryAllByRole("radio")).toHaveLength(0);
    expect(screen.getByRole("alert").textContent).toMatch(/no email or mobile number/);
  });

  it("shows the boxed OTP input on the verify step, sized to the code length", () => {
    renderView("verify");
    expect(screen.getAllByRole("textbox")).toHaveLength(6);
  });

  it("says where the backend sent the code, counts down its 5:00, and offers to resend or switch", () => {
    const props = renderView("verify", { form: { sentTo: "fe***@gmail.com", expiresAt: Date.now() + 300000 } });
    expect(screen.getByText(/We emailed it to fe\*\*\*@gmail.com\./)).toBeTruthy();
    expect(screen.getByText(/Expires in 5:00\./)).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "Resend code" }));
    expect(props.onSendCode).toHaveBeenLastCalledWith("email");
    fireEvent.click(screen.getByRole("button", { name: "Send by text message instead" }));
    expect(props.onSendCode).toHaveBeenLastCalledWith("sms");
  });

  it("says when the code has expired", () => {
    renderView("verify", { form: { sentTo: "fe***@gmail.com", expiresAt: Date.now() - 1000 } });
    expect(screen.getByText(/This code has expired/)).toBeTruthy();
  });

  it("offers 'Send to email instead' after a text, and holds both through the 0:30 wait", () => {
    renderView("verify", { form: { channel: "sms", sentTo: "0999****1", resendAt: Date.now() + 30000, expiresAt: Date.now() + 300000 } });
    expect(screen.getByText(/We texted it to 0999\*\*\*\*1\./)).toBeTruthy();
    expect(screen.getByText("Didn't get a code? Resend in 0:30")).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Resend code" })).toBeNull();
    expect(screen.getByRole("button", { name: "Send to email instead" }).disabled).toBe(true);
  });

  it("names the account on the new-password step", () => {
    renderView("reset", { form: { roleLabel: "Worker", username: "jojo_worker" } });
    expect(screen.getByLabelText("New password")).toBeTruthy();
    expect(screen.getByLabelText("Confirm password")).toBeTruthy();
    expect(screen.getByText(/For your Worker account \(@jojo_worker\)/)).toBeTruthy();
    expect(screen.getByRole("button", { name: "Change password" })).toBeTruthy();
  });

  it("confirms the change, says the other account was left alone, and goes back to login", () => {
    const onOpenLogin = vi.fn();
    renderView("done", {
      form: { username: "jojo_worker", roleLabel: "Worker", note: "Your Household account was not changed." },
      onOpenLogin,
    });
    expect(screen.getByText("Password changed")).toBeTruthy();
    expect(screen.getByText(/You can now log in to your Worker account/)).toBeTruthy();
    expect(screen.getByText(/Your Household account was not changed\./)).toBeTruthy();
    screen.getByRole("button", { name: "Back to login" }).click();
    expect(onOpenLogin).toHaveBeenCalledWith("jojo_worker");
  });
});
