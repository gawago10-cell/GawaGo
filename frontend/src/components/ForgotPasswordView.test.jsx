import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

// Whether SMS is on; off unless a test says otherwise.
vi.mock("../hooks/useSmsEnabled", () => ({ useSmsEnabled: vi.fn(() => false) }));

import { useSmsEnabled } from "../hooks/useSmsEnabled";
import ForgotPasswordView from "./ForgotPasswordView";

function renderView(step, overrides = {}) {
  return render(
    <ForgotPasswordView
      form={{ email: "worker@example.com", token: "", newPassword: "", confirmPassword: "" }}
      step={step}
      notice=""
      error=""
      loading={false}
      onChange={vi.fn()}
      onEmailSubmit={vi.fn()}
      onVerifyToken={vi.fn()}
      onResetPassword={vi.fn()}
      onOpenLogin={vi.fn()}
      onOpenForgotPassword={vi.fn()}
      {...overrides}
    />,
  );
}

describe("ForgotPasswordView", () => {
  afterEach(() => {
    useSmsEnabled.mockReturnValue(false);
  });

  it("promises a text only while SMS is on", () => {
    const { unmount } = renderView("email");
    expect(screen.getByText("We will send a reset code to the email on your account.")).toBeTruthy();
    expect(screen.queryByText(/by text/)).toBeNull();
    unmount();

    useSmsEnabled.mockReturnValue(true);
    renderView("email");
    expect(
      screen.getByText("We will send a reset code to your email, and by text when your number is on file."),
    ).toBeTruthy();
  });

  it("reuses the same landing hero shell as the login screen, not a separate card", () => {
    renderView("email");
    // .home-login-card is HomeView's own login panel class -- sharing it
    // (rather than a bespoke password-reset-card) is what keeps this screen
    // visually identical to login/signup instead of a different page.
    expect(document.querySelector(".home-login-card")).toBeTruthy();
    expect(document.querySelector(".hero-section.hero-dark")).toBeTruthy();
    expect(document.querySelector(".home-landing-header")).toBeTruthy();
    expect(document.querySelector(".password-reset-card")).toBeNull();
  });

  it("shows the boxed OTP input on the verify step, sized to the code length", () => {
    renderView("verify");
    expect(screen.getAllByRole("textbox")).toHaveLength(6);
  });

  it("shows new-password fields on the reset step", () => {
    renderView("reset");
    expect(screen.getByLabelText("New Password")).toBeTruthy();
    expect(screen.getByLabelText("Confirm Password")).toBeTruthy();
  });

  it("takes an email or a mobile number", () => {
    renderView("email");
    const input = screen.getByLabelText("Email or mobile number");
    expect(input.getAttribute("type")).toBe("text");
  });

  it("says where the backend sent the code, not where it might have gone", () => {
    renderView("verify", {
      form: { email: "0917 123 4567", token: "", newPassword: "", confirmPassword: "", sentTo: "ma•••@gmail.com" },
    });
    // SMS may be off: the old "We texted it to 0917..." was a guess.
    expect(screen.getByText("We sent it to ma•••@gmail.com.")).toBeTruthy();
    expect(screen.queryByText(/We texted it/)).toBeNull();
  });

  it("names the account after a reset and signs in to it", () => {
    const onOpenLogin = vi.fn();
    renderView("done", {
      form: { email: "m@gmail.com", token: "", newPassword: "", confirmPassword: "", username: "margarette" },
      onOpenLogin,
    });
    expect(screen.getByText("margarette")).toBeTruthy();
    expect(screen.queryByText("Send another code")).toBeNull();
    screen.getByRole("button", { name: "Sign In" }).click();
    expect(onOpenLogin).toHaveBeenCalledWith("margarette");
  });
});
