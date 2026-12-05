import { useEffect, useState } from "react";

/**
 * Whole seconds left until `untilMs` (a Date.now() timestamp), counting down
 * once a second and staying at 0 after it. Used for the wait between one-time
 * codes; the backend enforces the real wait, this only shows it.
 */
export function useCountdown(untilMs) {
  const [, setTick] = useState(0);
  const remaining = untilMs ? Math.max(0, Math.ceil((untilMs - Date.now()) / 1000)) : 0;
  const running = remaining > 0;

  useEffect(() => {
    if (!running) {
      return undefined;
    }
    const timer = setInterval(() => setTick((tick) => tick + 1), 1000);
    return () => clearInterval(timer);
  }, [running, untilMs]);

  return remaining;
}

/** 75 -> "1:15", 300 -> "5:00", 0 -> "0:00": the form the code timers use. */
export function formatClock(totalSeconds) {
  const seconds = Math.max(0, Math.floor(Number(totalSeconds) || 0));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
}
