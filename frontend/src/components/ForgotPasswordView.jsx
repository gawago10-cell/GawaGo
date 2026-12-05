import React from "react";
import { formatClock, useCountdown } from "../hooks/useCountdown";
import OtpAccountPicker from "./OtpAccountPicker";
import OtpChannelPicker from "./OtpChannelPicker";
import OtpCodeInput from "./OtpCodeInput";
import OtpResendControls from "./OtpResendControls";

const OTP_LENGTH = 6;

/**
 * Lives inside the same landing hero shell as HomeView's login/signup panel
 * (same header, same hero background, same .home-login-card form chrome) so
 * password reset looks and feels like a continuation of login, not a
 * separate, differently-themed page.
 */
export default function ForgotPasswordView({
  form,
  step,
  notice,
  error,
  loading,
  onChange,
  onEmailSubmit,
  onChooseAccount,
  onPickAccount,
  onSelectChannel,
  onSendCode,
  onVerifyToken,
  onResetPassword,
  onOpenLogin,
  onOpenForgotPassword,
}) {
  const accounts = form.accounts || [];
  const options = form.options || [];
  // The code's own clock, 5:00 counting down; the backend decides when it
  // really dies.
  const expiresIn = useCountdown(form.expiresAt);
  const who = form.roleLabel ? `${form.roleLabel} account` : "account";
  return (
    <div className="app-shell">
      <main>
      <header className="home-landing-header">
        <span className="home-landing-brand">Gawa<span>Go</span></span>
        <div className="home-landing-actions">
          <button className="btn btn-outline-light home-landing-signin" type="button" onClick={onOpenLogin}>
            Back to Login
          </button>
        </div>
      </header>
      <section className="hero-section hero-dark hero-fullscreen">
        <div className="container py-5 py-lg-6 position-relative hero-inner">
          <div className="home-landing-grid with-login">
            <div className="hero-copy">
              <p className="hero-kicker mb-2"><span className="eyebrow-dot"></span> Account Recovery</p>
              <h1 className="display-5 fw-bold mb-3 hero-title">
                Let's get you<br />
                back into<br />
                your account.
              </h1>
              <p className="lead hero-subtitle mb-4">
                {step === "done"
                  ? "Your password has been updated. You can sign back in with it now."
                  : "Tell us which account it is, then pick where to send your reset code: your email or a text message."}
              </p>
            </div>
            <aside className="home-login-card" aria-label="Password reset panel">
              {step === "email" && (
                <form onSubmit={onEmailSubmit}>
                  <div className="home-login-form-head">
                    <div>
                      <h2>Reset your password</h2>
                      <p>Enter the email, username or mobile number on your account. We'll ask where to send the code next.</p>
                    </div>
                  </div>
                  {error && (
                    <div className="home-login-error" role="alert">
                      {error}
                    </div>
                  )}
                  {notice && !error && (
                    <div className="home-login-notice" role="status">
                      {notice}
                    </div>
                  )}
                  <div className="mb-3">
                    <label className="form-label fw-semibold" htmlFor="reset-email">
                      Email, username or mobile number
                    </label>
                    <input
                      id="reset-email"
                      name="email"
                      type="text"
                      autoComplete="username"
                      className={`form-control${error ? " is-invalid" : ""}`}
                      value={form.email}
                      onChange={onChange}
                      placeholder="you@example.com, username or 0912 345 6789"
                    />
                  </div>
                  <button className="btn btn-primary w-100 home-login-submit" type="submit" disabled={loading}>
                    {loading ? "Looking..." : "Continue"}
                  </button>
                </form>
              )}

              {step === "account" && (
                <form
                  onSubmit={(event) => {
                    event.preventDefault();
                    onChooseAccount();
                  }}
                >
                  <div className="home-login-form-head">
                    <div>
                      <h2>Which account?</h2>
                      <p>{form.heading || "More than one account matches. Pick the one you want to reset."}</p>
                    </div>
                  </div>
                  {error && (
                    <div className="home-login-error" role="alert">
                      {error}
                    </div>
                  )}
                  <div className="mb-3">
                    <OtpAccountPicker
                      accounts={accounts}
                      value={form.pickedRef}
                      onChange={onPickAccount}
                      disabled={loading}
                    />
                  </div>
                  <button className="btn btn-primary w-100 home-login-submit" type="submit" disabled={loading || !form.pickedRef}>
                    Continue
                  </button>
                  <div className="text-center mt-3">
                    <button
                      type="button"
                      className="btn btn-link btn-sm text-decoration-none p-0"
                      onClick={onOpenForgotPassword}
                    >
                      Use a different email, username or number
                    </button>
                  </div>
                </form>
              )}

              {step === "channel" && (
                <form
                  onSubmit={(event) => {
                    event.preventDefault();
                    onSendCode(form.channel);
                  }}
                >
                  <div className="home-login-form-head">
                    <div>
                      <h2>Send the code to</h2>
                      <p>Resetting the {who}. Only this account gets a code.</p>
                    </div>
                  </div>
                  {error && (
                    <div className="home-login-error" role="alert">
                      {error}
                    </div>
                  )}
                  {options.length === 0 ? (
                    <div className="home-login-error" role="alert">
                      This account has no email or mobile number we can send a code to.
                    </div>
                  ) : (
                    <>
                      <div className="mb-3">
                        <OtpChannelPicker
                          options={options}
                          value={form.channel}
                          onChange={onSelectChannel}
                          disabled={loading}
                          name="reset-channel"
                        />
                      </div>
                      <button
                        className="btn btn-primary w-100 home-login-submit"
                        type="submit"
                        disabled={loading || !form.channel}
                      >
                        {loading ? "Sending..." : "Send Code"}
                      </button>
                    </>
                  )}
                  <div className="text-center mt-3">
                    <button
                      type="button"
                      className="btn btn-link btn-sm text-decoration-none p-0"
                      onClick={onOpenForgotPassword}
                    >
                      Use a different email, username or number
                    </button>
                  </div>
                </form>
              )}

              {step === "verify" && (
                <form onSubmit={onVerifyToken}>
                  <div className="home-login-form-head">
                    <div>
                      <h2>Enter the {OTP_LENGTH}-digit code</h2>
                      <p>
                        {form.sentTo
                          ? `We ${form.channel === "sms" ? "texted" : "emailed"} it to ${form.sentTo}.`
                          : "We sent it the way you picked."}{" "}
                        {expiresIn > 0 ? `Expires in ${formatClock(expiresIn)}.` : "This code has expired. Ask for a new one below."}
                      </p>
                    </div>
                  </div>
                  {error && (
                    <div className="home-login-error" role="alert">
                      {error}
                    </div>
                  )}
                  <div className="mb-3">
                    <OtpCodeInput
                      id="reset-token"
                      length={OTP_LENGTH}
                      name="token"
                      value={form.token}
                      onChange={onChange}
                      disabled={loading}
                    />
                  </div>
                  <button
                    className="btn btn-primary w-100 home-login-submit"
                    type="submit"
                    disabled={loading || form.token.length !== OTP_LENGTH}
                  >
                    {loading ? "Verifying..." : "Verify code"}
                  </button>
                  <OtpResendControls
                    options={options}
                    channel={form.channel}
                    resendAt={form.resendAt}
                    loading={loading}
                    onSend={onSendCode}
                  />
                </form>
              )}

              {step === "reset" && (
                <form onSubmit={onResetPassword}>
                  <div className="home-login-form-head">
                    <div>
                      <h2>Set a new password</h2>
                      <p>
                        For your {who}
                        {form.username ? ` (@${form.username})` : ""}. Choose a password with at least 8 characters.
                      </p>
                    </div>
                  </div>
                  {error && (
                    <div className="home-login-error" role="alert">
                      {error}
                    </div>
                  )}
                  <div className="mb-3">
                    <label className="form-label fw-semibold" htmlFor="new-password">
                      New password
                    </label>
                    <input
                      id="new-password"
                      name="newPassword"
                      type="password"
                      className="form-control"
                      value={form.newPassword}
                      onChange={onChange}
                      placeholder="At least 8 characters"
                    />
                  </div>
                  <div className="mb-3">
                    <label className="form-label fw-semibold" htmlFor="confirm-password">
                      Confirm password
                    </label>
                    <input
                      id="confirm-password"
                      name="confirmPassword"
                      type="password"
                      className="form-control"
                      value={form.confirmPassword}
                      onChange={onChange}
                      placeholder="Re-enter your new password"
                    />
                  </div>
                  <button className="btn btn-primary w-100 home-login-submit" type="submit" disabled={loading}>
                    {loading ? "Changing..." : "Change password"}
                  </button>
                </form>
              )}

              {step === "done" && (
                <div className="home-login-form-head text-center">
                  <div>
                    <h2>Password changed</h2>
                    <p>
                      {form.username
                        ? <>You can now log in to your {who} (<strong>@{form.username}</strong>) with your new password.</>
                        : "You can now log in with your new password."}
                      {form.note ? ` ${form.note}` : ""}
                    </p>
                  </div>
                  <div className="d-grid gap-2 mt-4">
                    <button type="button" className="btn btn-primary home-login-submit" onClick={() => onOpenLogin(form.username)}>
                      Back to login
                    </button>
                  </div>
                </div>
              )}
            </aside>
          </div>
        </div>
      </section>
      </main>
    </div>
  );
}
