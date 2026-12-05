import React, { useEffect } from "react";
import { checkEmailRoles } from "../services/backendDataService";

const LOOKS_LIKE_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function keyOf(email) {
  return String(email || "").trim().toLowerCase();
}

/**
 * True when this sign-up form's role can't be created with the email typed:
 * the email already has an account of that role (or can take none). Only
 * trusted while `status` was fetched for this very email.
 */
export function isRoleBlocked(status, email, role) {
  if (!status || status.email !== keyOf(email) || !Array.isArray(status.available)) {
    return false;
  }
  return !status.available.includes(role);
}

/**
 * Under the sign-up email field: once the email looks complete, asks the
 * backend which roles it already has and says so ("This email already has a
 * Worker account. You can still create 1 Household account."). One email
 * can hold one Worker and one Household account, so only the same role again
 * is refused; the submit button reads the same status through
 * isRoleBlocked(). The server still enforces it either way.
 */
export default function RegisterEmailNote({ email, role, status, onStatus }) {
  const key = keyOf(email);

  useEffect(() => {
    if (!LOOKS_LIKE_EMAIL.test(key)) {
      return undefined;
    }
    let active = true;
    const timer = setTimeout(async () => {
      const data = await checkEmailRoles(key);
      if (active && data) {
        onStatus?.({ email: key, taken: data.taken || [], available: data.available || [], message: data.message || "" });
      }
    }, 400);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  }, [key]);

  if (!status || status.email !== key || !status.message) {
    return null;
  }
  const blocked = isRoleBlocked(status, email, role);
  return (
    <div
      className={`small mt-1 ${blocked ? "text-danger" : "text-muted"}`}
      id="register-email-note"
      role={blocked ? "alert" : "status"}
    >
      {status.message}
    </div>
  );
}
