import { useEffect, useRef } from "react";
import { lookupResetAccounts, resetPassword, sendResetCode, verifyPasswordResetToken } from "../services/backendDataService";

// 09XXXXXXXXX, 9XXXXXXXXX or +639XXXXXXXXX, with any spaces or dashes --
// the spellings the backend's clean_mobile_number accepts.
export function isPhilippineMobileNumber(value) {
  const digits = String(value || "").replace(/\D/g, "");
  return /^(?:63|0)?9\d{9}$/.test(digits);
}

// What the Forgot password screen holds between steps. `email` is whatever
// the person typed to find their account (an email, username or number);
// from the lookup on, the account is only ever the signed `accountRef`.
export const EMPTY_FORGOT_PASSWORD_FORM = {
  email: "",
  token: "",
  newPassword: "",
  confirmPassword: "",
  accounts: [],
  heading: "",
  pickedRef: "",
  accountRef: "",
  options: [],
  channel: "",
  sentTo: "",
  resendAt: 0,
  expiresAt: 0,
  username: "",
  roleLabel: "",
  resetToken: "",
  note: "",
  // Set when the login screen's "Forgot your password?" brings what was typed
  // there: the lookup runs at once, so nobody types it twice.
  autoLookup: false,
};

// Seconds to wait before another code if the backend didn't say.
const DEFAULT_RESEND_SECONDS = 30;
// Seconds a code lives if the backend didn't say.
const DEFAULT_EXPIRES_SECONDS = 300;

