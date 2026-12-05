import React from "react";
import { useCountdown } from "../hooks/useCountdown";

/**
 * Under the code boxes: "Resend code" (the same channel) and, when the account
 * has another way to get a code, "Send to email instead" / "Send by text
 * message instead". Both wait out the backend's cooldown, shown as a count.
 */
export default function OtpResendControls({ options = [], channel, resendAt = 0, loading = false, onSend }) {
  const secondsLeft = useCountdown(resendAt);
  const other = options.find((option) => option.channel !== channel);
  const blocked = loading || secondsLeft > 0;

  return (
    <div className="otp-resend text-center mt-3">
      <div>
        <button
          type="button"
          className="btn btn-link btn-sm text-decoration-none p-0"
          onClick={() => onSend(channel)}
          disabled={blocked}
        >
          {secondsLeft > 0 ? `Resend code in ${secondsLeft}s` : "Resend code"}
        </button>
      </div>
      {other && (
        <div className="mt-2">
          <button
            type="button"
            className="btn btn-link btn-sm text-decoration-none p-0"
            onClick={() => onSend(other.channel)}
            disabled={blocked}
          >
            {other.channel === "email" ? "Send to email instead" : "Send by text message instead"}
          </button>
        </div>
      )}
    </div>
  );
}
