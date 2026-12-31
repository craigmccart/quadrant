// Scheduled Tasks: background jobs that did not come with Windows.

import { guidance } from "../guided.js";
import { emit } from "../store.js";
import { api } from "../api.js";
import { h, fill } from "../dom.js";
import * as fmt from "../format.js";
import { confirm, button, pageHead, stats, table, twoLine, toggle, showError, searchBox, chip, LIST_LOADING, LIST_FAILED } from "../ui.js";

// schtasks reports results as numbers. These are the ones worth naming.
const RESULTS = { "0": "Succeeded", "1": "Failed", "267009": "Running now", "267011": "Has not run yet", "267014": "Stopped by user" };
const blank = (v) => (!v || v === "N/A" ? "" : v);

function mount(root) {
  let tasks = [];
  let filter = "";
  let revision = 0;
  let ready = false; // False until this list has been read.
  const guide = guidance(render);
  const statsHost = h("div");

  const list = table(
    [
      {
        label: "On",
        tight: true,
        sort: (t) => (t.enabled ? 0 : 1),
        render: (t) => toggle(t.enabled, (enabled, input) => change(t, enabled, input), `${t.name} is enabled`),
      },
      { label: "Task", sort: (t) => t.name, render: (t) => twoLine(t.name, t.action, "mono"), wrap: true },
      { label: "From", sort: (t) => t.author, render: (t) => blank(t.author) },
      { label: "State", tight: true, sort: (t) => t.status, render: (t) => chip(t.status || "Unknown", t.status === "Running" ? "info" : t.enabled ? "good" : "") },
      { label: "Next run", tight: true, render: (t) => blank(t.nextRun) },
      { label: "Last result", tight: true, sort: (t) => t.lastResult, render: (t) => RESULTS[t.lastResult] || (blank(t.lastResult) && `Code ${t.lastResult}`) },
    ],
    { sortBy: 1, pageSize: 200, rowClass: (t) => (t.enabled ? "" : "dim") + guide.mark(t), empty: "No scheduled tasks from other software were found." }
  );

  function render() {
    if (!ready) return;
    const enabled = tasks.filter((t) => t.enabled).length;
    fill(statsHost, stats([{ value: fmt.count(tasks.length), label: "tasks from other software" }, { value: fmt.count(enabled), label: "enabled" }, { value: fmt.count(tasks.length - enabled), label: "switched off" }]));
    list.setRows(guide.rows(tasks).filter((t) => !filter || t.name.toLowerCase().includes(filter) || t.author.toLowerCase().includes(filter) || t.action.toLowerCase().includes(filter)));
  }

  async function change(task, enabled, input) {
    input.checked = !enabled;
    const action = enabled ? "Switch on" : "Switch off";
    if (!await confirm({
      title: action + " " + task.name + "?",
      body: h("div", { class: "stack" },
        h("p", { class: "selectable" }, task.path),
        h("p", { class: "selectable" }, task.action),
        h("p", null, "This changes future runs. Use the same switch to undo it.")),
      confirmLabel: action,
    })) return;
    input.disabled = true;
    ++revision;
    try {
      tasks = await api.taskSet(task.id, enabled);
      ready = true;
      guide.clear();
      emit("systemChanged");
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
    if (params?.question) {
      root.querySelector("input[type=search]").value = "";
      filter = "";
    }
    list.setMessage(LIST_LOADING);
    try {
      const result = await api.tasksList();
      if (request !== revision) return;
      tasks = result;
      ready = true;
      guide.review(tasks, params);
      render();
      guide.focus();
    } catch (err) {
      if (request === revision) list.setMessage(LIST_FAILED);
      showError(err);
    }
  }

  root.append(
    pageHead(
      "Scheduled Tasks",
      "Jobs that other software has asked Windows to run in the background, such as updaters. The tasks that are part of Windows are left out.",
      button("Task Scheduler", { icon: "external", onClick: () => api.openKnown("task-scheduler").catch(showError) }),
      button("Refresh", { icon: "refresh", onClick: load })
    ),
    statsHost,
    h("div", { class: "toolbar" }, searchBox("Search tasks", (q) => { guide.clear(); filter = q; render(); })),
    guide.host,
    list.el
  );
  return { onShow: load };
}

export default { id: "tasks", label: "Scheduled Tasks", icon: "tasks", mount };
