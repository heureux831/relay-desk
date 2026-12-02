"use strict";

let data = {agents: [], harnesses: [], adapters: [], projects: [], threads: [], plugins: [], tasks: [], running: []};
let page = "chat", threadId = "", projectId = "", thread = null;
let harnessId = "codex", permission = "read", selectedSkills = [], sending = false;
let useMemory = true;
let defaultAgentId = "", recipientId = "", consentAnswer = null;
let modelOverrides = {};
const agentById = id => data.agents.find(a => a.id === id);
const actualAgent = () => agentById(recipientId || defaultAgentId);
let navVersion = 0, refreshVersion = 0, searchVersion = 0, popVersion = 0;
let popType = "", popAnchor = null, skillList = [], modalReturn = null, combo = null, stopPosition = null;
let skillFromInput = false;
let collapsed = readPref("collapsed", false);
const closedProjects = new Set(readPref("closedProjects", []));
const drafts = readPref("drafts", {});
const profile = id => data.harnesses.find(h => h.id === id);
const receivingTool = () => profile(actualAgent()?.harnessId || harnessId);
const projectName = id => data.projects.find(p => p.id === id)?.name || "独立对话";
const preferredHarness = () => defaultHarness(data.harnesses, readPref("harness", ""), data.preferences?.newTool);
const draftKey = () => threadId || "draft:" + projectId;
const stoppingThreads = new Set();
const deliveryIssue = () => recipientIssue(actualAgent(),profile(actualAgent()?.harnessId),profile(harnessId));
const busy = () => Boolean(threadId && data.running.includes(threadId));
const titles = {memory: "记忆", usage: "用量", agents: "Agent", tasks: "自动任务", plugins: "插件", settings: "设置"};
const starters = [
  {name: "梳理项目", icon: "map", color: "", prompt: "请梳理这个项目的入口、主要模块和数据流。"},
  {name: "审阅改动", icon: "review", color: "gold", prompt: "请审阅当前工作区的改动，指出可能的回归和遗漏的边界条件。"},
  {name: "拆解任务", icon: "plan", color: "blue", prompt: "帮我把下面的需求拆成可以逐步验收的实现计划：\n"}
];

