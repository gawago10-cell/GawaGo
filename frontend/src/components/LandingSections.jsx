import React, { useState } from "react";
import { SKILLS, OTHER_SKILL } from "../constants/appConstants";

const TABS = [
  { id: "how", label: "How it works" },
  { id: "households", label: "For households" },
  { id: "workers", label: "For workers" },
  { id: "services", label: "Services" },
  { id: "trust", label: "Trust & safety" },
];

const STEPS = [
  { title: "Post or browse", text: "A household posts a job with its pay, dates and hours. A worker browses jobs near them." },
  { title: "Match", text: "Smart Matching ranks workers for each job and jobs for each worker by skill, distance, rating, rate and credentials." },
  { title: "Hire and work", text: "Apply or invite, agree on the terms, and the household hires. The worker confirms when the work is done." },
  { title: "Review", text: "The household marks the job done, then both sides leave a review. Ratings build a fair reputation." },
];

const HOUSEHOLD_POINTS = [
  "Post a job with the rate, dates, hours and the qualifications you need",
  "See matched workers on a map within the distance you choose",
  "Compare applicants and read a worker's offer or counter offer",
  "Mark the job done and rate the worker",
  "Download your employer record as CSV or PDF",
];

const WORKER_POINTS = [
  "Find jobs near you on a list or a map, filtered by your search radius",
  "Apply, or accept an invitation, and propose a different rate or start date",
  "Confirm the work is finished, with photos or a short video as proof",
  "Build a rating, a reputation tier and verified credentials",
  "Download your job history as CSV or PDF",
];

const TRUST_POINTS = [
  { title: "Verified accounts", text: "Workers and households submit an ID for review before they can post, apply or hire." },
  { title: "Tayabas City only", text: "Every worker and job site is pinned inside the city. Signed-out visitors only see an approximate job location." },
  { title: "Fair reputation", text: "Only a finished job can be reviewed, and reviews rate quality, punctuality, communication and professionalism." },
  { title: "Confidential complaints", text: "A complaint needs a hire and a started job. Only administrators read it, and the person named is never notified." },
];

/**
 * What GawaGo offers, below the landing hero: how it works, what households
 * and workers can do, the services, and how trust is kept (panel feedback,
 * 2026-12-07). Tabs, so the page stays short.
 */
export default function LandingSections({ metrics = {}, onOpenHouseholdRegister, onOpenWorkerRegister, activeTab, onTabChange }) {
  const [localTab, setLocalTab] = useState("how");
  const tab = activeTab || localTab;
  const select = (id) => {
    setLocalTab(id);
    onTabChange?.(id);
  };
  const services = SKILLS.filter((skill) => skill !== OTHER_SKILL);
  const counts = [
    { label: "Open jobs", value: metrics.openJobs },
    { label: "Verified workers", value: metrics.verifiedWorkers },
    { label: "Jobs completed", value: metrics.completedJobs },
    { label: "Accounts", value: metrics.totalAccounts },
  ].filter((item) => item.value != null);

  return (
    <section id="landing-info" className="landing-info" aria-label="About GawaGo">
      <div className="landing-info-inner">
        <h2 className="landing-info-title">Everything in one place</h2>
        {counts.length > 0 && (
          <ul className="landing-info-counts" aria-label="GawaGo today">
            {counts.map((item) => (
              <li key={item.label}>
                <strong>{item.value}</strong>
                <span>{item.label}</span>
              </li>
            ))}
          </ul>
        )}
        <div className="landing-info-tabs" role="tablist" aria-label="About GawaGo">
          {TABS.map((item) => (
            <button
              key={item.id}
              id={`landing-tab-${item.id}`}
              type="button"
              role="tab"
              aria-selected={tab === item.id}
              aria-controls={`landing-panel-${item.id}`}
              className={tab === item.id ? "active" : ""}
              onClick={() => select(item.id)}
            >
              {item.label}
            </button>
          ))}
        </div>
        <div
          className="landing-info-panel"
          role="tabpanel"
          id={`landing-panel-${tab}`}
          aria-labelledby={`landing-tab-${tab}`}
        >
          {tab === "how" && (
            <ol className="landing-info-steps">
              {STEPS.map((step, index) => (
                <li key={step.title}>
                  <span className="landing-info-step-no">{index + 1}</span>
                  <div>
                    <h3>{step.title}</h3>
                    <p>{step.text}</p>
                  </div>
                </li>
              ))}
            </ol>
          )}
          {tab === "households" && (
            <div>
              <ul className="landing-info-list">
                {HOUSEHOLD_POINTS.map((point) => (
                  <li key={point}>{point}</li>
                ))}
              </ul>
              <button type="button" className="btn btn-primary" onClick={onOpenHouseholdRegister}>
                Post a Job
              </button>
            </div>
          )}
          {tab === "workers" && (
            <div>
              <ul className="landing-info-list">
                {WORKER_POINTS.map((point) => (
                  <li key={point}>{point}</li>
                ))}
              </ul>
              <button type="button" className="btn btn-primary" onClick={onOpenWorkerRegister}>
                Find Work
              </button>
            </div>
          )}
          {tab === "services" && (
            <ul className="landing-info-chips" aria-label="Services">
              {services.map((service) => (
                <li key={service}>{service}</li>
              ))}
            </ul>
          )}
          {tab === "trust" && (
            <ul className="landing-info-trust">
              {TRUST_POINTS.map((point) => (
                <li key={point.title}>
                  <h3>{point.title}</h3>
                  <p>{point.text}</p>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
    </section>
  );
}
