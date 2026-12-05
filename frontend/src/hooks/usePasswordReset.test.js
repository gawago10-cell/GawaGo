import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { useState } from "react";

vi.mock("../services/backendDataService", () => ({
  lookupResetAccounts: vi.fn(),
  sendResetCode: vi.fn(),
  verifyPasswordResetToken: vi.fn(),
  resetPassword: vi.fn(),
}));

import {
  lookupResetAccounts,
  resetPassword,
  sendResetCode,
  verifyPasswordResetToken,
} from "../services/backendDataService";
import { EMPTY_FORGOT_PASSWORD_FORM, isPhilippineMobileNumber, usePasswordReset } from "./usePasswordReset";

const EMAIL = { channel: "email", label: "Email", masked: "fe***@gmail.com" };
const SMS = { channel: "sms", label: "Text message", masked: "0999****1" };
const HOUSEHOLD = { account_ref: "ref-h", label: "Household", role: "household", username: "jojo_home", options: [EMAIL, SMS] };
const WORKER = { account_ref: "ref-w", label: "Worker", role: "worker", username: "jojo_worker", options: [EMAIL] };

// The hook is driven the way App.jsx drives it: state lives outside it.
function useHarness() {
  const [form, setForm] = useState({ ...EMPTY_FORGOT_PASSWORD_FORM });
  const [step, setStep] = useState("email");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [loading, setLoading] = useState(false);
  const reset = usePasswordReset({
    forgotPasswordForm: form,
    setForgotPasswordError: setError,
    setForgotPasswordForm: setForm,
    setForgotPasswordLoading: setLoading,
    setForgotPasswordNotice: setNotice,
    setForgotPasswordStep: setStep,
  });
  return { ...reset, form, step, error, notice, loading, setForm };
}

const submit = (identifier) => ({ preventDefault() {}, identifier });

async function lookUp(result, identifier) {
  lookupResetAccounts.mockResolvedValueOnce(result);
  const hook = renderHook(() => useHarness());
  act(() => hook.result.current.handleForgotPasswordChange({ target: { name: "email", value: identifier } }));
  await act(async () => hook.result.current.handleForgotPasswordEmailSubmit(submit(identifier)));
  return hook;
}

