import React from "react";
import ChangePasswordCard from "./ChangePasswordCard";
import {
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  Legend,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";
import { DashboardSidebar, MetricCard, MobileDashboardTopbar } from "./DashboardLayout";
import SuperAdminHeatMap from "./SuperAdminHeatMap";
import VerificationBanFlag from "./VerificationBanFlag";
import AdminPlatformReport from "./AdminPlatformReport";
import ReportsView from "./ReportsView";
import AdminComplaintsQueue from "./AdminComplaintsQueue";
import AdminCredentialsQueue from "./AdminCredentialsQueue";
import AdminSmsBlastCard from "./AdminSmsBlastCard";
import UserManagementView from "./UserManagementView";
import VerificationRoleTabs, { filterVerificationRequestsByRole } from "./VerificationRoleTabs";
import {
  ANALYTICS_CHART_COLORS,
  PHILIPPINES_MAP_CENTER,
} from "../constants/appConstants";
import { formatCurrency, formatTimeAgo, formatTimestamp, formatWorkerRate, getDisplayName, isImagePreviewUrl } from "../utils/formatters";
import { loadLeafletAssets } from "../utils/mapAssets";
import { confirmDialog } from "./AppDialogs";
import {
  createAdminAccount,
  fetchAdminAccounts,
  fetchAdminAuditLog,
  setAdminAccountActive,
} from "../services/backendDataService";

const EMPTY_ADMIN_FORM = {
  username: "",
  email: "",
  firstName: "",
  lastName: "",
  password: "",
};

// Rating Distribution is one measure (worker count) across an ordered scale
// (5 stars down to 1), so it gets a sequential ramp -- one hue, more-is-
// better reads darker -- rather than the flat fill it had before. Built by
// tinting --gg-leaf-deep toward white; index 0 matches the backend's fixed
// [5, 4, 3, 2, 1]-star order (apps/analytics/services.py _build_rating_distribution).
const RATING_DISTRIBUTION_COLORS = [
  "rgba(92, 122, 52, 1)", // 5 stars
  "rgba(92, 122, 52, 0.78)", // 4 stars
  "rgba(92, 122, 52, 0.58)", // 3 stars
  "rgba(92, 122, 52, 0.4)", // 2 stars
  "rgba(92, 122, 52, 0.25)", // 1 star
];

export default function SuperAdminDashboardView({
  currentUser,
  dashboardMetrics,
  handleAdminApproveVerification,
  handleAdminRejectVerification,
  handleLogout,
  heatMapMetric,
  openFilePreview,
  openVerificationRequest,
  pendingVerificationRequests,
  postedJobs,
  refreshProfilesFromBackend,
  registeredHouseholds,
  registeredWorkers,
  rejectedVerificationRequests,
  selectedVerificationRequest,
  setHeatMapMetric,
  setSuperAdminSection,
  superAdminSection,
  verificationRequests,
}) {
  const [verificationModalRequestId, setVerificationModalRequestId] = React.useState(null);
  const [verificationRoleFilter, setVerificationRoleFilter] = React.useState("all");
  const visibleVerificationRequests = filterVerificationRequestsByRole(verificationRequests, verificationRoleFilter);
  // Real audit trail from the backend's AdminActionLog -- fetched only when
  // the tab is actually open, not kept fabricated from verification
  // requests plus a permanently-fake "Current session" row.
  const [auditLogs, setAuditLogs] = React.useState([]);
  const [auditLoading, setAuditLoading] = React.useState(false);
  const [auditError, setAuditError] = React.useState("");
  React.useEffect(() => {
    if (superAdminSection !== "audit") return;
    let cancelled = false;
    setAuditLoading(true);
    setAuditError("");
    fetchAdminAuditLog()
      .then((logs) => {
        if (cancelled) return;
        if (logs) {
          setAuditLogs(logs);
        } else {
          setAuditError("Unable to load the audit log right now.");
        }
      })
      .finally(() => {
        if (!cancelled) setAuditLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [superAdminSection]);
  // Registered admins, also from the backend. This table used to be a single
  // hardcoded row with buttons that did nothing.
  const [adminAccounts, setAdminAccounts] = React.useState([]);
  const [adminsLoading, setAdminsLoading] = React.useState(false);
  const [adminsError, setAdminsError] = React.useState("");
  const [adminFormOpen, setAdminFormOpen] = React.useState(false);
  const [adminForm, setAdminForm] = React.useState(EMPTY_ADMIN_FORM);
  const [adminFormError, setAdminFormError] = React.useState("");
  const [adminFormSaving, setAdminFormSaving] = React.useState(false);
  const [adminNotice, setAdminNotice] = React.useState("");
  const [adminBusyUsername, setAdminBusyUsername] = React.useState("");

  const loadAdminAccounts = React.useCallback(async () => {
    setAdminsLoading(true);
    setAdminsError("");
    try {
      const accounts = await fetchAdminAccounts();
      if (accounts) {
        setAdminAccounts(accounts);
      } else {
        setAdminsError("Unable to load the admin list right now.");
      }
    } finally {
      setAdminsLoading(false);
    }
  }, []);

  React.useEffect(() => {
    if (superAdminSection !== "adminmgmt") return;
    loadAdminAccounts();
  }, [superAdminSection, loadAdminAccounts]);
  // Change Password opens from a button beside Add Admin instead of sitting
  // under the admin table.
  const [passwordDialogOpen, setPasswordDialogOpen] = React.useState(false);
  React.useEffect(() => {
    if (!passwordDialogOpen) return undefined;
    const onKeyDown = (event) => {
      if (event.key === "Escape") setPasswordDialogOpen(false);
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [passwordDialogOpen]);

  async function handleCreateAdmin(event) {
    event.preventDefault();
    if (adminFormSaving) return;
    setAdminFormSaving(true);
    setAdminFormError("");
    setAdminNotice("");
    try {
      const created = await createAdminAccount(adminForm);
      setAdminForm(EMPTY_ADMIN_FORM);
      setAdminFormOpen(false);
      setAdminNotice(`Admin account "${created.username}" created.`);
      await loadAdminAccounts();
    } catch (error) {
      setAdminFormError(error.message);
    } finally {
      setAdminFormSaving(false);
    }
  }

  async function handleToggleAdminActive(admin) {
    if (adminBusyUsername) return;
    const nextActive = !admin.isActive;
    if (
      !nextActive &&
      !(await confirmDialog({
        title: `Deactivate "${admin.username}"?`,
        message: "They will be signed out immediately and won't be able to log in.",
        confirmLabel: "Deactivate",
        tone: "danger",
      }))
    ) {
      return;
    }
    setAdminBusyUsername(admin.username);
    setAdminsError("");
    setAdminNotice("");
    try {
      await setAdminAccountActive(admin.username, nextActive);
      setAdminNotice(`"${admin.username}" ${nextActive ? "reactivated" : "deactivated"}.`);
      await loadAdminAccounts();
    } catch (error) {
      setAdminsError(error.message);
    } finally {
      setAdminBusyUsername("");
    }
  }
  const analytics = dashboardMetrics?.analytics || {};
  const analyticsSummary = analytics.summary || {};
  const totalUsers = analyticsSummary.totalUsers ?? registeredWorkers.length + registeredHouseholds.length;
  const totalWorkers = analyticsSummary.totalWorkers ?? registeredWorkers.length;
  const householdCount = analyticsSummary.households ?? registeredHouseholds.length;
  const totalJobPostings = analyticsSummary.totalJobPostings ?? postedJobs.length;
  const activeJobs = analyticsSummary.activeJobs ?? postedJobs.filter((job) => job.status === "Open").length;
  const activeApplications = analyticsSummary.activeApplications ?? postedJobs.reduce(
    (sum, job) =>
      sum +
      (job.applications || []).filter(
        (application) => !["Rejected", "Completed", "Cancelled"].includes(application.status),
      ).length,
    0,
  );
  const completedServices = analyticsSummary.completedServices ?? postedJobs.filter((job) => job.status === "Completed").length;
  const cancelledRequests = analyticsSummary.cancelledRequests ?? postedJobs.filter((job) => job.status === "Cancelled").length;
  const ongoingMatches = analyticsSummary.ongoingMatches ?? postedJobs.filter((job) =>
    (job.applications || []).some((application) => application.status === "Hired"),
  ).length;
  const verifiedUsers = analyticsSummary.verifiedUsers ?? analyticsSummary.verifiedWorkers ?? registeredWorkers.filter((worker) => worker.verification === "Verified").length;
  const verifiedWorkers = analyticsSummary.verifiedWorkers ?? registeredWorkers.filter((worker) => worker.verification === "Verified").length;
  const verifiedPercent = analyticsSummary.verifiedPercent ?? (registeredWorkers.length ? Math.round((verifiedWorkers / registeredWorkers.length) * 100) : 0);
  const pendingVerificationCount = analyticsSummary.pendingVerifications ?? pendingVerificationRequests.length;
  const rejectedVerificationCount = analyticsSummary.rejectedVerifications ?? rejectedVerificationRequests.length;
  const rejectedWorkerVerifications = analyticsSummary.rejectedWorkers ?? registeredWorkers.filter((worker) => worker.verification === "Rejected").length;
  const monthlyJobRequests = analytics.monthlyJobRequests || [];
  const serviceAnalytics = analytics.serviceAnalytics || [];
  const geographicAnalytics = analytics.geographicAnalytics || {};
  const barangayDemandVsSupply = geographicAnalytics.demandVsSupply || [];
  const ratingDistribution = analytics.ratingDistribution || [];
  const rateTransparency = analytics.rateTransparency || {};
  const jobCategories = rateTransparency.averageRatesByCategory || analytics.serviceRateSummary || [];
  const pricingTrends = rateTransparency.pricingTrends || [];
  const averageWorkerRating = analyticsSummary.averageWorkerRating || "No ratings yet";
  const ratedWorkerCount = analyticsSummary.ratedWorkerCount ?? 0;
  // Complaints replaced Worker Availability and Pending Verifications here
  // (2026-11-05): the queue already shows what is waiting, and complaints
  // per barangay point the superadmin at trouble spots. The backend only
  // counts complaints for a superadmin (AGENTS.md II.D).
  const heatMapOptions = [
    {
      id: "jobs",
      label: "Job Demand",
    },
    {
      id: "completed",
      label: "Completed Services",
    },
    {
      id: "complaints",
      label: "Complaints",
    },
  ];
  const selectedHeatMapOption = heatMapOptions.find((option) => option.id === heatMapMetric) || heatMapOptions[0];
  const heatMapData = (analytics.heatMapData || []).map((item) => ({
    ...item,
    value:
      selectedHeatMapOption.id === "completed"
        ? item.completed
        : selectedHeatMapOption.id === "complaints"
          ? item.complaints ?? 0
          : item.jobs,
  }));
  const analyticsOverviewGroups = [
    {
      title: "Account Overview",
      note: "Registered users by role",
      items: [
        { label: "Total Users", value: totalUsers },
        { label: "Workers", value: totalWorkers },
        { label: "Households", value: householdCount },
      ],
    },
    {
      title: "Employment Activity",
      note: "Posting, application, and service status",
      items: [
        { label: "Total Postings", value: totalJobPostings },
        { label: "Active Jobs", value: activeJobs },
        { label: "Active Applications", value: activeApplications },
        { label: "Ongoing Matches", value: ongoingMatches },
        { label: "Completed Services", value: completedServices },
        { label: "Cancelled Requests", value: cancelledRequests },
      ],
    },
    {
      title: "Trust and Verification",
      note: "Worker verification and reputation",
      items: [
        { label: "Verified Users", value: verifiedUsers },
        { label: "Pending", value: pendingVerificationCount, tone: pendingVerificationCount > 0 ? "warning" : "neutral" },
        { label: "Rejected", value: rejectedVerificationCount, tone: rejectedVerificationCount > 0 ? "danger" : "neutral" },
        { label: "Average Rating", value: averageWorkerRating, wide: true },
      ],
    },
  ];
  const tabs = [
    {
      id: "dashboard",
      label: "Dashboard",
    },
    {
      id: "verification",
      label: "Verification Queue",
    },
    {
      id: "credentials",
      label: "Worker Credentials",
    },
    {
      id: "users",
      label: "User Management",
    },
    {
      id: "analytics",
      label: "Analytics",
    },
    {
      id: "reports",
      label: "Reports",
    },
    {
      id: "complaints",
      label: "Complaints",
      // Complaints nobody has opened yet (panel feedback, 2026-12-07).
      count: Number(analyticsSummary.newComplaints) || 0,
    },
    {
      id: "adminmgmt",
      label: "Admin Management",
      section: "Account",
    },
    {
      id: "audit",
      label: "Audit Logs",
    },
  ];
  const renderStatusBadge = (status) => {
    const badgeClass =
      status === "Approved" || status === "Success"
        ? "text-bg-success"
        : status === "Rejected"
          ? "text-bg-danger"
          : "text-bg-warning";
    return <span className={`badge ${badgeClass}`}>{status}</span>;
  };
  const verificationModalRequest =
    verificationRequests.find((request) => String(request.id) === String(verificationModalRequestId)) || null;
  const verificationModalWorker =
    verificationModalRequest &&
    // By username only: it is unique. Matching by display name (or by an id
    // that may be a profile id rather than the user id) showed another
    // worker's phone, email and address when two accounts shared a name --
    // exactly the case the banned-name warning is about (2026-11-05).
    registeredWorkers.find((worker) => worker.username === verificationModalRequest.workerUsername);
  const verificationModalWorkerDetails = verificationModalRequest
    ? {
        id: verificationModalWorker?.id || verificationModalRequest.workerId,
        username: verificationModalWorker?.username || verificationModalRequest.workerUsername,
        firstName: verificationModalWorker?.firstName || "",
        lastName: verificationModalWorker?.lastName || "",
        displayName:
          verificationModalWorker?.displayName ||
          (verificationModalWorker
            ? getDisplayName(
                verificationModalWorker.firstName,
                verificationModalWorker.lastName,
                verificationModalWorker.username,
              )
            : verificationModalRequest.workerName || verificationModalRequest.workerUsername || "Worker"),
        phone: verificationModalWorker?.phone || verificationModalRequest.workerPhone || "",
        email: verificationModalWorker?.email || verificationModalRequest.workerEmail || "",
        barangay: verificationModalWorker?.barangay || verificationModalRequest.workerBarangay || "",
        streetAddress: verificationModalWorker?.streetAddress || verificationModalRequest.workerStreetAddress || "",
        skills: verificationModalWorker?.skills?.length ? verificationModalWorker.skills : verificationModalRequest.workerSkills || [],
        dailyRate: verificationModalWorker?.dailyRate ?? verificationModalRequest.workerDailyRate,
        yearsExperience:
          verificationModalWorker?.yearsExperience ?? verificationModalRequest.workerYearsExperience ?? 0,
      }
    : null;
  // Households list no skills, rate or experience: their request shows only
  // what a household account has.
  const verificationModalIsHousehold = verificationModalRequest?.accountRole === "household";
  const verificationModalRoleLabel = verificationModalIsHousehold ? "Household" : "Worker";
  const openVerificationModal = (request) => {
    openVerificationRequest(request.id);
    setVerificationModalRequestId(request.id);
  };
  const closeVerificationModal = () => {
    setVerificationModalRequestId(null);
  };
  const approveVerificationRequest = (requestId) => {
    handleAdminApproveVerification(requestId);
    closeVerificationModal();
  };
  const rejectVerificationRequest = (requestId) => {
    handleAdminRejectVerification(requestId);
    closeVerificationModal();
  };
  return (
    <div className="app-shell">
      {/* Below 768px the sidebar slides off-screen; without this burger every
          section after the first, and Log Out, were unreachable on a phone. */}
      <MobileDashboardTopbar resetKey={superAdminSection} />
      <main>
        <section className="worker-dashboard superadmin-dashboard">
          <div className="worker-layout">
            <DashboardSidebar
              brand="SuperAdmin Panel"
              items={tabs.map((tab) => ({
                ...tab,
                active: superAdminSection === tab.id,
                onClick: () => setSuperAdminSection(tab.id),
              }))}
              footerAction={{
                label: "Log Out",
                onClick: handleLogout,
              }}
            />
            <div className="worker-content">
              {superAdminSection === "dashboard" && (
                <>
                  <div className="superadmin-analytics mt-3">
                    <section className="analytics-overview" aria-label="Platform overview">
                      <div className="analytics-overview-head">
                        <div>
                          <span>Employment Activity</span>
                          <h2>Operational snapshot</h2>
                        </div>
                        <p>
                          Live counts across accounts, employment activity, verification status, and worker
                          reputation.
                        </p>
                      </div>

                      <div className="analytics-overview-grid">
                        {analyticsOverviewGroups.map((group) => (
                          <article className="analytics-overview-panel" key={group.title}>
                            <div className="analytics-overview-panel-head">
                              <h3>{group.title}</h3>
                              <p>{group.note}</p>
                            </div>
                            <div className="analytics-overview-metrics">
                              {group.items.map((item) => (
                                <div
                                  className={`analytics-overview-metric ${
                                    item.wide ? "wide" : ""
                                  } ${item.tone ? `tone-${item.tone}` : ""}`}
                                  key={`${group.title}-${item.label}`}
                                >
                                  <span>{item.label}</span>
                                  <strong>{item.value}</strong>
                                </div>
                              ))}
                            </div>
                          </article>
                        ))}
                      </div>
                    </section>
                  </div>

                <div className="profile-card mt-3">
                  <div className="profile-card-head">Hiring Performance</div>
                  <div className="p-4">
                    {/* Metric Cards */}
                    <div className="row g-3 mb-4">
                      <div className="col-6 col-xl-4">
                        <div className="card border-0 shadow-sm bg-success text-white">
                          <div className="card-body">
                            <h6 className="card-title text-white-50">Hiring Success Rate</h6>
                            <h2 className="mb-0">{dashboardMetrics.analytics?.enhancedAnalytics?.hiringSuccessRate || 0}%</h2>
                            <small>Applications → Hires</small>
                          </div>
                        </div>
                      </div>
                      <div className="col-6 col-xl-4">
                        <div className="card border-0 shadow-sm bg-info text-white">
                          <div className="card-body">
                            <h6 className="card-title text-white-50">Job Match Rate</h6>
                            <h2 className="mb-0">{dashboardMetrics.analytics?.enhancedAnalytics?.jobMatchRate || 0}%</h2>
                            <small>Jobs Successfully Matched</small>
                          </div>
                        </div>
                      </div>
                      <div className="col-6 col-xl-4">
                        <div className="card border-0 shadow-sm bg-warning text-white">
                          <div className="card-body">
                            <h6 className="card-title text-white-50">Hired Workers</h6>
                            <h2 className="mb-0">{dashboardMetrics.analytics?.enhancedAnalytics?.workerHiringStats?.hiredWorkers || 0}</h2>
                            <small>{dashboardMetrics.analytics?.enhancedAnalytics?.workerHiringStats?.hirePercentage || 0}% of total workers</small>
                          </div>
                        </div>
                      </div>
                    </div>

                    {/* Application Trends Chart */}
                    <div className="row g-3">
                      <div className="col-12">
                        <div className="card border-0 shadow-sm">
                          <div className="card-header bg-light fw-bold">Application Trends (Last 6 Months)</div>
                          <div className="card-body">
                            <p className="analytics-chart-note">
                              How many job applications workers sent each month over the last six months.
                            </p>
                            {(dashboardMetrics.analytics?.enhancedAnalytics?.applicationTrends || []).length > 0 ? (
                              <ResponsiveContainer width="100%" height={300}>
                                <LineChart data={dashboardMetrics.analytics.enhancedAnalytics.applicationTrends}>
                                  <CartesianGrid strokeDasharray="3 3" />
                                  <XAxis dataKey="month" />
                                  <YAxis />
                                  <Tooltip />
                                  <Line type="monotone" dataKey="applications" stroke="#5c7a34" strokeWidth={2} />
                                </LineChart>
                              </ResponsiveContainer>
                            ) : (
                              <p className="text-muted">No application data available</p>
                            )}
                          </div>
                        </div>
                      </div>
                    </div>

                    {/* Jobs posted against workers hired, month by month (panel
                        feedback, 2026-12-07) */}
                    <div className="row g-3 mt-3">
                      <div className="col-12">
                        <div className="card border-0 shadow-sm">
                          <div className="card-header bg-light fw-bold">Jobs Posted vs. Workers Hired (Monthly)</div>
                          <div className="card-body">
                            <p className="analytics-chart-note">
                              For each of the last six months: jobs posted, workers hired, jobs completed and jobs
                              cancelled. Hires and cancellations count in the month they happened.
                            </p>
                            {(dashboardMetrics.analytics?.enhancedAnalytics?.monthlyHiring || []).length > 0 ? (
                              <ResponsiveContainer width="100%" height={300}>
                                <BarChart data={dashboardMetrics.analytics.enhancedAnalytics.monthlyHiring}>
                                  <CartesianGrid strokeDasharray="3 3" />
                                  <XAxis dataKey="month" />
                                  <YAxis allowDecimals={false} />
                                  <Tooltip />
                                  <Legend />
                                  <Bar dataKey="posted" name="Jobs posted" fill="#9ebf5e" />
                                  <Bar dataKey="hired" name="Workers hired" fill="#5c7a34" />
                                  <Bar dataKey="completed" name="Jobs completed" fill="#2f6f8f" />
                                  <Bar dataKey="cancelled" name="Jobs cancelled" fill="#b5573e" />
                                </BarChart>
                              </ResponsiveContainer>
                            ) : (
                              <p className="text-muted">No hiring data available</p>
                            )}
                          </div>
                        </div>
                      </div>
                    </div>

                    {/* Service Type Breakdown */}
                    <div className="row g-3 mt-3">
                      <div className="col-lg-6">
                        <div className="card border-0 shadow-sm">
                          <div className="card-header bg-light fw-bold">Service Type Distribution</div>
                          <div className="card-body">
                            <p className="analytics-chart-note">How many jobs households posted for each type of service.</p>
                            {(dashboardMetrics.analytics?.serviceAnalytics || []).length > 0 ? (
                              <ResponsiveContainer width="100%" height={300}>
                                <BarChart data={dashboardMetrics.analytics.serviceAnalytics}>
                                  <CartesianGrid strokeDasharray="3 3" />
                                  <XAxis dataKey="service" angle={-45} textAnchor="end" height={100} />
                                  <YAxis />
                                  <Tooltip />
                                  <Bar dataKey="requests" fill="#9ebf5e" />
                                </BarChart>
                              </ResponsiveContainer>
                            ) : (
                              <p className="text-muted">No service data available</p>
                            )}
                          </div>
                        </div>
                      </div>

                      {/* Monthly Job Requests */}
                      <div className="col-lg-6">
                        <div className="card border-0 shadow-sm">
                          <div className="card-header bg-light fw-bold">Monthly Job Postings</div>
                          <div className="card-body">
                            <p className="analytics-chart-note">
                              How many jobs households posted each month over the last six months.
                            </p>
                            {(dashboardMetrics.analytics?.monthlyJobRequests || []).length > 0 ? (
                              <ResponsiveContainer width="100%" height={300}>
                                <BarChart data={dashboardMetrics.analytics.monthlyJobRequests}>
                                  <CartesianGrid strokeDasharray="3 3" />
                                  <XAxis dataKey="month" />
                                  <YAxis />
                                  <Tooltip />
                                  <Bar dataKey="requests" fill="#9ebf5e" />
                                </BarChart>
                              </ResponsiveContainer>
                            ) : (
                              <p className="text-muted">No monthly data available</p>
                            )}
                          </div>
                        </div>
                      </div>
                    </div>
                  </div>
                </div>
                </>
              )}
              {superAdminSection === "reports" && (
                <>
                  <AdminPlatformReport />
                  <ReportsView
                    postedJobs={postedJobs}
                    registeredHouseholds={registeredHouseholds}
                    registeredWorkers={registeredWorkers}
                  />
                </>
              )}
              {superAdminSection === "complaints" && (
                <AdminComplaintsQueue
                  currentUser={currentUser}
                  postedJobs={postedJobs}
                  refreshProfilesFromBackend={refreshProfilesFromBackend}
                  registeredHouseholds={registeredHouseholds}
                  registeredWorkers={registeredWorkers}
                />
              )}
              {superAdminSection === "credentials" && <AdminCredentialsQueue />}
              {superAdminSection === "users" && (
                <UserManagementView
                  currentUser={currentUser}
                  postedJobs={postedJobs}
                  refreshProfilesFromBackend={refreshProfilesFromBackend}
                  registeredHouseholds={registeredHouseholds}
                  registeredWorkers={registeredWorkers}
                />
              )}
              {superAdminSection === "verification" && (
                <div className="profile-card mt-3">
                  <div className="profile-card-head d-flex justify-content-between align-items-center gap-3 flex-wrap">
                    <span>Verification Queue</span>
                    <span className="small text-muted">{verificationRequests.length} total requests</span>
                  </div>
                  <div className="px-3 pt-3">
                    <VerificationRoleTabs
                      requests={verificationRequests}
                      value={verificationRoleFilter}
                      onChange={setVerificationRoleFilter}
                    />
                  </div>
                  <div className="table-responsive gg-stack-wrap">
                    <table className="table align-middle mb-0 gg-stack-table">
                      <thead>
                        <tr>
                          <th>Account</th>
                          <th>Submitted</th>
                          <th>Submitted Files</th>
                          <th>Review Note</th>
                          <th>Status</th>
                        </tr>
                      </thead>
                      <tbody>
                        {visibleVerificationRequests.length > 0 ? (
                          visibleVerificationRequests.map((request) => (
                            <tr
                              className="verification-queue-row"
                              key={request.id}
                              role="button"
                              tabIndex={0}
                              onClick={() => openVerificationModal(request)}
                              onKeyDown={(event) => {
                                if (event.key === "Enter" || event.key === " ") {
                                  event.preventDefault();
                                  openVerificationModal(request);
                                }
                              }}
                            >
                              <td>
                                <strong>{request.workerName}</strong>
                                <br />
                                <span className="small text-muted">@{request.workerUsername}</span>
                                <span className={`verification-role-pill role-${request.accountRole}`}>
                                  {request.accountRole === "household" ? "Household" : "Worker"}
                                </span>
                                <div className="mt-1">
                                  <VerificationBanFlag request={request} compact />
                                </div>
                              </td>
                              <td>{formatTimestamp(request.submittedAt, "Recently")}</td>
                              <td>
                                {[request.primaryIdName || "Primary ID", request.secondaryDocName || "Supporting Doc"]
                                  .filter(Boolean)
                                  .join(", ")}
                              </td>
                              <td>{request.reviewNote || request.notes || "No notes yet"}</td>
                              <td>{renderStatusBadge(request.status)}</td>
                            </tr>
                          ))
                        ) : (
                          <tr>
                            <td colSpan="5" className="text-center text-muted py-4">
                              {verificationRequests.length > 0
                                ? `No ${verificationRoleFilter === "household" ? "household" : "worker"} verification requests.`
                                : "No verification requests yet."}
                            </td>
                          </tr>
                        )}
                      </tbody>
                    </table>
                  </div>
                  {verificationModalRequest && (
                    <div className="superadmin-verification-modal-backdrop" role="presentation" onClick={closeVerificationModal}>
                      <section
                        aria-modal="true"
                        className="superadmin-verification-modal"
                        role="dialog"
                        onClick={(event) => event.stopPropagation()}
                      >
                        <header className="superadmin-verification-modal-header">
                          <div className="superadmin-verification-identity">
                            <div className="superadmin-verification-avatar">
                              {String(verificationModalRequest.workerName || verificationModalRequest.workerUsername || verificationModalRoleLabel)
                                .slice(0, 2)
                                .toUpperCase()}
                            </div>
                            <div>
                              <div className="superadmin-verification-profile-name">
                                <h3>{verificationModalRequest.workerName || verificationModalRoleLabel}</h3>
                                {renderStatusBadge(verificationModalRequest.status)}
                              </div>
                              <p>@{verificationModalRequest.workerUsername || verificationModalRoleLabel.toLowerCase()}</p>
                            </div>
                          </div>
                          <p className="superadmin-verification-submitted">
                            <span>Submitted:</span> {formatTimestamp(verificationModalRequest.submittedAt, "Recently")}
                          </p>
                        </header>
                        <div className="superadmin-verification-modal-body">
                          <div className="superadmin-verification-worker-profile">
                            <VerificationBanFlag request={verificationModalRequest} />
                            <h4>{verificationModalRoleLabel} Details</h4>
                            <div className="superadmin-verification-profile-facts">
                              <div>
                                <strong>Full Name</strong>
                                <span>
                                  {verificationModalWorkerDetails?.displayName || "Not available"}
                                </span>
                              </div>
                              <div>
                                <strong>Phone</strong>
                                <span>{verificationModalWorkerDetails?.phone || "Not set"}</span>
                              </div>
                              <div>
                                <strong>Email</strong>
                                <span>{verificationModalWorkerDetails?.email || "Not set"}</span>
                              </div>
                              <div>
                                <strong>Barangay</strong>
                                <span>{verificationModalWorkerDetails?.barangay || "Not set"}</span>
                              </div>
                              <div>
                                <strong>Address</strong>
                                <span>{verificationModalWorkerDetails?.streetAddress || "Not set"}</span>
                              </div>
                              {!verificationModalIsHousehold && (
                                <>
                                  <div>
                                    <strong>Skills</strong>
                                    <span>
                                      {(verificationModalWorkerDetails?.skills || []).join(", ") || "No skills listed"}
                                    </span>
                                  </div>
                                  <div>
                                    <strong>Rate</strong>
                                    <span>{formatWorkerRate(verificationModalWorkerDetails?.dailyRate, "/day")}</span>
                                  </div>
                                  <div>
                                    <strong>Experience</strong>
                                    <span>
                                      {Number(verificationModalWorkerDetails?.yearsExperience || 0)}{" "}
                                      {Number(verificationModalWorkerDetails?.yearsExperience || 0) === 1 ? "year" : "years"}
                                    </span>
                                  </div>
                                </>
                              )}
                              <div>
                                <strong>ID Number</strong>
                                <span>
                                  {verificationModalRequest.primaryIdNumber
                                    ? `${verificationModalRequest.primaryIdTypeLabel || verificationModalRequest.primaryIdName || "ID"} · ${verificationModalRequest.primaryIdNumber}`
                                    : "Not given"}
                                </span>
                              </div>
                              <div>
                                <strong>{verificationModalRoleLabel} Notes</strong>
                                <span>{verificationModalRequest.notes || "No notes submitted."}</span>
                              </div>
                              <div>
                                <strong>Admin Note</strong>
                                <span>{verificationModalRequest.reviewNote || "No admin note yet."}</span>
                              </div>
                            </div>
                          </div>
                          <div className="superadmin-verification-documents h-100">
                            <h4>Submitted Documents</h4>
                            {[
                              {
                                label: "Primary ID",
                                name: verificationModalRequest.primaryIdName,
                                preview: verificationModalRequest.primaryIdPreview,
                              },
                              {
                                label: "Supporting Document",
                                name: verificationModalRequest.secondaryDocName,
                                preview: verificationModalRequest.secondaryDocPreview,
                              },
                            ].map((documentItem) => (
                              <div className="superadmin-verification-document-item" key={documentItem.label}>
                                <p className="small text-muted mb-1">{documentItem.label}</p>
                                <p className="fw-semibold mb-2">{documentItem.name || "No file name"}</p>
                                {documentItem.preview ? (
                                  isImagePreviewUrl(documentItem.preview) ? (
                                    <button
                                      type="button"
                                      className="verification-document-preview"
                                      onClick={() => openFilePreview(documentItem.preview)}
                                    >
                                      <img src={documentItem.preview} alt={`${documentItem.label} preview`} />
                                    </button>
                                  ) : (
                                    <button
                                      type="button"
                                      className="btn btn-outline-secondary btn-sm superadmin-document-open"
                                      onClick={() => openFilePreview(documentItem.preview)}
                                    >
                                      Open Document
                                    </button>
                                  )
                                ) : (
                                  <p className="small text-muted mb-0">
                                    Preview file is not stored for this backend record.
                                  </p>
                                )}
                              </div>
                            ))}
                          </div>
                        </div>

                        <div className="superadmin-verification-modal-actions">
                          <p className="superadmin-verification-review-note">
                            Review the submitted documents before approving.
                          </p>
                          {!["Approved", "Rejected"].includes(verificationModalRequest.status) ? (
                            <>
                              <button
                                className="btn btn-outline-danger"
                                type="button"
                                onClick={() => rejectVerificationRequest(verificationModalRequest.id)}
                              >
                                Reject
                              </button>
                              <button
                                className="btn btn-success"
                                type="button"
                                onClick={() => approveVerificationRequest(verificationModalRequest.id)}
                              >
                                Approve
                              </button>
                            </>
                          ) : (
                            <button className="btn btn-primary" type="button" onClick={closeVerificationModal}>
                              Done
                            </button>
                          )}
                        </div>
                      </section>
                    </div>
                  )}
                </div>
              )}

              {superAdminSection === "analytics" && (
                <>
                  <div className="superadmin-analytics mt-3">
                    <div className="profile-card analytics-card">
                      <div className="profile-card-head analytics-heatmap-head">
                        <span>Barangay Heat Map</span>
                        <div
                          className="btn-group btn-group-sm analytics-heatmap-tabs"
                          role="group"
                          aria-label="Heat map metric"
                        >
                          {heatMapOptions.map((option) => (
                            <button
                              key={option.id}
                              type="button"
                              className={`btn ${heatMapMetric === option.id ? "btn-primary" : "btn-outline-primary"}`}
                              onClick={() => setHeatMapMetric(option.id)}
                            >
                              {option.label}
                            </button>
                          ))}
                        </div>
                      </div>
                      <p className="analytics-chart-note">
                        {selectedHeatMapOption.id === "complaints"
                          ? "Complaints filed about jobs in each Tayabas City barangay. Bigger, redder circles mean more."
                          : "Activity in each Tayabas City barangay for the measure you pick above. Bigger, redder circles mean more."}
                      </p>
                      <SuperAdminHeatMap
                        data={heatMapData}
                        metricLabel={selectedHeatMapOption.label}
                        mapCenter={PHILIPPINES_MAP_CENTER}
                        loadLeafletAssets={loadLeafletAssets}
                      />
                    </div>

                    <div className="row g-3 mt-1 analytics-chart-grid">
                      <div className="col-xl-6">
                        <div className="profile-card analytics-card h-100">
                          <div className="profile-card-head">Monthly Job Requests</div>
                          <p className="analytics-chart-note">
                            How many jobs households posted each month over the last six months.
                          </p>
                          <div className="analytics-chart-wrap">
                            <ResponsiveContainer width="100%" height={280}>
                              <LineChart
                                data={monthlyJobRequests}
                                margin={{
                                  top: 16,
                                  right: 18,
                                  left: 0,
                                  bottom: 4,
                                }}
                              >
                                <CartesianGrid strokeDasharray="3 3" stroke="#ded7c4" />
                                <XAxis
                                  dataKey="month"
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <YAxis
                                  allowDecimals={false}
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <Tooltip />
                                <Line
                                  type="monotone"
                                  dataKey="requests"
                                  stroke="#5c7a34"
                                  strokeWidth={3}
                                  dot={{
                                    r: 4,
                                  }}
                                  activeDot={{
                                    r: 6,
                                  }}
                                />
                              </LineChart>
                            </ResponsiveContainer>
                          </div>
                        </div>
                      </div>
                      <div className="col-xl-6">
                        <div className="profile-card analytics-card h-100">
                          <div className="profile-card-head">Most Requested Services</div>
                          <p className="analytics-chart-note">
                            How many jobs were posted for each service, so you can see which work is most in demand.
                          </p>
                          <div className="analytics-chart-wrap">
                            <ResponsiveContainer width="100%" height={280}>
                              <BarChart
                                data={serviceAnalytics}
                                margin={{
                                  top: 16,
                                  right: 18,
                                  left: 0,
                                  bottom: 4,
                                }}
                              >
                                <CartesianGrid strokeDasharray="3 3" stroke="#ded7c4" />
                                <XAxis
                                  dataKey="service"
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <YAxis
                                  allowDecimals={false}
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <Tooltip />
                                {/* One measure, so one colour: a hue per bar meant nothing (fourth scan, 2026-11-01). */}
                                <Bar dataKey="requests" radius={[8, 8, 0, 0]} fill="#9ebf5e" />
                              </BarChart>
                            </ResponsiveContainer>
                          </div>
                        </div>
                      </div>
                    </div>

                    <div className="profile-card analytics-card analytics-geographic-card mt-3">
                      <div className="profile-card-head analytics-section-title">Geographic Analytics</div>
                      <p className="analytics-chart-note">
                        Job requests and available workers in the {barangayDemandVsSupply.length || 10} barangays with
                        the most demand. Where the job line is above the worker line, that barangay needs more workers.
                      </p>
                      <div className="analytics-chart-wrap">
                        {barangayDemandVsSupply.length > 0 ? (
                          <ResponsiveContainer width="100%" height={320}>
                            <LineChart
                              data={barangayDemandVsSupply}
                              margin={{
                                top: 16,
                                right: 18,
                                left: 0,
                                bottom: 4,
                              }}
                            >
                              <CartesianGrid strokeDasharray="3 3" stroke="#ded7c4" />
                              <XAxis
                                dataKey="barangay"
                                interval={0}
                                angle={-35}
                                textAnchor="end"
                                height={70}
                                tick={{
                                  fill: "#6b7460",
                                  fontSize: 12,
                                }}
                              />
                              <YAxis
                                allowDecimals={false}
                                tick={{
                                  fill: "#6b7460",
                                  fontSize: 12,
                                }}
                              />
                              <Tooltip />
                              <Legend verticalAlign="top" height={30} />
                              <Line
                                type="linear"
                                dataKey="jobs"
                                name="Job requests"
                                stroke={ANALYTICS_CHART_COLORS[0]}
                                strokeWidth={3}
                                dot={{
                                  r: 4,
                                }}
                                activeDot={{
                                  r: 6,
                                }}
                              />
                              <Line
                                type="linear"
                                dataKey="workers"
                                name="Available workers"
                                stroke={ANALYTICS_CHART_COLORS[2]}
                                strokeWidth={3}
                                // Dashed so an equal count doesn't hide the job line;
                                // the dots stay solid.
                                strokeDasharray="7 5"
                                dot={{
                                  r: 4,
                                  strokeDasharray: "",
                                }}
                                activeDot={{
                                  r: 6,
                                  strokeDasharray: "",
                                }}
                              />
                            </LineChart>
                          </ResponsiveContainer>
                        ) : (
                          <p className="text-center text-muted py-4 mb-0">No barangay data yet.</p>
                        )}
                      </div>
                    </div>

                    <div className="row g-3 mt-1">
                      <div className="col-xl-4">
                        <div className="profile-card analytics-card h-100">
                          <div className="profile-card-head">Average Worker Rating</div>
                          <p className="analytics-chart-note">The average overall rating across all rated workers.</p>
                          <div className="analytics-rating-summary">
                            <p className="analytics-rating-value mb-0">{averageWorkerRating}</p>
                            {ratedWorkerCount > 0 && (
                              <div className="analytics-rating-stars" role="img" aria-label={`${averageWorkerRating} out of 5 stars`}>
                                <span className="analytics-rating-stars-track" aria-hidden="true">
                                  ★★★★★
                                </span>
                                <span
                                  className="analytics-rating-stars-fill"
                                  aria-hidden="true"
                                  style={{
                                    width: `${(Math.max(0, Math.min(5, Number(averageWorkerRating) || 0)) / 5) * 100}%`,
                                  }}
                                >
                                  ★★★★★
                                </span>
                              </div>
                            )}
                            <p className="small text-muted mb-0">{ratedWorkerCount} rated worker profile(s)</p>
                          </div>
                        </div>
                      </div>
                      <div className="col-xl-4">
                        <div className="profile-card analytics-card h-100">
                          <div className="profile-card-head">Rating Distribution</div>
                          <p className="analytics-chart-note">How many workers have each star rating.</p>
                          <div className="analytics-chart-wrap compact">
                            <ResponsiveContainer width="100%" height={230}>
                              <BarChart
                                data={ratingDistribution}
                                margin={{
                                  top: 16,
                                  right: 18,
                                  left: 0,
                                  bottom: 4,
                                }}
                              >
                                <CartesianGrid strokeDasharray="3 3" stroke="#ded7c4" />
                                <XAxis
                                  dataKey="stars"
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <YAxis
                                  allowDecimals={false}
                                  tick={{
                                    fill: "#6b7460",
                                    fontSize: 12,
                                  }}
                                />
                                <Tooltip />
                                <Bar dataKey="count" radius={[8, 8, 0, 0]}>
                                  {ratingDistribution.map((entry, index) => (
                                    <Cell
                                      key={entry.stars}
                                      fill={RATING_DISTRIBUTION_COLORS[index] || RATING_DISTRIBUTION_COLORS[RATING_DISTRIBUTION_COLORS.length - 1]}
                                    />
                                  ))}
                                </Bar>
                              </BarChart>
                            </ResponsiveContainer>
                          </div>
                        </div>
                      </div>
                      <div className="col-xl-4">
                        <div className="profile-card analytics-card analytics-rates-card h-100">
                          <div className="profile-card-head">Average Rates by Category</div>
                          <p className="analytics-chart-note">
                            The average rate households offer for each service, kept apart by day, hour or fixed rate,
                            and how many job posts it comes from.
                          </p>
                          <div className="table-responsive" tabIndex={0} aria-label="Average rates by category (scrolls)">
                            <table className="table align-middle mb-0 analytics-table">
                              <thead>
                                <tr>
                                  <th>Category</th>
                                  <th className="text-end">Posts</th>
                                  <th className="text-end">Average Rate</th>
                                </tr>
                              </thead>
                              <tbody>
                                {jobCategories.length > 0 ? (
                                  jobCategories.map((item) => (
                                    <tr key={`${item.skill}-${item.rateType || "per_day"}`}>
                                      <td>{item.skill}</td>
                                      <td className="text-end">{item.count}</td>
                                      {/* A day, hourly and fixed rate never share an average (fourth scan, 2026-11-01). */}
                                      <td className="text-end">
                                        {item.averageRateLabel || `${formatCurrency(item.averageRate)} / day`}
                                      </td>
                                    </tr>
                                  ))
                                ) : (
                                  <tr>
                                    <td colSpan="3" className="text-center text-muted py-4">
                                      No rate data yet.
                                    </td>
                                  </tr>
                                )}
                              </tbody>
                            </table>
                          </div>
                        </div>
                      </div>
                    </div>

                    <div className="profile-card analytics-card analytics-pricing-card mt-3">
                      <div className="profile-card-head">Service Rate Trends</div>
                      <p className="analytics-chart-note">
                        The average day rate households offered on new per-day job posts each month over the last six
                        months. Hourly and fixed rates are in the table above.
                        {pricingTrends.some((item) => item.averageRate == null) && " Months with no per-day posts yet are left blank."}
                      </p>
                      <div className="analytics-chart-wrap">
                        <ResponsiveContainer width="100%" height={260}>
                          <LineChart
                            data={pricingTrends}
                            margin={{
                              top: 16,
                              right: 18,
                              left: 0,
                              bottom: 4,
                            }}
                          >
                            <CartesianGrid strokeDasharray="3 3" stroke="#ded7c4" />
                            <XAxis
                              dataKey="month"
                              tick={{
                                fill: "#6b7460",
                                fontSize: 12,
                              }}
                            />
                            <YAxis
                              tick={{
                                fill: "#6b7460",
                                fontSize: 12,
                              }}
                              tickFormatter={(value) => formatCurrency(value)}
                            />
                            <Tooltip
                              formatter={(value, name) => [
                                name === "averageRate" ? (value == null ? "No posts yet" : formatCurrency(value)) : value,
                                name === "averageRate" ? "Average Rate" : "Postings",
                              ]}
                            />
                            <Line
                              type="monotone"
                              dataKey="averageRate"
                              stroke="#5c7a34"
                              strokeWidth={3}
                              dot={{
                                r: 4,
                              }}
                              activeDot={{
                                r: 6,
                              }}
                            />
                          </LineChart>
                        </ResponsiveContainer>
                      </div>
                    </div>
                  </div>
                </>
              )}

              {superAdminSection === "adminmgmt" && (
                <div className="profile-card mt-3">
                  <div className="profile-card-head d-flex justify-content-between align-items-center gap-3 flex-wrap">
                    <span>Registered Admins</span>
                    <div className="d-flex gap-2 flex-wrap">
                      <button className="btn btn-primary btn-sm" type="button" onClick={() => setPasswordDialogOpen(true)}>
                        Change Password
                      </button>
                      <button
                        className="btn btn-primary btn-sm"
                        type="button"
                        onClick={() => {
                          setAdminFormOpen((open) => !open);
                          setAdminFormError("");
                          setAdminNotice("");
                        }}
                      >
                        {adminFormOpen ? "Cancel" : "Add Admin"}
                      </button>
                    </div>
                  </div>

                  {adminFormOpen && (
                    <form className="p-3 border-bottom" onSubmit={handleCreateAdmin}>
                      <div className="row g-3">
                        <div className="col-md-6">
                          <label className="form-label" htmlFor="new-admin-username">
                            Username
                          </label>
                          <input
                            id="new-admin-username"
                            className="form-control"
                            required
                            value={adminForm.username}
                            onChange={(event) =>
                              setAdminForm((form) => ({ ...form, username: event.target.value }))
                            }
                          />
                        </div>
                        <div className="col-md-6">
                          <label className="form-label" htmlFor="new-admin-email">
                            Email
                          </label>
                          <input
                            id="new-admin-email"
                            type="email"
                            className="form-control"
                            required
                            value={adminForm.email}
                            onChange={(event) => setAdminForm((form) => ({ ...form, email: event.target.value }))}
                          />
                        </div>
                        <div className="col-md-6">
                          <label className="form-label" htmlFor="new-admin-first-name">
                            First name
                          </label>
                          <input
                            id="new-admin-first-name"
                            className="form-control"
                            value={adminForm.firstName}
                            onChange={(event) =>
                              setAdminForm((form) => ({ ...form, firstName: event.target.value }))
                            }
                          />
                        </div>
                        <div className="col-md-6">
                          <label className="form-label" htmlFor="new-admin-last-name">
                            Last name
                          </label>
                          <input
                            id="new-admin-last-name"
                            className="form-control"
                            value={adminForm.lastName}
                            onChange={(event) =>
                              setAdminForm((form) => ({ ...form, lastName: event.target.value }))
                            }
                          />
                        </div>
                        <div className="col-md-6">
                          <label className="form-label" htmlFor="new-admin-password">
                            Temporary password
                          </label>
                          <input
                            id="new-admin-password"
                            type="password"
                            className="form-control"
                            required
                            minLength={8}
                            autoComplete="new-password"
                            value={adminForm.password}
                            onChange={(event) =>
                              setAdminForm((form) => ({ ...form, password: event.target.value }))
                            }
                          />
                          <div className="form-text">
                            At least 8 characters. The new admin should change it after signing in.
                          </div>
                        </div>
                      </div>
                      {adminFormError && <p className="text-danger mb-0 mt-3">{adminFormError}</p>}
                      <div className="mt-3">
                        <button className="btn btn-primary" type="submit" disabled={adminFormSaving}>
                          {adminFormSaving ? "Creating..." : "Create admin"}
                        </button>
                      </div>
                      <p className="form-text mb-0 mt-2">
                        New accounts are standard admins. Full system control can't be granted from here.
                      </p>
                    </form>
                  )}

                  {adminNotice && <p className="text-success p-3 mb-0">{adminNotice}</p>}
                  {adminsLoading && <p className="text-muted p-3 mb-0">Loading admins...</p>}
                  {!adminsLoading && adminsError && <p className="text-danger p-3 mb-0">{adminsError}</p>}
                  {!adminsLoading && !adminsError && adminAccounts.length === 0 && (
                    <p className="text-muted p-3 mb-0">No admin accounts found.</p>
                  )}
                  {!adminsLoading && !adminsError && adminAccounts.length > 0 && (
                    <div className="table-responsive gg-stack-wrap">
                      <table className="table align-middle mb-0 gg-stack-table">
                        <thead>
                          <tr>
                            <th>Admin Name</th>
                            <th>Username</th>
                            <th>Role</th>
                            <th>Status</th>
                            <th>Last sign-in</th>
                            <th>Action</th>
                          </tr>
                        </thead>
                        <tbody>
                          {adminAccounts.map((admin) => {
                            const isSelf = admin.username === currentUser?.username;
                            return (
                              <tr key={admin.id}>
                                <td>
                                  <strong>{admin.displayName}</strong>
                                  {admin.email && <div className="text-muted small">{admin.email}</div>}
                                </td>
                                <td>{admin.username}</td>
                                <td>{admin.roleLabel}</td>
                                <td>
                                  {admin.isOwner ? (
                                    <span className="badge text-bg-dark">Owner</span>
                                  ) : (
                                    <span className={`badge ${admin.isActive ? "text-bg-success" : "text-bg-secondary"}`}>
                                      {admin.isActive ? "Active" : "Deactivated"}
                                    </span>
                                  )}
                                </td>
                                <td className="text-muted small">
                                  {admin.lastLogin ? formatTimeAgo(admin.lastLogin) || admin.lastLogin : "Never"}
                                </td>
                                <td>
                                  {admin.isOwner || isSelf ? (
                                    <span className="text-muted small">
                                      {isSelf ? "This is you" : "Protected"}
                                    </span>
                                  ) : (
                                    <button
                                      className={`btn btn-sm ${
                                        admin.isActive ? "btn-outline-danger" : "btn-outline-success"
                                      }`}
                                      type="button"
                                      disabled={adminBusyUsername === admin.username}
                                      onClick={() => handleToggleAdminActive(admin)}
                                    >
                                      {adminBusyUsername === admin.username
                                        ? "Saving..."
                                        : admin.isActive
                                          ? "Deactivate"
                                          : "Reactivate"}
                                    </button>
                                  )}
                                </td>
                              </tr>
                            );
                          })}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              )}
              {superAdminSection === "adminmgmt" && <AdminSmsBlastCard />}
              {superAdminSection === "adminmgmt" && passwordDialogOpen && (
                <div
                  className="gg-modal-backdrop app-dialog-backdrop"
                  role="presentation"
                  onClick={() => setPasswordDialogOpen(false)}
                >
                  <section
                    className="gg-modal-panel app-dialog-panel"
                    role="dialog"
                    aria-modal="true"
                    aria-labelledby="admin-password-dialog-title"
                    onClick={(event) => event.stopPropagation()}
                  >
                    <div className="gg-modal-head">
                      <h2 id="admin-password-dialog-title">Change Password</h2>
                      <button
                        type="button"
                        className="gg-modal-close"
                        aria-label="Close"
                        onClick={() => setPasswordDialogOpen(false)}
                      >
                        ×
                      </button>
                    </div>
                    <ChangePasswordCard className="admin-password-dialog-form" showHeading={false} />
                  </section>
                </div>
              )}

              {superAdminSection === "audit" && (
                <div className="profile-card mt-3">
                  <div className="profile-card-head">Audit Logs</div>
                  {auditLoading && <p className="text-muted p-3 mb-0">Loading audit log...</p>}
                  {!auditLoading && auditError && <p className="text-danger p-3 mb-0">{auditError}</p>}
                  {!auditLoading && !auditError && auditLogs.length === 0 && (
                    <p className="text-muted p-3 mb-0">No admin actions recorded yet.</p>
                  )}
                  {!auditLoading && !auditError && auditLogs.length > 0 && (
                    <div className="table-responsive gg-stack-wrap">
                      <table className="table align-middle mb-0 gg-stack-table">
                        <thead>
                          <tr>
                            <th>When</th>
                            <th>Admin</th>
                            <th>Action</th>
                            <th>Target</th>
                            <th>Detail</th>
                          </tr>
                        </thead>
                        <tbody>
                          {auditLogs.map((log) => (
                            <tr key={log.id}>
                              <td>{formatTimeAgo(log.timestamp) || log.timestamp}</td>
                              <td>{log.admin}</td>
                              <td>{log.action}</td>
                              <td>{log.target}</td>
                              <td className="text-muted small">{log.detail}</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>
        </section>
      </main>
    </div>
  );
}
