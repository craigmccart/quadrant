// System: what this PC is, and how hard it is working right now.

import { reveal } from "../guided.js";
import { api, onProgress } from "../api.js";
import { h, fill } from "../dom.js";
import * as fmt from "../format.js";
import { anyBusy, emit, on, setBusy } from "../store.js";
import { button, pageHead, meter, fullnessTone, showError, chip } from "../ui.js";

const POLL_MS = 2000;

function percent(value) {
  if (!Number.isFinite(value)) return "Unavailable";
  if (value > 0 && value < 0.1) return "<0.1%";
  return Number(value.toFixed(1)) + "%";
}

function rate(value) {
  return Number.isFinite(value) ? fmt.bytes(value) + "/s" : "Unavailable";
}

function observation(report) {
  const { highCpuSamples: high, samples, memoryPercent: memory } = report;
  let text;
  if (!Number.isFinite(high)) text = "Processor readings were incomplete.";
  else if (high === 1) text = "Processor use reached 85% in just one reading. That could be a brief spike.";
  else if (high >= 4) text = "Processor use was at least 85% in " + high + " of " + samples + " readings.";
  else if (high) text = "Processor use varied, reaching 85% in " + high + " of " + samples + " readings.";
  else text = "Processor use stayed below 85% during this check.";
  if (memory > 85) text += " Memory was " + percent(memory) + " full at the end.";
  return text;
}

function ranking(resource, title, items, value) {
  return h("section", null,
    h("h3", null, title),
    items.length
      ? h("dl", { class: "diagnostic-ranking" }, items.map((item) => [
          h("dt", { dataset: { resource } }, h("bdi", { class: "selectable" }, item.name)),
          h("dd", { class: "num" }, value(item)),
        ]))
      : h("p", { class: "muted" }, "No process readings to rank."));
}

function diagnosticDetails(report) {
  const ownMemory = Number.isFinite(report.quadrantMemoryBytes)
    ? fmt.bytes(report.quadrantMemoryBytes) : "Unavailable";
  const row = (label, value) => h("div", null, h("dt", null, label), h("dd", { class: "num" }, value));
  return [
    h("p", { class: "diagnostic-observation" }, observation(report)),
    h("dl", { class: "diagnostic-totals" },
      row("Processor average", percent(report.cpuPercent)),
      row("Processor peak", percent(report.peakCpuPercent)),
      row("Memory at the end", percent(report.memoryPercent)),
      row("Disk reads", rate(report.diskReadBytesPerSec)),
      row("Disk writes", rate(report.diskWriteBytesPerSec))),
    h("div", { class: "diagnostic-lists" },
      ranking("cpu", "Highest average CPU use", report.topCpu, (item) => percent(item.cpuPercent)),
      ranking("memory", "Most memory at the end", report.topMemory, (item) => fmt.bytes(item.memoryBytes))),
    h("div", { class: "diagnostic-own" }, h("h3", null, "Quadrant’s main process"),
      h("dl", null, row("CPU", percent(report.quadrantCpuPercent)), row("Memory", ownMemory))),
    h("details", { class: "diagnostic-notes" },
      h("summary", null, "What these readings mean"),
      h("p", null, "High use alone cannot tell you why the PC felt slow. Try again during the slowdown to see if the same apps appear."),
      h("p", null, "The lists group processes by name. Windows can hide some processes. CPU use is a share of the whole PC for processes present at both the start and end."),
      h("p", null, "Memory includes shared pages, so the same memory can appear in several totals. Disk rates are averages across all physical drives. They cannot identify which app read or wrote the data."))
  ];
}

