"use strict";

function pageHeader(title, detail, action, label) {
  return `<div class="page-title"><div><h1>${e(title)}</h1><p>${e(detail)}</p></div>
    <button class="primary push" data-act="${action}">${ico("plus")}${e(label)}</button></div>`;
}
function renderLibrary() {
  if (page === "memory") { renderMemories(); return; }
  if (page === "usage") { renderUsage(); return; }
  if (page === "agents") { renderAgents(); return; }
  let title, content;
  if (page === "settings") {
    title = pageHeader("编程工具设置", "选择本机的 CLI，并为不同模型保存独立配置。", "harness-new", "添加编程工具");
    content = `<div class="tool-list">${toolProfiles(data.harnesses).map(h => `<article class="card tool-row">
      <span class="card-icon ${e(h.adapter)}">${ico(harnessIcon(h.adapter))}</span>
      <div class="card-text"><h3>${e(h.name)}</h3><p class="mono" title="${e(h.executable)}">${e(h.executable)}${h.model ? " · " + e(h.model) : ""}</p></div>
      <span class="tool-state"><i class="dot ${h.available ? "" : "off"}"></i>${toolStatus(h)}</span>
      <button class="secondary" data-act="harness-edit" data-id="${e(h.id)}" aria-label="编辑 ${e(h.name)}" ${h.supported === false ? "disabled" : ""}>编辑</button></article>`).join("")}</div>`;
  } else if (page === "plugins") {
    title = pageHeader("插件", "从本地目录导入 Skill 插件包，在对话输入框中调用。", "plugin-import", "导入插件");
    content = data.plugins.map(p => `<article class="card"><div class="card-row">
      <span class="card-icon">${ico("plugin")}</span><div class="card-text"><h3>${e(p.name)}</h3><p>${e(p.detail || p.path)}</p></div>
      ${switchBtn("plugin-toggle", p.id, p.enabled, (p.enabled ? "停用 " : "启用 ") + p.name)}</div>
      <div class="card-foot"><span>${p.id === "developer-kit" ? "随应用提供" : "本地插件"}</span>
      <button class="text-btn push" data-act="plugin-skills" data-id="${e(p.id)}">${p.count} 个 Skills ${ico("chevron")}</button></div></article>`).join("");
  } else {
    title = pageHeader("自动任务", "按本机时间运行。应用关闭期间错过的任务会在下次打开时补跑一次。", "task-new", "新建任务");
    content = data.tasks.map(taskCard).join("") || `<div class="empty-panel"><div class="card-icon">${ico("clock")}</div><h3>还没有自动任务</h3>
      <p>为重复工作设定时间，每次执行都会生成一段独立的会话记录。</p></div>`;
  }
  $("#surface").innerHTML = `<div class="page-scroll"><section class="page">${title}<div class="card-list">${content}</div></section></div>`;
}
function taskCard(t) {
  const cadence = {hourly: "每小时 " + t.clock.slice(3) + " 分", daily: "每天 " + t.clock, weekdays: "工作日 " + t.clock};
  const running = data.running.includes(t.lastThreadId);
  return `<article class="card"><div class="card-row"><span class="card-icon">${ico("clock")}</span>
    <div class="card-text"><h3>${e(t.name)}</h3><p>${e(cadence[t.cadence])} · ${e(projectName(t.projectId))} · ${e(profile(t.harnessId)?.name)}</p></div>
    ${switchBtn("task-toggle", t.id, t.enabled, (t.enabled ? "暂停 " : "启用 ") + t.name)}</div>
    <p>${e(t.prompt)}</p>${t.lastError ? `<p class="status error">${e(t.lastError)}</p>` : ""}
    <div class="card-foot"><span>${t.enabled ? "下次 " + e(dateTime(t.nextAt)) : "已暂停"}</span>
      <button class="text-btn push" data-act="task-run" data-id="${e(t.id)}" ${running ? "disabled" : ""}>${ico("play")}${running ? "运行中" : "立即运行"}</button>
      ${t.lastThreadId ? `<button class="text-btn" data-act="thread" data-id="${e(t.lastThreadId)}">上次记录</button>` : ""}
      <button class="text-btn" data-act="task-edit" data-id="${e(t.id)}">编辑</button>
      <button class="icon-btn" title="删除任务" aria-label="删除任务" data-act="task-delete" data-id="${e(t.id)}">${ico("trash")}</button>
    </div></article>`;
}
const field = (name, label, html, wide = false) => `<label class="field ${wide ? "full" : ""}" id="field-${name}"><span>${e(label)}</span>${html}</label>`;
const buttons = `<div class="form-actions"><button type="button" class="secondary" data-act="close">取消</button><button type="submit" class="primary">保存</button></div>`;
function dialogHead(title) {
  return `<div class="dialog-head"><h2 id="dialog-title">${e(title)}</h2>${iconBtn("close","close","关闭","push")}</div>`;
}
function showHarness(id) {
  const h = profile(id) || {name: "", executable: "", adapter: "codex", model: "", arguments: []};
  modal(dialogHead(id ? "编辑编程工具" : "添加编程工具") + `<form class="form-grid" data-kind="harness" data-id="${e(id)}">
    ${field("name","名称",`<input name="name" value="${e(h.name)}" placeholder="例如：本地 Codex" required autofocus>`)}
    ${field("adapter","适配协议",`<select name="adapter" ${id ? "disabled" : ""}>${data.adapters.map(a => option(a.id,a.name,h.adapter)).join("")}</select>`)}
    ${field("executable","可执行文件",`<input name="executable" value="${e(h.executable)}" placeholder="命令名称或绝对路径" required>`,true)}
    ${field("model","模型",`<input name="model" value="${e(h.model)}" placeholder="留空使用 CLI 默认模型">`,true)}
    ${field("arguments","启动参数，每行一个",`<textarea name="arguments" spellcheck="false">${e(h.arguments.join("\n"))}</textarea>`,true)}
    <p class="form-help" id="harness-help"></p>${buttons}</form>`);
  updateHarnessFields();
}
function updateHarnessFields() {
  const raw = $('select[name="adapter"]').value === "stdio";
  $("#field-model").hidden = raw;
  $("#field-arguments").hidden = !raw;
  $("#harness-help").textContent = raw
    ? "指令通过 stdin 传入，stdout 作为回复。此协议的权限由所配置的命令管理。"
    : "沿用此 CLI 的本机登录。请先在终端完成登录，再在这里开始对话。";
}
function showTask(id) {
  const t = data.tasks.find(t => t.id === id) || {name: "", prompt: "", projectId: "", harnessId: preferredHarness(),
    cadence: "daily", clock: "09:00", permission: "read"};
  modal(dialogHead(id ? "编辑自动任务" : "新建自动任务") + `<form class="form-grid" data-kind="task" data-id="${e(id)}">
    ${field("name","任务名称",`<input name="name" value="${e(t.name)}" required autofocus placeholder="例如：每日项目进展">`,true)}
    ${field("prompt","任务指令",`<textarea name="prompt" required placeholder="到点后要交给编程工具做什么？">${e(t.prompt)}</textarea>`,true)}
    ${field("projectId","工作目录",`<select name="projectId">${option("","独立对话",t.projectId || "")}${data.projects.map(p => option(p.id,p.name,t.projectId)).join("")}</select>`)}
    ${field("harnessId","编程工具",`<select name="harnessId">${data.harnesses.map(h => option(h.id,h.name,t.harnessId)).join("")}</select>`)}
    ${field("cadence","频率",`<select name="cadence">${[["daily","每天"],["weekdays","周一至周五"],["hourly","每小时"]].map(([k,v]) => option(k,v,t.cadence)).join("")}</select>`)}
    ${field("clock","本机时间",`<input type="time" name="clock" value="${e(t.clock)}" required>`)}
    ${field("permission","执行权限",'<select name="permission"></select>',true)}
    <p class="form-help" id="schedule-help"></p>${buttons}</form>`, true);
  updateTaskFields(t.permission);
}
function updateTaskFields(selected) {
  const h = profile($('select[name="harnessId"]').value);
  const picker = $('select[name="permission"]');
  const options = protocol(h.adapter)?.modes || [];
  const value = selected || picker.value;
  picker.innerHTML = options.map(mode => option(mode.id,mode.name,value)).join("");
  picker.form.querySelector('[type="submit"]').disabled = !options.length;
  $("#schedule-help").textContent = !options.length ? "当前版本不支持此协议，请更换编程工具。" : $('select[name="cadence"]').value === "hourly" ? "每小时按时间中的分钟数执行。" : "";
}
async function submitForm(form) {
  if (form.dataset.kind === "memory") { await submitMemory(form); return; }
  if (form.dataset.kind === "appointment") { await draftAppointment(form); return; }
  const value = Object.fromEntries(new FormData(form));
  if (form.dataset.kind === "agent") value.tools = form.querySelector(".tool-choices") ? [...form.querySelectorAll("[name=tool]:checked")].map(input => input.value) : null;
  value.id = form.dataset.id;
  if (form.dataset.kind === "harness") {
    value.adapter = form.elements.adapter.value;
    value.arguments = value.arguments ? value.arguments.split(/\r?\n/).filter(arg => arg.length) : [];
  }
  const save = form.querySelector('[type="submit"]');
  save.disabled = true;
  try {
    await call(form.dataset.kind + ".save", value);
    if (form.isConnected) closeModal();
    await refresh(); toast("已保存");
  } finally { save.disabled = false; }
}
async function libraryAction(action, id) {
  switch (action) {
    case "usage-detail": await showRun(id); break;
    case "usage-page": usageOffset = Math.max(0,usageOffset + Number(id)); await loadUsage(); break;
    case "usage-thread": {
      const message = $("#overlay [data-message-id]")?.dataset.messageId;
      await openThread(id);
      if (threadId === id) $(`[data-message="${message}"]`)?.scrollIntoView({block:"center"});
      break;
    }
    case "agent-new": showAppointment(); break;
    case "agent-edit": showAgentForm(data.agents.find(a => a.id === id)); break;
    case "agent-toggle": await call("agent.toggle",{id,enabled:!data.agents.find(a => a.id === id).enabled}); await refresh(); break;
    case "harness-new": case "harness-edit": showHarness(id); break;
    case "task-new": case "task-edit": showTask(id); break;
    case "task-run": await openThread(await call("task.run", {id})); await refresh(); break;
    case "task-toggle": case "plugin-toggle": {
      const task = action === "task-toggle";
      const item = (task ? data.tasks : data.plugins).find(item => item.id === id);
      await call(task ? "task.toggle" : "plugin.toggle", {id, enabled: !item.enabled});
      await refresh(); break;
    }
    case "plugin-import":
      if (await call("plugin.import")) { await refresh(); toast("插件已导入"); }
      break;
    case "plugin-skills": {
      const p = data.plugins.find(p => p.id === id);
      const skills = await call("plugin.skills", {id});
      modal(dialogHead(p.name) + (skills.map(s => `<div class="menu-item">${ico("skill")}<span class="item-main"><strong>${e(s.name)}</strong><small>${e(s.detail)}</small></span></div>`).join("") || '<p class="no-results">插件目录中没有可用的 Skills。</p>'));
      break;
    }
    case "task-delete": {
      const task = data.tasks.find(t => t.id === id);
      modal(dialogHead("删除自动任务") + `<p>删除「${e(task.name)}」的日程？已生成的会话会保留。</p><div class="form-actions">
        <button class="secondary" data-act="close">取消</button><button class="primary" data-act="task-confirm-delete" data-id="${e(id)}">删除日程</button></div>`);
      break;
    }
    case "task-confirm-delete": await call("task.delete", {id}); closeModal(); await refresh(); break;
  }
}
