import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, waitFor } from "@testing-library/react";

import App from "./App";

// One email, a Worker and a Household account, the same password on both: the
// login asks which one instead of guessing, and sends the pick back as `role`.

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

const CHOICES = {
  detail: "This email has a Worker and a Household account. Which one do you want to sign in to?",
  code: "choose_account",
  accounts: [
    { role: "worker", role_label: "Worker", username: "jojo_worker" },
    { role: "household", role_label: "Household", username: "jojo_home" },
  ],
};

async function openLoginPanel() {
  render(<App />);
  const signIn = await waitFor(() => {
    const button = document.querySelector(".home-landing-signin");
    expect(button).toBeTruthy();
    return button;
  });
  fireEvent.click(signIn);
  await waitFor(() => expect(document.querySelector("#home-login-username")).toBeTruthy());
}

describe("login with an email shared by two accounts", () => {
  afterEach(() => vi.restoreAllMocks());

  it("asks which account, then signs in with the one picked", async () => {
    const bodies = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, options) => {
      if (String(url).includes("/accounts/login/")) {
        const body = JSON.parse(options.body);
        bodies.push(body);
        if (!body.role) {
          return jsonResponse(CHOICES, 400);
        }
        return jsonResponse({ detail: "Wrong password." }, 400);
      }
      return jsonResponse([]);
    });
    await openLoginPanel();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "jojo@gmail.com" } });
    fireEvent.change(document.querySelector("#home-login-password"), { target: { value: "same-pass-123" } });
    fireEvent.click(document.querySelector(".home-login-submit"));

    const picker = await waitFor(() => {
      const node = document.querySelector("[aria-label='Which account?']");
      expect(node).toBeTruthy();
      return node;
    });
    expect(picker.textContent).toContain("@jojo_worker");
    expect(picker.textContent).toContain("@jojo_home");
    expect(document.querySelector(".home-login-error").textContent).toContain("Which one do you want to sign in to?");
    // A question, not a failure: only the first request was made.
    expect(bodies).toEqual([{ username: "jojo@gmail.com", password: "same-pass-123" }]);

    fireEvent.click(Array.from(picker.querySelectorAll("button")).find((b) => b.textContent.includes("@jojo_home")));
    await waitFor(() => expect(bodies).toHaveLength(2));
    expect(bodies[1]).toEqual({ username: "jojo@gmail.com", password: "same-pass-123", role: "household" });
  });

  it("withdraws the question when the credentials are edited", async () => {
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url) =>
      String(url).includes("/accounts/login/") ? jsonResponse(CHOICES, 400) : jsonResponse([]),
    );
    await openLoginPanel();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "jojo@gmail.com" } });
    fireEvent.change(document.querySelector("#home-login-password"), { target: { value: "same-pass-123" } });
    fireEvent.click(document.querySelector(".home-login-submit"));
    await waitFor(() => expect(document.querySelector("[aria-label='Which account?']")).toBeTruthy());

    fireEvent.change(document.querySelector("#home-login-password"), { target: { value: "other" } });
    expect(document.querySelector("[aria-label='Which account?']")).toBeNull();
  });
});
