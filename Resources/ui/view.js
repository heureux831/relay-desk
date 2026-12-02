"use strict";

const $ = selector => document.querySelector(selector);
const $$ = selector => Array.from(document.querySelectorAll(selector));
const e = value => String(value ?? "").replace(/[&<>"']/g, ch => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[ch]);
const paths = {
  memory: '<path d="M7 3.5h11a1 1 0 0 1 1 1V21l-6.5-4-6.5 4V4.5a1 1 0 0 1 1-1z"/><path d="M9.5 8h6m-6 3h4"/>',
  more: '<circle cx="5" cy="12" r="1" fill="currentColor"/><circle cx="12" cy="12" r="1" fill="currentColor"/><circle cx="19" cy="12" r="1" fill="currentColor"/>',
  usage: '<path d="M4 3v17h17M8 16v-4m5 4V7m5 9v-6"/>',
  new: '<path d="M12 5H6a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-6M10 14l1-4 8-8 3 3-8 8z"/>',
  search: '<circle cx="10" cy="10" r="6.6"/><path d="m15 15 5.5 5.5"/>',
  clock: '<rect x="3" y="5" width="18" height="15" rx="3"/><path d="M7 3v4m10-4v4M3 10h18m-9 3v3l2 1"/>',
  plugin: '<path d="M9 4H5a1 1 0 0 0-1 1v4c3-1 4 1 4 2s-1 3-4 2v6a1 1 0 0 0 1 1h5c-1-3 1-4 2-4s3 1 2 4h5a1 1 0 0 0 1-1v-5c3 1 4-1 3-3-.5-1-1.5-2-3-1V5a1 1 0 0 0-1-1h-5c1-3-1-4-3-3-1 .5-2 1.5-2 3Z"/>',
  fold: '<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="M9 5v14"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  back: '<path d="M20 12H4m6-6-6 6 6 6"/>',
  pin: '<path d="m15 3 6 6-3 1.2-3.4 4.4.4 3.5-4.7-4.7-5 5M10.3 13.4 6 9.1l3.5.4 4.4-3.4z"/>',
  appearance: '<circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 1 0 17Z" fill="currentColor" stroke="none"/>',
  chevron: '<path d="m9 5 7 7-7 7"/>',
  down: '<path d="m5 9 7 7 7-7"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/>',
  chat: '<path d="M20.5 14a3 3 0 0 1-3 3H9l-5 4v-5a3 3 0 0 1-1.5-2.5V6.8a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3Z"/>',
  settings: '<path d="M4 7h9m4 0h3M4 17h3m4 0h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>',
  model: '<rect x="6" y="6" width="12" height="12" rx="3"/><path d="M10 3v3m4-3v3m-4 12v3m4-3v3M3 10h3m-3 4h3m12-4h3m-3 4h3"/>',
  terminal: '<rect x="2.8" y="4.5" width="18.4" height="15" rx="2.5"/><path d="m6.8 9 3.1 3-3.1 3m6.2 0h4"/>',
  claude: '<path d="m12 2 .6 6.3 4.7-4.4-2.9 5.7 6.4-1.4-5.1 3.9 5.5 3.3-6.4-.8 3.3 5.6-5-4-1.1 6.2-.8-6.3-4.8 4.1 2.9-5.7-6.2.9 5.2-3.5L3 8.2l6.2 1.2L6.3 3.8l4.7 4.4Z"/>',
  shield: '<path d="M12 3 4.5 6v5.7c0 4.5 3.6 7.5 7.5 9.3 3.9-1.8 7.5-4.8 7.5-9.3V6Z"/><path d="m9 12 2 2 4-4"/>',
  skill: '<path d="m12 3 8.8 5-8.8 5-8.8-5 8.8-5Zm-8.8 9 8.8 5 8.8-5M3.2 16l8.8 5 8.8-5"/>',
  up: '<path d="M12 19V5m-6 6 6-6 6 6"/>',
  stop: '<rect x="6.5" y="6.5" width="11" height="11" rx="1.5" fill="currentColor" stroke="none"/>',
  map: '<rect x="8" y="3" width="8" height="5" rx="1"/><path d="M12 8v4M5.5 15v-3h13v3"/><rect x="2" y="15" width="7" height="5" rx="1"/><rect x="15" y="15" width="7" height="5" rx="1"/>',
  review: '<path d="M11 18H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v5M8 7h6m-6 4h3"/><circle cx="16.5" cy="16" r="3.5"/><path d="m19 18.5 3 3"/>',
  plan: '<path d="m3 6 1.5 1.5L7 4m3 2h10M3 12l1.5 1.5L7 10m3 2h10M3 18l1.5 1.5L7 16m3 2h10"/>',
  corner: '<path d="M5 18 18 5M8 5h10v10"/>',
  user: '<circle cx="12" cy="8" r="3.3"/><path d="M5 20v-2a6 6 0 0 1 6-5h2a6 6 0 0 1 6 5v2"/>',
  copy: '<rect x="8" y="8" width="12" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>', check: '<path d="m4 12 5 5L20 6"/>',
  play: '<path d="m7 4 13 8-13 8z"/>', trash: '<path d="M3 6h18M9 6V3h6v3M6 6l1 14h10l1-14M10 10v6m4-6v6"/>',
  branch: '<circle cx="7" cy="5" r="2"/><circle cx="7" cy="19" r="2"/><circle cx="17" cy="7" r="2"/><path d="M7 7v10m0-3c6 0 10-1 10-5"/>'
};
function threadsByProject(threads) {
  const groups = new Map();
  for (const pinned of [true,false]) {
    for (const row of threads) {
      if (Boolean(row.pinned) !== pinned) continue;
      const id = row.projectId || "";
      if (!groups.has(id)) groups.set(id,[]);
      groups.get(id).push(row);
    }
  }
  return groups;
}
function threadTime(seconds, now = new Date()) {
  const date = new Date(seconds*1000);
  if (!Number.isFinite(date.getTime())) return "";
  if (date.toDateString() === now.toDateString()) return clockTime.format(date);
  return `${date.getMonth()+1}/${date.getDate()}`;
}
function toolProfiles(profiles) {
  return [...profiles.filter(p => p.available), ...profiles.filter(p => !p.available)];
}
function matchingRecipients(agents, profiles, query) {
  const names = new Map(profiles.map(p=>[p.id,p.name]));
  const term = query.trim().toLocaleLowerCase();
  return agents.filter(a => a.enabled && [a.name,a.remit,names.get(a.harnessId)].join(" ").toLocaleLowerCase().includes(term));
}
function modelRoutingHint(adapter, mode, id) {
  return adapter === "claude" && mode === "read" && id?.toLowerCase() === "haiku"
    ? "计划模式可能改用 Sonnet。可选完整模型 ID 指定 Haiku。" : "";
}
function modelChoices(options, selected, configured, query) {
  const choices = [{id:"", name:"跟随工具默认", source:configured || "由 CLI 决定"}];
  if (selected && !options.some(option => option.id === selected))
    choices.push({id:selected, name:selected, source:"当前对话"});
  choices.push(...options);
  const term = query.trim(), search = term.toLowerCase();
  const matches = choices.filter(item => [item.name,item.id].some(value => value.toLowerCase().includes(search)));
  if (term && !/^-|[\u0000-\u001f\u007f-\u009f]/.test(term) && !choices.some(item => item.id === term))
    matches.push({id:term, name:term, source:"使用自定义模型 ID"});
  return matches;
}
function toolStatus(profile) {
  if (profile.supported === false) return "当前版本不支持此协议";
  return profile.available ? "可用" : "未找到命令";
}
function ico(name, cls = "") {
  return `<svg class="icon ${e(cls)}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths[name] || ""}</svg>`;
}
function mark(size) {
  return `<span class="mark ${size}" aria-hidden="true"><svg viewBox="0 0 24 24"><path fill="#eff7df" d="M9 2h10L10 14H0z"/><path fill="#aed4ab" d="M14 10h10l-9 12H5z"/></svg></span>`;
}
function iconBtn(action, icon, label, extra = "") {
  return `<button type="button" class="icon-btn ${extra}" data-act="${e(action)}" aria-label="${e(label)}" title="${e(label)}">${ico(icon)}</button>`;
}
function switchBtn(action, id, enabled, label) {
  return `<button type="button" class="switch" role="switch" aria-label="${e(label)}" aria-checked="${Boolean(enabled)}" data-act="${e(action)}" data-id="${e(id)}"><span></span></button>`;
}
function option(value, label, selected) {
  return `<option value="${e(value)}"${value === selected ? " selected" : ""}>${e(label)}</option>`;
}
const protocol = id => data.adapters.find(adapter => adapter.id === id);
const modeName = id => data.adapters.flatMap(adapter => adapter.modes).find(mode => mode.id === id)?.name || id;
const harnessIcon = adapter => adapter === "claude" ? "claude" : "terminal";
function defaultHarness(profiles, remembered, configured = "") {
  const supported = profiles.filter(h => h.supported !== false);
  return supported.find(h => h.id === configured)?.id || supported.find(h => h.id === remembered)?.id ||
    supported.find(h => h.available)?.id || supported[0]?.id || "codex";
}
function needsCommandToSend(mode, text) {
  return mode === "command" || (mode === "multiline" && /[\r\n]/.test(text));
}
function sendsPrompt(event, mode, text) {
  return event.key === "Enter" && !event.shiftKey && !event.altKey && !event.isComposing && event.keyCode !== 229 &&
    (event.metaKey || event.ctrlKey || !needsCommandToSend(mode,text));
}
const clockTime = new Intl.DateTimeFormat("zh-CN", {hour:"2-digit",minute:"2-digit"});
function shortTime(seconds) {
  const date = new Date(seconds*1000);
  return Number.isFinite(date.getTime()) ? clockTime.format(date) : "";
}
const dateTime = seconds => new Date(seconds * 1000).toLocaleString("zh-CN", {month: "short", day: "numeric", hour: "2-digit", minute: "2-digit"});
function readPref(key, fallback) {
  try { return JSON.parse(localStorage.getItem("relay." + key)) ?? fallback; } catch { return fallback; }
}
function setPref(key, value) {
  try { localStorage.setItem("relay." + key, JSON.stringify(value)); } catch { /* The window still keeps its live draft. */ }
}
async function call(action, input = {}) {
  return window.webkit.messageHandlers.desk.postMessage({action, input});
}
let toastTimer;
function toast(message) {
  $("#toast").textContent = String(message);
  $("#toast").hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { $("#toast").hidden = true; }, 4600);
}
function report(error) {
  const message = String(error?.message || error);
  const dialog = $("#overlay[open] .dialog");
  if (!dialog) { toast(message); return; }
  let issue = dialog.querySelector(".form-error");
  if (!issue) {
    issue = document.createElement("p"); issue.className = "form-error"; issue.setAttribute("role","alert");
    (dialog.querySelector(".form-actions") || dialog.lastElementChild).before(issue);
  }
  issue.textContent = message; issue.scrollIntoView({block:"nearest"});
}

function inlineMarkdown(text) {
  // Escape every text fragment before inserting the few inline tags the viewer supports.
  const pattern = /(\x60[^\x60\n]+\x60|\*\*[^*\n]+\*\*|\[[^\]\n]+\]\(https?:\/\/[^\s)]+\))/g;
  return text.split(pattern).map(part => {
    if (/^\x60[^\x60]+\x60$/.test(part)) return "<code>" + e(part.slice(1, -1)) + "</code>";
    if (/^\*\*[^*]+\*\*$/.test(part)) return "<strong>" + e(part.slice(2, -2)) + "</strong>";
    const link = /^\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)$/.exec(part);
    if (link) return `<a href="${e(link[2])}" data-act="open-link" data-url="${e(link[2])}">${e(link[1])}</a>`;
    return e(part);
  }).join("");
}
function markdown(source) {
  const html = [], paragraph = [], code = [];
  let fenced = false, list = "";
  function flush() {
    if (paragraph.length) html.push("<p>" + inlineMarkdown(paragraph.splice(0).join("\n")) + "</p>");
    if (list) { html.push("</" + list + ">"); list = ""; }
  }
  for (const line of source.split("\n")) {
    if (/^\s*\x60{3}/.test(line)) {
      if (fenced) html.push("<pre><code>" + e(code.splice(0).join("\n")) + "</code></pre>");
      else flush();
      fenced = !fenced; continue;
    }
    if (fenced) { code.push(line); continue; }
    if (!line.trim()) { flush(); continue; }
    const heading = /^(#{1,6})\s+(.*)/.exec(line), item = /^\s*([-*]|\d+\.)\s+(.*)/.exec(line);
    if (heading) {
      flush(); const n = Math.min(heading[1].length + 1, 4);
      html.push(`<h${n}>${inlineMarkdown(heading[2])}</h${n}>`);
    } else if (item) {
      const kind = /\d/.test(item[1]) ? "ol" : "ul";
      if (list !== kind) { flush(); list = kind; html.push("<" + list + ">"); }
      html.push("<li>" + inlineMarkdown(item[2]) + "</li>");
    } else if (line.startsWith("> ")) {
      flush(); html.push("<blockquote>" + inlineMarkdown(line.slice(2)) + "</blockquote>");
    } else { if (list) flush(); paragraph.push(line); }
  }
  if (fenced) html.push("<pre><code>" + e(code.join("\n")) + "</code></pre>");
  flush();
  return html.join("");
}

function menuIndex(current, length, key) {
  if (!length) return -1;
  if (key === "Home") return 0;
  if (key === "End") return length - 1;
  return (current + (key === "ArrowUp" ? -1 : 1) + length) % length;
}

function atBottom(scroll) {
  return scroll.scrollHeight - scroll.clientHeight - scroll.scrollTop <= 4;
}
function firstAppearance(seen, key, incoming, reducedMotion) {
  const first = !seen.has(key);
  seen.add(key);
  return first && incoming && !reducedMotion;
}

function draftAfterSend(current, sent) {
  const usedSkills = new Set(sent.skills.map(skill => skill.id));
  return {...current,
    text: current.text === sent.text ? "" : current.text,
    recipientId: current.recipientId === sent.recipientId ? "" : current.recipientId,
    useMemory: current.useMemory === sent.useMemory ? true : current.useMemory,
    skills: current.skills.filter(skill => !usedSkills.has(skill.id))
  };
}

function inlineTrigger(text, caret) {
  const match = /(?:^|[\s，。！？、])([@/])([^\s@/，。！？、]*)$/.exec(text.slice(0,caret));
  return match ? {kind:match[1],query:match[2],start:caret-match[2].length-1} : null;
}

function readRunSnapshot(raw) {
  if (!raw) return null;
  try {
    const value = JSON.parse(raw);
    return value && typeof value === "object" && !Array.isArray(value) ? value : null;
  } catch { return null; }
}

function costEstimate(run, adapter, inputRate, outputRate) {
  if (inputRate === "" || outputRate === "" || run.inputTokens == null || run.outputTokens == null) return null;
  const rates = [Number(inputRate),Number(outputRate)];
  if (rates.some(n => !Number.isFinite(n) || n < 0)) return null;
  let inputs = run.inputTokens;
  if (["claude","opencode"].includes(adapter)) {
    if (run.cacheRead == null || run.cacheWrite == null) return null;
    inputs += run.cacheRead + run.cacheWrite;
  } else if (!["codex","gemini","copilot"].includes(adapter)) return null;
  return (inputs*rates[0] + run.outputTokens*rates[1])/1e6;
}

function recipientIssue(agent, harness, home) {
  if (!agent?.enabled) return {message:"接收者已停用。请选择其他 Agent，或重新启用。",action:"agents",label:"管理 Agent"};
  if (harness?.supported === false || home?.supported === false) return {message:"当前版本不支持所选编程工具的协议。请选择其他编程工具。",action:"tool-settings",label:"编程工具设置"};
  if (!harness?.available) return {message:"未找到 " + (harness?.executable || "CLI") + "。请安装 CLI 或设置可执行文件路径。",action:"tool-settings",label:"配置编程工具"};
  return null;
}
