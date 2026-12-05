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
const HOUSEHOLD = { account_ref: "ref-h", label: "Household", options: [EMAIL, SMS] };
const WORKER = { account_ref: "ref-w", label: "Worker", options: [EMAIL] };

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

  it("asks which account when a shared number matches several, then sends nothing until a channel is chosen", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD, WORKER] }, "09171234567");
    expect(hook.result.current.step).toBe("account");
    expect(hook.result.current.form.accountRef).toBe("");
    expect(sendResetCode).not.toHaveBeenCalled();

    act(() => hook.result.current.handleChooseAccount(WORKER));
    expect(hook.result.current.step).toBe("channel");
    expect(hook.result.current.form.accountRef).toBe("ref-w");
    expect(hook.result.current.form.options).toEqual([EMAIL]);
    expect(sendResetCode).not.toHaveBeenCalled();
  });

  it("sends through the chosen channel only, then resends and switches with the same account", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockResolvedValue({ channel: "sms", sent_to: "0999****1", resend_in: 60, expires_in: 300, options: [EMAIL, SMS] });

    act(() => hook.result.current.handleSelectChannel("sms"));
    await act(async () => hook.result.current.handleSendCode(hook.result.current.form.channel));
    expect(sendResetCode).toHaveBeenLastCalledWith("ref-h", "sms");
    expect(hook.result.current.step).toBe("verify");
    expect(hook.result.current.form.sentTo).toBe("0999****1");
    expect(hook.result.current.form.resendAt).toBeGreaterThan(Date.now() + 55000);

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

  it("verifies and resets with the account reference, never with what was typed", async () => {
    const hook = await lookUp({ accounts: [HOUSEHOLD] }, "felix");
    sendResetCode.mockResolvedValue({ channel: "email", sent_to: "fe***@gmail.com", resend_in: 60, options: [EMAIL, SMS] });
    await act(async () => hook.result.current.handleSendCode("email"));
    act(() => hook.result.current.handleForgotPasswordChange({ target: { name: "token", value: "123456" } }));
    verifyPasswordResetToken.mockResolvedValue({ detail: "Code verified." });
    await act(async () => hook.result.current.handleVerifyResetToken(submit()));
    expect(verifyPasswordResetToken).toHaveBeenCalledWith("ref-h", "123456");
    expect(hook.result.current.step).toBe("reset");

    act(() => {
      hook.result.current.handleForgotPasswordChange({ target: { name: "newPassword", value: "Brand#New2026" } });
      hook.result.current.handleForgotPasswordChange({ target: { name: "confirmPassword", value: "Brand#New2026" } });
    });
    resetPassword.mockResolvedValue({ detail: "Password reset successful.", username: "felix" });
    await act(async () => hook.result.current.handleResetPassword(submit()));
    expect(resetPassword).toHaveBeenCalledWith({ accountRef: "ref-h", token: "123456", newPassword: "Brand#New2026" });
    expect(hook.result.current.step).toBe("done");
    expect(hook.result.current.form.username).toBe("felix");
  });
});