function saveDraft() {
  const input = $("#prompt");
  if (!input || page !== "chat") return;
  const defaultMode = protocol(profile(harnessId)?.adapter)?.modes[0].id;
  if (!threadId && !input.value && useMemory && !selectedSkills.length && !recipientId && !Object.keys(modelOverrides).length && defaultAgentId === "base:" + harnessId && harnessId === preferredHarness() && permission === defaultMode) {
    delete drafts[draftKey()];
  } else drafts[draftKey()] = {text: input.value, useMemory, harnessId, defaultAgentId, recipientId, permission, modelOverrides, skills: selectedSkills};
  setPref("drafts", drafts);
}
function settleSubmittedDraft(submission, destination = "") {
  const {key, draft} = submission;
  const visible = page === "chat" && draftKey() === key;
  if (visible) saveDraft();
  const current = drafts[key];
  // A new draft can occupy the same project slot after the user navigates away.
  if (!current || (!destination && JSON.stringify(current) !== JSON.stringify(draft))) return;
  delete drafts[key];
  if (destination) drafts[destination] = draftAfterSend(current,draft);
  else if (visible) {
    $("#prompt").value = ""; selectedSkills = []; recipientId = ""; useMemory = true;
    modelOverrides = {...thread?.modelOverrides};
    adjustInput(); updateComposer();
  }
  setPref("drafts",drafts);
}
function restoreDraft() {
  const draft = drafts[draftKey()] || {};
  useMemory = draft.useMemory !== false;
  harnessId = profile(draft.harnessId)?.id || profile(thread?.harnessId)?.id || preferredHarness();
  defaultAgentId = draft.defaultAgentId || thread?.defaultAgentId || "base:" + harnessId;
  const home = agentById(defaultAgentId);
  if (home) harnessId = home.harnessId;
  recipientId = draft.recipientId || "";
  modelOverrides = {...(draft.modelOverrides || thread?.modelOverrides)};
  permission = home && !home.builtin ? home.permission : draft.permission || thread?.permission || "read";
  normalizePermission();
  selectedSkills = draft.skills || [];
}
function normalizePermission() {
  const modes = protocol(profile(harnessId)?.adapter)?.modes || [];
  if (!modes.some(mode => mode.id === permission)) permission = modes[0]?.id || "read";
}
function navItem(pageName, icon, label, key = "") {
  return `<button class="nav-item ${page === pageName ? "active" : ""}" data-act="${pageName}">${ico(icon)}<span>${label}</span>${key ? "<kbd>" + key + "</kbd>" : ""}</button>`;
}
function threadRow(t) {
  const live = data.running.includes(t.id);
  const current = page === "chat" && t.id === threadId;
  return `<div class="thread-line"><button class="tree-row ${current ? "selected" : ""}" data-act="thread" data-id="${e(t.id)}" title="${e(t.title)}" ${current ? 'aria-current="page"' : ""}>
    ${ico(t.pinned ? "pin" : "chat", t.pinned ? "pinned" : "")}${t.pinned ? '<span class="sr-only">已置顶</span>' : ""}<span class="truncate">${e(t.title)}</span>
    ${live ? '<i class="dot live" title="运行中" aria-label="运行中"></i>' : `<time class="thread-time">${e(threadTime(t.updated))}</time>`}</button>
    <button class="thread-more icon-btn" data-act="thread-menu" data-id="${e(t.id)}" title="对话操作" aria-label="${e(t.title)}的对话操作" aria-haspopup="true">${ico("more")}</button></div>`;
}
function renderNav() {
  $("#app").classList.toggle("collapsed", collapsed);
  const grouped = threadsByProject(data.threads);
  const solo = grouped.get("") || [];
  const groups = data.projects.map(project => {
    const open = !closedProjects.has(project.id);
    const threads = grouped.get(project.id) || [];
    return `<div class="project-row"><button class="tree-row" data-act="project-toggle" data-id="${e(project.id)}" aria-expanded="${open}" title="${e(project.path)}">
      ${ico("chevron","chev " + (open ? "open" : ""))}${ico("folder")}<span class="truncate">${e(project.name)}</span></button>
      <button class="icon-btn" data-act="project-chat" data-id="${e(project.id)}" aria-label="在 ${e(project.name)} 新建对话" title="在项目中新建对话">${ico("plus")}</button>
      <button class="icon-btn project-settings" data-act="project-folders" data-id="${e(project.id)}" aria-label="管理 ${e(project.name)} 的文件夹" title="管理项目文件夹">${ico("more")}</button></div>
      ${open ? `<div class="subtree">${threads.map(threadRow).join("") || `<button class="tree-row" data-act="project-chat" data-id="${e(project.id)}">新建项目对话</button>`}</div>` : ""}`;
  }).join("");
  const scroll = $(".sidenav-scroll")?.scrollTop || 0;
  const sidebar = $("#sidebar"), focus = sidebar.contains(document.activeElement) ? document.activeElement.dataset : null;
  const html = `<div class="brand-row">${mark("small")}<span class="wordmark">Relay Desk</span>${iconBtn("collapse","fold","收起侧边栏","push")}</div>
    <nav class="nav" aria-label="工作台操作"><button class="nav-item new-chat" data-act="new">${ico("new")}<span>新建对话</span><kbd>⌘ N</kbd></button>
      ${navItem("search","search","搜索对话","⌘ K")}${navItem("tasks","clock","自动任务")}${navItem("plugins","plugin","插件")}</nav>
    <div class="sidenav-scroll"><div class="section-title">项目${iconBtn("project-add","plus","添加项目")}</div>${groups || `<button class="open-project" data-act="project-add">${ico("folder")}打开项目文件夹</button>`}
      <div class="section-title">独立对话${iconBtn("new","plus","新建独立对话")}</div>
      ${solo.map(threadRow).join("") || '<div class="side-empty">还没有独立对话</div>'}
    </div><nav class="side-foot" aria-label="工作台管理"><div class="side-tools">${navItem("memory","memory","记忆")}${navItem("agents","user","Agent")}${navItem("usage","usage","用量")}</div>
    ${navItem("settings","settings","设置","⌘ ,")}</nav>`;
  if (sidebar.lastHTML === html) return;
  sidebar.lastHTML = html; sidebar.innerHTML = html;
  $(".sidenav-scroll").scrollTop = scroll;
  if (focus?.act) [...sidebar.querySelectorAll("[data-act]")].find(b => b.dataset.act === focus.act && b.dataset.id === focus.id)?.focus({preventScroll:true});
}
function renderHeader() {
  const section = page === "chat" ? projectName(projectId) : "工作台";
  const title = page === "chat" ? (data.threads.find(t=>t.id===threadId)?.title || thread?.title || "新对话") : titles[page];
  $("#bar").innerHTML = `${collapsed ? iconBtn("collapse","fold","展开侧边栏") : ""}<div class="breadcrumbs">
    ${ico(page === "chat" && projectId ? "folder" : "chat")}<span>${e(section)}</span><span class="slash">/</span>
    <strong class="truncate">${e(title)}</strong></div>
    ${page === "chat" && projectId ? `<button class="header-action" data-act="project-folders" data-id="${e(projectId)}">${ico("folder")}${data.projects.find(p => p.id === projectId)?.folders.length || 1} 个文件夹</button>` : ""}
    ${page === "settings" ? `<button class="header-action" data-act="settings-back">${ico("back")}返回${e(titles[settingsReturn] || "对话")}</button>` : ""}`;
}
async function refresh() {
  const revision = ++refreshVersion;
  const snapshot = await call("state");
  if (revision !== refreshVersion) return;
  data = snapshot;
  for (const [key,edit] of pendingPreferences) data.preferences[key] = edit.value;
  document.documentElement.dataset.density = data.preferences.density;
  for (const id of stoppingThreads) if (!data.running.includes(id)) stoppingThreads.delete(id);
  renderNav(); renderHeader();
  if (page !== "chat") {
    const scroll = $(".page-scroll")?.scrollTop || 0;
    renderLibrary(); $(".page-scroll").scrollTop = scroll;
  } else updateComposer();
}
function startDraft(project = "") {
  saveDraft(); navVersion++; closeModal(); hidePop();
  page = "chat"; threadId = ""; projectId = project; thread = null;
  if (project) { closedProjects.delete(project); setPref("closedProjects", [...closedProjects]); }
  restoreDraft(); renderNav(); renderHeader(); renderChat(); $("#prompt").focus();
}
async function openThread(id, submission = null) {
  if (!id) return;
  saveDraft(); const rev = ++navVersion; closeModal(); hidePop();
  let record;
  try { record = await call("thread", {id}); }
  finally {
    if (submission) settleSubmittedDraft(submission,record && rev === navVersion ? id : "");
  }
  if (rev !== navVersion) return;
  const same = page === "chat" && threadId === id && !!$("#messages");
  page = "chat"; threadId = id; thread = record; projectId = record.projectId || "";
  closedProjects.delete(projectId); setPref("closedProjects", [...closedProjects]);
  restoreDraft(); renderNav(); renderHeader();
  const incoming = submission ? new Set(record.messages.slice(-2).map(m => m.id)) : new Set();
  if (same) {
    if (submission) { $("#prompt").value = drafts[id]?.text || ""; adjustInput(); }
    renderMessages(false,null,incoming); updateComposer();
  }
  else renderChat(incoming);
  $("#prompt").focus({preventScroll:true});
}
function changePage(target) {
  saveDraft(); navVersion++; closeModal(); hidePop();
  page = target; renderNav(); renderHeader(); renderLibrary();
}
function composer() {
  const projectPicker = !threadId ? `<button class="context-btn" data-act="choose-project" title="选择新对话的工作目录">
    ${ico(projectId ? "folder" : "chat")}<span class="truncate">${e(projectName(projectId))}</span>${ico("down")}</button>` : "";
  return `<div class="composer"><div class="turn-context"><div id="recipient"></div><div id="skill-tags" class="skill-tags"></div></div>
    <textarea id="prompt" aria-label="消息" rows="2" placeholder="描述任务，输入 @ 选择 Agent，/ 调用技能…"></textarea>
    <div class="composer-bar" id="composer-bar"></div><div id="delivery-issue" role="status"></div></div>
    <div class="composer-meta"><div class="compose-context">${projectPicker}<span id="folder-scope"></span></div><span class="composer-hint"></span></div>`;
}
function renderChat(incoming = new Set()) {
  if (!threadId) {
    $("#surface").innerHTML = `<div class="welcome-scroll"><section class="welcome">
      <h1>${projectId ? `在${e(projectName(projectId))}中开始对话` : "今天想做什么？"}</h1>
      ${composer()}<div class="quick-start" aria-label="常用指令">${starters.map((s,i) => `<button class="starter" data-act="starter" data-id="${i}" title="${e(s.prompt)}"><span class="mini-tile ${s.color}">${ico(s.icon)}</span>${s.name}${ico("corner","trailing")}</button>`).join("")}</div></section></div>`;
  } else {
    $("#surface").innerHTML = `<div class="thread-scroll"><div class="messages" id="messages"></div></div><div class="compose-dock"><button class="jump-latest secondary" data-act="latest" hidden>回到最新 ↓</button><div class="compose-inner">
      ${composer()}</div></div>`;
    $(".thread-scroll").addEventListener("scroll", updateJump, {passive:true});
    renderMessages(true, null, incoming);
  }
  $("#prompt").value = drafts[draftKey()]?.text || "";
  adjustInput(); updateComposer();
}
function messageHTML(m) {
  const user = m.role === "user";
  const meta = user ? "" : [m.agentName && m.agentName !== m.harness ? m.harness : "",readRunSnapshot(m.agentSnapshot)?.model,modeName(m.permission)].filter(Boolean).join(" · ");
  const open = m.activity?.length ? `<details><summary>${e(m.agentName || m.harness)} · ${m.activity.length} 项执行活动</summary><div class="trace">${m.activity.map(e).join("\n")}</div></details>` : "";
  let status = "";
  if (m.status === "running") status = '<div class="status"><i class="dot live"></i> 正在运行…</div>';
  if (m.status === "failed" || m.status === "stopped") status = `<div class="status ${m.status === "failed" ? "error" : ""}">${e(m.error || (m.status === "failed" ? "运行失败" : "已停止"))}</div>`;
  return `<article class="message ${user ? "user" : "assistant"}" data-message="${m.id}"><div class="msg-meta">
    <span class="avatar ${user ? "user" : ""}">${ico(user ? "user" : "terminal")}</span><strong>${e(user ? "你" : m.agentName || m.harness)}</strong>
    <time>${e(shortTime(m.created))}</time>${!user ? `<span class="source truncate" title="${e(meta)}">${e(meta)}</span>` : ""}
    <button class="icon-btn msg-remember" data-act="memory-from-message" data-id="${m.id}" title="保存为记忆" aria-label="保存为记忆">${ico("memory")}</button><button class="icon-btn msg-copy" data-act="copy" data-id="${m.id}" title="复制消息" aria-label="复制消息">${ico("copy")}</button></div>
    ${open}<div class="body">${user ? e(m.body) : markdown(m.body)}</div>
    ${user && m.skills?.length ? `<div class="msg-skills">${m.skills.map(s => "/" + e(s)).join(" · ")}</div>` : ""}${status}</article>`;
}
const seenMessages = new Set();
function updateJump() {
  const scroll = $(".thread-scroll"), button = $(".jump-latest");
  if (scroll && button) button.hidden = atBottom(scroll);
}
function renderMessages(forceScroll = false, only = null, incoming = new Set()) {
  const list = $("#messages"), scroll = $(".thread-scroll");
  if (!list || !thread) return;
  const follow = forceScroll || atBottom(scroll), top = scroll.getBoundingClientRect().top;
  const anchor = !follow && [...list.children].find(el => el.getBoundingClientRect().bottom > top);
  const before = anchor && anchor.getBoundingClientRect().top;
  for (const m of only ? [only] : thread.messages) {
    let article = list.querySelector('[data-message="' + m.id + '"]');
    const fingerprint = JSON.stringify([m.body,m.status,m.error,m.activity]);
    if (article?.lastContent === fingerprint) continue;
    const template = document.createElement("template");
    template.innerHTML = messageHTML(m);
    const next = template.content.firstElementChild;
    if (!article) {
      article = next; list.append(article);
      if (firstAppearance(seenMessages,threadId + "/" + m.id,incoming.has(m.id),matchMedia("(prefers-reduced-motion: reduce)").matches))
        article.classList.add("message-enter");
    } else {
      for (const selector of ["details",".body",".status"]) {
        const current = article.querySelector(selector), replacement = next.querySelector(selector);
        if (current && replacement) {
          if (current.innerHTML !== replacement.innerHTML) current.innerHTML = replacement.innerHTML;
          current.className = replacement.className;
        } else if (current) current.remove();
        else if (replacement && selector === "details") article.querySelector(".body").before(replacement);
        else if (replacement) article.append(replacement);
      }
    }
    article.lastContent = fingerprint;
  }
  if (follow) scroll.scrollTop = scroll.scrollHeight;
  else if (anchor) scroll.scrollTop += anchor.getBoundingClientRect().top - before;
  updateJump();
}
function adjustInput() {
  const area = $("#prompt");
  if (area) { area.style.height = "auto"; area.style.height = Math.min(175,area.scrollHeight + 1) + "px"; }
  updateSendHint();
}
function updateSendHint() {
  const area = $("#prompt");
  if (!area) return;
  const modified = needsCommandToSend(data.preferences?.sendKey,area.value);
  const shortcut = modified ? "⌘ Enter" : "Enter";
  const hint = $(".composer-hint"), button = $('.send-btn[data-act="send"]');
  if (hint) hint.textContent = `${shortcut} 发送 · ${modified ? "Enter" : "Shift + Enter"} 换行`;
  if (button) button.title = `发送 (${shortcut})`;
}
function updateComposer() {
  if (!$("#composer-bar")) return;
  const home = agentById(defaultAgentId), receiver = actualAgent(), h = profile(harnessId);
  $("#recipient").innerHTML = recipientId ? `<button class="skill-tag recipient-tag" data-act="clear-recipient" title="移除本轮派单">本轮接收者 · ${e(receiver?.name || "已停用 Agent")} · ${e(profile(receiver?.harnessId)?.name || "")} ${ico("close")}</button>` : "";
  $("#skill-tags").innerHTML = selectedSkills.map(s => `<button class="skill-tag" data-act="remove-skill" data-id="${e(s.id)}" title="移除 ${e(s.name)}">/${e(s.name)}${ico("close")}</button>`).join("");
  const roots = data.projects.find(p => p.id === projectId)?.folders || [];
  const tool = receivingTool(), adapter = protocol(tool?.adapter);
  const lockedMode = Boolean(recipientId || (home && !home.builtin));
  const activeMode = receiver && !receiver.builtin ? receiver.permission : recipientId ? adapter?.modes[0]?.id : permission;
  const modeTitle = !adapter ? "当前版本不支持此协议" : lockedMode ? "本轮使用接收者的已配置权限" : "切换权限方案";
  let folderHint = "";
  if (roots.length > 1 && !adapter?.multipleFolders) folderHint = `${adapter?.name || "当前工具"} 本轮仅传入主文件夹`;
  else if (roots.length > 1 && adapter?.id === "codex" && activeMode === "read") folderHint = `以只读权限引用 ${roots.length - 1} 个附加目录`;
  $("#folder-scope").textContent = folderHint;
  const issue = deliveryIssue();
  $("#delivery-issue").innerHTML = issue ? `<span>${e(issue.message)}</span> <button class="text-btn" data-act="${issue.action}">${issue.label}</button>` : "";
  const html = `<button class="context-add" data-act="choose-context" title="添加上下文" aria-label="添加上下文" aria-haspopup="true">${ico("plus")}</button>
    ${useMemory ? "" : `<button class="memory-off" data-act="memory-preview" title="查看本轮记忆">${ico("memory")}记忆已关</button>`}
    <button class="chip-btn primary-chip" data-act="choose-harness" title="选择对话默认 Agent" aria-label="选择对话默认 Agent">
    ${ico(harnessIcon(h?.adapter))}<span class="truncate">${e(home?.name || h?.name || "Agent")}</span>${ico("down","down")}</button>
    ${modelButton(tool,activeMode)}
    <button class="chip-btn" data-act="choose-perm" title="${modeTitle}" ${!adapter || lockedMode ? "disabled" : ""}>${ico("shield")}${e(adapter ? modeName(activeMode) : "权限不可用")}${ico("down","down")}</button>
    ${busy() ? `<button class="send-btn stop" data-act="stop" ${stoppingThreads.has(threadId) ? 'disabled aria-label="正在停止" title="正在停止"' : 'aria-label="停止运行" title="停止运行"'}>${ico("stop")}</button>` :
      `<button class="send-btn" data-act="send" aria-label="发送" title="发送" ${sending || issue || !$("#prompt").value.trim() ? "disabled" : ""}>${ico("up")}</button>`}`;
  const bar = $("#composer-bar");
  if (bar.lastHTML !== html) { bar.innerHTML = html; bar.lastHTML = html; }
  const sendButton = bar.querySelector('[data-act="send"]');
  if (sendButton) sendButton.disabled = sending || !!issue || !$("#prompt").value.trim();
  updateSendHint();
}
async function send() {
  const input = $("#prompt"), text = input?.value.trim();
  if (!text || sending || busy() || deliveryIssue()) return;
  saveDraft();
  const revision = navVersion, key = draftKey();
  const submission = {key,draft:drafts[key]};
  const request = {threadId, projectId, defaultAgentId, recipientId, permission, text, useMemory, skills: selectedSkills.map(s => s.id)};
  const tool = receivingTool();
  if (tool && tool.adapter !== "stdio") {
    request.model = selectedModel(tool);
    request.modelProfileId = tool.id;
  }
  sending = true; hidePop(); updateComposer();
  try {
    let id = await call("send", request);
    if (id?.approvalId) {
      const ticket = id;
      const allow = revision === navVersion && await confirmTurn(ticket);
      id = await call("approval.resolve",{id:ticket.approvalId,allow});
      if (!allow) { toast("已取消启动，草稿已保留"); return; }
    }
    if (revision === navVersion && page === "chat") await openThread(id,submission);
    else settleSubmittedDraft(submission);
    await refresh();
  } finally { sending = false; updateComposer(); }
}

