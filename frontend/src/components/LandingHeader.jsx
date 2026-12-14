import React from "react";

/**
 * The landing page's header: the logo with Login and Sign Up on top, and the
 * menu below it. How it works opens a dropdown (For households / For
 * workers); About, Services and Trust & safety go straight to their page. On a
 * phone the menu sits behind a Menu button.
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

  const dropdown = (id, label, menu, { active = false } = {}) => (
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
      <div className="lh-menu">{menu}</div>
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
            aria-label="Menu"
            onClick={() => setMobileOpen((open) => !open)}
          >
            {/* An icon, not the word: three lines, or an X while open. */}
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
              {mobileOpen ? (
                <path d="M6 6l12 12M18 6L6 18" />
              ) : (
                <path d="M4 7h16M4 12h16M4 17h16" />
              )}
            </svg>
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
          {/* Only How it works opens a menu: it has two pages. About, Services and
              Trust & safety each open one page, so they are plain links. */}
          <button
            type="button"
            className={`lh-item${activeTab === "who" ? " is-active" : ""}`}
            onClick={() => go("who")}
          >
            About
          </button>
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
          <button
            type="button"
            className={`lh-item${activeTab === "services" ? " is-active" : ""}`}
            onClick={() => go("services")}
          >
            Services
          </button>
          <button
            type="button"
            className={`lh-item${activeTab === "trust" ? " is-active" : ""}`}
            onClick={() => go("trust")}
          >
            Trust &amp; safety
          </button>
        </div>
      </nav>
    </header>
  );
}
