import React, { useEffect, useState } from "react";
import { fetchSmsGatewayStatus, sendSmsGatewayTest } from "../services/backendDataService";

/**
 * Admin Management > Text Messages: shows whether SMS (SMS Gate) is set up
 * and sends one fixed test text, so the superadmin can check the gateway
 * phone is on and sending before relying on texted codes and notices.
 */
export default function AdminSmsGatewayCard() {
  const [status, setStatus] = useState(null);
  const [phone, setPhone] = useState("");
  const [sending, setSending] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    fetchSmsGatewayStatus().then((data) => {
      if (active) setStatus(data || { enabled: false, unavailable: true });
    });
    return () => {
      active = false;
    };
  }, []);

  async function handleSubmit(event) {
    event.preventDefault();
    setSending(true);
    setNotice("");
    setError("");
    try {
      const data = await sendSmsGatewayTest(phone.trim());
      setNotice(data?.detail || "Test text sent.");
    } catch (sendError) {
      setError(sendError.message);
    } finally {
      setSending(false);
    }
  }

  const enabled = Boolean(status?.enabled);
  return (
    <div className="profile-card mt-3">
      <div className="profile-card-head d-flex justify-content-between align-items-center gap-3 flex-wrap">
        <span>Text Messages (SMS)</span>
        <span className={`badge ${enabled ? "text-bg-success" : "text-bg-secondary"}`}>
          {status === null ? "Checking..." : enabled ? "Set up" : "Not set up"}
        </span>
      </div>
      <div className="p-3">
        <p className="small mb-3">
          {enabled
            ? `Sign-up and password-reset codes, new applications, hires, hire requests, rejections, finished jobs, verification decisions and suspensions are also texted, through the SMS Gate phone (${status.gateway}). Demo accounts are never texted.`
            : "SMS is off: everything still goes by email. To turn it on, install SMS Gate on an Android phone with a loaded SIM, switch on its Cloud Server, and set SMSGATE_USERNAME and SMSGATE_PASSWORD on the backend."}
        </p>
        <form className="d-flex gap-2 flex-wrap align-items-end" onSubmit={handleSubmit}>
          <div className="flex-grow-1" style={{ minWidth: "12rem" }}>
            <label className="form-label" htmlFor="sms-test-phone">
              Send a test text to
            </label>
            <input
              id="sms-test-phone"
              className="form-control"
              inputMode="tel"
              placeholder="0912 345 6789"
              value={phone}
              onChange={(event) => setPhone(event.target.value)}
              disabled={!enabled || sending}
            />
          </div>
          <button className="btn btn-primary" type="submit" disabled={!enabled || sending || !phone.trim()}>
            {sending ? "Sending..." : "Send Test Text"}
          </button>
        </form>
        {notice && (
          <div className="alert alert-success small mt-3 mb-0" role="status">
            {notice}
          </div>
        )}
        {error && (
          <div className="alert alert-danger small mt-3 mb-0" role="alert">
            {error}
          </div>
        )}
      </div>
    </div>
  );
}