function diagnosticPanel() {
  const status = h("p", { class: "muted", role: "status" }, "Check during a slowdown. It takes about 10 seconds and leaves your apps running.");
  const progress = h("div", { class: "progress", hidden: true }, h("div", { class: "progress-fill" }));
  const details = h("div", { class: "diagnostic-details", hidden: true });
  const action = button("Check performance", { variant: "primary", onClick: () => running ? stop() : run() });
  const el = h("section", { class: "panel diagnostics", "aria-labelledby": "diagnostic-heading" },
    h("div", { class: "diagnostic-head" },
      h("div", null, h("h2", { class: "section-title", id: "diagnostic-heading" }, "Running apps"), status), action),
    progress, details);
  let running = false;
  let stopReason = "";

  function stop(reason = "Check stopped. No results saved.") {
    if (!running || stopReason) return;
    stopReason = reason;
    status.textContent = "Stopping the check";
    action.setAttribute("aria-disabled", "true");
    api.cancel("diagnose").catch(showError);
  }

  function clear() {
    fill(details);
    details.hidden = true;
    emit("diagnostic", null);
  }

  async function run() {
    if (running) return;
    if (anyBusy()) {
      status.textContent = "Another task could affect the readings. Check again when it finishes.";
      return;
    }
    clear();
    running = true;
    stopReason = "";
    setBusy("system", true);
    action.textContent = "Stop";
    status.textContent = "Preparing the check";
    progress.hidden = false;
    progress.firstChild.style.width = "0%";
    const offProgress = onProgress("diagnose", (p) => {
      if (stopReason) return;
      if (p.message) status.textContent = p.message;
      if (Number.isFinite(p.fraction)) progress.firstChild.style.width = Math.round(p.fraction * 100) + "%";
    });
    const offBusy = on("busy", ({ pageId, busy }) => {
      if (busy && pageId !== "system") stop("Another task started. Check again when it finishes.");
    });
    let report;
    try {
      report = await api.diagnose();
    } catch (err) {
      status.textContent = err.kind === "cancelled" ? "Check stopped." : "Could not complete the check. Try again.";
      showError(err);
    } finally {
      offBusy();
      offProgress();
      running = false;
      progress.hidden = true;
      action.removeAttribute("aria-disabled");
      action.textContent = "Check again";
      setBusy("system", false);
    }
    if (stopReason) {
      status.textContent = stopReason;
      return;
    }
    if (!report) return;
    status.textContent = "Checked " + fmt.when(report.scannedAt) + " over " + fmt.elapsed(report.elapsedMs) + ".";
    fill(details, diagnosticDetails(report));
    details.hidden = false;
    emit("diagnostic", report);
  }

  for (const event of ["cleaned", "removed", "startupChanged", "systemChanged"]) {
    on(event, () => {
      if (running) stop("The PC changed during the check. Check again for fresh readings.");
      if (details.hidden) return;
      clear();
      status.textContent = "The PC has changed. Check again for fresh readings.";
    });
  }

  return {
    el,
    onShow(params) {
      const guided = params?.focus === "diagnose";
      el.classList.toggle("is-guided", guided);
      for (const row of details.querySelectorAll(".guided-item")) row.classList.remove("guided-item");
      if (!guided) return;
      if (params.process && !params.run) {
        const row = [...details.querySelectorAll("dt[data-resource]")].find(
          item => item.dataset.resource === params.resource && item.textContent === params.process
        );
        if (row) {
          row.classList.add("guided-item");
          reveal(row);
          return;
        }
      }
      action.focus({ preventScroll: true });
      el.scrollIntoView({ block: "start" });
      if (params.run === true) run();
    },
  };
}

