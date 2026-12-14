import React from "react";

import LandingIcon from "./LandingIcon";
import TayabasOutline from "./TayabasOutline";
import {
  AUDIENCES,
  MISSION,
  RADIUS_CHIPS,
  SERVICE_GROUPS,
  SERVICE_INFO,
  TRUST_POINTS,
  VISION,
} from "./landingContent";

// Where the picture's pin, search radius and dots sit (inside the outline).
const PIN = { x: 132, y: 114 };
const RADIUS = 58;
const DOTS = [
  [181, 110], [95, 115], [147, 148], [150, 127], [135, 63], [96, 84], [125, 154],
];

/** For households / For workers: a checklist beside the search-radius picture. */
function AudienceSection({ kind, onCta, onOther }) {
  const copy = AUDIENCES[kind];
  return (
    <div className="about-audience">
      <div className="about-audience-main">
        <p className="about-eyebrow">{copy.eyebrow}</p>
        <h2>{copy.headline}</h2>
        <p className="about-lead">{copy.lead}</p>
        <ul className="about-checklist">
          {copy.rows.map((row, index) => (
            <li key={row.title}>
              <span className="about-check">{index + 1}</span>
              <div>
                <strong>{row.title}</strong>
                <span>{row.text}</span>
              </div>
            </li>
          ))}
        </ul>
        <div className="about-audience-actions">
          <button type="button" className="btn btn-primary about-cta" onClick={onCta}>
            {copy.cta}
          </button>
          <button type="button" className="about-other-side" onClick={onOther}>
            {copy.otherLabel}
          </button>
        </div>
      </div>
      <div className="about-audience-map">
        <p className="about-eyebrow about-eyebrow-dark">{copy.mapEyebrow}</p>
        <p className="about-audience-note">{copy.mapText}</p>
        <TayabasOutline tone="dark" label={copy.mapLabel}>
          <circle className="radius-ring" cx={PIN.x} cy={PIN.y} r={RADIUS} />
          {DOTS.map(([x, y]) =>
            copy.dotShape === "square" ? (
              <rect key={`${x}-${y}`} className="radius-dot" x={x - 4.5} y={y - 4.5} width="9" height="9" rx="2" />
            ) : (
              <circle key={`${x}-${y}`} className="radius-dot" cx={x} cy={y} r="4.5" />
            ),
          )}
          <circle className="radius-pin" cx={PIN.x} cy={PIN.y} r="11" />
          <text className="radius-pin-text" x={PIN.x} y={PIN.y + 4} textAnchor="middle">{copy.pin}</text>
        </TayabasOutline>
        <p className="about-legend">{copy.legend}</p>
        <ul className="about-radius-chips" aria-label="Search radius choices">
          {RADIUS_CHIPS.map((chip) => (
            <li key={chip} className={chip === "5 km" ? "is-picked" : ""}>{chip}</li>
          ))}
        </ul>
      </div>
    </div>
  );
}

/**
 * The four trust cards under the landing hero: what GawaGo checks, in a line
 * each, with a way into the full Trust & safety section.
 */
export function LandingTrustStrip({ onNavigate }) {
  return (
    <section className="landing-trust" aria-labelledby="landing-trust-title">
      <div className="landing-trust-inner">
        <h2 id="landing-trust-title">Built so you can trust who you hire</h2>
        <p className="landing-trust-lead">
          Four things GawaGo checks, so a household and a worker both know who they are dealing with.
        </p>
        <ul className="landing-trust-grid">
          {[TRUST_POINTS[0], TRUST_POINTS[1], TRUST_POINTS[3], TRUST_POINTS[4]].map((point) => (
            <li key={point.title}>
              <span className="landing-trust-icon"><LandingIcon name={point.icon} size={26} /></span>
              <h3>{point.title}</h3>
              <p>{point.short}</p>
            </li>
          ))}
        </ul>
        <button type="button" className="landing-trust-link" onClick={() => onNavigate("trust")}>
          Read more on the About Us page
        </button>
      </div>
    </section>
  );
}

/**
 * The About Us page. The header's menu picks the section (`tab`); nothing
 * scrolls past the section on screen. Mission, vision and the Tayabas map
 * come first, then the rules that make GawaGo trustworthy.
 */
