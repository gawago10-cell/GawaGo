import { renderHook } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { useGawaGoNavigation } from "./useGawaGoNavigation";

describe("opening a worker's My Profile", () => {
  it("keeps the certificates, skills and work samples already loaded", () => {
    const setWorkerProfileForm = vi.fn();
    const setView = vi.fn();
    const { result } = renderHook(() =>
      useGawaGoNavigation({
        currentWorker: { username: "ana", firstName: "Ana", skills: ["Gardening"] },
        setWorkerProfileForm,
        setView,
      }),
    );

    result.current.openWorkerProfile();

    // The sidebar click used to replace the whole form with profile fields
    // only, so an approved certificate vanished from the page until a reload.
    expect(setWorkerProfileForm).toHaveBeenCalledTimes(1);
    const update = setWorkerProfileForm.mock.calls[0][0];
    expect(typeof update).toBe("function");
    const certifications = [{ id: 1, name: "Domestic NC II", verificationStatus: "approved", isVerified: true }];
    const portfolioSkills = [{ id: 4, name: "Gardening" }];
    const workSamples = [{ id: 9, title: "Garden" }];
    const next = update({ certifications, portfolioSkills, workSamples, bio: "old" });
    expect(next.certifications).toBe(certifications);
    expect(next.portfolioSkills).toBe(portfolioSkills);
    expect(next.workSamples).toBe(workSamples);
    expect(next.firstName).toBe("Ana");
    expect(setView).toHaveBeenCalledWith("worker-profile");
  });
});
