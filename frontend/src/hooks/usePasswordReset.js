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
  accountRef: "",
  options: [],
  channel: "",
  sentTo: "",
  resendAt: 0,
  expiresIn: 0,
  username: "",
};

// Seconds to wait before another code if the backend didn't say.
const DEFAULT_RESEND_SECONDS = 60;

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
      token: "",
    }));
  }

  // A signed reference that has gone stale (an hour, or a restart) can't be
  // used again: back to the first step with the backend's words.
  function restartIfStale(error) {
    if (error?.code === "account_expired") {
      setForgotPasswordStep("email");
    }
  }

  async function handleForgotPasswordEmailSubmit(event) {
    event.preventDefault();
    // The account can be named by its email, its username or its mobile number.
    const identifier = forgotPasswordForm.email.trim();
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
        setForgotPasswordError("No GawaGo account uses that email, username or mobile number.");
      } else if (accounts.length === 1) {
        setForgotPasswordForm((prev) => ({ ...prev, accounts }));
        applyAccount(accounts[0]);
        setForgotPasswordStep("channel");
      } else {
        setForgotPasswordForm((prev) => ({ ...prev, accounts, accountRef: "", options: [], channel: "" }));
        setForgotPasswordStep("account");
      }
    } catch (error) {
      setForgotPasswordError(error.message || "Unable to find that account.");
    } finally {
      setForgotPasswordLoading(false);
    }
  }

  function handleChooseAccount(account) {
    setForgotPasswordError("");
    setForgotPasswordNotice("");
    applyAccount(account);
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
        expiresIn: Number(data?.expires_in) || 0,
        token: "",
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
    const { accountRef, token, newPassword, confirmPassword } = forgotPasswordForm;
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
      const data = await resetPassword({
        accountRef,
        token: token.trim(),
        newPassword,
      });
      // The username lets the done step say which account to sign in to and
      // fill it in on the login form.
      setForgotPasswordForm((prev) => ({
        ...prev,
        username: data?.username || "",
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
    handleResetPassword,
    handleSelectChannel,
    handleSendCode,
    handleVerifyResetToken,
  };
}
