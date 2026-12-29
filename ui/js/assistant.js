// The chat only has read and navigation actions. Tools own their confirmations.
import { api, onProgress } from "./api.js";
import { app, emit, on, anyBusy, setBusy } from "./store.js";
import { navigate, currentPage } from "./router.js";
import { h, fill, icon, s } from "./dom.js";
import { button, confirm, showError } from "./ui.js";
import { bytes, when, plural } from "./format.js";

const labels = {
  health: "Health Check", junk: "Junk Cleaner", privacy: "Privacy", duplicates: "Duplicates",
  large: "Large Files", disk: "Disk Map", startup: "Startup", programs: "Programs",
  tasks: "Scheduled Tasks", security: "Security", network: "Network", system: "System", settings: "Settings"
};
let model = null;
let loading;
let transfer = false;
let problem = "";
let questionBusy = false;
const controls = new Set();

function changed() {
  for (const update of controls) update();
}

async function readModel() {
  if (!loading) loading = api.localModelStatus().then(value => {model = value; problem = "";})
    .catch(err => {problem = err.message;})
    .finally(() => {loading = null; changed();});
  return loading;
}

async function install(remove) {
  if (transfer || questionBusy || !model?.available || anyBusy()) return;
  if (remove && !await confirm({title:"Remove the local model?",
    body: h("p",null,"This removes the model from this PC. You can download it again. Scans and review tools will still work."),
    confirmLabel:"Remove model",danger:true})) return;
  if (transfer || questionBusy || anyBusy()) return;
  transfer = true;
  setBusy("model",true);
  problem = "";
  changed();
  const stop = onProgress("local_ai", ({ message, fraction }) => {
    for (const box of document.querySelectorAll(".model-progress")) {
      box.textContent = message + (fraction == null ? "" : " · " + Math.round(100*fraction) + "%");
    }
  });
  try {
    model = remove ? await api.localModelRemove() : await api.localModelDownload();
    emit("systemChanged");
  } catch (e) {
    problem = e.kind === "cancelled" ? "Download stopped. You can try again." : e.message;
  } finally {
    stop();
    transfer = false;
    setBusy("model",false);
    changed();
  }
}

// A local status read is the only operation when opening Settings or the panel.
export function modelControl(settings = false) {
  const host = h("div",{class:"model-control", "aria-live":"polite"});
  function update() {
    const restoreFocus = host.contains(document.activeElement);
    const copy = h("div",{class:"model-copy"});
    const available = model?.available && !app.isElevated;
    const verified = available && model.installed && model.verified;
    let action;
    if (transfer) {
      copy.append(h("strong",{class:"model-progress"},"Preparing local model"));
      action = button("Stop download",{size:"sm",onClick:()=>api.cancel("local_ai").catch(showError)});
    } else if (!model) {
      copy.append(h("span",null,problem || (anyBusy() ? "Finish this check before using the local model." : "Checking for the local model…")));
      if (problem) action = button("Retry",{onClick:readModel});
    } else if (!available) {
      copy.append(h("strong",null,"Built-in guidance"),
        h("p",null,app.isElevated ? "Open with standard rights to use the local model." : "The model is unavailable on this PC. You can still ask about your results."));
    } else if (verified) {
      // File verification cannot tell us whether inference will fit in memory.
      copy.append(h("strong",null,"Local model installed"),h("p",null,model.model + " · " + bytes(model.bytes)));
      if (settings) action = button("Remove model",{size:"sm",disabled:questionBusy || anyBusy(),onClick:()=>install(true)});
    } else {
      const needed = model.bytes + 64 * 1024 * 1024;
      const short = model.freeBytes != null && model.freeBytes < needed;
      copy.append(h("strong",null,model.installed ? "Model needs replacing" : "Optional local AI"),
        h("p",null,model.model+" · "+bytes(model.bytes)+" from "+model.source),
        h("p",null,model.installed ? "The file failed verification. Remove it before downloading again." : short ? "There is not enough free space for this model." :
          "Needs "+bytes(needed)+" free. Quadrant processes questions on this PC."));
      action = button(model.installed ? "Remove model" : "Download model",{
        size:"sm", disabled:(!model.installed && short) || questionBusy || anyBusy(), icon:model.installed ? "trash" : "plug", onClick:()=>install(model.installed)
      });
    }
    if (problem && model) copy.append(h("p",{role:"alert",class:"model-error"},problem));
    fill(host,copy,action);
    if (restoreFocus) host.querySelector("button")?.focus();
  }
  controls.add(update);
  update();
  if (!model && !anyBusy()) readModel();
  return host;
}

