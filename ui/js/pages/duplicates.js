// Duplicates: files with identical contents. Keep one copy of each, send
// the rest to the Recycle Bin.

import { api, onProgress } from "../api.js";
import { h, icon, fill } from "../dom.js";
import * as fmt from "../format.js";
import { app, settings, on, setBusy, emit } from "../store.js";
import { button, pageHead, emptyState, busyPanel, stats, checkbox, revealButton, folderField, select, showError, note, toast, chip, focusReview } from "../ui.js";
import { removeFiles } from "../removeflow.js";

const KB = 1024;
const MB = KB * KB;
const SIZES = [
  { value: 100 * KB, label: "100 KB or more" },
  { value: MB, label: "1 MB or more" },
  { value: 10 * MB, label: "10 MB or more" },
  { value: 100 * MB, label: "100 MB or more" },
];
const PAGE = 60;

function mount(root) {
  let scan = null;
  let revision = 0;
  let running = false;
  let shown = PAGE;
  const selected = new Set();

  const folder = folderField(app.homeDir ? `${app.homeDir}\\Documents` : "C:\\");
  const minSize = select(SIZES, MB, "Smallest file to compare");
  const scanBtn = button("Find duplicates", { variant: "primary", icon: "search", onClick: runScan });
  const controls = h(
    "div",
    { class: "controls" },
    h("label", { class: "field field-grow" }, h("span", { class: "field-label" }, "Look in"), folder.el),
    h("label", { class: "field" }, h("span", { class: "field-label" }, "Size"), minSize),
    scanBtn
  );
  folder.input.addEventListener("keydown", (e) => e.key === "Enter" && runScan());

  const busyHost = h("div");
  const body = h("div", { class: "stack" });
  const summary = h("div");
  const groupsHost = h("div", { class: "dup-groups" });
  const removeBtn = button("", { variant: "primary", onClick: remove });
  const hiddenNote = h("p", { class: "selection-scope", role: "status" });

  const allFiles = () => scan.groups.flatMap((g) => g.files);
  const picks = () => allFiles().filter((f) => selected.has(f.id));
  const hiddenCount = () => scan.groups.slice(shown).reduce((n, g) => n + g.files.filter((f) => selected.has(f.id)).length, 0);

  /** Tick every copy except one in each group. `keep` picks which survives. */
  function autoSelect(keep) {
    selected.clear();
    for (const g of scan.groups) {
      const dated = g.files.filter((f) => f.modified != null).sort((a, b) => a.modified - b.modified);
      // An unknown date cannot reliably choose which copy should stay.
      if (dated.length !== g.files.length) continue;
      const survivor = keep === "newest" ? dated[dated.length - 1] : dated[0];
      for (const f of g.files) if (f.id !== survivor.id && !f.protected) selected.add(f.id);
    }
    renderGroups();
    renderToolbar();
  }

  function renderToolbar() {
    const chosen = picks();
    const bytes = chosen.reduce((n, f) => n + f.bytes, 0);
    removeBtn.disabled = chosen.length === 0;
    fill(
      removeBtn,
      icon(settings.recycle ? "recycle" : "trash"),
      chosen.length === 0 ? "Select copies to remove" : `${settings.recycle ? "Move" : "Delete"} ${fmt.plural(chosen.length, "copy", "copies")} · ${fmt.bytes(bytes)}`
    );
    const hidden = hiddenCount();
    hiddenNote.textContent = chosen.length ? (hidden ? `${fmt.plural(hidden, "selected copy", "selected copies")} outside this view. ` : "") +
      "Review the files to remove and the copies to keep before confirming." : "";
  }

  function renderSummary() {
    fill(
      summary,
      stats([
        { value: fmt.bytes(scan.wastedBytes), label: "taken up by extra copies" },
        { value: fmt.count(scan.totalGroups), label: scan.totalGroups === 1 ? "set of identical files" : "sets of identical files" },
        { value: fmt.count(scan.filesChecked), label: `files compared in ${fmt.elapsed(scan.elapsedMs)}` },
      ])
    );
  }

  function groupCard(g) {
    const tickable = g.files.filter((f) => !f.protected);
    return h(
      "article",
      { class: "dup-group" },
      h(
        "header",
        { class: "dup-head" },
        h("div", { class: "dup-name" }, g.files[0].name),
        h("div", { class: "dup-meta num" }, `${fmt.plural(g.files.length, "copy", "copies")} · ${fmt.bytes(g.bytes)} each`),
        chip(`${fmt.bytes(g.wastedBytes)} extra`, "attention")
      ),
      h(
        "ul",
        { class: "dup-files" },
        g.files.map((f) =>
          h(
            "li",
            { class: selected.has(f.id) ? "is-going" : "", dataset: { fileId: f.id } },
            f.protected
              ? h("span", { class: "lock", title: "This copy is protected or could not be verified." }, icon("lock", "Protected or unavailable"))
              : checkbox(selected.has(f.id), (on_, input) => {
                  if (on_) {
                    // One copy must always survive.
                    const others = tickable.filter((x) => x.id !== f.id);
                    const wouldGo = others.every((x) => selected.has(x.id)) && tickable.length === g.files.length;
                    if (wouldGo) {
                      toast("One copy of each file is always kept. Untick another copy first.", "info");
                      input.checked = false;
                      return;
                    }
                    selected.add(f.id);
                  } else {
                    selected.delete(f.id);
                  }
                  const row = input.closest("li");
                  row.classList.toggle("is-going", on_);
                  row.querySelector(".dup-fate").textContent = on_ ? "Remove" : "Keep";
                  renderToolbar();
                }, `Remove ${f.path}`),
            h("div", { class: "dup-path" }, h("bdi", { class: "path", dir: "ltr" }, f.path)),
            h("span", { class: "subtle num" }, fmt.date(f.modified)),
            h("span", { class: "dup-fate" }, selected.has(f.id) ? "Remove" : "Keep"),
            revealButton(f.path)
          )
        )
      )
    );
  }

  function renderGroups() {
    const groups = scan.groups.slice(0, shown);
    fill(
      groupsHost,
      groups.map(groupCard),
      scan.groups.length > shown &&
        h("div", { class: "table-foot dup-more" }, h("span", null, `Showing ${fmt.count(shown)} of ${fmt.count(scan.groups.length)} sets`),
          button("Show more", { size: "sm", onClick: () => {
            const first = shown;
            shown += PAGE;
            renderGroups();
            renderToolbar();
            focusReview(groupsHost.children[first]);
          } }))
    );
  }

  function render() {
    controls.inert = running;
    scanBtn.disabled = running;
    if (running) return;
    if (!scan) {
      fill(body, emptyState({ icon: "duplicates", title: "Find identical files", text: "Quadrant compares file contents, not names, so a renamed copy is still found. You choose which copies go. One copy of every file is always kept." }));
      return;
    }
    if (scan.groups.length === 0) {
      fill(body, emptyState({ icon: "good", title: "No duplicates found", text: `Quadrant compared ${fmt.plural(scan.filesChecked, "file")} in ${scan.root} and found no identical copies.` }));
      return;
    }
    fill(
      body,
      summary,
      scan.truncated && note("info", `Showing the ${fmt.count(scan.groups.length)} sets that waste the most space, of ${fmt.count(scan.totalGroups)} found.`),
      h(
        "div",
        null,
        h(
          "div",
          { class: "toolbar" },
          button("Keep the newest of each", { size: "sm", onClick: () => autoSelect("newest") }),
          button("Keep the oldest of each", { size: "sm", onClick: () => autoSelect("oldest") }),
          button("Clear selection", { size: "sm", variant: "quiet", onClick: () => { selected.clear(); renderGroups(); renderToolbar(); } }),
          h("span", { class: "toolbar-spacer" }),
          removeBtn
        ),
        hiddenNote, groupsHost
      )
    );
    renderSummary();
    renderGroups();
    renderToolbar();
  }

  function reset() {
    scan = null;
    selected.clear();
    shown = PAGE;
    emit("filesScanned", { pageId: "duplicates", scan });
  }

  async function runScan() {
    if (running) return;
    const path = folder.value();
    if (!path) return;
    const startRevision = revision;
    running = true;
    reset();
    setBusy("duplicates", true);
    const busy = busyPanel(() => api.cancel("duplicates"));
    fill(busyHost, busy.el);
    fill(body);
    render();
    const stop = onProgress("duplicates", busy.update);
    try {
      const result = await api.dupScan(path, Number(minSize.value));
      if (revision !== startRevision) return;
      scan = result;
      emit("filesScanned", { pageId: "duplicates", scan });
    } catch (err) {
      showError(err);
    } finally {
      stop();
      running = false;
      setBusy("duplicates", false);
      fill(busyHost);
      render();
    }
  }

  async function remove() {
    if (running) return;
    const busy = busyPanel(() => api.cancel("remove"));
    try {
      const report = await removeFiles("duplicates", picks(), (p) => {
        running = true;
        controls.inert = true;
        scanBtn.disabled = true;
        body.inert = true;
        fill(busyHost, busy.el);
        busy.update(p);
      }, { groups: scan.groups, hidden: hiddenCount() });
      if (report) {
        if (report.failed || scan.truncated) {
          reset();
          return;
        }
        const gone = new Set(report.removedIds);
        for (const g of scan.groups) {
          g.files = g.files.filter((f) => !gone.has(f.id));
          g.wastedBytes = g.bytes * Math.max(0, g.files.length - 1);
        }
        scan.groups = scan.groups.filter((g) => g.files.length > 1);
        scan.totalGroups = scan.groups.length;
        scan.wastedBytes = scan.groups.reduce((n, g) => n + g.wastedBytes, 0);
        selected.clear();
        emit("filesScanned", { pageId: "duplicates", scan: null });
      }
    } catch (err) {
      reset();
      showError(err);
    } finally {
      const refresh = running || !scan;
      running = false;
      body.inert = false;
      controls.inert = false;
      scanBtn.disabled = false;
      fill(busyHost);
      if (refresh) {
        render();
        scanBtn.focus();
      }
    }
  }

  root.append(pageHead("Duplicates", "Files with exactly the same contents, wherever they are and whatever they are called."), controls, busyHost, body);
  render();
  on("settings", (key) => key === "recycle" && scan && renderToolbar());
  function invalidate() {
    revision++;
    if (scan && !running) {
      reset();
      render();
    }
  }
  on("cleaned", invalidate);
  on("removed", invalidate);
  return {
    onShow(params) {
      if (params?.fileId == null) return;
      const index = scan?.groups.findIndex((g) => g.files.some((f) => f.id === params.fileId)) ?? -1;
      if (index >= shown) {
        shown = Math.ceil((index + 1) / PAGE) * PAGE;
        renderGroups();
        renderToolbar();
      }
      focusReview(index < 0 ? null : [...groupsHost.children[index].querySelectorAll("li")].find(
        (row) => row.dataset.fileId === String(params.fileId)));
    },
  };
}

export default { id: "duplicates", label: "Duplicates", icon: "duplicates", mount };
