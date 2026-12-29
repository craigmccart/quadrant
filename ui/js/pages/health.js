// Health Check is read-only. Review opens a tool, never a clean.
import { api, onProgress } from "../api.js";
import { h, icon, fill } from "../dom.js";
import * as fmt from "../format.js";
import { app, cleanOptions, emit, on, setBusy } from "../store.js";
import { navigate } from "../router.js";
import { button, link, statusChip, meter, fullnessTone, showError, dialog } from "../ui.js";
import { createDial } from "../dial.js";

const LAST_KEY = "quadrant.lastHealth";

const PILLARS = [
  { id: "space", label: "Space", icon: "space", page: "junk", blurb: "Temporary files and available storage" },
  { id: "privacy", label: "Privacy", icon: "privacy", page: "privacy", blurb: "Recent files, searches and activity lists" },
  { id: "speed", label: "Speed", icon: "speed", page: "startup", blurb: "Startup apps, memory and uptime" },
  { id: "security", label: "Security", icon: "security", page: "security", blurb: "Antivirus, firewall and other protections" },
];

const NAMES = { junk: "Junk Cleaner", privacy: "Privacy", large: "Large Files", duplicates: "Duplicates" };
const RANK = { problem: 0, attention: 1, unknown: 2, good: 3 };

function recent(entry) {
  const items = entry.items;
  if (!items.length || items.some((item) => item.toRecycleBin == null)) {
    return fmt.plural(entry.removed, "item") + " removed · " + entry.skipped + " skipped";
  }
  const moved = items.filter((i) => i.toRecycleBin).reduce((n, i) => n + i.removed, 0);
  return [
    moved && moved + " moved to bin",
    entry.removed > moved && (entry.removed - moved) + (entry.kind === "privacy" ? " cleared" : " deleted"),
    entry.skipped && entry.skipped + " skipped",
  ].filter(Boolean).join(" · ");
}

function summaryFor(p, report) {
  if (p.id === "security") {
    const issues = report.security.filter((c) => c.status === "attention" || c.status === "problem")
      .sort((a, b) => RANK[a.status] - RANK[b.status]);
    if (issues.length) {
      const first = issues[0];
      return first.label + " · " + first.summary;
    }
    if (p.status === "unknown") return "Some protection settings could not be read";
  }
  if (p.id === "space") {
    if (p.page === "disk") return p.headline + " " + p.caption;
    if (report.junk.safeBytes) return p.headline + " available to clear";
    const drive = p.facts.find((f) => f.label.startsWith("Free on "));
    return drive ? drive.label + " · " + drive.value : "No recommended clean-up";
  }
  return p.headline + " " + p.caption;
}

