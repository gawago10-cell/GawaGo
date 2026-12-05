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
    accountRef: "ref-1",
    options: [EMAIL_OPTION, SMS_OPTION],
    channel: "email",
    sentTo: "",
    resendAt: 0,
    expiresIn: 0,
    username: "",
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

  it("lists the accounts that share a number with their role and masked email", () => {
    const accounts = [
      { account_ref: "a", label: "Household", masked_email: "fe***@gmail.com", options: [EMAIL_OPTION] },
      { account_ref: "b", label: "Worker", masked_email: "wa***@gmail.com", options: [EMAIL_OPTION] },
    ];
    const props = renderView("account", { form: { accounts } });
    expect(screen.getByText("Choose your account")).toBeTruthy();
    expect(screen.getByText("Household")).toBeTruthy();
    expect(screen.getByText("wa***@gmail.com")).toBeTruthy();

    fireEvent.click(screen.getByText("Worker"));
    expect(props.onChooseAccount).toHaveBeenCalledWith(accounts[1]);
    // Picking an account is not asking for a code.
    expect(props.onSendCode).not.toHaveBeenCalled();
  });

  it("offers email and text message as radio cards showing only masked values", () => {
    const props = renderView("channel");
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

  it("says where the backend sent the code, and offers to resend or switch", () => {
    const props = renderView("verify", { form: { sentTo: "fe***@gmail.com", expiresIn: 300 } });
    expect(screen.getByText(/We emailed it to fe\*\*\*@gmail.com\./)).toBeTruthy();
    expect(screen.getByText(/It expires in 5 minutes\./)).toBeTruthy();

    fireEvent.click(screen.getByRole("button", { name: "Resend code" }));
    expect(props.onSendCode).toHaveBeenLastCalledWith("email");
    fireEvent.click(screen.getByRole("button", { name: "Send by text message instead" }));
    expect(props.onSendCode).toHaveBeenLastCalledWith("sms");
  });

  it("offers 'Send to email instead' after a text, and holds both buttons through the wait", () => {
    renderView("verify", { form: { channel: "sms", sentTo: "0999****1", resendAt: Date.now() + 30000 } });
    expect(screen.getByText(/We texted it to 0999\*\*\*\*1\./)).toBeTruthy();
    const resend = screen.getByRole("button", { name: /Resend code in \d+s/ });
    expect(resend.disabled).toBe(true);
    expect(screen.getByRole("button", { name: "Send to email instead" }).disabled).toBe(true);
  });

  it("shows new-password fields on the reset step", () => {
    renderView("reset");
    expect(screen.getByLabelText("New Password")).toBeTruthy();
    expect(screen.getByLabelText("Confirm Password")).toBeTruthy();
  });

  it("names the account after a reset and signs in to it", () => {
    const onOpenLogin = vi.fn();
    renderView("done", { form: { username: "margarette" }, onOpenLogin });
    expect(screen.getByText("margarette")).toBeTruthy();
    screen.getByRole("button", { name: "Sign In" }).click();
    expect(onOpenLogin).toHaveBeenCalledWith("margarette");
  });
});