function chatIcon() {
  return s("svg",{class:"icon",viewBox:"0 0 24 24",fill:"none",stroke:"currentColor","stroke-width":"1.7","stroke-linecap":"round","stroke-linejoin":"round","aria-hidden":"true"},
    s("path",{d:"M8 18l-5 3V7a4 4 0 0 1 4-4h10a4 4 0 0 1 4 4v7a4 4 0 0 1-4 4H8Z M8 8.5h8 M8 12.5h5"}));
}

const normalise = text => " " + text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu," ").trim() + " ";
const scans = new Map();
function matchOne(rows, question, label) {
  const words = normalise(question);
  const choices = rows.filter(row => {
    const key = normalise(label(row));
    return key.trim().length >= 3 && words.includes(key);
  });
  return choices.length === 1 ? choices[0] : null;
}

// Local names remain in the UI. They are not part of the model context.
function reviewFor(answer, text) {
  const page=answer.page;
  const saved=scans.get(page);
  const age=Date.now() - saved?.at;
  const scan=age>=0 && age<=1800000 ? saved.scan : null;
  const params={};
  if(page==="startup") {
    params.startupId=answer.target;
    params.question=text;
  }
  if(page==="disk") params.drive=answer.target;
  if(page==="security") params.checkId=answer.target;
  if(page==="junk"||page==="privacy") params.categoryId=answer.target;
  if(page==="system") Object.assign(params,{focus:"diagnose", process:answer.target, resource:answer.topic});
  if(page==="settings") params.focus="model";
  if(page==="programs"||page==="tasks"||page==="network") params.question=text;
  if (scan && (page==="large"||page==="duplicates")) {
    answer.at=Math.floor(saved.at/1000);
    const files=page==="large"?scan.files:scan.groups.flatMap(g=>g.files);
    const matched=matchOne(files,text,f=>f.name);
    if (matched) params.fileId=matched.id;
    answer.text=page==="large" ? plural(files.length,"large file")+" listed · "+bytes(scan.totalBytes)+" in the scan." :
      plural(scan.groups.length,"duplicate set")+" listed · "+bytes(scan.wastedBytes)+" in extra copies.";
    if (matched && !answer.continuation) answer.detail=matched.name+" · "+bytes(matched.bytes)+". Review the path before making a change.";
  }
  return params;
}

