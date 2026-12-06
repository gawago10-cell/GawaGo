import React, { useState } from "react";
import OtpAccountPicker from "./OtpAccountPicker";
import OtpChannelPicker from "./OtpChannelPicker";
import OtpCodeInput from "./OtpCodeInput";
import OtpResendControls from "./OtpResendControls";
import TermsAgreementDialog from "./TermsAgreementDialog";
import { acceptTerms, fetchTerms, findSignupAccount, sendSignupCode, verifySignupCode } from "../services/backendDataService";

const CODE_LENGTH = 6;
// Seconds to wait before another code if the backend didn't say.
const DEFAULT_RESEND_SECONDS = 60;

/**
 * The step after sign-up when the backend holds a new account until a
 * one-time code is entered (REQUIRE_SIGNUP_EMAIL_CODE). Nothing has been sent
 * yet on arrival: the person picks email or text message, using only the
 * email and number they signed up with, then enters the code. Same landing
 * shell as Forgot password, so it reads as part of signing up.
 *
 * `accountRef` and `options` come from the sign-up (or sign-in) reply. A
 * refresh drops them; the screen then asks for the email or username to find
 * the waiting account again.
 */
export default function ConfirmEmailView({ accountRef: initialRef = "", options: initialOptions = [], onConfirmed, onOpenLogin }) {
  const [accountRef, setAccountRef] = useState(initialRef);
  const [options, setOptions] = useState(initialOptions || []);
  const [channel, setChannel] = useState((initialOptions || [])[0]?.channel || "");
  const [identifier, setIdentifier] = useState("");
  // A Worker and a Household account signed up on one email and both wait:
  // the person says which to confirm first.
  const [accounts, setAccounts] = useState([]);
  const [pickedRef, setPickedRef] = useState("");
  const [stage, setStage] = useState(initialRef ? "channel" : "find");
  const [sentTo, setSentTo] = useState("");
  const [expiresIn, setExpiresIn] = useState(0);
  const [resendAt, setResendAt] = useState(0);
  const [code, setCode] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);
  // After the right code: the Terms & Agreements, accepted before the account
  // is confirmed. The token is what the backend gave for this code.
  const [terms, setTerms] = useState(null);
  const [termsToken, setTermsToken] = useState("");
  const [termsOpen, setTermsOpen] = useState(false);
  const [termsError, setTermsError] = useState("");
  const [accepting, setAccepting] = useState(false);

  // A stale reference can't be used again: ask for the account once more.
  function startOverIf(requestError) {
    if (requestError?.code === "account_expired") {
      setAccountRef("");
      setStage("find");
    }
  }

  async function handleFind(event) {
    event.preventDefault();
    setLoading(true);
    setError("");
    try {
      const data = await findSignupAccount(identifier.trim());
      if (!data.account_ref && data.accounts?.length) {
        setAccounts(data.accounts);
        setPickedRef(data.accounts[0].account_ref);
        setStage("account");
        return;
      }
      setAccountRef(data.account_ref);
      setOptions(data.options || []);
      setChannel(data.options?.[0]?.channel || "");
      setStage("channel");
    } catch (findError) {
      setError(findError.message || "We couldn't find an account waiting for a code.");
    } finally {
      setLoading(false);
    }
  }

  function handleChooseAccount(event) {
    event.preventDefault();
    const chosen = accounts.find((account) => account.account_ref === pickedRef);
    if (!chosen) {
      setError("Pick the account you want to confirm.");
      return;
    }
    setError("");
    setAccountRef(chosen.account_ref);
    setOptions(chosen.options || []);
    setChannel(chosen.options?.[0]?.channel || "");
    setStage("channel");
  }

  // The picked card, "Resend code" (same channel) or "Send to ... instead".
  async function handleSend(nextChannel) {
    const chosen = typeof nextChannel === "string" && nextChannel ? nextChannel : channel;
    if (!chosen) {
      setError("Choose where to send the code.");
      return;
    }
    setLoading(true);
    setError("");
    try {
      const data = await sendSignupCode(accountRef, chosen);
      setChannel(data.channel || chosen);
      setSentTo(data.sent_to || "");
      setExpiresIn(Number(data.expires_in) || 0);
      if (data.options?.length) {
        setOptions(data.options);
      }
      setResendAt(Date.now() + (Number(data.resend_in) || DEFAULT_RESEND_SECONDS) * 1000);
      setCode("");
      setStage("verify");
    } catch (sendError) {
      if (sendError.retryAfter) {
        setResendAt(Date.now() + sendError.retryAfter * 1000);
      }
      setError(sendError.message || "Unable to send a code right now.");
      startOverIf(sendError);
    } finally {
      setLoading(false);
    }
  }

  async function handleVerify(event) {
    event.preventDefault();
    setLoading(true);
    setError("");
    try {
      const data = await verifySignupCode(accountRef, code);
      if (!data?.terms_required) {
        // A backend without the terms step has already confirmed the account.
        onConfirmed?.();
        return;
      }
      const text = await fetchTerms();
      setTerms(text);
      setTermsToken(data.terms_token);
      setTermsError("");
      setTermsOpen(true);
    } catch (verifyError) {
      setError(verifyError.message || "That code didn't work. Check it or ask for a new one.");
      startOverIf(verifyError);
    } finally {
      setLoading(false);
    }
  }

  async function handleAcceptTerms() {
    setAccepting(true);
    setTermsError("");
    try {
      await acceptTerms(termsToken, terms?.version);
      setTermsOpen(false);
      onConfirmed?.();
    } catch (acceptError) {
      if (acceptError.code === "terms_changed") {
        // The text was updated while the dialog was open: show the new one.
        try {
          setTerms(await fetchTerms());
          setTermsError("The Terms & Agreements were updated. Please read them again.");
        } catch (fetchError) {
          setTermsError(fetchError.message);
        }
      } else if (acceptError.code === "terms_expired") {
        setTermsOpen(false);
        setCode("");
        setError("That took too long. Enter your code again.");
      } else {
        setTermsError(acceptError.message || "We couldn't finish creating your account. Try again.");
      }
    } finally {
      setAccepting(false);
    }
  }

  // Cancelling accepts nothing: the code stays typed and the account waits.
  function handleCancelTerms() {
    setTermsOpen(false);
    setError("You need to accept the Terms & Agreements to finish creating your account.");
  }

  return (
    <div className="app-shell">
      <main>
        <header className="home-landing-header">
          <span className="home-landing-brand">
            Gawa<span>Go</span>
          </span>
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
                <p className="hero-kicker mb-2">
                  <span className="eyebrow-dot"></span> Almost done
                </p>
                <h1 className="display-5 fw-bold mb-3 hero-title">
                  Confirm your
                  <br />
                  account.
                </h1>
                <p className="lead hero-subtitle mb-4">
                  This keeps your notices and password resets going to an email and number you own.
                </p>
              </div>
              <aside className="home-login-card" aria-label="Confirm account panel">
                {stage === "find" && (
                  <form onSubmit={handleFind}>
                    <div className="home-login-form-head">
                      <div>
                        <h2>Find your account</h2>
                        <p>Enter the email or username you signed up with.</p>
                      </div>
                    </div>
                    {error && (
                      <div className="home-login-error" role="alert">
                        {error}
                      </div>
                    )}
                    <div className="mb-3">
                      <label className="form-label" htmlFor="signup-code-identifier">
                        Email or username
                      </label>
                      <input
                        id="signup-code-identifier"
                        type="text"
                        autoComplete="username"
                        className="form-control"
                        value={identifier}
                        onChange={(event) => setIdentifier(event.target.value)}
                        required
                      />
                    </div>
                    <button
                      className="btn btn-primary w-100 home-login-submit"
                      type="submit"
                      disabled={loading || !identifier.trim()}
                    >
                      {loading ? "Looking..." : "Continue"}
                    </button>
                  </form>
                )}

                {stage === "account" && (
                  <form onSubmit={handleChooseAccount}>
                    <div className="home-login-form-head">
                      <div>
                        <h2>Which account?</h2>
                        <p>More than one account is waiting for a code. Pick the one to confirm first.</p>
                      </div>
                    </div>
                    {error && (
                      <div className="home-login-error" role="alert">
                        {error}
                      </div>
                    )}
                    <div className="mb-3">
                      <OtpAccountPicker accounts={accounts} value={pickedRef} onChange={setPickedRef} name="signup-account" />
                    </div>
                    <button className="btn btn-primary w-100 home-login-submit" type="submit" disabled={!pickedRef}>
                      Continue
                    </button>
                  </form>
                )}

                {stage === "channel" && (
                  <form
                    onSubmit={(event) => {
                      event.preventDefault();
                      handleSend(channel);
                    }}
                  >
                    <div className="home-login-form-head">
                      <div>
                        <h2>Where should we send your code?</h2>
                        <p>Pick one. We only use the email and number you signed up with.</p>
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
                            value={channel}
                            onChange={setChannel}
                            disabled={loading}
                            name="signup-channel"
                          />
                        </div>
                        <button
                          className="btn btn-primary w-100 home-login-submit"
                          type="submit"
                          disabled={loading || !channel}
                        >
                          {loading ? "Sending..." : "Send Code"}
                        </button>
                      </>
                    )}
                  </form>
                )}

                {stage === "verify" && (
                  <form onSubmit={handleVerify}>
                    <div className="home-login-form-head">
                      <div>
                        <h2>Enter the {CODE_LENGTH}-digit code</h2>
                        <p>
                          {sentTo
                            ? `We ${channel === "sms" ? "texted" : "emailed"} it to ${sentTo}.`
                            : "We sent it the way you picked."}
                          {expiresIn ? ` It expires in ${Math.round(expiresIn / 60)} minutes.` : ""}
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
                        id="signup-code"
                        length={CODE_LENGTH}
                        name="code"
                        value={code}
                        onChange={(event) => setCode(event.target.value)}
                        disabled={loading}
                      />
                    </div>
                    <button
                      className="btn btn-primary w-100 home-login-submit"
                      type="submit"
                      disabled={loading || code.length !== CODE_LENGTH}
                    >
                      {loading ? "Checking..." : "Confirm Account"}
                    </button>
                    <OtpResendControls
                      options={options}
                      channel={channel}
                      resendAt={resendAt}
                      loading={loading}
                      onSend={handleSend}
                    />
                  </form>
                )}
              </aside>
            </div>
          </div>
        </section>
      </main>
      <TermsAgreementDialog
        isOpen={termsOpen}
        terms={terms}
        busy={accepting}
        error={termsError}
        onAccept={handleAcceptTerms}
        onCancel={handleCancelTerms}
      />
    </div>
  );
}
