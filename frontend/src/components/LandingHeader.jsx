import React from "react";

import { SERVICE_GROUPS, TRUST_POINTS } from "./landingContent";

const ABOUT_ITEMS = ["Who we are", "Mission & Vision", "Where we serve"];

/**
 * The landing page's header: the logo with Login and Sign Up on top, and the
 * menu below it. Every menu opens a dropdown; each item opens the About Us or
 * How it works page on the matching section. On a phone the menu
 * sits behind a Menu button.
 */
export default function LandingHeader({ activeTab = null, onHome, onNavigate, onLogin, onSignup }) {
  const [openId, setOpenId] = React.useState(null);
  const [mobileOpen, setMobileOpen] = React.useState(false);
  const navRef = React.useRef(null);

  React.useEffect(() => {
    function closeOutside(event) {
      if (navRef.current && !navRef.current.contains(event.target)) setOpenId(null);
    }
    function closeOnEscape(event) {
      if (event.key === "Escape") setOpenId(null);
    }
    document.addEventListener("mousedown", closeOutside);
    document.addEventListener("keydown", closeOnEscape);
    return () => {
      document.removeEventListener("mousedown", closeOutside);
      document.removeEventListener("keydown", closeOnEscape);
    };
  }, []);

  const go = (tab) => {
    setOpenId(null);
    setMobileOpen(false);
    onNavigate(tab);
  };

  const dropdown = (id, label, menu, { wide = false, active = false } = {}) => (
    <div
      className={`lh-dd${openId === id ? " is-open" : ""}`}
      onMouseEnter={() => setOpenId(id)}
      onMouseLeave={() => setOpenId(null)}
      onFocus={() => setOpenId(id)}
      onBlur={(event) => {
        if (!event.currentTarget.contains(event.relatedTarget)) setOpenId(null);
      }}
    >
      <button
        type="button"
        className={`lh-item${active ? " is-active" : ""}`}
        aria-haspopup="true"
        aria-expanded={openId === id}
        onClick={() => setOpenId(id)}
      >
        {label}
      </button>
      <div className={`lh-menu${wide ? " is-wide" : ""}`}>{menu}</div>
    </div>
  );

  return (
    <header className="home-landing-header landing-header">
      <div className="lh-top">
        <button type="button" className="lh-brand" onClick={onHome} aria-label="GawaGo home">
          Gawa<span>Go</span>
        </button>
        <div className="lh-actions">
          <button
            className="btn btn-outline-light home-landing-signin"
            type="button"
            onClick={onLogin}
          >
            Login
          </button>
          <button
            className="btn btn-outline-light home-landing-signup"
            type="button"
            onClick={onSignup}
          >
            Sign Up
          </button>
          <button
            type="button"
            className="lh-menu-toggle"
            aria-expanded={mobileOpen}
            aria-controls="landing-main-nav"
            onClick={() => setMobileOpen((open) => !open)}
          >
            Menu
          </button>
        </div>
      </div>
      <nav
        id="landing-main-nav"
        ref={navRef}
        className={`lh-nav${mobileOpen ? " is-open" : ""}`}
        aria-label="Main"
      >
        <div className="lh-nav-inner">
          {dropdown(
            "about",
            "About",
            ABOUT_ITEMS.map((item) => (
              <button key={item} type="button" className="lh-link" onClick={() => go("who")}>
                {item}
              </button>
            )),
            { active: activeTab === "who" },
          )}
          {dropdown(
            "how",
            "How it works",
            <>
              <button type="button" className="lh-link" onClick={() => go("households")}>
                For households
              </button>
              <button type="button" className="lh-link" onClick={() => go("workers")}>
                For workers
              </button>
            </>,
            { active: activeTab === "households" || activeTab === "workers" },
          )}
          {dropdown(
            "services",
            "Services",
            <div className="lh-menu-cols">
              {SERVICE_GROUPS.map((group) => (
                <div key={group.title}>
                  <p className="lh-menu-title">{group.title}</p>
                  {group.items.map((item) => (
                    <button key={item} type="button" className="lh-link" onClick={() => go("services")}>
                      {item}
                    </button>
                  ))}
                </div>
              ))}
            </div>,
            { wide: true, active: activeTab === "services" },
          )}
          {dropdown(
            "trust",
            "Trust & safety",
            TRUST_POINTS.filter((point) => point.title !== "You decide").map((point) => (
              <button key={point.title} type="button" className="lh-link" onClick={() => go("trust")}>
                {point.title}
              </button>
            )),
            { active: activeTab === "trust" },
          )}
        </div>
      </nav>
    </header>
  );
}
