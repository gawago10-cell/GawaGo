import { describe, expect, it } from "vitest";

import { isPhilippineMobileNumber } from "./usePasswordReset";
import { resetAccountKey } from "../services/backendDataService";

describe("password reset by email or mobile number", () => {
  it("recognises Philippine mobile numbers in the spellings the backend accepts", () => {
    for (const value of ["09171234567", "9171234567", "+63 917 123 4567", "0917-123-4567"]) {
      expect(isPhilippineMobileNumber(value)).toBe(true);
    }
    for (const value of ["", "12345", "02 8765 4321", "worker@example.com"]) {
      expect(isPhilippineMobileNumber(value)).toBe(false);
    }
  });

  it("sends an email as email and anything else as phone", () => {
    expect(resetAccountKey(" worker@example.com ")).toEqual({ email: "worker@example.com" });
    expect(resetAccountKey("0917 123 4567")).toEqual({ phone: "0917 123 4567" });
  });
});