describe("password reset by email, username or mobile number", () => {
  beforeEach(() => vi.clearAllMocks());

  it("recognises Philippine mobile numbers in the spellings the backend accepts", () => {
    for (const value of ["09171234567", "9171234567", "+63 917 123 4567", "0917-123-4567"]) {
      expect(isPhilippineMobileNumber(value)).toBe(true);
    }
    for (const value of ["", "12345", "02 8765 4321", "worker@example.com"]) {
      expect(isPhilippineMobileNumber(value)).toBe(false);
    }
  });

  it("goes straight to the channel step for one account and sends nothing", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    expect(lookupResetAccounts).toHaveBeenCalledWith("felix");
    expect(hook.result.current.step).toBe("channel");
    expect(hook.result.current.form.accountRef).toBe("ref-h");
    expect(hook.result.current.form.channel).toBe("email");
    expect(sendResetCode).not.toHaveBeenCalled();
  });

  it("asks which account when several match, then sends nothing until a channel is chosen", async () => {
    const hook = await lookUp(
      { accounts: [HOUSEHOLD, WORKER], heading: "2 accounts use 0917****7. Pick the one you want to reset." },
      "09171234567",
    );
    expect(hook.result.current.step).toBe("account");
    expect(hook.result.current.form.heading).toMatch(/2 accounts use/);
    // The first card starts selected; nothing is chosen for the person.
    expect(hook.result.current.form.pickedRef).toBe("ref-h");
    expect(hook.result.current.form.accountRef).toBe("");
    expect(sendResetCode).not.toHaveBeenCalled();

    act(() => hook.result.current.handlePickAccount("ref-w"));
    expect(hook.result.current.step).toBe("account");
    act(() => hook.result.current.handleChooseAccount());
    expect(hook.result.current.step).toBe("channel");
    expect(hook.result.current.form.accountRef).toBe("ref-w");
    expect(hook.result.current.form.roleLabel).toBe("Worker");
    expect(hook.result.current.form.options).toEqual([EMAIL]);
    expect(sendResetCode).not.toHaveBeenCalled();
  });

  it("stays put with a neutral notice when nothing matches", async () => {
    const hook = await lookUp({ accounts: [], detail: "If an account exists for that, we'll send a code." }, "nobody@example.com");
    expect(hook.result.current.step).toBe("email");
    expect(hook.result.current.notice).toMatch(/If an account exists/);
    expect(hook.result.current.error).toBe("");
    expect(sendResetCode).not.toHaveBeenCalled();
  });

  it("sends through the chosen channel only, then resends and switches with the same account", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockResolvedValue({ channel: "sms", sent_to: "0999****1", resend_in: 30, expires_in: 300, options: [EMAIL, SMS] });

    act(() => hook.result.current.handleSelectChannel("sms"));
    await act(async () => hook.result.current.handleSendCode(hook.result.current.form.channel));
    expect(sendResetCode).toHaveBeenLastCalledWith("ref-h", "sms");
    expect(hook.result.current.step).toBe("verify");
    expect(hook.result.current.form.sentTo).toBe("0999****1");
    expect(hook.result.current.form.resendAt).toBeGreaterThan(Date.now() + 25000);
    expect(hook.result.current.form.expiresAt).toBeGreaterThan(Date.now() + 295000);

    sendResetCode.mockResolvedValue({ channel: "email", sent_to: "fe***@gmail.com", resend_in: 60, expires_in: 300, options: [EMAIL, SMS] });
    await act(async () => hook.result.current.handleSendCode("email"));
    expect(sendResetCode).toHaveBeenLastCalledWith("ref-h", "email");
    expect(hook.result.current.form.channel).toBe("email");
  });

  it("keeps the wait the backend reports when a second code is asked for too soon", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockRejectedValue(Object.assign(new Error("Please wait 42 seconds before asking for another code."), { code: "cooldown", retryAfter: 42 }));
    await act(async () => hook.result.current.handleSendCode("email"));
    expect(hook.result.current.error).toMatch(/wait 42 seconds/);
    expect(hook.result.current.form.resendAt).toBeGreaterThan(Date.now() + 40000);
    expect(hook.result.current.step).toBe("channel");
  });

  it("starts over when the account reference has gone stale", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockRejectedValue(Object.assign(new Error("This page timed out. Start again."), { code: "account_expired" }));
    await act(async () => hook.result.current.handleSendCode("email"));
    expect(hook.result.current.step).toBe("email");
    expect(hook.result.current.error).toMatch(/Start again/);
  });

  it("opens the new-password step only on a reset token, and resets with that token alone", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockResolvedValue({ channel: "email", sent_to: "fe***@gmail.com", resend_in: 30, expires_in: 300, options: [EMAIL, SMS] });
    await act(async () => hook.result.current.handleSendCode("email"));
    act(() => hook.result.current.handleForgotPasswordChange({ target: { name: "token", value: "123456" } }));
    verifyPasswordResetToken.mockResolvedValue({
      detail: "Code verified.",
      reset_token: "signed-token",
      username: "jojo_home",
      role_label: "Household",
    });
    await act(async () => hook.result.current.handleVerifyResetToken(submit()));
    expect(verifyPasswordResetToken).toHaveBeenCalledWith("ref-h", "123456");
    expect(hook.result.current.step).toBe("reset");
    expect(hook.result.current.form.resetToken).toBe("signed-token");

    act(() => {
      hook.result.current.handleForgotPasswordChange({ target: { name: "newPassword", value: "Brand#New2026" } });
      hook.result.current.handleForgotPasswordChange({ target: { name: "confirmPassword", value: "Brand#New2026" } });
    });
    resetPassword.mockResolvedValue({
      detail: "Password reset successful.",
      username: "jojo_home",
      role_label: "Household",
      note: "Your Worker account was not changed.",
    });
    await act(async () => hook.result.current.handleResetPassword(submit()));
    // Not the code, not the account reference: only the token.
    expect(resetPassword).toHaveBeenCalledWith({ resetToken: "signed-token", newPassword: "Brand#New2026" });
    expect(hook.result.current.step).toBe("done");
    expect(hook.result.current.form.username).toBe("jojo_home");
    expect(hook.result.current.form.note).toBe("Your Worker account was not changed.");
    expect(hook.result.current.form.resetToken).toBe("");
  });

  it("refuses to reset without a verified code", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    act(() => {
      hook.result.current.handleForgotPasswordChange({ target: { name: "newPassword", value: "Brand#New2026" } });
      hook.result.current.handleForgotPasswordChange({ target: { name: "confirmPassword", value: "Brand#New2026" } });
    });
    await act(async () => hook.result.current.handleResetPassword(submit()));
    expect(resetPassword).not.toHaveBeenCalled();
    expect(hook.result.current.step).toBe("verify");
  });

  it("goes back to ask for a new code when the verified code's time ran out", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockResolvedValue({ channel: "email", sent_to: "fe***@gmail.com", resend_in: 30, options: [EMAIL, SMS] });
    await act(async () => hook.result.current.handleSendCode("email"));
    act(() => hook.result.current.handleForgotPasswordChange({ target: { name: "token", value: "123456" } }));
    verifyPasswordResetToken.mockResolvedValue({ reset_token: "signed-token" });
    await act(async () => hook.result.current.handleVerifyResetToken(submit()));
    act(() => {
      hook.result.current.handleForgotPasswordChange({ target: { name: "newPassword", value: "Brand#New2026" } });
      hook.result.current.handleForgotPasswordChange({ target: { name: "confirmPassword", value: "Brand#New2026" } });
    });
    resetPassword.mockRejectedValue(Object.assign(new Error("This page timed out. Ask for a new code."), { code: "reset_expired" }));
    await act(async () => hook.result.current.handleResetPassword(submit()));
    expect(hook.result.current.step).toBe("channel");
    expect(hook.result.current.form.resetToken).toBe("");
    expect(hook.result.current.error).toMatch(/Ask for a new code/);
  });
});
