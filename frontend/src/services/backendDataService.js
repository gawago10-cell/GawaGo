import { apiRequest } from "../api/apiClient";
import { getDisplayName } from "../utils/formatters";
import { readResponseData } from "../utils/apiUtils";
import {
  normalizeBackendComplaint,
  normalizeBackendJob,
  normalizeBackendNotification,
  normalizeBackendReview,
  normalizeBackendWorker,
  normalizeAvailabilityWindow,
  normalizeCertificate,
  normalizeProfileRecord,
  normalizeVerificationRequest,
  getApiErrorMessage,
} from "../utils/normalizers";

function unwrapRecords(data) {
  return Array.isArray(data) ? data : data?.results || [];
}

// DRF paginates list endpoints at PAGE_SIZE (20). The app holds these as
// complete collections, so reading only `results` silently drops everything
// past the first page once a list outgrows it -- follow `next` instead.
const MAX_PAGES = 100;

async function fetchAllRecords(path, options) {
  const records = [];
  for (let page = 1; page <= MAX_PAGES; page += 1) {
    const separator = path.includes("?") ? "&" : "?";
    const response = await apiRequest(page === 1 ? path : `${path}${separator}page=${page}`, options);
    if (!response.ok) {
      // A failure on any page -- not just the first -- must not resolve to a
      // truncated-but-successful-looking list: callers treat `null` as "keep
      // whatever we already had" and a real array as "this is the complete,
      // current collection," so a partial page here would silently replace
      // good state with fewer records and no visible error.
      return null;
    }
    const data = await readResponseData(response);
    if (Array.isArray(data)) {
      return data;
    }
    records.push(...(data?.results || []));
    if (!data?.next) {
      return records;
    }
  }
  console.warn(`fetchAllRecords: stopped at MAX_PAGES (${MAX_PAGES}) for ${path}; collection may be incomplete.`);
  return records;
}

export async function fetchVerificationRequests() {
  const records = await fetchAllRecords("common/verification-requests/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeVerificationRequest).filter(Boolean);
}

export async function fetchAdminAuditLog() {
  const records = await fetchAllRecords("common/admin-action-log/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map((row) => ({
    id: `admin-action-${row.id}`,
    timestamp: row.created_at,
    admin: row.actor_username || "Unknown admin",
    action: row.action_label || row.action,
    target: row.target_label || "",
    detail: row.detail || "",
  }));
}

function normalizeAdminAccount(row) {
  return {
    id: row.id,
    username: row.username || "",
    email: row.email || "",
    displayName: row.full_name || row.username || "",
    isActive: Boolean(row.is_active),
    isOwner: Boolean(row.is_superuser),
    roleLabel: row.role_label || (row.is_superuser ? "Full System Control" : "Admin"),
    lastLogin: row.last_login || null,
    dateJoined: row.date_joined || null,
  };
}