function mount(root) {
  let running = false;
  let revision = 0;
  let last = 0;
  try {
    // Older versions cached a verdict. Show only the time of that check.
    last = Number(JSON.parse(localStorage.getItem(LAST_KEY))?.scannedAt) || 0;
  } catch { /* Storage is optional. */ }

  const dial = createDial((id) => focusPillar(id));
  dial.el.append(h("span", { class: "score-info", "aria-hidden": "true" }, icon("info")));

  // ── Hero ──────────────────────────────────────────────────────────────────
  const headline = h("h1", { class: "hero-headline", "aria-live": "polite" });
  const sub = h("p", { class: "hero-sub" });
  const actions = h("div", { class: "hero-actions" });
  const progressText = h("div", { class: "hero-progress-text" });
  const progressBar = h("div", { class: "progress" }, h("div", { class: "progress-fill" }));
  const progress = h("div", { class: "hero-progress", hidden: true, role: "status", "aria-live": "polite" }, progressText, progressBar);

  const hero = h(
    "section",
    { class: "hero" },
    dial.el,
    h("div", { class: "hero-body" }, headline, sub, progress, actions)
  );

  // ── Pillars ───────────────────────────────────────────────────────────────
  const pillars = h("section", { class: "pillars", "aria-label": "Health Check areas" });

  function review(area) {
    const page = area.finding?.page || area.page;
    if (page === "disk") {
      const fact = area.finding?.facts.find(f => f.label.startsWith("Free on "));
      return navigate(page, { drive: fact?.label.slice("Free on ".length) });
    }
    if (page === "system") return navigate(page, { focus: "diagnose" });
    if (page === "security") {
      const worst = app.health?.security.slice().sort((a,b) => RANK[a.status] - RANK[b.status])[0];
      return navigate(page, { checkId: worst?.id });
    }
    navigate(page);
  }

  function focusPillar(id) {
    dial.highlight(id);
    for (const row of pillars.children) row.classList.toggle("is-focus", row.dataset.pillar === id);
  }

  function renderPillars(report) {
    const areas = PILLARS.map((area) => ({ ...area, finding: report?.pillars.find((p) => p.id === area.id) }));
    if (report) {
      areas.sort((a, b) => RANK[a.finding.status] - RANK[b.finding.status]
        || Number(b.id === "security") - Number(a.id === "security"));
    }
    fill(pillars, areas.map(({ id, label, page, blurb, finding }) => {
      const issueCount = id === "security" && report ?
        report.security.filter((c) => c.status === "attention" || c.status === "problem").length : 0;
      const highlight = () => dial.highlight(id);
      const reset = () => dial.highlight(null);
      return h("button", {
        type: "button", class: "pillar", dataset: { pillar: id },
        onmouseenter: highlight, onmouseleave: reset, onfocus: highlight, onblur: reset,
        onclick: () => review({ page, finding }),
      }, h("span", { class: "pillar-title" }, icon(id), label),
      h("span", { class: "pillar-description" }, finding ? summaryFor(finding, report) : blurb),
      finding && statusChip(finding.status, finding.status === "unknown" ? "Incomplete" : issueCount > 1 ? issueCount + " findings" : undefined),
      h("span", { class: "pillar-link" }, h("span", null, finding ? "Review" : "Open"), icon("chevron-right")));
    }));
    return areas.find((area) => area.finding && area.finding.status !== "good");
  }

  const storageBody = h("div", { class: "drive-list" });
  const historyBody = h("div", { class: "history" });
  const activity = h("details", { class: "panel activity" }, h("summary", null, "Recent activity", icon("chevron-right")), historyBody);
  const storage = h("section", { class: "panel storage", "aria-label": "Storage" }, storageBody, link("Disk map", () => navigate("disk")));
  activity.addEventListener("toggle", () => { if (activity.open) loadHistory(); });

  async function loadStorage() {
    try {
      const drives = await api.drives();
      if (drives.length === 0) {
        fill(storageBody, h("p", { class: "muted" }, "No drives found."));
        return;
      }
      fill(
        storageBody,
        drives.map((d) => {
          const used = d.totalBytes - d.freeBytes;
          const usedFraction = d.totalBytes ? used / d.totalBytes : 0;
          const letter = d.mount.replace(/\\$/, "");
          return h("div", { class: "drive" },
            h("strong", { title: d.label }, letter),
            meter(usedFraction, fullnessTone(usedFraction)),
            h("span", { class: "num" }, fmt.bytes(d.freeBytes) + " free of " + fmt.bytes(d.totalBytes)));
        })
      );
    } catch (err) {
      fill(storageBody, h("p", { class: "muted" }, err.message));
    }
  }

  async function loadHistory() {
    try {
      const history = await api.history();
      fill(historyBody, history.entries.length ? h("ul", { class: "history-list" }, history.entries.slice(0, 4).map((e) =>
        h("li", null, h("strong", null, NAMES[e.kind] || "Clean-up"), h("span", null, fmt.when(e.at)), h("span", null, recent(e)))
      )) : "Your clean-up receipts will appear here.");
    } catch (err) {
      fill(historyBody, h("p", { class: "muted" }, err.message));
    }
  }

  // ── States ────────────────────────────────────────────────────────────────

  function render() {
    progress.hidden = true;
    const report = app.health;
    const priority = renderPillars(report);
    hero.dataset.state = report ? "result" : "idle";
    if (!report) {
      dial.idle();
      dial.el.removeAttribute("aria-label");
      dial.el.removeAttribute("title");
      dial.el.removeAttribute("role");
      dial.el.removeAttribute("tabindex");
      dial.el.onclick = dial.el.onkeydown = null;
      headline.textContent = last ? "Ready for a fresh check?" : "How’s your PC doing?";
      sub.textContent = (last ? "Last checked " + fmt.when(last) + ". " : "") + "Check four areas of your PC without changing anything.";
      fill(actions, button("Run Health Check", { variant: "primary", size: "lg", icon: "play", onClick: run }));
      return;
    }
    const incomplete = !report.security.length || report.security.some((c) => c.status === "unknown");
    dial.result(report, incomplete);
    dial.el.setAttribute("role","button");
    dial.el.title = incomplete ? "Why the score is hidden" : "How the score works";
    dial.el.tabIndex = 0;
    dial.el.setAttribute("aria-label", incomplete ? "Why the score is hidden" : "Explain the score of " + report.score);
    dial.el.onclick = () => dialog({
      title: incomplete ? "Why the score is hidden" : "How the score works",
      body: [
        h("p", null, incomplete ? "Some protection settings could not be checked. The overall score stays hidden until all checks are available." : "Security accounts for 30%, speed and space for 25% each, and privacy for 20%. The score is a guide. It does not measure start-up time."),
        ...report.pillars.map((p) => h("div", {class:"score-breakdown"},
          h("strong", null, p.label + (p.status === "unknown" || (p.id === "security" && incomplete)
            ? " · Incomplete" : " · " + p.score + "/100")),
          h("p", {class:"muted"}, p.facts.map((f) => f.label + " · " + f.value).join("  /  "))))
      ],
      buttons: [{label:"Close", value:true, autofocus:true}]
    });
    dial.el.onkeydown = (e) => {
      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); dial.el.click(); }
    };
    headline.textContent = report.summary;
    sub.textContent = "Checked " + fmt.when(report.scannedAt) + ". " +
      (incomplete ? "Security checks incomplete. No changes made." : "No changes made.");
    fill(actions,
      priority && button("Review findings", { variant: "primary", size: "lg", iconAfter: "chevron-right", onClick: () => review(priority) }),
      button("Check again", { size: "lg", icon: "refresh", variant: priority ? "quiet" : "primary", onClick: run }));
  }

  function showProgress(p) {
    progress.hidden = false;
    progressText.textContent = p.message || "Working";
    if (typeof p.fraction === "number") {
      progressBar.classList.remove("indeterminate");
      progressBar.firstChild.style.width = `${Math.round(p.fraction * 100)}%`;
      dial.scanning(p.fraction);
    }
  }

  async function run() {
    if (running) return;
    running = true;
    dial.el.removeAttribute("aria-label");
    dial.el.removeAttribute("title");
    dial.el.removeAttribute("role");
    dial.el.removeAttribute("tabindex");
    dial.el.onclick = dial.el.onkeydown = null;
    setBusy("health", true);
    hero.dataset.state = "scanning";
    headline.textContent = "Checking this PC";
    const startRevision = revision;
    sub.textContent = "You can use the other tools while this runs.";
    renderPillars(null);
    const stopButton = button("Stop", { icon: "stop", onClick: () => api.cancel("health").catch(showError) });
    fill(actions, stopButton);
    stopButton.focus({ preventScroll: true });
    progressBar.firstChild.style.width = "0%";
    showProgress({ message: "Starting", fraction: 0 });
    const stop = onProgress("health", showProgress);
    try {
      const report = await api.healthCheck(cleanOptions());
      if (revision !== startRevision) return;
      last = report.scannedAt;
      try { localStorage.setItem(LAST_KEY, JSON.stringify({ scannedAt: last })); } catch { /* Optional. */ }
      app.health = report;
      emit("health", report);
    } catch (err) {
      showError(err);
    } finally {
      stop();
      running = false;
      setBusy("health", false);
      const restoreFocus = document.activeElement === stopButton;
      render();
      if (restoreFocus) actions.firstElementChild.focus({ preventScroll: true });
      loadStorage();
    }
  }

  function invalidate() {
    revision++;
    app.health = null;
    if (!running) render();
    loadStorage();
    if (activity.open) loadHistory();
  }
  root.append(hero, pillars, storage, activity);
  on("cleaned", invalidate);
  on("removed", invalidate);
  on("startupChanged", invalidate);
  on("systemChanged", invalidate);
  on("settings", (key) => { if (key === "tempMinAgeHours") invalidate(); });
  render();
  loadStorage();
}

export default { id: "health", label: "Health Check", icon: "health", mount };
