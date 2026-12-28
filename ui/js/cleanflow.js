// The steps every clean goes through, shared by Health Check, Junk Cleaner
// and Privacy: show exactly what will go, do it, show the receipt.

import { api, onProgress } from "./api.js";
import { h } from "./dom.js";
import * as fmt from "./format.js";
import { app, cleanOptions, emit, isBusy, setBusy } from "./store.js";
import { confirm, dialog, ledger, note, toast } from "./ui.js";

function sizeOrCount(category) {
  // Registry-backed privacy items have no size, only a count.
  return category.bytes > 0 ? fmt.bytes(category.bytes) : fmt.plural(category.itemCount, "item");
}

/** Ask before cleaning. Resolves true if the user goes ahead. */
export function confirmClean(area, categories) {
  const totalBytes = categories.reduce((n, c) => n + c.bytes, 0);
  const totalItems = categories.reduce((n, c) => n + c.itemCount, 0);
  const review = categories.filter((c) => c.risk === "review");
  const recycled = categories.reduce((n, c) => n + (c.toRecycleBin ? c.bytes : 0), 0);
  const needAdmin = !app.isElevated && categories.some((c) => c.needsAdmin);

  const rows = categories.map((c) => ({
    name: c.label,
    note: c.toRecycleBin ? "Move to the Recycle Bin" : area === "privacy" ? c.note : "Delete permanently. " + c.note,
    value: sizeOrCount(c),
  }));
  if (area === "privacy") {
    rows.push({ name: "Selected traces", value: fmt.plural(totalItems, "item"), total: true });
  } else {
    if (recycled) rows.push({ name: "Move to the Recycle Bin", value: fmt.bytes(recycled), total: true });
    if (totalBytes > recycled) rows.push({ name: "Delete permanently", value: fmt.bytes(totalBytes - recycled), total: true });
  }

  const permanent = categories.some((c) => !c.toRecycleBin);
  const body = [
    h(
      "p",
      null,
      area === "junk"
        ? "This clears every eligible file in each selected category, including files outside the preview. Sizes are estimates. Quadrant checks again and skips files in use."
        : "This clears the selected history lists, including entries outside the preview. Your original documents stay where they are."
    ),
    ledger(rows),
    review.length > 0 &&
      note(
        "attention",
        "Check the contents before clearing " + review.map((c) => c.label).join(", ") + "."
      ),
    needAdmin &&
      note("info", "Some of this needs administrator rights. Without them, protected files are skipped and reported."),
    permanent && h("p", { class: "muted" }, area === "privacy" ? "Clearing history cannot be undone." : "Permanent deletion cannot be undone."),
  ];

  return confirm({
    title: `Clear ${fmt.plural(categories.length, "category", "categories")}?`,
    body,
    confirmLabel: "Clear now",
    icon: "junk",
    danger: permanent,
    wide: categories.length > 6,
  });
}

/** Show what a clean did, itemised. */
export function showReceipt(report, categories = []) {
  const rows = report.items.map((item) => ({
    name: item.label,
    note: fmt.plural(item.removed, "item") + (item.toRecycleBin ? " moved to the Recycle Bin" :
      report.area === "privacy" ? " cleared" : " permanently deleted") + (item.skipped ? ", " + item.skipped + " skipped" : ""),
    value: item.freedBytes || item.recycledBytes ? fmt.bytes(item.freedBytes + item.recycledBytes) : fmt.count(item.removed),
  }));
  const moved = report.items.filter((item) => item.toRecycleBin).reduce((n, item) => n + item.recycledBytes, 0);
  const untouched = categories.filter((c) => !report.items.some((item) => item.id === c.id));
  for (const category of untouched) rows.push({ name: category.label, value: "Not started" });
  if (moved) rows.push({ name: "Moved to the Recycle Bin", value: fmt.bytes(moved), total: true });
  if (report.freedBytes) rows.push({ name: "Space freed (estimate)", value: fmt.bytes(report.freedBytes), total: true });
  return dialog({
    title: report.removed ? "Clean-up results" : "No removals confirmed",
    body: [
      h("p", null, fmt.plural(report.removed, "item") + (report.area === "privacy" ? " cleared in " : " removed in ") + fmt.elapsed(report.elapsedMs) + "."),
      ledger(rows),
      moved > 0 && h("p", null, "Files in the Recycle Bin still take up space. Check them before emptying it."),
      untouched.length > 0 && note("info", "Cleaning stopped before every category was checked."),
      report.skipped > 0 && note("info", fmt.plural(report.skipped, "item") + " skipped or unconfirmed. Some files may be in use, protected or too recent."),
    ],
    buttons: [{ label: "Done", value: true, variant: "primary", autofocus: true }],
  });
}

/**
 * Confirm, clean, show the receipt.
 * Returns the report, or null if the user backed out.
 * `onProgressUpdate` gets each progress record while it runs.
 */
export async function runClean(area, categories, onProgressUpdate) {
  if (categories.length === 0) return null;
  if (isBusy("clean") || isBusy("remove")) {
    toast("Wait for the current clean-up to finish first.", "info");
    return null;
  }
  const options = cleanOptions();
  if (!(await confirmClean(area, categories))) return null;

  setBusy("clean", true);
  onProgressUpdate?.({ message: "Checking selected categories" });
  const stop = onProgress("clean", (p) => onProgressUpdate?.(p));
  try {
    const report = await api.cleanRun(area, categories.map((c) => c.id), options);
    emit("cleaned", report);
    await showReceipt(report, categories);
    return report;
  } finally {
    stop();
    setBusy("clean", false);
  }
}