function mount(root) {
  const diagnostic = diagnosticPanel();
  const device = h("dl", { class: "kv" });
  const drives = h("div", { class: "system-drives" });
  const cpuValue = h("span", { class: "live-value num" }, "–");
  const ramValue = h("span", { class: "live-value num" }, "–");
  const cpuMeter = h("div");
  const ramMeter = h("div");
  const ramNote = h("div", { class: "subtle num" });
  let timer = null;

  async function load() {
    try {
      const o = await api.systemOverview();
      const rows = [
        ["Device name", o.hostName],
        ["Signed in as", o.userName],
        ["Windows", [o.osName, o.osVersion && `version ${o.osVersion}`, o.osBuild && `build ${o.osBuild}`].filter(Boolean).join(", ")],
        ["Device", [o.manufacturer, o.model].filter(Boolean).join(" ")],
        ["Processor", o.cpuName],
        ["Cores", o.cpuCoresPhysical ? `${o.cpuCoresPhysical} cores, ${o.cpuCoresLogical} threads` : ""],
        ["Graphics", o.gpus.join(", ")],
        ["Memory", o.ramTotalBytes ? fmt.bytes(o.ramTotalBytes) : ""],
        ["Running since", o.bootTime ? `${fmt.when(o.bootTime)} (${fmt.duration(o.uptimeSecs)})` : ""],
        ["Quadrant rights", o.isElevated ? "Administrator" : "Standard"],
      ].filter(([, value]) => value);
      fill(device, rows.map(([k, v]) => [h("dt", null, k), h("dd", null, v)]));
      fill(
        drives,
        o.drives.map((d) => {
          const used = d.totalBytes ? (d.totalBytes - d.freeBytes) / d.totalBytes : 0;
          return h(
            "div",
            { class: "drive" },
            h("div", { class: "drive-top" }, h("span", { class: "drive-name" }, d.mount.replace(/\\$/, ""), d.label && h("span", { class: "drive-label" }, d.label)), d.kind !== "Unknown" && chip(d.kind), d.fileSystem && chip(d.fileSystem), h("span", { class: "drive-free num" }, `${fmt.bytes(d.freeBytes)} free of ${fmt.bytes(d.totalBytes)}`)),
            meter(used, fullnessTone(used))
          );
        })
      );
    } catch (err) {
      showError(err);
    }
  }

  async function sample() {
    try {
      const s = await api.systemLive();
      const ram = s.ramTotalBytes > 0 ? s.ramUsedBytes / s.ramTotalBytes : null;
      const cpu = Number.isFinite(s.cpuPercent) ? s.cpuPercent / 100 : null;
      cpuValue.textContent = cpu == null ? "Unavailable" : fmt.percent(cpu);
      ramValue.textContent = ram == null ? "Unavailable" : fmt.percent(ram);
      ramNote.textContent = ram == null ? "" : `${fmt.bytes(s.ramUsedBytes)} of ${fmt.bytes(s.ramTotalBytes)} in use`;
      for (const [host, value, label] of [[cpuMeter, cpu, "Processor use"], [ramMeter, ram, "Memory use"]]) {
        const bar = value == null ? null : meter(value, fullnessTone(value));
        bar?.setAttribute("aria-label", label);
        fill(host, bar);
      }
    } catch {
      cpuValue.textContent = "Unavailable";
      ramValue.textContent = "Unavailable";
      ramNote.textContent = "";
      fill(cpuMeter);
      fill(ramMeter);
    }
  }

  root.append(
    pageHead("System", "Hardware, storage and current activity.", button("Refresh details", { icon: "refresh", onClick: load })),
    diagnostic.el,
    h(
      "div",
      { class: "system-grid" },
      h("section", { class: "panel" }, h("div", { class: "panel-head" }, h("h2", { class: "section-title" }, "This PC")), h("div", { class: "panel-pad" }, device)),
      h(
        "div",
        { class: "stack" },
        h(
          "section",
          { class: "panel" },
          h("div", { class: "panel-head" }, h("h2", { class: "section-title" }, "Right now")),
          h(
            "div",
            { class: "panel-pad live" },
            h("div", null, h("div", { class: "live-top" }, h("span", null, "Processor"), cpuValue), cpuMeter),
            h("div", null, h("div", { class: "live-top" }, h("span", null, "Memory"), ramValue), ramMeter, ramNote)
          )
        ),
        h("section", { class: "panel" }, h("div", { class: "panel-head" }, h("h2", { class: "section-title" }, "Drives")), h("div", { class: "panel-pad" }, drives))
      )
    )
  );
  load();

  return {
    // Only sample while the page is on screen.
    onShow(params) {
      diagnostic.onShow(params);
      sample();
      clearInterval(timer);
      timer = setInterval(sample, POLL_MS);
    },
    onHide() {
      clearInterval(timer);
    },
  };
}

export default { id: "system", label: "System", icon: "system", mount };