export function mountAssistant(launcher) {
  let revision=0;
  let previous=null;
  let previousReview=null;
  let modelBox;
  let firstQuestion=true;
  let currentStop;
  const log=h("div",{class:"ask-log selectable",role:"log","aria-label":"Conversation",tabIndex:0});
  const status=h("p",{class:"ask-status",role:"status"});
  const question=h("input",{class:"input",type:"text",maxLength:480,autocomplete:"off",spellcheck:false,
    placeholder:"Ask about this PC…","aria-label":"Your question"});
  const send=button("Ask",{variant:"primary",icon:"up",onClick:()=>ask(question.value)});
  const form=h("form",{class:"ask-form",onsubmit:e=>{e.preventDefault();ask(question.value);}},question,send);
  const hide=()=>panel.close();
  const intro=h("div",{class:"ask-intro"});
  const setup=h("div",{class:"ask-setup"});
  const clear=button("Clear conversation",{size:"sm",variant:"quiet",icon:"trash",iconOnly:true,onClick:()=>{invalidate();question.focus();}});
  const panel=h("dialog",{class:"ask-panel","aria-labelledby":"ask-title"},
    h("div",{class:"ask-heading"},chatIcon(),h("h2",{id:"ask-title"},"Ask Quadrant"),clear,
      button("Close assistant",{size:"sm",variant:"quiet",iconOnly:true,icon:"close",onClick:hide})),
    h("div",{class:"ask-content"},intro,log),setup,status,form);
  const open=()=>{
    if (!modelBox) {modelBox=modelControl();setup.append(modelBox);}
    if (firstQuestion) welcome();
    panel.showModal();
    question.focus();
  };
  document.body.append(panel);
  launcher.append(h("button",{type:"button",class:"ask-launch",onclick:open,"aria-haspopup":"dialog",title:"Ask Quadrant (Ctrl+/)"},
    chatIcon(),"Ask Quadrant"));
  document.addEventListener("keydown",e=>{
    if (e.ctrlKey && e.key==="/" && !document.querySelector("dialog[open]")) {e.preventDefault();open();}
  });
  function welcome(){
    const options=[
      app.health ? "What should I review first?" : "How do I check my PC?",
      "Why is my PC slow?", "What’s using my space?"
    ];
    if (currentPage()!=="health" && labels[currentPage()]) options[0]="Explain "+labels[currentPage()];
    fill(intro,h("p",null,"I can explain a result and take you to the right tool. You decide what to change."),
      h("div",{class:"ask-examples"},options.map(t=>h("button",{type:"button",onclick:()=>ask(t)},t,icon("chevron-right")))));
    intro.hidden=false;
    log.hidden=true;
    clear.hidden=true;
  }
  function invalidate(){
    revision++;
    previous=null;
    previousReview=null;
    firstQuestion=true;
    if (questionBusy) api.cancel("local_ai").catch(()=>{});
    fill(log);
    status.textContent="";
    if(panel.open) welcome();
  }
  function resetEvidence(){
    scans.clear();
    invalidate();
  }
  for (const name of ["cleaned","removed","startupChanged","systemChanged"]) on(name,resetEvidence);
  on("busy",() => {
    if (!anyBusy() && !model && controls.size) readModel();
    changed();
  });
  on("settings",key=>{
    if(key==="tempMinAgeHours") {resetEvidence();api.forgetResults().catch(showError);}
  });
  on("health",invalidate);
  on("diagnostic",()=>invalidate());
  on("categoriesScanned",invalidate);
  on("filesScanned",({pageId,scan})=>{
    if (scan) scans.set(pageId,{scan,at:Date.now()}); else scans.delete(pageId);
    invalidate();
  });
  async function ask(raw) {
    const text=raw.trim();
    if(!text || questionBusy)return;
    if(transfer || anyBusy()) {status.textContent="Finish the current scan or download, then ask again.";return;}
    const rev=revision;
    question.value="";
    questionBusy=true;
    firstQuestion=false;
    changed();
    intro.hidden=true;
    log.hidden=false;
    clear.hidden=false;
    send.disabled=true;
    const entry=h("section",{class:"ask-turn"},h("p",{class:"ask-question"},text));
    log.append(entry);
    if(log.childElementCount>12)log.firstElementChild.remove();
    const stop=button("Stop",{size:"sm",variant:"quiet",onClick:()=>api.cancel("local_ai").catch(showError)});
    const caption=h("span",null,"Checking the latest results…");
    fill(status,caption,stop);
    currentStop=onProgress("local_ai",p=>{caption.textContent=p.message;});
    entry.scrollIntoView({block:"end"});
    try {
      if(loading)await loading;
      if(rev!==revision)return;
      const useModel=Boolean(model?.available && model.verified && model.installed && !app.isElevated);
      const a=await api.assistantAsk({text,previous,previousTarget:previousReview?.target,useModel});
      if(rev!==revision)return;
      const follow=a.topic===previous && a.continuation && previousReview;
      const context=follow ? previousReview.question : text;
      const params=reviewFor(a,context);
      if (a.topic!=="confirm" && a.topic!=="help") {
        previous=a.topic;
        previousReview={question:context,target:a.target};
      }
      const view = (destination,opts) => {
        if(rev!==revision)return;
        hide();
        navigate(destination,opts);
      };
      const actions=h("div",{class:"ask-review"});
      if(Object.hasOwn(labels,a.page)) {
        const action=button("Review in "+labels[a.page],{size:"sm",iconAfter:"chevron-right",onClick:()=>view(a.page,params)});
        actions.append(action);
        if(a.page==="system")actions.append(button("Check performance",{size:"sm",onClick:()=>view("system",{...params,run:true})}));
      }
      const source=a.fallback?"Model unavailable for this question · Built-in guidance":a.modelUsed?"Local AI · Checked against app data":"Built-in guidance";
      entry.append(h("p",{class:"ask-answer"},a.text),h("p",{class:"ask-detail"},a.detail),actions,
        h("small",{class:"ask-source"},source,a.at?" · "+when(a.at):""));
      entry.scrollIntoView({block:"nearest"});
    } catch(err){
      if (rev===revision) entry.append(h("p",{class:"ask-detail"},err.kind==="cancelled"?"Stopped. Nothing changed.":err.message));
    } finally {
      currentStop?.();
      questionBusy=false;
      send.disabled=false;
      changed();
      fill(status);
      if(panel.open) question.focus({preventScroll:true});
    }
  }
  welcome();
}
