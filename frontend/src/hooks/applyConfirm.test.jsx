import { renderHook } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { useGawaGoActions } from "./useGawaGoActions";

// Applying tells the household at once, so it asks first (as the app does).
// Without <AppDialogHost /> the confirm falls back to window.confirm.
function setup() {
  const apiRequest = vi.fn(async () => ({ ok: true }));
  const setView = vi.fn();
  const { result } = renderHook(() =>
    useGawaGoActions({
      apiRequest,
      currentWorker: { id: 7, username: "cora", firstName: "Cora", lastName: "Santos" },
      postedJobs: [{ id: 5, jobTitle: "Weekend cleaning", serviceType: "Cleaning", canApply: true, applications: [] }],
      readResponseData: async () => ({ id: 1 }),
      getApiErrorMessage: (_data, fallback) => fallback,
      getDisplayName: (first, last) => `${first} ${last}`,
      refreshJobsFromBackend: vi.fn(async () => {}),
      refreshNotificationsFromBackend: vi.fn(async () => {}),
      setPostedJobs: vi.fn(),
      setView,
    }),
  );
  return { apply: result.current.handleApplyToJob, apiRequest, setView };
}

describe("applying to a job", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("asks first and sends nothing when the worker backs out", async () => {
    const confirmSpy = vi.spyOn(window, "confirm").mockReturnValue(false);
    const { apply, apiRequest } = setup();

    await apply(5);

    expect(confirmSpy).toHaveBeenCalledWith("Apply to Weekend cleaning?\n\nThe household will be notified.");
    expect(apiRequest).not.toHaveBeenCalled();
  });

  it("applies once the worker confirms", async () => {
    vi.spyOn(window, "confirm").mockReturnValue(true);
    vi.spyOn(window, "alert").mockImplementation(() => {});
    const { apply, apiRequest, setView } = setup();

    await apply(5);

    expect(apiRequest).toHaveBeenCalledWith("jobs/5/apply/", expect.objectContaining({ method: "POST" }));
    expect(setView).toHaveBeenCalledWith("worker-applications");
  });
});
