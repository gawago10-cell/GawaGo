import { afterEach, describe, expect, it, vi } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";

import { setAuthToken } from "../api/apiClient";
import { fetchSmsEnabled } from "../services/backendDataService";
import { useSmsEnabled } from "./useSmsEnabled";

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

describe("whether codes also go by text", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    setAuthToken("");
  });

  it("asks the public status endpoint, without sending a token", async () => {
    setAuthToken("stale-token");
    const fetchSpy = vi.spyOn(globalThis, "fetch").mockResolvedValue(jsonResponse({ enabled: true }));

    expect(await fetchSmsEnabled()).toBe(true);
    const [url, options] = fetchSpy.mock.calls[0];
    expect(String(url)).toMatch(/\/common\/sms-status\/$/);
    expect(options.headers.Authorization).toBeUndefined();
  });

  it("reads off, an error reply or no connection as off", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch");
    fetchSpy.mockResolvedValueOnce(jsonResponse({ enabled: false }));
    expect(await fetchSmsEnabled()).toBe(false);
    fetchSpy.mockResolvedValueOnce(jsonResponse({ detail: "Server error." }, 500));
    expect(await fetchSmsEnabled()).toBe(false);
    fetchSpy.mockRejectedValueOnce(new TypeError("Failed to fetch"));
    expect(await fetchSmsEnabled()).toBe(false);
  });

  it("starts off and turns on once the backend says SMS is on", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(jsonResponse({ enabled: true }));
    const { result } = renderHook(() => useSmsEnabled());
    expect(result.current).toBe(false);
    await waitFor(() => expect(result.current).toBe(true));
  });
});
