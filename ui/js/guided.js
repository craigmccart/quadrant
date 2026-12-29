// Only a current, unambiguous result is highlighted. A question never
// supplies an actionable id or a selector, and never switches a control.
import { h, fill } from "./dom.js";
import { note, button } from "./ui.js";

const words = (value) => " " + String(value).toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim() + " ";

export function reveal(row) {
  requestAnimationFrame(() => {
    if (!row?.isConnected || !row.getClientRects().length || document.querySelector("dialog[open]")) return;
    row.tabIndex = -1;
    row.focus({ preventScroll: true });
    row.scrollIntoView({ block: "center" });
  });
}

export function guidance(render, name = item => item.name) {
  const host = h("div", { class: "guided-choice" });
  let matches = null;
  function clear() {
    matches = null;
    fill(host);
  }
  function review(rows, params) {
    clear();
    if (!params?.question) return;
    const question = words(params.question);
    matches = rows.filter(item => {
      if (params.startupId) return params.startupId === item.id;
      const label = words((name(item) || "").replace(/\.exe$/i, ""));
      return label.trim().length >= 3 && question.includes(label);
    });
    if (!matches.length && !params.startupId) {
      clear();
      return;
    }
    const message = !matches.length ? "That entry changed or disappeared. Review the current list before continuing." :
      matches.length === 1 ? "One match for your question. Check the details before making a change." :
      matches.length + " matches. Review each entry before choosing.";
    fill(host, note("info", message, button("Show all", { size: "sm", onClick: () => { clear(); render(); } })));
  }
  return {
    host, clear, review,
    rows: items => matches ? items.filter(item => matches.includes(item)) : items,
    mark: item => matches?.length === 1 && matches[0] === item ? " guided-item" : "",
    focus: () => matches && reveal(host.parentElement.querySelector(".guided-item") || host),
  };
}
