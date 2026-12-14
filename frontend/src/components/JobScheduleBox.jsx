import React from "react";
import { formatJobDay } from "../utils/formatters";

function localIsoDate() {
  const now = new Date();
  return new Date(now.getTime() - now.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
}

// Calendar days from start to end, both counted; null without both dates.
function calendarSpan(startDate, endDate) {
  const start = Date.parse(`${startDate}T00:00:00Z`);
  const end = Date.parse(`${endDate}T00:00:00Z`);
  if (!startDate || !endDate || !Number.isFinite(start) || !Number.isFinite(end) || end < start) {
    return null;
  }
  return Math.round((end - start) / 86400000) + 1;
}

/**
 * "3 working days", or "1 working day out of 2" when the household set fewer
 * working days than the dates span (the old Post a Job form allowed that,
 * and reports pay by the count), so "Dec 8 to Dec 9 (1 working day)" no
 * longer reads as a mistake. "" without a count.
 */
export function workingDaysText(startDate, endDate, workingDays) {
  const days = Number(workingDays) || 0;
  if (days < 1) {
    return "";
  }
  const text = `${days} working day${days === 1 ? "" : "s"}`;
  const span = calendarSpan(startDate, endDate);
  return span && days < span ? `${text} out of ${span}` : text;
}

/** "08:30" -> "8:30 AM"; "" when there is no time. */
export function formatClock(value) {
  const match = /^(\d{1,2}):(\d{2})/.exec(String(value || ""));
  if (!match) {
    return "";
  }
  const hour = Number(match[1]);
  return `${hour % 12 || 12}:${match[2]} ${hour < 12 ? "AM" : "PM"}`;
}

/** "8:00 AM to 5:00 PM", or "" unless the job has both times. */
export function describeJobHours(startTime, endTime) {
  const start = formatClock(startTime);
  const end = formatClock(endTime);
  return start && end ? `${start} to ${end}` : "";
}

/**
 * A job's schedule in words, shared by the box (My Jobs, dashboard) and the
 * compact lines (My Applications): Starts / Started, Ends / Ended, each date
 * with its day of the week. A one-day job with no end date ends the day it
 * starts. Null when the job has no dates.
 */
export function describeJobSchedule({
  startDate,
  endDate,
  workingDays,
  startTime = "",
  endTime = "",
  finished = false,
  cancelled = false,
}) {
  if (!startDate && !endDate) {
    return null;
  }
  const days = Number(workingDays) || null;
  const end = endDate || (days === 1 ? startDate : "");
  const today = localIsoDate();
  return {
    // A cancelled job never took place, so its dates are the planned ones;
    // "Started" read as if work had happened (mobile household audit,
    // 2026-11-23).
    startWord: !startDate ? "Start" : cancelled ? "Planned start" : startDate > today ? "Starts" : "Started",
    startText: formatJobDay(startDate) || "Not set",
    startSet: Boolean(startDate),
    endWord: !end ? "End" : cancelled ? "Planned end" : finished || end < today ? "Ended" : "Ends",
    endText: formatJobDay(end) || "Not set",
    endSet: Boolean(end),
    daysText: workingDaysText(startDate, endDate, days),
    hoursText: describeJobHours(startTime, endTime),
    // Starts and ends the same day: one date, not "Starts Wed, Dec 2 / Ends
    // Wed, Dec 2" (mobile worker audit, 2026-11-23).
    oneDay: Boolean(startDate) && end === startDate,
    dayWord: cancelled ? "Planned date" : "Date",
  };
}

/**
 * A job's start and end, each with the day of the week, and its working days
 * (panel review: both sides should see which day work starts and the date it
 * ends).
 */
export default function JobScheduleBox(props) {
  const schedule = describeJobSchedule(props);
  if (!schedule) {
    return null;
  }
  return (
    <div className={`job-schedule-box${schedule.oneDay ? " is-one-day" : ""}`}>
      {schedule.oneDay ? (
        <div>
          <span>{schedule.dayWord}</span>
          <strong>{schedule.startText}</strong>
        </div>
      ) : (
        <>
          <div className={schedule.startSet ? "" : "is-unset"}>
            <span>{schedule.startWord}</span>
            <strong>{schedule.startText}</strong>
          </div>
          <div className={schedule.endSet ? "" : "is-unset"}>
            <span>{schedule.endWord}</span>
            <strong>{schedule.endText}</strong>
          </div>
        </>
      )}
      {schedule.hoursText ? <div className="job-schedule-days">{schedule.hoursText}</div> : null}
      {schedule.daysText ? <div className="job-schedule-days">{schedule.daysText}</div> : null}
    </div>
  );
}

/**
 * The same schedule as three short lines for a table cell (My Applications),
 * with the schedule type ("One-Time") beside the working days. Without dates
 * it shows the schedule wording alone, as before.
 */
export function JobScheduleLines({
  startDate,
  endDate,
  workingDays,
  startTime = "",
  endTime = "",
  finished = false,
  cancelled = false,
  scheduleLabel = "",
}) {
  // `cancelled`: "Planned start" / "Planned end" -- My Applications read
  // "Started" for a job that never took place (mobile worker audit,
  // 2026-11-23).
  const schedule = describeJobSchedule({ startDate, endDate, workingDays, startTime, endTime, finished, cancelled });
  if (!schedule) {
    return scheduleLabel || "Not set";
  }
  const extra = [scheduleLabel, schedule.hoursText, schedule.daysText].filter(Boolean).join(" · ");
  return (
    <div className="job-schedule-lines">
      {schedule.oneDay ? (
        <div>
          <span>{schedule.dayWord}</span>
          <strong>{schedule.startText}</strong>
        </div>
      ) : (
        <>
          <div className={schedule.startSet ? "" : "is-unset"}>
            <span>{schedule.startWord}</span>
            <strong>{schedule.startText}</strong>
          </div>
          <div className={schedule.endSet ? "" : "is-unset"}>
            <span>{schedule.endWord}</span>
            <strong>{schedule.endText}</strong>
          </div>
        </>
      )}
      {extra ? <small>{extra}</small> : null}
    </div>
  );
}