export default function AboutView({ tab, onNavigate, onHome, onOpenHouseholdRegister, onOpenWorkerRegister }) {
  const isHow = tab === "households" || tab === "workers";
  return (
    <main className="about-view" id="about-us">
      <section className="about-hero">
        <div className="about-inner">
          <button type="button" className="about-back" onClick={onHome}>
            <span aria-hidden="true">&larr;</span> Back to home
          </button>
          <h1>{isHow ? "How it works" : "About GawaGo"}</h1>
          <p>
            {isHow
              ? "Pick a side to see the steps, from the first click to a fair review."
              : "Trusted help for households and fair work for workers, in Tayabas City."}
          </p>
        </div>
      </section>
      <section className="about-body">
        <div className="about-inner">
          {isHow && (
            <div className="about-switch" role="group" aria-label="Choose a side">
              <button
                type="button"
                aria-pressed={tab === "households"}
                className={tab === "households" ? "is-on" : ""}
                onClick={() => onNavigate("households")}
              >
                For households
              </button>
              <button
                type="button"
                aria-pressed={tab === "workers"}
                className={tab === "workers" ? "is-on" : ""}
                onClick={() => onNavigate("workers")}
              >
                For workers
              </button>
            </div>
          )}
          <div className="about-card" aria-live="polite">
            {tab === "who" && (
              <div>
                <h2>Who we are</h2>
                <p className="about-lead">
                  GawaGo is a hiring platform for Tayabas City. A household posts a job, GawaGo suggests nearby workers
                  whose skills fit, the household chooses who to hire, and both sides review each other when the work is
                  done. If something goes wrong, either side can file a complaint that only administrators read.
                </p>
                <div className="about-mv">
                  <div>
                    <p className="about-eyebrow">Mission</p>
                    <p>{MISSION}</p>
                  </div>
                  <div>
                    <p className="about-eyebrow">Vision</p>
                    <p>{VISION}</p>
                  </div>
                </div>
                <div className="about-map">
                  <div className="about-map-art">
                    <TayabasOutline />
                  </div>
                  <div>
                    <p className="about-eyebrow">Where we serve</p>
                    <h3>Tayabas City, Quezon</h3>
                    <p>
                      GawaGo works only inside Tayabas City. Every worker and every job site is pinned inside this
                      boundary, across all 66 barangays.
                    </p>
                    <small>Map data &copy; OpenStreetMap contributors</small>
                  </div>
                </div>
                <button type="button" className="btn about-outline-btn" onClick={() => onNavigate("trust")}>
                  Why you can trust GawaGo
                </button>
              </div>
            )}
            {tab === "trust" && (
              <div>
                <h2>Trust &amp; safety</h2>
                <p className="about-lead">
                  Every rule below is built into the app, not left to chance. The household always makes the final
                  choice.
                </p>
                <ul className="about-trust-grid">
                  {TRUST_POINTS.map((point) => (
                    <li key={point.title}>
                      <span className="about-trust-icon"><LandingIcon name={point.icon} /></span>
                      <div>
                        <h3>{point.title}</h3>
                        <p>{point.text}</p>
                      </div>
                    </li>
                  ))}
                </ul>
              </div>
            )}
            {tab === "households" && (
              <AudienceSection kind="households" onCta={onOpenHouseholdRegister} onOther={() => onNavigate("workers")} />
            )}
            {tab === "workers" && (
              <AudienceSection kind="workers" onCta={onOpenWorkerRegister} onOther={() => onNavigate("households")} />
            )}
            {tab === "services" && (
              <div>
                <h2>Services</h2>
                <p className="about-lead">
                  Workers pick up to three of these skills. A household posts a job for one of them and sees the workers
                  who fit it first.
                </p>
                {SERVICE_GROUPS.map((group) => (
                  <section key={group.title} className="about-service-group" aria-label={group.title}>
                    <h3 className="about-eyebrow">{group.title}</h3>
                    <ul className="about-service-grid">
                      {group.items.map((service) => (
                        <li key={service}>
                          <strong>{service}</strong>
                          <span>{SERVICE_INFO[service]}</span>
                        </li>
                      ))}
                    </ul>
                  </section>
                ))}
              </div>
            )}
          </div>
        </div>
      </section>
    </main>
  );
}