export async function fetchAdminAccounts() {
  const records = await fetchAllRecords("accounts/admin/admins/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeAdminAccount);
}

export async function createAdminAccount({ username, email, password, firstName, lastName }) {
  const response = await apiRequest("accounts/admin/admins/", {
    method: "POST",
    auth: true,
    body: {
      username,
      email,
      password,
      first_name: firstName || "",
      last_name: lastName || "",
    },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to create that admin account."));
  }
  return normalizeAdminAccount(data);
}

export async function setAdminAccountActive(username, isActive) {
  const response = await apiRequest(`accounts/admin/admins/${encodeURIComponent(username)}/`, {
    method: "PATCH",
    auth: true,
    body: { is_active: isActive },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update that admin account."));
  }
  return normalizeAdminAccount(data);
}

export async function fetchCurrentAccount(currentUser) {
  const response = await apiRequest("accounts/me/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    return null;
  }
  const profileData = await readResponseData(response);
  const refreshedUser = {
    id: profileData?.user?.id || currentUser.id || currentUser.username,
    role: currentUser.role,
    username: profileData?.user?.username || currentUser.username,
    email: profileData?.user?.email || currentUser.email || "",
    first_name: profileData?.user?.first_name || currentUser.first_name || "",
    last_name: profileData?.user?.last_name || currentUser.last_name || "",
    displayName: profileData?.user?.first_name || profileData?.user?.last_name
      ? getDisplayName(profileData?.user?.first_name || "", profileData?.user?.last_name || "", profileData?.user?.username || currentUser.username)
      : (currentUser.displayName || currentUser.username),
    profile: profileData?.profile || currentUser.profile || null,
    is_staff: Boolean(currentUser.is_staff),
  };
  return {
    refreshedUser,
    worker: normalizeBackendWorker(refreshedUser),
  };
}

export async function updateWorkerAvailability(availabilityWindows) {
  const response = await apiRequest("accounts/me/availability/", {
    method: "PUT",
    auth: true,
    body: {
      availability_windows: (availabilityWindows || []).map((window) => ({
        date: window.date,
        start_time: window.startTime,
        end_time: window.endTime,
        is_available: window.isAvailable !== false,
      })),
    },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update availability."));
  }
  return unwrapRecords(data).map(normalizeAvailabilityWindow).filter(Boolean);
}

export async function fetchJobs() {
  const records = await fetchAllRecords("jobs/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeBackendJob).filter(Boolean);
}

export async function fetchMyAccount() {
  const response = await apiRequest("accounts/me/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    return null;
  }
  return readResponseData(response);
}

export async function fetchWorkerEmploymentHistory(workerId) {
  const records = await fetchAllRecords(`jobs/?worker=${workerId}&status=completed`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map((job) => ({
    id: job.id,
    title: job.title,
    household_name: job.household_name,
    location: job.location_label || "",
    completed_at: job.completed_at,
    skill_ratings: job.skill_ratings || [],
    // The household's own rating of this worker for the job; the history
    // shows it as the job's overall so both sides read the same number.
    household_rating: job.household_rating || null,
  }));
}

export async function fetchMyPortfolio() {
  const response = await apiRequest("accounts/me/portfolio/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    return null;
  }
  const data = await readResponseData(response);
  return {
    bio: data?.bio || "",
    yearsExperience: data?.years_experience ?? 0,
    // One entry per profile skill (the backend keeps the two in step), with
    // the proficiency the worker set and the households' rating.
    portfolioSkills: (data?.skills || []).map((item) => ({
      id: item.id,
      name: item.skill_name || "",
      proficiency: item.proficiency || "",
      averageRating: item.average_rating ?? null,
      ratingCount: item.rating_count ?? 0,
    })),
    certifications: (data?.certifications || []).map((item) => ({
      id: item.id,
      name: item.certificate_name || "",
      certificateType: item.certificate_type || "",
      issuer: item.issuer || "",
      issueDate: item.issue_date || "",
      expiryDate: item.expiry_date || "",
      verificationStatus: item.verification_status || "pending",
      // The admin's reason when it was rejected (shown to the worker).
      verificationNotes: item.verification_notes || "",
      isVerified: Boolean(item.is_verified),
      certificatePreview: item.certificate_file_url || "",
      fileType: item.certificate_file_type || "",
    })),
    workSamples: (data?.portfolio_items || []).map((item) => ({
      id: item.id,
      title: item.title || "",
      description: item.description || "",
      beforePreview: item.before_image_url || item.image_url || "",
      afterPreview: item.after_image_url || "",
    })),
  };
}

export async function updatePortfolioSkillProficiency(skillId, proficiency) {
  const response = await apiRequest(`accounts/me/portfolio/skills/${skillId}/`, {
    method: "PATCH",
    auth: true,
    body: { proficiency },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update this skill."));
  }
  return data;
}

export async function deletePortfolioCertification(certificationId) {
  const response = await apiRequest(`accounts/me/portfolio/certifications/${certificationId}/`, {
    method: "DELETE",
    auth: true,
  });
  if (!response.ok && response.status !== 404) {
    const data = await readResponseData(response);
    throw new Error(getApiErrorMessage(data, "Unable to delete this certification."));
  }
}

export async function deletePortfolioItem(itemId) {
  const response = await apiRequest(`accounts/me/portfolio/items/${itemId}/`, {
    method: "DELETE",
    auth: true,
  });
  if (!response.ok && response.status !== 404) {
    const data = await readResponseData(response);
    throw new Error(getApiErrorMessage(data, "Unable to delete this work sample."));
  }
}

export async function fetchProfiles() {
  const records = await fetchAllRecords("accounts/profiles/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  const normalizedProfiles = records.map(normalizeProfileRecord).filter(Boolean);
  return {
    normalizedProfiles,
    workerProfiles: normalizedProfiles.filter((profile) => profile.role === "worker"),
    householdProfiles: normalizedProfiles.filter((profile) => profile.role === "household"),
  };
}

export async function fetchRecommendedWorkers(jobId, rank) {
  const rankParam = rank ? `&rank=${encodeURIComponent(rank)}` : "";
  const response = await apiRequest(`matching/recommended-workers/?job_id=${encodeURIComponent(jobId)}${rankParam}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (response.status === 404) {
    return [];
  }
  if (!response.ok) {
    return null;
  }
  const data = await readResponseData(response);
  return Array.isArray(data?.results) ? data.results : [];
}

/** Change the signed-in account's password. */
export async function changePassword(currentPassword, newPassword) {
  const response = await apiRequest("accounts/me/password/", {
    method: "POST",
    auth: true,
    body: { current_password: currentPassword, new_password: newPassword },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to change your password."));
  }
  return data;
}

/**
 * POST one of the one-time-code endpoints (sign-up and password reset). The
 * account is carried by the signed `account_ref` the backend hands out, never
 * by an email or number. A refusal becomes an Error that keeps the backend's
 * `code` and, for the wait between codes, `retryAfter` in seconds.
 */
async function postOtpRequest(path, body, fallbackMessage) {
  const response = await apiRequest(path, { method: "POST", auth: false, body });
  const data = await readResponseData(response);
  if (!response.ok) {
    const error = new Error(getApiErrorMessage(data, fallbackMessage));
    error.code = data?.code || "";
    error.retryAfter = Number(data?.retry_after) || 0;
    error.status = response.status;
    throw error;
  }
  return data;
}

/**
 * Sign-up form: which roles this email already has accounts for and which are
 * still free. Never throws; on any failure the form simply carries on and the
 * server still refuses a role the email already has.
 */
export async function checkEmailRoles(email) {
  try {
    const response = await apiRequest("accounts/check-email/", { method: "POST", auth: false, body: { email } });
    if (!response.ok) {
      return null;
    }
    return await readResponseData(response);
  } catch {
    return null;
  }
}

/** Sign-up code (REQUIRE_SIGNUP_EMAIL_CODE): find the waiting account again. */
export function findSignupAccount(identifier) {
  return postOtpRequest("accounts/signup-code-options/", { identifier }, "No account is waiting for a code.");
}

/** Send, or send again, the sign-up code through one channel: "email" or "sms". */
export function sendSignupCode(accountRef, channel) {
  return postOtpRequest("accounts/send-signup-code/", { account_ref: accountRef, channel }, "Unable to send a code.");
}

/**
 * Check the sign-up code. With `terms_step` the backend holds the account
 * until the Terms & Agreements are accepted and replies
 * `{ terms_required, terms_token, terms_version }`; an older backend that
 * doesn't know the step confirms the account and replies without them.
 */
export function verifySignupCode(accountRef, token) {
  return postOtpRequest(
    "accounts/verify-signup/",
    { account_ref: accountRef, token, terms_step: true },
    "That code didn't work."
  );
}

/** The Terms & Agreements text and its version (the same copy the app shows). */
export async function fetchTerms() {
  const response = await apiRequest("accounts/terms/", { auth: false });
  const data = await readResponseData(response);
  if (!response.ok || !Array.isArray(data?.sections)) {
    throw new Error("We couldn't load the Terms & Agreements. Check your connection and try again.");
  }
  return data;
}

/** Accept the terms shown after the code: this is what confirms the account. */
export function acceptTerms(termsToken, termsVersion) {
  return postOtpRequest(
    "accounts/accept-terms/",
    { terms_token: termsToken, terms_version: termsVersion },
    "We couldn't finish creating your account."
  );
}

/** Home page totals anyone may see: counts only, no profiles. */
export async function fetchPublicSummary() {
  const response = await apiRequest("analytics/public-summary/", {});
  if (!response.ok) {
    return null;
  }
  return readResponseData(response);
}

export async function fetchRateGuide(skill, rateType) {
  const query = new URLSearchParams({ skill, rate_type: rateType }).toString();
  const response = await apiRequest(`jobs/rate-guide/?${query}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    return null;
  }
  return readResponseData(response);
}

export async function fetchRecommendedJobs() {
  const response = await apiRequest("matching/recommended-jobs/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (response.status === 403) {
    return null;
  }
  if (!response.ok) {
    return null;
  }
  const data = await readResponseData(response);
  const results = Array.isArray(data?.results) ? data.results : [];
  // An empty list comes with the backend's reason (already applied, no skill
  // fit, out of range...), so the page never guesses at it.
  const jobs = results
    .map((entry) => {
      const job = normalizeBackendJob(entry.job);
      if (!job) {
        return null;
      }
      return {
        ...job,
        aiScore: entry.ai_score,
        aiSkillSimilarity: entry.skill_similarity,
        aiDistanceKm: entry.distance_km,
        aiSkillContribution: entry.skill_contribution,
        aiProximityContribution: entry.proximity_contribution,
        aiCertificateContribution: entry.certificate_contribution,
        aiHistoryContribution: entry.history_contribution,
        aiCertificateMatch: entry.certificate_match,
        aiHistoryJobs: entry.history_jobs,
        aiRatingContribution: entry.rating_contribution,
        aiRateContribution: entry.rate_contribution,
        aiRatingValue: entry.rating_value,
        aiRatingIsDefault: entry.rating_is_default,
        aiRateMatch: entry.rate_match,
        aiExactSkillMatch: entry.exact_skill_match,
      };
    })
    .filter(Boolean);
  return { jobs, emptyMessage: typeof data?.empty_message === "string" ? data.empty_message : "" };
}

export async function fetchNotifications(username) {
  const records = await fetchAllRecords("notifications/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeBackendNotification).filter(Boolean);
}

export async function fetchReviews({ username, role, selectedWorkerUsername = "" }) {
  const requests = [
    fetchAllRecords(`reviews/?username=${encodeURIComponent(username)}`, { auth: false, suppressUnauthorized: true }),
    fetchAllRecords(`reviews/?author_username=${encodeURIComponent(username)}`, { auth: true, suppressUnauthorized: true }),
  ];
  if (role === "household" && selectedWorkerUsername) {
    requests.push(fetchAllRecords(`reviews/?username=${encodeURIComponent(selectedWorkerUsername)}`, { auth: false, suppressUnauthorized: true }));
  }
  const results = await Promise.all(requests);
  // A failed list stays null ("keep what we had"), the same contract as
  // fetchAllRecords: turning it into [] used to blank the review screens
  // until the next poll.
  return results.map((records) => (records ? records.map(normalizeBackendReview).filter(Boolean) : null));
}

// Chat between a household and the worker it hired. A conversation id is the
// hire's JobApplication id; the backend refuses (403) once the hire is no
// longer active, so errors carry the HTTP status for the widget to react to.
function normalizeChatMessage(message) {
  return {
    id: message.id,
    conversationId: message.conversation_id,
    senderId: message.sender_id,
    senderName: message.sender_name || "",
    isMine: Boolean(message.is_mine),
    content: message.content || "",
    createdAt: message.created_at || "",
    isRead: Boolean(message.is_read),
    status: "sent",
  };
}

function normalizeConversation(conversation) {
  const other = conversation.other_party || {};
  return {
    id: conversation.id,
    jobId: conversation.job_id,
    jobTitle: conversation.job_title || "Service Request",
    statusLabel: conversation.status_label || "",
    // The job is done or cancelled: the thread can be read, not added to.
    readOnly: Boolean(conversation.read_only),
    serviceRate: conversation.service_rate,
    otherPartyName: other.name || other.username || "",
    otherPartyRole: other.role || "",
    otherPartyPhoto: other.photo_url || "",
    lastMessage: conversation.last_message ? normalizeChatMessage(conversation.last_message) : null,
    unreadCount: conversation.unread_count || 0,
  };
}

async function chatRequest(path, options, fallbackMessage) {
  const response = await apiRequest(path, { auth: true, ...options });
  const data = await readResponseData(response);
  if (!response.ok) {
    const error = new Error(getApiErrorMessage(data, fallbackMessage));
    error.status = response.status;
    throw error;
  }
  return data;
}

export async function getConversations() {
  const data = await chatRequest("conversations/", { suppressUnauthorized: true }, "Unable to load conversations.");
  return unwrapRecords(data).map(normalizeConversation);
}

export async function getMessages(hireId, afterId = null) {
  const query = afterId ? `?after=${encodeURIComponent(afterId)}` : "";
  const data = await chatRequest(
    `conversations/${hireId}/messages/${query}`,
    { suppressUnauthorized: true },
    "Unable to load messages.",
  );
  return unwrapRecords(data).map(normalizeChatMessage);
}

export async function sendMessage(hireId, content) {
  const data = await chatRequest(
    `conversations/${hireId}/messages/`,
    { method: "POST", body: { content } },
    "Message not sent.",
  );
  return normalizeChatMessage(data);
}

export async function markConversationRead(hireId) {
  return chatRequest(
    `conversations/${hireId}/read/`,
    { method: "POST", suppressUnauthorized: true },
    "Unable to update messages.",
  );
}

/**
 * "Report an issue" -- an incident filed against a specific job's other
 * party (a household reporting a worker, or vice versa), reviewed by admin.
 * Distinct from the activity reports above: this is a complaint queue, not
 * a personal summary.
 */
export async function fetchMyComplaints(statusFilter) {
  const query = statusFilter ? `?status=${encodeURIComponent(statusFilter)}` : "";
  const records = await fetchAllRecords(`complaints/${query}`, { auth: true, suppressUnauthorized: true });
  if (!records) {
    return null;
  }
  return records.map(normalizeBackendComplaint).filter(Boolean);
}

export async function createComplaint({ jobId, respondentId, complaintType, otherType = "", description, evidence = [], video = null }) {
  const fields = {
    job: jobId,
    respondent: respondentId,
    complaint_type: complaintType,
    // What the filer called it when they chose "Other".
    other_type: otherType,
    description,
  };
  // Photos force multipart; without them keep the plain JSON body so the
  // existing (JSON-only) callers and tests are unaffected.
  let body = fields;
  if (evidence.length > 0 || video) {
    body = new FormData();
    Object.entries(fields).forEach(([key, value]) => {
      if (value !== undefined && value !== null) body.append(key, value);
    });
    evidence.forEach((file) => body.append("evidence", file));
    if (video) body.append("video", video);
  }
  const response = await apiRequest("complaints/create/", {
    method: "POST",
    auth: true,
    body,
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to submit this complaint."));
  }
  return normalizeBackendComplaint(data);
}

/** The person who filed a complaint adds photos or a video while it is still
 * being reviewed. */
export async function addComplaintEvidence(complaintId, { photos = [], video = null } = {}) {
  const body = new FormData();
  photos.forEach((file) => body.append("evidence", file));
  if (video) body.append("video", video);
  const response = await apiRequest(`complaints/${complaintId}/add-evidence/`, {
    method: "POST",
    auth: true,
    body,
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to add this proof."));
  }
  return normalizeBackendComplaint(data);
}

export async function fetchAdminComplaints({ status: statusFilter, type: typeFilter } = {}) {
  const params = new URLSearchParams();
  if (statusFilter) params.set("status", statusFilter);
  if (typeFilter) params.set("type", typeFilter);
  const query = params.toString();
  const records = await fetchAllRecords(`complaints/admin/${query ? `?${query}` : ""}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeBackendComplaint).filter(Boolean);
}

export async function updateComplaintAdmin(complaintId, { status: nextStatus, resolution, adminNotes }) {
  const body = {};
  if (nextStatus !== undefined) body.status = nextStatus;
  if (resolution !== undefined) body.resolution = resolution;
  if (adminNotes !== undefined) body.admin_notes = adminNotes;
  const response = await apiRequest(`complaints/admin/${complaintId}/`, {
    method: "PATCH",
    auth: true,
    body,
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update this complaint."));
  }
  return normalizeBackendComplaint(data);
}

export async function setComplaintRespondentBlocked(complaintId, { blocked, reason = "", durationDays = null }) {
  const response = await apiRequest(`complaints/admin/${complaintId}/block/`, {
    method: "POST",
    auth: true,
    body: { blocked, reason, duration_days: durationDays },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update this account."));
  }
  return normalizeBackendComplaint(data);
}

/** Sends the person a complaint names a warning (superadmin only). */
export async function warnComplaintRespondent(complaintId, message) {
  const response = await apiRequest(`complaints/admin/${complaintId}/warn/`, {
    method: "POST",
    auth: true,
    body: { message },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to send this warning."));
  }
  return normalizeBackendComplaint(data);
}

/**
 * The jobs the signed-in household or worker can file a complaint about,
 * each with who it could name (the backend applies the create rule).
 */
export async function fetchFileableJobs() {
  const records = await fetchAllRecords("complaints/fileable-jobs/", { auth: true, suppressUnauthorized: true });
  if (!records) {
    return null;
  }
  return records.map((job) => ({
    id: job.job,
    title: job.title || "",
    jobType: job.job_type || "",
    locationLabel: job.location_label || "",
    startDate: job.job_start_date || "",
    endDate: job.job_end_date || "",
    status: job.status || "",
    statusLabel: job.status_label || "",
    people: (job.people || []).map((person) => ({
      id: person.id,
      username: person.username || "",
      name: person.name || person.username || "",
    })),
  }));
}

/**
 * The User Management screen's suspend/restore action -- targets a username
 * directly, unlike setComplaintRespondentBlocked() above which only works
 * through a complaint record. Both hit the same shared backend logic.
 */
export async function setUserAccountBlocked(username, { blocked, reason = "", durationDays = null }) {
  const response = await apiRequest(`accounts/profiles/${encodeURIComponent(username)}/block/`, {
    method: "POST",
    auth: true,
    body: { blocked, reason, duration_days: durationDays },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to update this account."));
  }
  return normalizeProfileRecord(data);
}

function buildReportQuery({ start, end } = {}) {
  const params = new URLSearchParams();
  if (start) params.set("start", start);
  if (end) params.set("end", end);
  const query = params.toString();
  return query ? `?${query}` : "";
}

/** Whether the household can post a job now, and if not, which job to close
 * out first: {can_post, kind: "mark_done" | "rate", job_id, job_title, message}. */
export async function fetchPostingStatus() {
  const response = await apiRequest("jobs/posting-status/", { auth: true, suppressUnauthorized: true });
  if (!response.ok) {
    return null;
  }
  return readResponseData(response);
}

export async function fetchPlatformReport(period) {
  const response = await apiRequest(`reports/platform/${buildReportQuery(period)}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    return null;
  }
  return readResponseData(response);
}

/**
 * Reports download as CSV through the same endpoints. The browser cannot set
 * an Authorization header on a plain link, so the file is fetched normally
 * and handed to the user as an object URL.
 */
export async function downloadPlatformReportCsv(period) {
  const query = buildReportQuery(period);
  const separator = query ? "&" : "?";
  const response = await apiRequest(`reports/platform/${query}${separator}export=csv`, { auth: true });
  if (!response.ok) {
    throw new Error("Unable to download the report.");
  }
  const blob = await response.blob();
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = "gawago-platform-report.csv";
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
  return true;
}

/** The superadmin complaints queue as CSV, with the same status filter. */
export async function downloadComplaintsCsv({ status: statusFilter } = {}) {
  const params = new URLSearchParams({ export: "csv" });
  if (statusFilter) params.set("status", statusFilter);
  const response = await apiRequest(`complaints/admin/?${params.toString()}`, { auth: true });
  if (!response.ok) {
    throw new Error("Unable to download the complaints.");
  }
  const blob = await response.blob();
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `gawago-complaints${statusFilter ? `-${statusFilter}` : ""}.csv`;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
  return true;
}

export async function fetchDashboardMetrics() {
  const response = await apiRequest("analytics/dashboard-metrics/", {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!response.ok) {
    throw new Error("Failed to load dashboard metrics");
  }
  return readResponseData(response);
}

export async function markBackendNotificationRead(backendId) {
  if (!backendId) {
    return false;
  }
  const response = await apiRequest(`notifications/${backendId}/read/`, {
    method: "PATCH",
    auth: true,
    suppressUnauthorized: true,
  });
  return response.ok;
}

/** Marks every notification of the signed-in account read in one request. */
export async function markAllBackendNotificationsRead() {
  const response = await apiRequest("notifications/read-all/", {
    method: "POST",
    auth: true,
    suppressUnauthorized: true,
  });
  return response.ok;
}

export async function deleteBackendNotification(backendId) {
  if (!backendId) {
    return false;
  }
  const response = await apiRequest(`notifications/${backendId}/`, {
    method: "DELETE",
    auth: true,
  });
  if (!response.ok) {
    const data = await readResponseData(response);
    throw new Error(getApiErrorMessage(data, "Unable to delete notification."));
  }
  return true;
}

// Password reset (AGENTS.md III.A). Typing an email, username or mobile
// number only finds the account(s); nothing is sent until one account and one
// channel are chosen, and the rest of the flow carries the signed account_ref.
export function lookupResetAccounts(identifier) {
  return postOtpRequest(
    "accounts/forgot-password/lookup/",
    { identifier: String(identifier || "").trim() },
    "Unable to find that account.",
  );
}

/** Send, or send again, the reset code through one channel: "email" or "sms". */
export function sendResetCode(accountRef, channel) {
  return postOtpRequest("accounts/forgot-password/", { account_ref: accountRef, channel }, "Unable to send reset code.");
}

export function verifyPasswordResetToken(accountRef, token) {
  return postOtpRequest("accounts/verify-reset-token/", { account_ref: accountRef, token }, "Invalid reset code.");
}

/** Sets the new password with the reset token a verified code earned. */
export function resetPassword({ resetToken, newPassword }) {
  return postOtpRequest(
    "accounts/reset-password/",
    { reset_token: resetToken, new_password: newPassword },
    "Unable to reset password.",
  );
}

/**
 * Admin certificate verification (panelist feature #11) and worker ID
 * document verification (#12). Both backends shipped with tests but no UI,
 * so these are the client calls that finally make them reachable.
 */
export async function fetchAdminCertificates(statusFilter = "pending") {
  const query = statusFilter ? `?status=${encodeURIComponent(statusFilter)}` : "";
  const records = await fetchAllRecords(`accounts/admin/certificates/${query}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    return null;
  }
  return records.map(normalizeCertificate).filter(Boolean);
}

/** Downloads the signed-in person's own job history (worker) or employer
 * record (household) as "csv" or "pdf". */
export async function downloadJobHistory(format, { isHousehold = false } = {}) {
  const response = await apiRequest(`reports/me/history/?export=${format === "pdf" ? "pdf" : "csv"}`, {
    auth: true,
    timeoutMs: 60000,
  });
  if (!response.ok) {
    const data = await readResponseData(response);
    throw new Error(getApiErrorMessage(data, "Unable to download your record."));
  }
  const blob = await response.blob();
  const match = /filename="([^"]+)"/.exec(response.headers.get("Content-Disposition") || "");
  // The server's own name; a cross-origin response hides Content-Disposition,
  // so the same name is built here (the app saves it under it too).
  const filename = match
    ? match[1]
    : `gawago-${isHousehold ? "household-record" : "worker-history"}.${format === "pdf" ? "pdf" : "csv"}`;
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/** The worker proposes a different rate and/or start date on their
 * application or invitation. */
export async function proposeCounterOffer(applicationId, { rate = "", startDate = "", message = "" } = {}) {
  const response = await apiRequest(`jobs/applications/${applicationId}/counter-offer/`, {
    method: "POST",
    auth: true,
    body: { rate: rate === "" ? null : rate, start_date: startDate || null, message },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to send your offer."));
  }
  return data;
}

/** The household accepts or declines a worker's counter offer. */
export async function decideCounterOffer(offerId, decision) {
  const response = await apiRequest(`jobs/counter-offers/${offerId}/decision/`, {
    method: "POST",
    auth: true,
    body: { decision },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to answer this offer."));
  }
  return data;
}

/** The worker steps away from a job: takes back a pending application, or
 * backs out of a hire before the job starts (a reason is required then). */
export async function withdrawApplication(applicationId, reason = "") {
  const response = await apiRequest(`jobs/applications/${applicationId}/withdraw/`, {
    method: "POST",
    auth: true,
    body: { reason },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to withdraw from this job."));
  }
  return data;
}

/** The worker says the work is finished, with an optional note, up to five
 * photos and one short video as proof. The household still marks the job
 * done. */
export async function confirmWorkFinished(applicationId, { note = "", photos = [], video = null } = {}) {
  const body = new FormData();
  body.append("note", note);
  photos.forEach((photo) => body.append("photos", photo));
  if (video) {
    body.append("video", video);
  }
  const response = await apiRequest(`jobs/applications/${applicationId}/confirm-completion/`, {
    method: "POST",
    auth: true,
    body,
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to send your confirmation."));
  }
  return data;
}

export async function reviewCertificate(certificateId, { status, notes = "" }) {
  const response = await apiRequest(`accounts/admin/certificates/${certificateId}/`, {
    method: "PATCH",
    auth: true,
    body: { verification_status: status, verification_notes: notes },
  });
  const data = await readResponseData(response);
  if (!response.ok) {
    throw new Error(getApiErrorMessage(data, "Unable to review this certificate."));
  }
  return normalizeCertificate(data);
}


/** The superadmin's SMS check: is the SMS Gate gateway set up? */
/**
 * Whether the backend also texts sign-up and reset codes (SMS Gate is set
 * up). Public and sent without a token. Any failure reads as "no", so a
 * screen never promises a text that won't come.
 */
export async function fetchSmsEnabled() {
  try {
    const response = await apiRequest("common/sms-status/", { auth: false, timeoutMs: 10000 });
    if (!response.ok) {
      return false;
    }
    const data = await readResponseData(response);
    return data?.enabled === true;
  } catch {
    return false;
  }
}

// --- Text blast (superadmin: Admin Management > Text Messages) -----------------
// Recipients are re-checked on the server when a blast is made; the list here
// is only for choosing from. Sent = the SMS Gate phone accepted the text.

async function blastRequest(path, options, fallbackMessage) {
  const response = await apiRequest(path, { auth: true, ...options });
  const data = await readResponseData(response);
  if (!response.ok) {
    const error = new Error(getApiErrorMessage(data, fallbackMessage));
    error.status = response.status;
    throw error;
  }
  return data;
}

export function fetchSmsBlastLimits() {
  return blastRequest("admin/sms/limits/", {}, "Unable to load the text blast limits.");
}

/** Everyone who can be texted that matches the filters, every page. */
export async function fetchSmsBlastRecipients({ role = "", verified = "", query = "" } = {}) {
  const params = new URLSearchParams();
  if (role) params.set("role", role);
  if (verified) params.set("verified", verified);
  if (query.trim()) params.set("q", query.trim());
  const suffix = params.toString();
  const records = await fetchAllRecords(`admin/sms/recipients/${suffix ? `?${suffix}` : ""}`, {
    auth: true,
    suppressUnauthorized: true,
  });
  if (!records) {
    throw new Error("Unable to load the people who can be texted.");
  }
  return records;
}

export function createSmsBlast({ message, recipientIds }) {
  return blastRequest(
    "admin/sms/blast/",
    { method: "POST", body: { message, recipient_ids: recipientIds } },
    "The text blast couldn't be started.",
  );
}

/** One page of the blast history (newest first): {results, next, count}. */
export function fetchSmsBlasts(page = 1) {
  return blastRequest(`admin/sms/blasts/?page=${page}`, {}, "Unable to load the blast history.");
}

export function fetchSmsBlast(id) {
  return blastRequest(`admin/sms/blasts/${id}/`, {}, "Unable to load that blast.");
}

/** One page of who a blast texted and how each went. */
export function fetchSmsBlastRecipientPage(id, page = 1) {
  return blastRequest(`admin/sms/blasts/${id}/recipients/?page=${page}`, {}, "Unable to load that blast's recipients.");
}

export function retrySmsBlast(id) {
  return blastRequest(`admin/sms/blasts/${id}/retry/`, { method: "POST" }, "Unable to retry the failed texts.");
}
