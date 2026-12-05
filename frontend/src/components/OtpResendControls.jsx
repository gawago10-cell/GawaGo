import React from "react";
import { formatClock, useCountdown } from "../hooks/useCountdown";

/**
 * Under the code boxes: "Didn't get a code? Resend in 0:30", which becomes a
 * "Resend code" button (same channel) when the wait is over, and, when the
 * account has another way to get a code, "Send to email instead" / "Send by
 * text message instead". Both wait out the backend's cooldown.
 */
export default function OtpResendControls({ options = [], channel, resendAt = 0, loading = false, onSend }) {
  const secondsLeft = useCountdown(resendAt);
  const other = options.find((option) => option.channel !== channel);
  const blocked = loading || secondsLeft > 0;

  return (
    <div className="otp-resend text-center mt-3">
      <div className="otp-resend-line">
        {secondsLeft > 0 ? (
          <span className="otp-resend-wait">Didn't get a code? Resend in {formatClock(secondsLeft)}</span>
        ) : (
          <>
            <span className="otp-resend-wait">Didn't get a code? </span>
            <button
              type="button"
              className="btn btn-link btn-sm text-decoration-none p-0 align-baseline"
              onClick={() => onSend(channel)}
              disabled={blocked}
            >
              Resend code
            </button>
          </>
        )}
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