export function usePasswordReset({
  forgotPasswordForm,
  setForgotPasswordError,
  setForgotPasswordForm,
  setForgotPasswordLoading,
  setForgotPasswordNotice,
  setForgotPasswordStep,
}) {
  function handleForgotPasswordChange(event) {
    const { name, value } = event.target;
    setForgotPasswordForm((prev) => ({
      ...prev,
      [name]: value,
    }));
  }

  // The picked account and what it can be sent to, ready for the channel step.
  function applyAccount(account) {
    const options = account?.options || [];
    setForgotPasswordForm((prev) => ({
      ...prev,
      accountRef: account?.account_ref || "",
      options,
      channel: options[0]?.channel || "",
      username: account?.username || "",
      roleLabel: account?.label || "",
      token: "",
      resetToken: "",
    }));
  }

  // A signed reference that has gone stale (an hour, or a restart) can't be
  // used again: back to the first step with the backend's words.
  function restartIfStale(error) {
    if (error?.code === "account_expired") {
      setForgotPasswordStep("email");
    } else if (error?.code === "reset_expired") {
      // The verified code's ten minutes ran out (or a newer code replaced it):
      // the account is still known, so ask for a new code.
      setForgotPasswordForm((prev) => ({ ...prev, resetToken: "", token: "" }));
      setForgotPasswordStep("channel");
    }
  }

  async function handleForgotPasswordEmailSubmit(event) {
    event.preventDefault();
    await lookUpAccount(forgotPasswordForm.email);
  }

  // Coming from the login screen with the email or username already typed:
  // look it up right away instead of asking for it again.
  const autoLookupStarted = useRef(false);
  useEffect(() => {
    if (!forgotPasswordForm.autoLookup) {
      autoLookupStarted.current = false;
      return;
    }
    if (autoLookupStarted.current) {
      return;
    }
    autoLookupStarted.current = true;
    setForgotPasswordForm((prev) => ({ ...prev, autoLookup: false }));
    lookUpAccount(forgotPasswordForm.email);
  }, [forgotPasswordForm.autoLookup]);

  async function lookUpAccount(typed) {
    // The account can be named by its email, its username or its mobile number.
    const identifier = String(typed || "").trim();
    if (!identifier) {
      setForgotPasswordError("Enter your email address, username or mobile number.");
      return;
    }
    setForgotPasswordLoading(true);
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    try {
      // Looking up sends nothing. One account goes straight to "where should
      // we send it"; a shared number asks which account first.
      const data = await lookupResetAccounts(identifier);
      const accounts = data?.accounts || [];
      if (accounts.length === 0) {
        // No match is a plain notice, not an error. It does not hide that
        // nothing matched (a match lists its accounts); it only avoids a
        // "no such account" refusal.
        setForgotPasswordNotice(data?.detail || "If an account exists for that, we'll send a code.");
      } else if (accounts.length === 1) {
        setForgotPasswordForm((prev) => ({ ...prev, accounts, heading: "", pickedRef: "" }));
        applyAccount(accounts[0]);
        setForgotPasswordStep("channel");
      } else {
        setForgotPasswordForm((prev) => ({
          ...prev,
          accounts,
          heading: data?.heading || "",
          pickedRef: accounts[0].account_ref,
          accountRef: "",
          options: [],
          channel: "",
        }));
        setForgotPasswordStep("account");
      }
    } catch (error) {
      setForgotPasswordError(error.message || "Unable to find that account.");
    } finally {
      setForgotPasswordLoading(false);
    }
  }

  function handlePickAccount(accountRef) {
    setForgotPasswordForm((prev) => ({ ...prev, pickedRef: accountRef }));
  }

  // "Continue" on the "Which account?" step.
  function handleChooseAccount(account) {
    const chosen =
      account && typeof account === "object" && !("preventDefault" in account)
        ? account
        : (forgotPasswordForm.accounts || []).find((item) => item.account_ref === forgotPasswordForm.pickedRef);
    if (!chosen) {
      setForgotPasswordError("Pick the account you want to reset.");
      return;
    }
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    applyAccount(chosen);
    setForgotPasswordStep("channel");
  }

  function handleSelectChannel(channel) {
    setForgotPasswordForm((prev) => ({ ...prev, channel }));
  }

  // Sends the code through exactly one channel: the card picked, "Resend
  // code" (the same channel) or "Send to ... instead" (the other one).
  async function handleSendCode(channel) {
    const chosen = typeof channel === "string" && channel ? channel : forgotPasswordForm.channel;
    if (!forgotPasswordForm.accountRef || !chosen) {
      setForgotPasswordError("Choose where to send the code.");
      return;
    }
    setForgotPasswordLoading(true);
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    try {
      const data = await sendResetCode(forgotPasswordForm.accountRef, chosen);
      const waitSeconds = Number(data?.resend_in) || DEFAULT_RESEND_SECONDS;
      setForgotPasswordForm((prev) => ({
        ...prev,
        channel: data?.channel || chosen,
        sentTo: data?.sent_to || "",
        options: data?.options?.length ? data.options : prev.options,
        resendAt: Date.now() + waitSeconds * 1000,
        expiresAt: Date.now() + (Number(data?.expires_in) || DEFAULT_EXPIRES_SECONDS) * 1000,
        token: "",
        resetToken: "",
      }));
      setForgotPasswordStep("verify");
      setForgotPasswordNotice(data?.detail || "Reset code sent.");
    } catch (error) {
      if (error.retryAfter) {
        setForgotPasswordForm((prev) => ({ ...prev, resendAt: Date.now() + error.retryAfter * 1000 }));
      }
      setForgotPasswordError(error.message || "Unable to send reset code.");
      restartIfStale(error);
    } finally {
      setForgotPasswordLoading(false);
    }
  }

  async function handleVerifyResetToken(event) {
    event.preventDefault();
    const token = forgotPasswordForm.token.trim();
    if (!forgotPasswordForm.accountRef || !token) {
      setForgotPasswordError("Please enter the reset code.");
      return;
    }
    setForgotPasswordLoading(true);
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    try {
      const data = await verifyPasswordResetToken(forgotPasswordForm.accountRef, token);
      // A right code earns a short-lived reset token; only that token can set
      // a password, and the next screen names the account it is for.
      setForgotPasswordForm((prev) => ({
        ...prev,
        resetToken: data?.reset_token || "",
        username: data?.username || prev.username,
        roleLabel: data?.role_label || prev.roleLabel,
      }));
      setForgotPasswordStep("reset");
      setForgotPasswordNotice(data?.detail || "Code verified.");
    } catch (error) {
      setForgotPasswordError(error.message || "Invalid reset code.");
      restartIfStale(error);
    } finally {
      setForgotPasswordLoading(false);
    }
  }

  async function handleResetPassword(event) {
    event.preventDefault();
    const { resetToken, newPassword, confirmPassword } = forgotPasswordForm;
    if (!resetToken) {
      setForgotPasswordError("Enter the code we sent first.");
      setForgotPasswordStep("verify");
      return;
    }
    if (!newPassword || newPassword.length < 8) {
      setForgotPasswordError("Password must be at least 8 characters.");
      return;
    }
    if (newPassword !== confirmPassword) {
      setForgotPasswordError("Passwords do not match.");
      return;
    }
    setForgotPasswordLoading(true);
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    try {
      const data = await resetPassword({ resetToken, newPassword });
      // The username lets the done step say which account to sign in to and
      // fill it in on the login form.
      setForgotPasswordForm((prev) => ({
        ...prev,
        username: data?.username || prev.username,
        roleLabel: data?.role_label || prev.roleLabel,
        note: data?.note || "",
        resetToken: "",
        token: "",
        newPassword: "",
        confirmPassword: "",
      }));
      setForgotPasswordNotice(data?.detail || "Password reset successful.");
      setForgotPasswordStep("done");
    } catch (error) {
      setForgotPasswordError(error.message || "Unable to reset password.");
      restartIfStale(error);
    } finally {
      setForgotPasswordLoading(false);
    }
  }

  return {
    handleChooseAccount,
    handleForgotPasswordChange,
    handleForgotPasswordEmailSubmit,
    handlePickAccount,
    handleResetPassword,
    handleSelectChannel,
    handleSendCode,
    handleVerifyResetToken,
  };
}
