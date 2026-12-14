import React from "react";

import LandingIcon from "./LandingIcon";
import { CONTACT } from "./landingContent";

/** The footer under the landing page and the About Us page. */
export default function LandingFooter({ onNavigate, onLogin, onSignup, onOpenHouseholdRegister, onOpenWorkerRegister }) {
  return (
    <footer className="landing-footer">
      <div className="landing-footer-inner">
        <div className="landing-footer-brand">
          <span className="landing-footer-logo">
            Gawa<span>Go</span>
          </span>
          <p>Connecting households in Tayabas City with domestic helpers and skilled workers.</p>
          <ul className="landing-footer-contact" aria-label="Contact GawaGo">
            <li>
              <a href={`mailto:${CONTACT.email}`}>
                <span className="landing-footer-icon"><LandingIcon name="mail" size={20} /></span>
                {CONTACT.email}
              </a>
            </li>
            <li>
              <a href={CONTACT.phoneHref}>
                <span className="landing-footer-icon"><LandingIcon name="phone" size={20} /></span>
                {CONTACT.phone}
              </a>
            </li>
            <li>
              <span>
                <span className="landing-footer-icon"><LandingIcon name="pin" size={20} /></span>
                {CONTACT.place}
              </span>
            </li>
          </ul>
        </div>
        <nav className="landing-footer-col" aria-label="Information">
          <h2>Information</h2>
          <button type="button" onClick={() => onNavigate("who")}>About Us</button>
          <button type="button" onClick={() => onNavigate("trust")}>Trust &amp; safety</button>
          <button type="button" onClick={() => onNavigate("households")}>How it works</button>
          <button type="button" onClick={() => onNavigate("services")}>Services</button>
        </nav>
        <nav className="landing-footer-col" aria-label="Get started">
          <h2>Get started</h2>
          <button type="button" onClick={onLogin}>Login</button>
          <button type="button" onClick={onSignup}>Sign Up</button>
          <button type="button" onClick={onOpenHouseholdRegister}>Post a Job</button>
          <button type="button" onClick={onOpenWorkerRegister}>Find Work</button>
        </nav>
      </div>
      <p className="landing-footer-legal">&copy; {new Date().getFullYear()} GawaGo. All rights reserved.</p>
    </footer>
  );
}
