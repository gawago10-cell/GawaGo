import { useEffect, useState } from "react";
import { fetchSmsEnabled } from "../services/backendDataService";

/**
 * Whether sign-up and reset codes also go by text right now. False until the
 * backend says otherwise, and on any error, so the sign-up and reset screens
 * only say "and by text" while SMS is actually on.
 */
export function useSmsEnabled() {
  const [enabled, setEnabled] = useState(false);

  useEffect(() => {
    let active = true;
    fetchSmsEnabled()
      .then((on) => {
        if (active) setEnabled(on === true);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, []);

  return enabled;
}
