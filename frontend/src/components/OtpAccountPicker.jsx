import React from "react";

/**
 * "Which account?": one radio card per account the lookup found, each with
 * its display name, @username and a Worker / Household badge. The masked
 * email or number is in the heading the backend sends, never a whole one.
 */
export default function OtpAccountPicker({ accounts = [], value, onChange, disabled = false, name = "reset-account" }) {
  return (
    <div className="otp-channel-picker" role="radiogroup" aria-label="Which account?">
      {accounts.map((account) => {
        const id = `${name}-${account.account_ref.slice(-12)}`;
        const selected = value === account.account_ref;
        return (
          <label key={account.account_ref} htmlFor={id} className={`otp-channel-card${selected ? " is-selected" : ""}`}>
            <input
              id={id}
              type="radio"
              name={name}
              value={account.account_ref}
              checked={selected}
              disabled={disabled}
              onChange={() => onChange?.(account.account_ref)}
            />
            <span className="otp-channel-text">
              <span className="otp-channel-label">{account.display_name || account.username}</span>
              <span className="otp-channel-masked">@{account.username}</span>
            </span>
            <span className={`otp-role-badge is-${account.role || "other"}`}>{account.label}</span>
          </label>
        );
      })}
    </div>
  );
}
