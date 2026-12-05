import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, waitFor } from "@testing-library/react";

import App from "./App";

// "Forgot your password?" on the login screen takes what was already typed
// there: no second typing. Two accounts on the email go to "Which account?",
// one goes straight to "Send the code to".

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

const EMAIL = { channel: "email", label: "Email", masked: "jo***@gmail.com" };
const WORKER = { account_ref: "ref-w", label: "Worker", role: "worker", display_name: "Jo Worker", username: "jojo_worker", options: [EMAIL] };
const HOUSEHOLD = { account_ref: "ref-h", label: "Household", role: "household", display_name: "Jo Home", username: "jojo_home", options: [EMAIL] };

async function openLogin() {
  render(<App />);
  const signIn = await waitFor(() => {
    const button = document.querySelector(".home-landing-signin");
    expect(button).toBeTruthy();
    return button;
  });
  fireEvent.click(signIn);
  await waitFor(() => expect(document.querySelector("#home-login-username")).toBeTruthy());
}

function forgotButton() {
  return Array.from(document.querySelectorAll("button")).find((b) => b.textContent.includes("Forgot your password?"));
}

function mockBackend(lookupBody) {
  const lookups = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (url, options) => {
    if (String(url).includes("/forgot-password/lookup/")) {
      lookups.push(JSON.parse(options.body));
      return jsonResponse(lookupBody);
    }
    return jsonResponse([]);
  });
  return lookups;
}

describe("Forgot your password? from the login screen", () => {
  afterEach(() => vi.restoreAllMocks());

  it("goes straight to 'Which account?' for an email with two accounts", async () => {
    const lookups = mockBackend({
      accounts: [HOUSEHOLD, WORKER],
      heading: "2 accounts use jo***@gmail.com. Pick the one you want to reset.",
    });
    await openLogin();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "jojo@gmail.com" } });
    fireEvent.click(forgotButton());

    await waitFor(() => expect(document.body.textContent).toContain("Which account?"));
    // The email typed on the login screen was used; the person typed it once.
    expect(lookups).toEqual([{ identifier: "jojo@gmail.com" }]);
    expect(document.querySelector("#reset-email")).toBeNull();
    expect(document.body.textContent).toContain("@jojo_worker");
    expect(document.body.textContent).toContain("@jojo_home");
  });

  it("goes straight to 'Send the code to' when only one account matches", async () => {
    const lookups = mockBackend({ accounts: [WORKER] });
    await openLogin();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "jojo_worker" } });
    fireEvent.click(forgotButton());

    await waitFor(() => expect(document.body.textContent).toContain("Send the code to"));
    expect(lookups).toEqual([{ identifier: "jojo_worker" }]);
    expect(document.body.textContent).toContain("Resetting the Worker account");
  });

  it("asks for it as before when nothing was typed on the login screen", async () => {
    const lookups = mockBackend({ accounts: [WORKER] });
    await openLogin();
    fireEvent.click(forgotButton());

    await waitFor(() => expect(document.querySelector("#reset-email")).toBeTruthy());
    expect(document.querySelector("#reset-email").value).toBe("");
    expect(lookups).toEqual([]);
  });

  it("keeps what was typed on the first step when nothing matches, so it can be corrected", async () => {
    mockBackend({ accounts: [], detail: "If an account exists for that, we'll send a code." });
    await openLogin();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "typo@gmial.com" } });
    fireEvent.click(forgotButton());

    await waitFor(() => expect(document.body.textContent).toContain("If an account exists for that"));
    expect(document.querySelector("#reset-email").value).toBe("typo@gmial.com");
  });

  it("'Use a different email' starts blank, not from the login screen's email", async () => {
    mockBackend({ accounts: [HOUSEHOLD, WORKER], heading: "2 accounts use jo***@gmail.com." });
    await openLogin();
    fireEvent.change(document.querySelector("#home-login-username"), { target: { value: "jojo@gmail.com" } });
    fireEvent.click(forgotButton());
    await waitFor(() => expect(document.body.textContent).toContain("Which account?"));

    fireEvent.click(Array.from(document.querySelectorAll("button")).find((b) => b.textContent.includes("Use a different email")));
    await waitFor(() => expect(document.querySelector("#reset-email")).toBeTruthy());
    expect(document.querySelector("#reset-email").value).toBe("");
  });
});
