import React, { useEffect, useRef, useState } from "react";

/**
 * The Terms & Agreements shown after the sign-up code, before the account is
 * confirmed. The text comes from the backend (`GET accounts/terms/`), so web
 * and app always read the same words. "Accept & Create Account" stays off
 * until the box under the text is ticked; closing or cancelling accepts
 * nothing and the account keeps waiting.
 *
 * `terms` is `{ title, agreement_label, sections: [{ heading, paragraphs?, bullets? }] }`.
 */
export default function TermsAgreementDialog({ isOpen, terms, busy = false, error = "", onAccept, onCancel }) {
  const [agreed, setAgreed] = useState(false);
  const checkboxRef = useRef(null);

  // A fresh read each time it opens (or the text changes under the person).
  useEffect(() => {
    if (isOpen) {
      setAgreed(false);
    }
  }, [isOpen, terms?.version]);

  useEffect(() => {
    if (!isOpen) {
      return undefined;
    }
    const onKey = (event) => {
      if (event.key === "Escape" && !busy) {
        onCancel?.();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [isOpen, busy, onCancel]);

  if (!isOpen || !terms) {
    return null;
  }

  const label = terms.agreement_label || "I have read and agree to the Terms and Agreements";
  const close = () => {
    if (!busy) {
      onCancel?.();
    }
  };

  return (
    <div className="gg-modal-backdrop terms-dialog-backdrop" role="presentation" onClick={close}>
      <div
        className="gg-modal-panel terms-dialog-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby="terms-dialog-title"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="terms-dialog-head">
          <h2 id="terms-dialog-title">{terms.title || "Terms & Agreements"}</h2>
          <button type="button" className="terms-dialog-close" aria-label="Close" onClick={close} disabled={busy}>
            &times;
          </button>
        </div>
        <div className="terms-dialog-body" tabIndex={0}>
          {(terms.sections || []).map((section) => (
            <section key={section.heading} className="terms-section">
              <h3>{section.heading}</h3>
              {(section.paragraphs || []).map((paragraph) => (
                <p key={paragraph}>{paragraph}</p>
              ))}
              {section.bullets?.length > 0 && (
                <ul>
                  {section.bullets.map((bullet) => (
                    <li key={bullet}>{bullet}</li>
                  ))}
                </ul>
              )}
            </section>
          ))}
          <hr />
          <label className="terms-agree" htmlFor="terms-agree-checkbox">
            <input
              id="terms-agree-checkbox"
              ref={checkboxRef}
              type="checkbox"
              checked={agreed}
              onChange={(event) => setAgreed(event.target.checked)}
              disabled={busy}
            />
            <span>{label}</span>
          </label>
          {error && (
            <div className="home-login-error mt-2" role="alert">
              {error}
            </div>
          )}
        </div>
        <div className="terms-dialog-foot">
          <button type="button" className="terms-btn terms-btn-cancel" onClick={close} disabled={busy}>
            Cancel
          </button>
          <button
            type="button"
            className="terms-btn terms-btn-accept"
            onClick={() => onAccept?.()}
            disabled={!agreed || busy}
          >
            {busy ? "Creating..." : "Accept & Create Account"}
          </button>
        </div>
      </div>
    </div>
  );
}
