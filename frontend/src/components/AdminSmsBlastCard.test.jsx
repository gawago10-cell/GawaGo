import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";

vi.mock("../services/backendDataService", () => ({
  createSmsBlast: vi.fn(),
  fetchSmsBlast: vi.fn(),
  fetchSmsBlastLimits: vi.fn(),
  fetchSmsBlastRecipientPage: vi.fn(),
  fetchSmsBlastRecipients: vi.fn(),
  fetchSmsBlasts: vi.fn(),
  retrySmsBlast: vi.fn(),
}));

import {
  createSmsBlast,
  fetchSmsBlast,
  fetchSmsBlastLimits,
  fetchSmsBlastRecipientPage,
  fetchSmsBlastRecipients,
  fetchSmsBlasts,
  retrySmsBlast,
} from "../services/backendDataService";
import AdminSmsBlastCard, { renderPreview, segmentCount } from "./AdminSmsBlastCard";

const PEOPLE = [
  { id: 1, name: "Maria Santos", first_name: "Maria", phone: "0994 727 6312", role: "worker", role_label: "Worker", verified: true },
  { id: 2, name: "Jun Dela Cruz", first_name: "Jun", phone: "0917 220 4481", role: "household", role_label: "Household", verified: true },
  { id: 3, name: "Ana Reyes", first_name: "Ana", phone: "0928 331 0095", role: "worker", role_label: "Worker", verified: false },
];
const BLAST = {
  id: 7,
  created_at: "2026-12-05T13:40:00Z",
  created_by_username: "root",
  message: "Hi {name}, may bagong update sa GawaGo.",
  total: 3,
  sent: 2,
  failed: 1,
  pending: 0,
  status: "done_with_failures",
};

function setUp({ enabled = true, blasts = [BLAST] } = {}) {
  fetchSmsBlastLimits.mockResolvedValue({ enabled, segment_length: 160, max_length: 300 });
  fetchSmsBlastRecipients.mockResolvedValue(PEOPLE);
  fetchSmsBlasts.mockResolvedValue({ results: blasts, next: null, count: blasts.length });
  return render(<AdminSmsBlastCard />);
}

async function loaded() {
  await screen.findByText("Maria Santos");
}

describe("renderPreview and segments", () => {
  it("fills {name} with the first name and collapses spaces like the backend", () => {
    expect(renderPreview("Hi {name},   may  update", PEOPLE[0])).toBe("Hi Maria, may update");
    expect(renderPreview("Hi {name}", null)).toBe("Hi Name");
  });

  it("counts 160 characters to a text", () => {
    expect([0, 1, 160, 161, 320].map((n) => segmentCount(n, 160))).toEqual([0, 1, 1, 2, 2]);
  });
});

