import React from "react";

/**
 * "Where should we send your code?": one radio card per way the backend says
 * this account can be reached, each showing the masked address or number
 * ("Email  jo***@gmail.com", "Text message  0999****1"). The backend decides
 * which options exist, so an account with no phone simply has no text card.
 */
export default function OtpChannelPicker({ options = [], value, onChange, disabled = false, name = "otp-channel" }) {
  return (
    <div className="otp-channel-picker" role="radiogroup" aria-label="Where should we send your code?">
      {options.map((option) => {
        const id = `${name}-${option.channel}`;
        const selected = value === option.channel;
        return (
          <label key={option.channel} htmlFor={id} className={`otp-channel-card${selected ? " is-selected" : ""}`}>
            <input
              id={id}
              type="radio"
              name={name}
              value={option.channel}
              checked={selected}
              disabled={disabled}
              onChange={() => onChange?.(option.channel)}
            />
            <span className="otp-channel-text">
              <span className="otp-channel-label">{option.label}</span>
              <span className="otp-channel-masked">{option.masked}</span>
            </span>
          </label>
        );
      })}
    </div>
  );
}
