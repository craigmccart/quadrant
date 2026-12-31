// Startup: what launches with Windows, with a switch for each. Switching
// off works the way Task Manager does it, so it can always be undone.

import { guidance } from "../guided.js";
import { api } from "../api.js";
import { h, fill } from "../dom.js";
import * as fmt from "../format.js";
import { app, emit, on } from "../store.js";
import { button, pageHead, stats, table, twoLine, toggle, showError, note, confirm, toast, restartAsAdmin, chip, LIST_LOADING, LIST_FAILED } from "../ui.js";

function mount(root) {
  let items = [];
  let revision = 0;
  let ready = false; // False until this list has been read.
  const guide = guidance(render);
  const statsHost = h("div");
  const noteHost = h("div");

  const whyLocked = (item) => (!item.canToggle ? "Windows removes this one by itself after it has run once." : "Items for all users need administrator rights to change.");
  const locked = (item) => !item.canToggle || (item.needsAdmin && !app.isElevated);

  const list = table(
    [
      {
        label: "On",
        tight: true,
        sort: (i) => (i.enabled ? 0 : 1),
        render: (item) =>
          toggle(item.enabled, (enabled, input) => change(item, enabled, input), `${item.name} starts with Windows`, locked(item), locked(item) ? whyLocked(item) : undefined),
      },
      { label: "App", sort: (i) => i.name, render: (i) => twoLine(i.name, i.target || i.command, "mono"), wrap: true },
      { label: "Registered in", sort: (i) => i.location, render: (i) => i.location },
      { label: "For", tight: true, sort: (i) => i.scope, render: (i) => chip(i.scope === "user" ? "You" : "All users", "", i.scope === "user" ? "user" : "users") },
    ],
    { sortBy: 1, rowClass: (i) => (i.enabled ? "" : "dim") + guide.mark(i), empty: "Nothing is set to start with Windows." }
  );

  function render() {
    if (!ready) return;
    const enabled = items.filter((i) => i.enabled).length;
    fill(
      statsHost,
      stats([
        { value: fmt.count(enabled), label: enabled === 1 ? "app starts with Windows" : "apps start with Windows" },
        { value: fmt.count(items.length - enabled), label: "switched off" },
      ])
    );
    const needAdmin = !app.isElevated && items.some((i) => i.needsAdmin && i.canToggle);
    fill(noteHost, needAdmin && note("info", "Items that start for all users need administrator rights to change. The rest can be switched here.", button("Restart as administrator", { size: "sm", onClick: restartAsAdmin })));
    list.setRows(guide.rows(items));
  }

  async function change(item, enabled, input) {
    input.checked = !enabled;
    const action = enabled ? "Switch on" : "Switch off";
    if (!await confirm({
      title: action + " " + item.name + " at sign-in?",
      body: h("div", { class: "stack" }, h("p", null, item.location + " · " + item.scope),
        h("p", { class: "selectable" }, item.command),
        h("p", null, "This affects your next sign-in. You can undo the change with the same switch.")),
      confirmLabel: action,
    })) return;
    input.disabled = true;
    ++revision;
    try {
      items = await api.startupSet(item.id, enabled);
      ready = true;
      guide.clear();
      toast("Startup updated. Use the same switch to undo the change.", "info");
      emit("startupChanged");
    } catch (err) {
      input.disabled = false;
      showError(err);
      load();
      return;
    }
    render();
  }

  async function load(params) {
    const request = ++revision;
    ready = false;
    guide.clear();
    list.setMessage(LIST_LOADING);
    try {
      const result = await api.startupList();
      if (request !== revision) return;
      items = result;
      ready = true;
      guide.review(items, params);
      render();
      guide.focus();
    } catch (err) {
      if (request === revision) list.setMessage(LIST_FAILED);
      showError(err);
    }
  }

  root.append(
    pageHead(
      "Startup",
      "Apps that launch when you sign in. Switching one off does not uninstall it, and you can switch it back on here.",
      button("Windows startup settings", { icon: "external", onClick: () => api.openKnown("startup-apps").catch(showError) }),
      button("Refresh", { icon: "refresh", onClick: load })
    ),
    statsHost,
    h("div", { class: "stack" }, noteHost, guide.host, list.el)
  );
  on("health", (report) => {
    ++revision;
    guide.clear();
    items = report.startup;
    ready = true;
    render();
  });
  return { onShow: load };
}

export default { id: "startup", label: "Startup", icon: "startup", mount };