function releaseCombo() { combo?.destroy(); combo = null; }
function attachCombo(input, list) {
  releaseCombo();
  combo = new PickerUI.Combobox(input, list, {tabInsertsSuggestions:false, firstOptionSelectionMode:"selected"});
  list.setAttribute("role","listbox");
  combo.start();
}
function resetOptions(list) {
  list.querySelectorAll("button").forEach((button, index) => {
    button.id = list.id + "-option-" + index;
    button.setAttribute("role","option");
    button.tabIndex = -1;
  });
  combo?.resetSelection();
}
function confirmTurn(ticket) {
  const modelHint = modelRoutingHint(ticket.adapter,ticket.mode,ticket.model);
  modal(dialogHead("允许启动本轮任务？") + `<p><strong>${e(ticket.agent)}</strong> · ${e(ticket.harness)} · ${e(modeName(ticket.mode))}</p>
    ${ticket.model ? `<p>指定模型 · ${e(ticket.model)}${modelHint ? " · " + e(modelHint) : ""}</p>` : ""}
    <p class="approval-prompt">${e(ticket.text)}</p><p>工作目录 · ${e(ticket.folder)}</p>${(ticket.folders || []).slice(1).map(path => `<p>附加目录 · ${e(path)}</p>`).join("")}<p>工具 · ${e(ticket.tools ? ticket.tools.join("、") || "无" : "按原生权限方案")}</p>
    ${ticket.skills?.length ? `<p>本轮技能 · ${ticket.skills.map(e).join("、")}</p>` : ""}
    ${ticket.memories?.length ? `<details class="approval-memory"><summary>本轮记忆 · ${ticket.memories.length} 条</summary>${ticket.memories.map(memoryNote).join("")}</details>` : ""}
    <div class="form-actions"><button class="secondary" data-act="close" autofocus>拒绝</button><button class="primary" data-act="approve-once">允许本轮</button></div>`);
  return new Promise(resolve => { consentAnswer = resolve; });
}
function hidePop(restore = false) {
  if (popType) {
    releaseCombo(); stopPosition?.(); stopPosition = null;
    if (popType === "choose-model") popAnchor?.setAttribute("aria-expanded","false");
    if (restore) (popAnchor?.isConnected ? popAnchor : $("#prompt"))?.focus();
    $("#popover").replaceChildren();
  }
  popVersion++; popType = ""; popAnchor = null; $("#popover").hidden = true;
}
function pop(type, anchor, html) {
  popType = type; popAnchor = anchor;
  const box = $("#popover"), version = popVersion;
  box.innerHTML = html; box.hidden = false; box.dataset.positioned = "false"; box.style.maxHeight = "";
  const reposition = async () => {
    if (!anchor.isConnected) { if (version === popVersion) hidePop(); return; }
    const pos = await PickerUI.computePosition(anchor,box,{
      placement:"bottom-start",strategy:"fixed",
      middleware:[PickerUI.offset(5), PickerUI.flip({padding:8}), PickerUI.shift({padding:8}),
        PickerUI.size({padding:8,apply({availableHeight}) {
          if (version === popVersion) box.style.maxHeight = Math.min(365,Math.max(45,availableHeight)) + "px";
        }})]
    });
    if (version === popVersion) { box.style.left = pos.x + "px"; box.style.top = pos.y + "px"; box.dataset.positioned = "true"; }
  };
  stopPosition = PickerUI.autoUpdate(anchor,box,reposition);
  if (!box.querySelector("input") && !["choose-agent-mention","choose-skill"].includes(type))
    (box.querySelector(".chosen") || box.querySelector("button"))?.focus({preventScroll:true});
}
function menuItem(action, id, icon, title, detail = "", chosen = false) {
  return `<button class="menu-item ${chosen ? "chosen" : ""}" data-act="${action}" data-id="${e(id)}">${ico(icon)}
    <span class="item-main"><strong>${e(title)}</strong>${detail ? `<small>${e(detail)}</small>` : ""}</span>${chosen ? ico("check") : ""}</button>`;
}
function pick(type, anchor) {
  if (popType === type) { hidePop(); return; }
  hidePop();
  const h = profile(harnessId);
  if (type === "choose-context") pop(type,anchor,[
    ["choose-recipient","user","指定本轮 Agent","@"],["choose-skill","skill","选择技能","/"],["memory-preview","memory","本轮记忆",""]
  ].map(([action,icon,title,key])=>`<button class="menu-item" data-act="${action}">${ico(icon)}<span class="item-main">${title}</span>${key ? `<kbd>${key}</kbd>` : ""}</button>`).join(""));
  if (type === "choose-harness") pop(type, anchor, data.harnesses.map(p => menuItem("use-harness",p.id,harnessIcon(p.adapter),p.name,
    p.available ? p.model || protocol(p.adapter).name : toolStatus(p),"base:" + p.id === defaultAgentId)).join("") +
    data.agents.filter(a => !a.builtin && a.enabled).map(a => menuItem("use-agent",a.id,"user",a.name,profile(a.harnessId).name + " · " + a.remit,a.id === defaultAgentId)).join("") + '<hr class="menu-divider">' +
    menuItem("tool-settings","","settings","配置编程工具"));
  if (type === "choose-perm") {
    pop(type, anchor, protocol(h.adapter).modes.map(mode => menuItem("use-perm",mode.id,"shield",mode.name,mode.detail,permission === mode.id)).join(""));
  }
  if (type === "choose-project") pop(type, anchor, menuItem("project-chat","","chat","独立对话","",!projectId) +
    data.projects.map(p => menuItem("project-chat",p.id,"folder",p.name,p.path,p.id === projectId)).join("") +
    '<hr class="menu-divider">' + menuItem("project-add","","plus","打开项目文件夹"));
}
async function chooseSkills(anchor, query = "", slash = false) {
  hidePop(); const version = popVersion;
  const skills = await call("skills", {projectId});
  if (version !== popVersion || page !== "chat" || !anchor.isConnected) return;
  skillList = skills; skillFromInput = slash;
  pop("choose-skill", anchor, `<input class="filter" id="skill-filter" aria-label="筛选 Skill" placeholder="搜索 Skill…" value="${e(query)}"><div id="skill-options"></div>`);
  drawSkills(query);
  attachCombo(slash ? $("#prompt") : $("#skill-filter"), $("#skill-options"));
  resetOptions($("#skill-options"));
  if (!slash) $("#skill-filter").focus();
}
function drawRecipients(query, inline) {
  const rows = matchingRecipients(data.agents,data.harnesses,query);
  $("#agent-options").innerHTML = rows.map(a => menuItem(inline ? "mention-agent" : "assign-agent",a.id,"user",a.name,profile(a.harnessId)?.name,a.id===recipientId)).join("") || '<div class="no-results">没有匹配的 Agent</div>';
  resetOptions($("#agent-options"));
}
function chooseRecipient() {
  const anchor = $('[data-act="choose-context"]');
  hidePop(); pop("choose-recipient",anchor,'<input class="filter" id="agent-filter" aria-label="搜索本轮接收者" placeholder="搜索 Agent…"><div id="agent-options"></div>');
  attachCombo($("#agent-filter"),$("#agent-options")); drawRecipients("",false); $("#agent-filter").focus();
}
function drawSkills(query) {
  const term = query.toLocaleLowerCase();
  const options = skillList.filter(s => (s.name + " " + s.detail + " " + s.source).toLocaleLowerCase().includes(term));
  $("#skill-options").innerHTML = options.map(s => menuItem("use-skill",s.id,"skill",s.name,
    s.source + (s.detail ? " · " + s.detail : ""),selectedSkills.some(p => p.id === s.id))).join("") || '<div class="no-results">没有匹配的 Skill</div>';
  resetOptions($("#skill-options"));
}
function modal(html, wide = false) {
  if (consentAnswer) closeModal();
  hidePop();
  const dialog = $("#overlay");
  if (!dialog.open) modalReturn = document.activeElement;
  releaseCombo();
  dialog.innerHTML = `<section class="dialog ${wide ? "wide" : ""}">${html}</section>`;
  if (!dialog.open) dialog.showModal();
  (dialog.querySelector("[autofocus]") || dialog.querySelector("input") || dialog.querySelector("button"))?.focus();
}
function closeModal(approved = false) {
  searchVersion++;
  const dialog = $("#overlay");
  if (dialog.open) {
    releaseCombo(); dialog.close(); dialog.replaceChildren();
    if (modalReturn?.isConnected) modalReturn.focus();
    modalReturn = null;
    if (consentAnswer) { const answer = consentAnswer; consentAnswer = null; answer(approved === true); }
  }
}
$("#overlay").addEventListener("cancel", event => { event.preventDefault(); closeModal(); });
function highlight(value, query) {
  const text = String(value || ""), at = text.toLocaleLowerCase().indexOf(query.toLocaleLowerCase());
  if (!query || at < 0) return e(text);
  return e(text.slice(0,at)) + "<mark>" + e(text.slice(at,at+query.length)) + "</mark>" + e(text.slice(at+query.length));
}
function searchDialog() {
  modal(`<div class="find-box">${ico("search")}<input id="find" placeholder="搜索标题或消息内容…" aria-label="搜索对话" autofocus>
    ${iconBtn("close","close","关闭搜索")}</div><div class="search-hint" id="dialog-title">最近对话</div><div class="results" id="results"></div>`, true);
  attachCombo($("#find"), $("#results")); void searchFor("").catch(report);
}
async function searchFor(query) {
  const revision = ++searchVersion;
  $("#results").replaceChildren(); combo?.resetSelection();
  $("#results").setAttribute("aria-busy","true");
  const rows = await call("search", {query});
  if (revision !== searchVersion || !$("#results")) return;
  $("#results").removeAttribute("aria-busy");
  $("#dialog-title").textContent = query ? "匹配的对话" : "最近对话";
  $("#results").innerHTML = rows.map((row,i) => `<button class="result" data-act="thread" data-id="${e(row.id)}">${ico("chat")}
    <span class="result-main"><strong>${highlight(row.title,query)}</strong><small>${highlight(row.snippet,query)}</small></span><span class="source">${e(row.projectName || "独立对话")}</span></button>`).join("") ||
    `<div class="no-results">${query ? "没有匹配的对话" : "还没有会话记录"}</div>`;
  resetOptions($("#results"));
}
async function addProject() {
  const id = await call("project.add");
  if (id) { await refresh(); startDraft(id); }
}
async function act(action, id, element) {
  if (action !== "thread-menu" && !action.startsWith("choose-") && !action.startsWith("use-")) hidePop(popType==="choose-context");
  switch (action) {
    case "new": startDraft(); break;
    case "project-chat": startDraft(id); break;
    case "project-add": await addProject(); break;
    case "project-folders": showProjectFolders(id); break;
    case "folder-primary": case "folder-detach": case "folder-attach": await editProjectFolder(action,id); break;
    case "project-toggle":
      if (closedProjects.has(id)) closedProjects.delete(id); else closedProjects.add(id);
      setPref("closedProjects", [...closedProjects]); renderNav(); break;
    case "thread": await openThread(id); break;
    case "thread-menu": {
      if (popType === action && popAnchor === element) { hidePop(true); break; }
      const row = data.threads.find(t=>t.id===id);
      if (!row) break;
      hidePop(); pop(action,element,
        menuItem(row.pinned ? "thread-unpin" : "thread-pin",id,"pin",row.pinned ? "取消置顶" : "置顶对话")+
        menuItem("thread-rename",id,"new","重命名"));
      break;
    }
    case "thread-pin": case "thread-unpin": {
      const rev = navVersion;
      await call("thread.pin",{id,pinned:action==="thread-pin"}); await refresh();
      if (navVersion===rev) $$('[data-act="thread-menu"]').find(b=>b.dataset.id===id)?.focus({preventScroll:true});
      break;
    }
    case "thread-rename": {
      const row = data.threads.find(t=>t.id===id);
      if (!row) break;
      modal(dialogHead("重命名对话")+`<form class="form-grid" data-kind="thread-title" data-id="${e(id)}">
        ${field("title","对话名称",`<input name="title" value="${e(row.title)}" required autofocus>`,true)}${buttons}</form>`);
      modalReturn = $$('[data-act="thread-menu"]').find(b=>b.dataset.id===id);
      $('#overlay input[name="title"]').select();
      break;
    }
    case "collapse": collapsed = !collapsed; setPref("collapsed", collapsed); renderNav(); renderHeader(); break;
    case "settings": case "tool-settings": openSettings(action === "tool-settings" ? "tools" : settingsSection); break;
    case "settings-section": selectSettingsSection(id); break;
    case "settings-back":
      if (settingsReturn !== "chat") changePage(settingsReturn);
      else if (threadId) await openThread(threadId);
      else startDraft(projectId);
      break;
    case "memory": case "usage": case "agents": case "tasks": case "plugins": changePage(action); break;
    case "search": searchDialog(); break;
    case "memory-preview": case "memory-use": case "memory-new": case "memory-edit": case "memory-from-message": case "memory-filter":
    case "memory-toggle": case "memory-delete": case "memory-confirm-delete": await memoryAction(action,id); break;
    case "close": closeModal(); break;
    case "choose-context": case "choose-harness": case "choose-perm": case "choose-project": pick(action,element); break;
    case "choose-model": await chooseModel(element); break;
    case "use-model": {
      const tool = receivingTool();
      if (popType !== "choose-model" || !popAnchor?.isConnected || popAnchor.dataset.toolId !== tool?.id) { hidePop(); break; }
      modelOverrides = {...modelOverrides,[tool.id]:id};
      if (!id) delete modelOverrides[tool.id];
      hidePop(); updateComposer(); saveDraft(); $("#prompt")?.focus(); break;
    }
    case "choose-recipient": chooseRecipient(); break;
    case "choose-skill":
      await chooseSkills($('[data-act="choose-context"]'));
      break;
    case "approve-once": closeModal(true); break;
    case "clear-recipient": recipientId = ""; saveDraft(); updateComposer(); $("#prompt").focus(); break;
    case "assign-agent": case "mention-agent": {
      const input = $("#prompt");
      if (action === "mention-agent") {
        const cut = inlineTrigger(input.value,input.selectionStart);
        if (!cut || cut.kind !== "@") break;
        input.setRangeText("",cut.start,input.selectionStart,"end");
      }
      recipientId = id;
      hidePop(); updateComposer(); adjustInput(); saveDraft(); input.focus(); break;
    }
    case "use-agent":
      defaultAgentId = id; harnessId = agentById(id).harnessId; permission = agentById(id).permission;
      hidePop(); updateComposer(); saveDraft(); $("#prompt").focus(); break;
    case "use-harness":
      defaultAgentId = "base:" + id; harnessId = id; setPref("harness", id); normalizePermission(); hidePop(); updateComposer(); saveDraft(); $("#prompt")?.focus(); break;
    case "use-perm": permission = id; hidePop(); updateComposer(); saveDraft(); $("#prompt")?.focus(); break;
    case "use-skill": {
      const s = skillList.find(s => s.id === id);
      if (!s) break;
      if (selectedSkills.some(s => s.id === id)) selectedSkills = selectedSkills.filter(s => s.id !== id);
      else selectedSkills = [...selectedSkills, {id: s.id, name: s.name}];
      const input = $("#prompt");
      const token = inlineTrigger(input.value,input.selectionStart);
      if (skillFromInput && token?.kind === "/") input.setRangeText("",token.start,input.selectionStart,"end");
      hidePop(); updateComposer(); adjustInput(); saveDraft(); input.focus(); break;
    }
    case "remove-skill": selectedSkills = selectedSkills.filter(s => s.id !== id); updateComposer(); saveDraft(); break;
    case "starter": {
      const input = $("#prompt"); input.value = starters[Number(id)].prompt; input.focus();
      input.setSelectionRange(input.value.length,input.value.length); adjustInput(); updateComposer(); saveDraft(); break;
    }
    case "latest": $(".thread-scroll").scrollTop = $(".thread-scroll").scrollHeight; updateJump(); break;
    case "send": await send(); break;
    case "stop": {
      const id = threadId; stoppingThreads.add(id); updateComposer();
      try { await call("stop",{id}); } catch (error) { stoppingThreads.delete(id); updateComposer(); throw error; }
      break;
    }
    case "copy": {
      const message = thread?.messages.find(m => String(m.id) === id);
      if (message && await call("copy", {text: message.body})) toast("已复制");
      break;
    }
    case "open-link": await call("link.open", {url: element.dataset.url}); break;
    default: await libraryAction(action,id);
  }
}
document.addEventListener("click", event => {
  if (event.target === $("#overlay")) { closeModal(); return; }
  const button = event.target.closest("[data-act]");
  if (button) {
    event.preventDefault();
    void act(button.dataset.act,button.dataset.id || "",button).catch(report);
  } else if (!event.target.closest("#popover") && event.target !== $("#prompt")) hidePop();
});
document.addEventListener("input", event => {
  const input = event.target;
  if (input.id === "find") void searchFor(input.value).catch(report);
  if (input.id === "skill-filter") drawSkills(input.value);
  if (input.id === "agent-filter") drawRecipients(input.value,false);
  if (input.id !== "prompt") return;
  adjustInput(); saveDraft();
  const sendButton = $('.send-btn[data-act="send"]');
  if (sendButton) sendButton.disabled = sending || !!deliveryIssue() || !input.value.trim();
  if (event.isComposing || composing) return;
  const token = inlineTrigger(input.value,input.selectionStart);
  if (token?.kind === "@") {
    if (popType !== "choose-agent-mention") {
      hidePop(); pop("choose-agent-mention",input,'<div id="agent-options" aria-label="本轮接收者"></div>');
      attachCombo(input,$("#agent-options"));
    }
    drawRecipients(token.query,true);
  } else if (token?.kind === "/") {
    if (popType === "choose-skill") { $("#skill-filter").value = token.query; drawSkills(token.query); }
    else void chooseSkills(input,token.query,true).catch(report);
  } else hidePop();
});
document.addEventListener("submit", event => {
  event.preventDefault();
  if (event.target.matches("[data-kind]")) void submitForm(event.target).catch(report);
});
document.addEventListener("change", event => {
  if (event.target.dataset.pref) { void savePreference(event.target).catch(report); return; }
  if (event.target.closest('[data-kind="agent"]') && ["harnessId","permission"].includes(event.target.name)) { updateAgentFields(event.target.name === "harnessId"); return; }
  if (event.target.name === "adapter") updateHarnessFields();
  if (event.target.closest('[data-kind="task"]') && ["harnessId","cadence"].includes(event.target.name)) updateTaskFields();
});
document.addEventListener("keydown", event => {
  if (event.defaultPrevented || event.isComposing || event.keyCode === 229 || composing) return;
  if (event.key === "Escape") { event.preventDefault(); if (popType) hidePop(true); else closeModal(); return; }
  if ((event.metaKey || event.ctrlKey) && ["k","n",","].includes(event.key.toLowerCase())) {
    event.preventDefault();
    const action = {k: "search", n: "new", ",": "settings"}[event.key.toLowerCase()];
    void act(action,"",null).catch(report); return;
  }
  if (popType && !combo && ["ArrowUp","ArrowDown","Home","End"].includes(event.key)) {
    const items = $$("#popover button:not(:disabled)");
    const next = menuIndex(items.indexOf(document.activeElement),items.length,event.key);
    items[next]?.focus({preventScroll:true}); items[next]?.scrollIntoView({block:"nearest"}); event.preventDefault(); return;
  }
  if (combo && event.key === "Enter" && !event.shiftKey) { event.preventDefault(); return; }
  if (event.target.id === "prompt" && sendsPrompt(event,data.preferences?.sendKey,event.target.value)) {
    event.preventDefault();
    if (!inlineTrigger(event.target.value,event.target.selectionStart)) void send().catch(report);
  }
});
let composing = false;
document.addEventListener("compositionstart", () => { composing = true; });
document.addEventListener("compositionend", () => { composing = false; });
document.addEventListener("keydown", event => {
  if (composing || event.isComposing || event.keyCode === 229) event.stopPropagation();
}, true);
window.relayEvent = async (kind, payload) => {
  try {
    if (kind === "command") { await act(payload.name === "project" ? "project-add" : payload.name,"",null); return; }
    if (kind === "notice") { toast(payload.message); return; }
    if (kind === "state") { await refresh(); return; }
    if (kind === "progress" && page === "chat" && payload.threadId === threadId && thread) {
      const message = thread.messages.find(m => m.id === payload.id);
      if (message) { Object.assign(message, {body: payload.body, activity: payload.activity}); renderMessages(false,message); }
    }
    if (kind === "finished") {
      await refresh();
      if (page === "chat" && threadId === payload.threadId) {
        const revision = navVersion;
        const record = await call("thread", {id: threadId});
        if (revision === navVersion && page === "chat" && threadId === record.id) { thread = record; renderMessages(); updateComposer(); }
      }
    }
  } catch (err) { report(err); }
};
async function init() {
  await refresh();
  startDraft();
}
void init().catch(err => { $("#surface").textContent = "工作台加载失败：" + (err.message || err); });
