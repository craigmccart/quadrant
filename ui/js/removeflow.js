// Removing files the user picked in Large Files or Duplicates: confirm with
// the list in front of them, remove, then say plainly what happened.

import { api, onProgress } from "./api.js";
import { h, fill } from "./dom.js";
import * as fmt from "./format.js";
import { emit, settings, isBusy, setBusy } from "./store.js";
import { button, confirm, dialog, ledger, note, toast } from "./ui.js";

// The confirmation is built from the whole selection, independent of table
// filters and collapsed sets. Bound the DOM, including for a very large set.
function reviewList(files, groups, toBin) {
  const selected = new Set(files.map((file) => file.id));
  const rows = groups
    ? groups.filter((g) => g.files.some((f) => selected.has(f.id)))
      .flatMap((g, index) => g.files.map((file) => ({ file, set: index + 1 })))
    : files.map((file) => ({ file }));
  const pageSize = 200;
  const list = h("ol", { class: "review-files", tabIndex: -1, "aria-label": "File decisions" });
  const controls = h("div", { class: "review-pager" });
  const show = (offset) => {
    const page = rows.slice(offset, offset + pageSize);
    fill(list, page.map(({ file, set }) => {
      const removing = selected.has(file.id);
      const action = removing ? toBin ? "Recycle" : "Delete" : "Keep";
      return h("li", { class: removing ? "is-going" : "" },
        h("div", { class: "review-fate" }, set && h("span", { class: "muted" }, "Set " + set), h("strong", null, action)),
        h("bdi", { class: "review-path mono selectable", dir: "ltr" }, file.path),
        h("span", { class: "num" }, fmt.bytes(file.bytes)));
    }));
    if (rows.length > pageSize) {
      const change = (next) => {
        show(next);
        list.focus({ preventScroll: true });
        controls.scrollIntoView({ block: "start" });
      };
      fill(controls,
        button("Previous", { size: "sm", disabled: offset === 0, onClick: () => change(offset - pageSize) }),
        h("span", { role: "status" }, `${fmt.count(offset + 1)} to ${fmt.count(offset + page.length)} of ${fmt.count(rows.length)}`),
        button("Next", { size: "sm", disabled: offset + pageSize >= rows.length, onClick: () => change(offset + pageSize) })
      );
    }
  };
  show(0);
  return h("div", null, controls, list);
}

/**
 * kind: "large" | "duplicates". files: the FoundFile objects to remove.
 * Returns the RemoveReport, or null if the user backed out.
 */
export async function removeFiles(kind, files, onProgressUpdate, { groups, hidden = 0 } = {}) {
  if (files.length === 0) return null;
  if (isBusy("remove") || isBusy("clean")) {
    toast("Wait for the current removal to finish first.", "info");
    return null;
  }
  const toBin = settings.recycle;
  const total = files.reduce((n, f) => n + f.bytes, 0);

  const ok = await confirm({
    title: toBin ? `Move ${fmt.plural(files.length, "file")} to the Recycle Bin?` : `Delete ${fmt.plural(files.length, "file")} for good?`,
    body: [
      h("p", null, fmt.bytes(total) + " selected." + (hidden ? ` Includes ${fmt.plural(hidden, "file")} outside the current view.` : "")),
      toBin
        ? note("info", "Moving files to the Recycle Bin does not free up space yet. If Windows offers permanent deletion, cancel it.")
        : note("attention", "Permanent deletion cannot be undone. You can switch to the Recycle Bin in Settings."),
      groups && h("p", null, "Quadrant checks a copy marked Keep before removing duplicates in each set."),
      reviewList(files, groups, toBin),
    ],
    confirmLabel: toBin ? "Move to Recycle Bin" : "Delete permanently",
    danger: !toBin,
    icon: toBin ? "recycle" : "trash",
    wide: true,
  });
  if (!ok) return null;

  setBusy("remove", true);
  onProgressUpdate?.({ message: "Checking the selected files" });
  const stop = onProgress("remove", (p) => onProgressUpdate?.(p));
  let report;
  try {
    const ids = files.map((f) => f.id);
    report = kind === "large" ? await api.largeRemove(ids, toBin) : await api.dupRemove(ids, toBin);
  } finally {
    stop();
    setBusy("remove", false);
  }
  emit("removed", report);

  const result = fmt.plural(report.removed, "file") + (report.toRecycleBin
    ? " moved to the Recycle Bin (" + fmt.bytes(report.recycledBytes) + ")"
    : " permanently deleted (" + fmt.bytes(report.freedBytes) + ")");
  const pending = files.length - report.removed - report.failed;
  await dialog({
    title: report.removed ? "File removal results" : "No removals confirmed",
    body: [
      h("p", null, result + "."),
      report.toRecycleBin && report.removed > 0 && h("p", null, "Check the Recycle Bin before emptying it. You can restore files from there."),
      pending > 0 && h("p", null, fmt.plural(pending, "file") + " left unprocessed."),
      report.failed > 0 && note("attention", fmt.plural(report.failed, "item") + " skipped or unconfirmed. Scan again before retrying."),
      report.failures.length > 0 && ledger(report.failures.map((f) => ({ name: f.path, note: f.reason, value: "" }))),
      report.failed > report.failures.length && h("p", { class: "subtle" }, `and ${fmt.count(report.failed - report.failures.length)} more.`),
    ],
    buttons: [{ label: "Done", value: true, variant: "primary", autofocus: true }],
    wide: true,
  });
  return report;
}
