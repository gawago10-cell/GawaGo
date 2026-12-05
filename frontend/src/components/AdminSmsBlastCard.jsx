import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  createSmsBlast,
  fetchSmsBlast,
  fetchSmsBlastLimits,
  fetchSmsBlastRecipientPage,
  fetchSmsBlastRecipients,
  fetchSmsBlasts,
  retrySmsBlast,
} from "../services/backendDataService";
import { confirmDialog } from "./AppDialogs";

const NAME_PLACEHOLDER = "{name}";
const ROLE_CHIPS = [
  { key: "", label: "All" },
  { key: "worker", label: "Workers" },
  { key: "household", label: "Households" },
];
const VERIFIED_CHIPS = [
  { key: "true", label: "Verified" },
  { key: "false", label: "Unverified" },
];
// How often the history refreshes while a blast is still going out.
const POLL_MS = 5000;

export function renderPreview(message, recipient) {
  const name = recipient?.first_name || recipient?.name || "";
  return String(message || "")
    .split(NAME_PLACEHOLDER)
    .join(name || "Name")
    .split(/\s+/)
    .filter(Boolean)
    .join(" ");
}

export function segmentCount(length, segmentLength) {
  return length <= 0 ? 0 : Math.ceil(length / segmentLength);
}

function formatWhen(value) {
  if (!value) return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  return date.toLocaleString("en-PH", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
}

function statusClass(status) {
  if (status === "sent") return "text-bg-success";
  if (status === "failed") return "text-bg-danger";
  return "text-bg-secondary";
}

/**
 * Admin Management > Text Messages > Text blast: choose who, write one
 * message ({name} becomes each person's first name), see how it reads, confirm
 * and send. Nothing is sent by this request: the backend queues the blast and
 * sends the texts one at a time, so the history below shows queued, sent and
 * failed as it goes. "Sent" means the SMS Gate phone accepted the text, not
 * that it was delivered.
 */
export default function AdminSmsBlastCard() {
  const [limits, setLimits] = useState(null);
  const [roleFilter, setRoleFilter] = useState("");
  const [verifiedFilter, setVerifiedFilter] = useState("");
  const [search, setSearch] = useState("");
  const [recipients, setRecipients] = useState([]);
  const [loadingRecipients, setLoadingRecipients] = useState(true);
  const [recipientsError, setRecipientsError] = useState("");
  // Everything the superadmin ticked, kept across filter changes: id -> person.
  const [selected, setSelected] = useState({});
  const [message, setMessage] = useState("");
  const [errors, setErrors] = useState({});
  const [sending, setSending] = useState(false);
  const [notice, setNotice] = useState("");
  const [sendError, setSendError] = useState("");

  // The newest page refreshes on its own; older pages are added below it by
  // "Show older blasts" and kept when the newest page refreshes.
  const [firstPage, setFirstPage] = useState({ results: [], hasNext: false });
  const [older, setOlder] = useState({ items: [], next: null, loaded: false });
  const [historyError, setHistoryError] = useState("");
  const [openBlastId, setOpenBlastId] = useState(null);
  const requestId = useRef(0);

  useEffect(() => {
    let active = true;
    fetchSmsBlastLimits()
      .then((data) => active && setLimits(data))
      .catch(() => active && setLimits({ enabled: false, segment_length: 160, max_length: 300, unavailable: true }));
    return () => {
      active = false;
    };
  }, []);

  // The list for the current chips and search; a slow older answer never
  // overwrites a newer one.
  useEffect(() => {
    const mine = ++requestId.current;
    setLoadingRecipients(true);
    const timer = setTimeout(async () => {
      try {
        const list = await fetchSmsBlastRecipients({ role: roleFilter, verified: verifiedFilter, query: search });
        if (mine === requestId.current) {
          setRecipients(list);
          setRecipientsError("");
        }
      } catch (error) {
        if (mine === requestId.current) {
          setRecipients([]);
          setRecipientsError(error.message);
        }
      } finally {
        if (mine === requestId.current) setLoadingRecipients(false);
      }
    }, search ? 300 : 0);
    return () => clearTimeout(timer);
  }, [roleFilter, verifiedFilter, search]);

  const loadHistory = useCallback(async () => {
    try {
      const data = await fetchSmsBlasts(1);
      setFirstPage({ results: data.results || [], hasNext: Boolean(data.next) });
      setHistoryError("");
    } catch (error) {
      setHistoryError(error.message);
    }
  }, []);

  useEffect(() => {
    loadHistory();
  }, [loadHistory]);

  const newestIds = new Set(firstPage.results.map((blast) => blast.id));
  const history = [...firstPage.results, ...older.items.filter((blast) => !newestIds.has(blast.id))];
  const historyNext = older.loaded ? older.next : firstPage.hasNext ? 2 : null;

  const anyPending = history.some((blast) => blast.pending > 0);
  useEffect(() => {
    if (!anyPending) return undefined;
    const timer = setInterval(loadHistory, POLL_MS);
    return () => clearInterval(timer);
  }, [anyPending, loadHistory]);

  async function loadMoreHistory() {
    if (!historyNext) return;
    try {
      const data = await fetchSmsBlasts(historyNext);
      setOlder((prev) => ({
        items: [...prev.items, ...(data.results || [])],
        next: data.next ? historyNext + 1 : null,
        loaded: true,
      }));
    } catch (error) {
      setHistoryError(error.message);
    }
  }

  // One text per number: two ticked people who share a number (ticked under
  // different filters) count, and are sent, once.
  const chosen = useMemo(() => {
    const seen = new Set();
    return Object.values(selected).filter((person) => {
      if (!person.phone) return true;
      if (seen.has(person.phone)) return false;
      seen.add(person.phone);
      return true;
    });
  }, [selected]);
  // Everyone is listed; only those without a `blocked` reason can be ticked.
  const tickable = recipients.filter((person) => !person.blocked);
  const blockedCount = recipients.length - tickable.length;
  const shownSelectedCount = tickable.filter((person) => selected[person.id]).length;
  const allShownSelected = tickable.length > 0 && shownSelectedCount === tickable.length;
  const segmentLength = limits?.segment_length || 160;
  const maxLength = limits?.max_length || 300;
  const previewPerson = chosen[0] || null;
  const previewText = renderPreview(message, previewPerson);
  // The count is of the text as it will be sent, so a long first name counts.
  const length = previewText.length;
  const segments = segmentCount(length, segmentLength);
  const enabled = Boolean(limits?.enabled);

  function toggle(person) {
    setErrors((prev) => ({ ...prev, recipients: "" }));
    setSelected((prev) => {
      const next = { ...prev };
      if (next[person.id]) delete next[person.id];
      else next[person.id] = person;
      return next;
    });
  }

  function toggleAllShown() {
    setErrors((prev) => ({ ...prev, recipients: "" }));
    setSelected((prev) => {
      const next = { ...prev };
      if (allShownSelected) {
        tickable.forEach((person) => delete next[person.id]);
      } else {
        tickable.forEach((person) => {
          next[person.id] = person;
        });
      }
      return next;
    });
  }

  function validate() {
    const found = {};
    if (chosen.length === 0) found.recipients = "Choose at least one person to text.";
    if (!message.trim()) found.message = "Type the message to send.";
    else if (length > maxLength) found.message = `That is ${length} characters once {name} is filled in. The limit is ${maxLength}.`;
    setErrors(found);
    return Object.keys(found).length === 0;
  }

  async function handleSend(event) {
    event.preventDefault();
    setNotice("");
    setSendError("");
    if (!validate()) return;
    const count = chosen.length;
    const ok = await confirmDialog({
      title: `Send to ${count} ${count === 1 ? "user" : "users"}?`,
      message: "Each person gets this text from the SMS Gate phone, one at a time. It can't be recalled once it is sent.",
      confirmLabel: "Send text blast",
    });
    if (!ok) return;
    setSending(true);
    try {
      const blast = await createSmsBlast({ message: message.trim(), recipientIds: chosen.map((person) => person.id) });
      const skipped = blast.skipped ? ` ${blast.skipped} couldn't be texted (suspended since, a demo account, no usable number or a number already chosen) and were left out.` : "";
      setNotice(`Text blast started for ${blast.total} ${blast.total === 1 ? "person" : "people"}. They go out one at a time; watch the history below.${skipped}`);
      setMessage("");
      setSelected({});
      setErrors({});
      await loadHistory();
    } catch (error) {
      setSendError(error.message);
    } finally {
      setSending(false);
    }
  }

  return (
    <>
      <div className="profile-card mt-3 sms-blast-card">
        <div className="profile-card-head d-flex justify-content-between align-items-center gap-3 flex-wrap">
          <span>Text blast</span>
          {limits && !enabled && <span className="badge text-bg-secondary">SMS not set up</span>}
        </div>
        <form className="p-3" onSubmit={handleSend} noValidate>
          <div className="row g-4">
            <div className="col-lg-6">
              <div className="sms-blast-step">1. Recipients</div>
              <div className="d-flex flex-wrap gap-2 mb-2" role="group" aria-label="Who to text">
                {ROLE_CHIPS.map((chip) => (
                  <button
                    key={chip.label}
                    type="button"
                    className={`sms-blast-chip${roleFilter === chip.key ? " is-active" : ""}`}
                    aria-pressed={roleFilter === chip.key}
                    onClick={() => setRoleFilter(chip.key)}
                  >
                    {chip.label}
                  </button>
                ))}
                {VERIFIED_CHIPS.map((chip) => (
                  <button
                    key={chip.label}
                    type="button"
                    className={`sms-blast-chip${verifiedFilter === chip.key ? " is-active" : ""}`}
                    aria-pressed={verifiedFilter === chip.key}
                    onClick={() => setVerifiedFilter(verifiedFilter === chip.key ? "" : chip.key)}
                  >
                    {chip.label}
                  </button>
                ))}
              </div>
              <input
                className="form-control mb-2"
                type="search"
                placeholder="Search name or number"
                aria-label="Search name or number"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
              />
              <div className="d-flex justify-content-between align-items-center small mb-2">
                <label className="d-flex align-items-center gap-2 mb-0">
                  <input
                    type="checkbox"
                    checked={allShownSelected}
                    onChange={toggleAllShown}
                    disabled={tickable.length === 0}
                  />
                  Select all shown
                </label>
                <span aria-live="polite">{chosen.length} selected</span>
              </div>
              <div className="sms-blast-list" role="list" aria-busy={loadingRecipients}>
                {recipientsError && <div className="p-3 small text-danger">{recipientsError}</div>}
                {!recipientsError && !loadingRecipients && recipients.length === 0 && (
                  <div className="p-3 small text-muted">
                    No one matches here.
                  </div>
                )}
                {recipients.map((person) => (
                  <label
                    key={person.id}
                    className={`sms-blast-row${person.blocked ? " is-blocked" : ""}`}
                    role="listitem"
                    title={person.blocked ? person.blocked_label : undefined}
                  >
                    <input
                      type="checkbox"
                      checked={!person.blocked && Boolean(selected[person.id])}
                      disabled={Boolean(person.blocked)}
                      onChange={() => toggle(person)}
                    />
                    <span className="sms-blast-person">
                      <strong>{person.name}</strong>
                      <span className="small text-muted">
                        {[person.phone, person.role_label].filter(Boolean).join(" · ")}
                      </span>
                      {person.blocked && <span className="small sms-blast-blocked-note">{person.blocked_label}</span>}
                    </span>
                    <span className={`badge ${person.verified ? "text-bg-success" : "text-bg-warning"}`}>
                      {person.verified ? "Verified" : "Pending"}
                    </span>
                  </label>
                ))}
              </div>
              {errors.recipients && (
                <div className="text-danger small mt-2" role="alert">
                  {errors.recipients}
                </div>
              )}
            </div>

            <div className="col-lg-6">
              <div className="sms-blast-step">2. Message</div>
              <textarea
                className={`form-control${errors.message ? " is-invalid" : ""}`}
                rows={5}
                aria-label="Message"
                placeholder="Hi {name}, may bagong update sa GawaGo."
                value={message}
                onChange={(event) => {
                  setMessage(event.target.value);
                  setErrors((prev) => ({ ...prev, message: "" }));
                }}
              />
              <div className="d-flex justify-content-between small text-muted mt-1">
                <span>Use {NAME_PLACEHOLDER} to personalize</span>
                <span aria-live="polite" className={length > maxLength ? "text-danger" : ""}>
                  {length} / {Math.max(segmentLength, segments * segmentLength)}
                  {segments > 1 ? ` · ${segments} texts each` : ""}
                </span>
              </div>
              {errors.message && (
                <div className="text-danger small mt-1" role="alert">
                  {errors.message}
                </div>
              )}

              <div className="sms-blast-step mt-3">
                3. Preview{previewPerson ? ` (${previewPerson.first_name || previewPerson.name})` : ""}
              </div>
              <div className="sms-blast-bubble" aria-label="Message preview">
                {previewText || <span className="text-muted">Your message will show here.</span>}
              </div>
            </div>
          </div>

          <hr />
          <div className="d-flex justify-content-between align-items-center gap-3 flex-wrap">
            <span className="small text-muted">
              {chosen.length} {chosen.length === 1 ? "recipient" : "recipients"}
              {blockedCount > 0 && ` · ${blockedCount} listed can't be texted (demo, suspended, no usable number or a shared number)`}
            </span>
            <button className="btn btn-primary" type="submit" disabled={sending || !enabled}>
              {sending ? "Starting..." : "Send text blast"}
            </button>
          </div>
          {limits && !enabled && (
            <div className="small text-muted mt-2">
              SMS is off, so nothing can be sent yet. Install SMS Gate on an Android phone with a loaded SIM, switch on
              its Cloud Server, and set SMSGATE_USERNAME and SMSGATE_PASSWORD on the backend.
            </div>
          )}
          {notice && (
            <div className="alert alert-success small mt-3 mb-0" role="status">
              {notice}
            </div>
          )}
          {sendError && (
            <div className="alert alert-danger small mt-3 mb-0" role="alert">
              {sendError}
            </div>
          )}
        </form>
      </div>

      <div className="profile-card mt-3 sms-blast-history">
        <div className="profile-card-head">
          <span>Blast history</span>
        </div>
        <div className="p-3">
          {historyError && (
            <div className="alert alert-danger small" role="alert">
              {historyError}
            </div>
          )}
          {!historyError && history.length === 0 && <p className="small text-muted mb-0">No text blasts yet.</p>}
          {history.length > 0 && (
            <div className="table-responsive">
              <table className="table table-sm align-middle mb-0">
                <thead>
                  <tr>
                    <th>Date</th>
                    <th>Message</th>
                    <th className="text-end">Total</th>
                    <th className="text-end">Sent</th>
                    <th className="text-end">Failed</th>
                  </tr>
                </thead>
                <tbody>
                  {history.map((blast) => (
                    <BlastRow
                      key={blast.id}
                      blast={blast}
                      open={openBlastId === blast.id}
                      onToggle={() => setOpenBlastId(openBlastId === blast.id ? null : blast.id)}
                      onChanged={loadHistory}
                    />
                  ))}
                </tbody>
              </table>
            </div>
          )}
          {historyNext && (
            <div className="text-center mt-3">
              <button type="button" className="btn btn-outline-secondary btn-sm" onClick={loadMoreHistory}>
                Show older blasts
              </button>
            </div>
          )}
          <p className="small text-muted mt-3 mb-0">
            "Sent" means the SMS Gate phone accepted the text. It can't tell us the person received it.
          </p>
        </div>
      </div>
    </>
  );
}

function BlastRow({ blast, open, onToggle, onChanged }) {
  const summary = blast.message.length > 48 ? `${blast.message.slice(0, 48)}...` : blast.message;
  return (
    <>
      <tr className="sms-blast-history-row">
        <td className="text-nowrap">
          <button
            type="button"
            className="btn btn-link btn-sm p-0 text-decoration-none"
            onClick={onToggle}
            aria-expanded={open}
          >
            {formatWhen(blast.created_at)}
          </button>
        </td>
        <td>{summary}</td>
        <td className="text-end">{blast.total}</td>
        <td className="text-end">
          {blast.sent}
          {blast.pending > 0 && <span className="small text-muted"> (+{blast.pending} waiting)</span>}
        </td>
        <td className="text-end">{blast.failed}</td>
      </tr>
      {open && (
        <tr>
          <td colSpan={5} className="bg-light">
            <BlastDetail blast={blast} onChanged={onChanged} />
          </td>
        </tr>
      )}
    </>
  );
}

function BlastDetail({ blast, onChanged }) {
  const [rows, setRows] = useState([]);
  const [next, setNext] = useState(null);
  const [error, setError] = useState("");
  const [retrying, setRetrying] = useState(false);
  const [detail, setDetail] = useState(blast);

  const load = useCallback(
    async (page = 1) => {
      try {
        const [data, fresh] = await Promise.all([fetchSmsBlastRecipientPage(blast.id, page), fetchSmsBlast(blast.id)]);
        setRows((prev) => (page === 1 ? data.results : [...prev, ...data.results]));
        setNext(data.next ? page + 1 : null);
        setDetail(fresh);
        setError("");
      } catch (loadError) {
        setError(loadError.message);
      }
    },
    [blast.id],
  );

  useEffect(() => {
    load(1);
  }, [load, blast.pending, blast.failed, blast.sent]);

  async function handleRetry() {
    setRetrying(true);
    setError("");
    try {
      await retrySmsBlast(blast.id);
      await load(1);
      await onChanged();
    } catch (retryError) {
      setError(retryError.message);
    } finally {
      setRetrying(false);
    }
  }

  return (
    <div className="p-2">
      <div className="small mb-2">
        <strong>Message:</strong> {blast.message}
      </div>
      <div className="small text-muted mb-2">
        Sent by {blast.created_by_username || "an admin"}. {detail.sent} sent, {detail.failed} failed
        {detail.pending > 0 ? `, ${detail.pending} waiting` : ""}.
      </div>
      {error && (
        <div className="alert alert-danger small" role="alert">
          {error}
        </div>
      )}
      <ul className="list-unstyled mb-2 sms-blast-recipient-status">
        {rows.map((row) => (
          <li key={row.id} className="d-flex flex-wrap gap-2 align-items-center py-1 border-bottom">
            <span className="fw-semibold">{row.name || "Unnamed"}</span>
            <span className="small text-muted">{row.phone}</span>
            <span className={`badge ${statusClass(row.status)}`}>{row.status_label}</span>
            {row.error && <span className="small text-danger">{row.error}</span>}
          </li>
        ))}
      </ul>
      <div className="d-flex gap-2 flex-wrap">
        {next && (
          <button type="button" className="btn btn-outline-secondary btn-sm" onClick={() => load(next)}>
            Show more
          </button>
        )}
        {detail.failed > 0 && (
          <button type="button" className="btn btn-outline-danger btn-sm" onClick={handleRetry} disabled={retrying}>
            {retrying ? "Retrying..." : `Retry ${detail.failed} failed`}
          </button>
        )}
      </div>
    </div>
  );
}