describe("Text blast card", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.spyOn(window, "confirm").mockReturnValue(true);
  });

  it("lists who can be texted with number, role and verified status, and none ticked", async () => {
    setUp();
    await loaded();
    expect(screen.getByText("0994 727 6312 · Worker")).toBeTruthy();
    expect(screen.getAllByText("Verified").length).toBeGreaterThan(0);
    expect(screen.getByText("Pending")).toBeTruthy();
    expect(screen.getByText("0 selected")).toBeTruthy();
    expect(screen.getByText("0 recipients")).toBeTruthy();
  });

  it("lists accounts that can't be texted too, greyed out with the reason", async () => {
    fetchSmsBlastLimits.mockResolvedValue({ enabled: true, segment_length: 160, max_length: 300 });
    fetchSmsBlasts.mockResolvedValue({ results: [], next: null, count: 0 });
    fetchSmsBlastRecipients.mockResolvedValue([
      ...PEOPLE,
      { id: 9, name: "Demo Household", first_name: "Demo", phone: "", role: "household", role_label: "Household", verified: true, blocked: "demo", blocked_label: "Demo account, never texted" },
      { id: 10, name: "Sam Twin", first_name: "Sam", phone: "0994 727 6312", role: "household", role_label: "Household", verified: true, blocked: "same_number", blocked_label: "Same number as Maria Santos" },
    ]);
    render(<AdminSmsBlastCard />);
    await loaded();
    expect(screen.getByText("Demo Household")).toBeTruthy();
    expect(screen.getByText("Demo account, never texted")).toBeTruthy();
    expect(screen.getByText("Same number as Maria Santos")).toBeTruthy();
    const demoBox = screen.getByRole("checkbox", { name: /Demo Household/ });
    expect(demoBox.disabled).toBe(true);
    expect(screen.getByRole("checkbox", { name: /^Maria Santos/ }).disabled).toBe(false);
    // Select-all ticks only the people who can be texted.
    fireEvent.click(screen.getByLabelText("Select all shown"));
    expect(screen.getByText("3 selected")).toBeTruthy();
    expect(demoBox.checked).toBe(false);
    expect(screen.getByText("3 recipients · 2 listed can't be texted (demo, suspended, no usable number or a shared number)")).toBeTruthy();
  });

  it("filters with the chips and the search box through the backend", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByRole("button", { name: "Workers" }));
    await waitFor(() => expect(fetchSmsBlastRecipients).toHaveBeenLastCalledWith({ role: "worker", verified: "", query: "" }));
    fireEvent.click(screen.getByRole("button", { name: "Unverified" }));
    await waitFor(() =>
      expect(fetchSmsBlastRecipients).toHaveBeenLastCalledWith({ role: "worker", verified: "false", query: "" }),
    );
    // Clicking the active verification chip again drops it.
    fireEvent.click(screen.getByRole("button", { name: "Unverified" }));
    await waitFor(() => expect(fetchSmsBlastRecipients).toHaveBeenLastCalledWith({ role: "worker", verified: "", query: "" }));
    fireEvent.change(screen.getByLabelText("Search name or number"), { target: { value: "maria" } });
    await waitFor(() =>
      expect(fetchSmsBlastRecipients).toHaveBeenLastCalledWith({ role: "worker", verified: "", query: "maria" }),
    );
  });

  it("selects all shown, counts them, and previews for the first selected person", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByLabelText("Select all shown"));
    expect(screen.getByText("3 selected")).toBeTruthy();
    expect(screen.getByText("3 recipients")).toBeTruthy();

    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "Hi {name}, may bagong update." } });
    expect(screen.getByText("3. Preview (Maria)")).toBeTruthy();
    expect(screen.getByLabelText("Message preview").textContent).toBe("Hi Maria, may bagong update.");
    expect(screen.getByText("Use {name} to personalize")).toBeTruthy();
    expect(screen.getByText("28 / 160")).toBeTruthy();

    // Unticking one person changes the count, not the rest.
    fireEvent.click(screen.getByRole("checkbox", { name: /Jun Dela Cruz/ }));
    expect(screen.getByText("2 selected")).toBeTruthy();
    // Select-all tops the selection up when only some are ticked, and clears it when all are.
    fireEvent.click(screen.getByLabelText("Select all shown"));
    expect(screen.getByText("3 selected")).toBeTruthy();
    fireEvent.click(screen.getByLabelText("Select all shown"));
    expect(screen.getByText("0 selected")).toBeTruthy();
  });

  it("says how many texts a long message becomes", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Santos/ }));
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "x".repeat(170) } });
    expect(screen.getByText("170 / 320 · 2 texts each")).toBeTruthy();
  });

  it("shows inline errors for no recipients and an empty message, and sends nothing", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));
    expect(await screen.findByText("Choose at least one person to text.")).toBeTruthy();
    expect(screen.getByText("Type the message to send.")).toBeTruthy();
    expect(window.confirm).not.toHaveBeenCalled();
    expect(createSmsBlast).not.toHaveBeenCalled();
  });

  it("refuses a message over the limit once the name is filled in", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Santos/ }));
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "x".repeat(301) } });
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));
    expect(await screen.findByText(/The limit is 300/)).toBeTruthy();
    expect(createSmsBlast).not.toHaveBeenCalled();
  });

  it("asks 'Send to N users?' first, and does nothing when it is declined", async () => {
    setUp();
    await loaded();
    fireEvent.click(screen.getByLabelText("Select all shown"));
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "Hello {name}" } });
    window.confirm.mockReturnValueOnce(false);
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));
    await waitFor(() => expect(window.confirm).toHaveBeenCalled());
    expect(window.confirm.mock.calls[0][0]).toContain("Send to 3 users?");
    expect(createSmsBlast).not.toHaveBeenCalled();
    expect(screen.getByText("3 selected")).toBeTruthy();
  });

  it("sends the ticked ids and the message once confirmed, then clears the form and refreshes the history", async () => {
    setUp();
    createSmsBlast.mockResolvedValue({ ...BLAST, id: 8, total: 2, sent: 0, failed: 0, pending: 2, skipped: 0 });
    await loaded();
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Santos/ }));
    fireEvent.click(screen.getByRole("checkbox", { name: /Ana Reyes/ }));
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "  Hello {name}  " } });
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));

    await waitFor(() => expect(createSmsBlast).toHaveBeenCalledWith({ message: "Hello {name}", recipientIds: [1, 3] }));
    expect(await screen.findByText(/Text blast started for 2 people/)).toBeTruthy();
    expect(screen.getByLabelText("Message").value).toBe("");
    expect(screen.getByText("0 selected")).toBeTruthy();
    expect(fetchSmsBlasts.mock.calls.length).toBeGreaterThan(1);
  });

  it("counts and sends one text per number when two ticked people share it", async () => {
    setUp();
    // Maria (worker) and a household on the same number, ticked under different filters.
    fetchSmsBlastRecipients.mockResolvedValueOnce(PEOPLE).mockResolvedValue([
      { id: 5, name: "Maria Home", first_name: "Maria", phone: "0994 727 6312", role: "household", role_label: "Household", verified: true },
    ]);
    createSmsBlast.mockResolvedValue({ ...BLAST, id: 9, total: 1, sent: 0, failed: 0, pending: 1, skipped: 0 });
    await loaded();
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Santos/ }));
    fireEvent.click(screen.getByRole("button", { name: "Households" }));
    await screen.findByText("Maria Home");
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Home/ }));
    // Two ticks, one number: one recipient.
    expect(screen.getByText("1 selected")).toBeTruthy();
    expect(screen.getByText("1 recipient")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "Hello" } });
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));
    await waitFor(() => expect(createSmsBlast).toHaveBeenCalledWith({ message: "Hello", recipientIds: [1] }));
  });

  it("shows the backend's refusal and keeps what was typed", async () => {
    setUp();
    createSmsBlast.mockRejectedValue(new Error("SMS isn't set up yet."));
    await loaded();
    fireEvent.click(screen.getByRole("checkbox", { name: /Maria Santos/ }));
    fireEvent.change(screen.getByLabelText("Message"), { target: { value: "Hello" } });
    fireEvent.click(screen.getByRole("button", { name: "Send text blast" }));
    expect(await screen.findByText("SMS isn't set up yet.")).toBeTruthy();
    expect(screen.getByLabelText("Message").value).toBe("Hello");
  });

  it("disables sending while SMS is off", async () => {
    setUp({ enabled: false });
    await loaded();
    expect(screen.getByText("SMS not set up")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Send text blast" }).disabled).toBe(true);
  });

  it("shows the history with date, message, total, sent and failed, and each recipient's status on click", async () => {
    setUp();
    fetchSmsBlast.mockResolvedValue(BLAST);
    fetchSmsBlastRecipientPage.mockResolvedValue({
      results: [
        { id: 1, name: "Maria Santos", phone: "0994 727 6312", status: "sent", status_label: "Sent", error: "" },
        { id: 2, name: "Jun Dela Cruz", phone: "0917 220 4481", status: "failed", status_label: "Failed", error: "The SMS gateway couldn't be reached." },
      ],
      next: null,
    });
    await loaded();
    const table = await screen.findByRole("table");
    expect(within(table).getByText(/Hi \{name\}, may bagong update/)).toBeTruthy();
    const cells = within(table).getAllByRole("cell").map((cell) => cell.textContent);
    expect(cells).toEqual(expect.arrayContaining(["3", "2", "1"]));

    fireEvent.click(within(table).getByRole("button", { name: /Dec 5/ }));
    expect(await screen.findByText("The SMS gateway couldn't be reached.")).toBeTruthy();
    // The column heading and the recipient's badge both say Failed.
    expect(screen.getAllByText("Failed")).toHaveLength(2);
    expect(fetchSmsBlastRecipientPage).toHaveBeenCalledWith(7, 1);
  });

  it("retries only the failed texts", async () => {
    setUp();
    fetchSmsBlast.mockResolvedValue(BLAST);
    fetchSmsBlastRecipientPage.mockResolvedValue({ results: [], next: null });
    retrySmsBlast.mockResolvedValue({ ...BLAST, failed: 0, sent: 3, retried: 1 });
    await loaded();
    fireEvent.click(await screen.findByRole("button", { name: /Dec 5/ }));
    fireEvent.click(await screen.findByRole("button", { name: "Retry 1 failed" }));
    await waitFor(() => expect(retrySmsBlast).toHaveBeenCalledWith(7));
  });

  it("says plainly when nothing has been sent yet", async () => {
    setUp({ blasts: [] });
    await loaded();
    expect(await screen.findByText("No text blasts yet.")).toBeTruthy();
  });
});
