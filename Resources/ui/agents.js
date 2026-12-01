"use strict";

function renderAgents() {
  const card = a => {
    const h = profile(a.harnessId);
    return `<article class="card"><div class="card-row"><span class="card-icon">${ico(a.builtin ? harnessIcon(h.adapter) : "user")}</span>
      <div class="card-text"><h3>${e(a.name)}</h3><p>${a.builtin ? "基础 Agent · 无角色" : e(a.remit)}</p></div>
      ${a.builtin ? "" : switchBtn("agent-toggle",a.id,a.enabled,(a.enabled ? "停用 " : "启用 ") + a.name)}</div>
      <div class="card-foot"><span>${e(h.name)} · ${!h.available ? toolStatus(h) : a.builtin ? "随对话权限运行" : a.approval === "confirm" ? "每轮先确认" : "直接运行"}</span>
      ${a.builtin ? "" : `<button class="text-btn push" data-act="agent-edit" data-id="${e(a.id)}">编辑</button>`}</div></article>`;
  };
  const group = (title, list) => list.length ? `<section class="agent-group"><h2>${title}</h2><div class="card-list">${list.map(card).join("")}</div></section>` : "";
  $("#surface").innerHTML = `<div class="page-scroll"><section class="page">${pageHeader("Agent","选择无角色的基础 Agent，或为具体岗位任命执行者。","agent-new","任命 Agent")}${group("已任命",data.agents.filter(a => !a.builtin))}${group("基础 Agent",data.agents.filter(a => a.builtin))}</section></div>`;
}
function harnessOptions(id) { return data.harnesses.map(h => option(h.id,h.name,id)).join(""); }
function showAppointment() {
  modal(dialogHead("任命 Agent") + `<form data-kind="appointment" class="form-grid">
    ${field("description","描述岗位",'<textarea name="description" required autofocus placeholder="负责后端 API 设计与数据库迁移的后端开发"></textarea>',true)}
    ${field("harnessId","使用编程工具",`<select name="harnessId">${harnessOptions(preferredHarness())}</select>`,true)}
    <div class="form-actions"><button type="button" class="secondary" data-act="close">取消</button><button type="submit" class="primary">生成任命草案</button></div></form>`);
}
async function draftAppointment(form) {
  const draft = await call("agent.draft",Object.fromEntries(new FormData(form)));
  if (form.isConnected) showAgentForm(draft);
}
function showAgentForm(a) {
  modal(dialogHead(a.id ? "编辑 Agent" : "确认任命草案") + `<form data-kind="agent" data-id="${e(a.id || "")}" class="form-grid">
    ${field("name","名称",`<input name="name" value="${e(a.name)}" required autofocus>`,true)}
    ${field("remit","岗位职责",`<textarea name="remit" required>${e(a.remit)}</textarea>`,true)}
    ${field("boundary","工作边界",`<textarea name="boundary">${e(a.boundary)}</textarea>`,true)}
    ${field("harnessId","编程工具",`<select name="harnessId">${harnessOptions(a.harnessId)}</select>`)}
    ${field("permission","原生权限方案",'<select name="permission"></select>')}
    <div id="agent-tools" class="field full"></div>
    ${field("approval","启动审批",`<select name="approval">${option("confirm","每轮启动前确认",a.approval)}${option("direct","按已配置的权限直接运行",a.approval)}</select>`,true)}${buttons}</form>`, true);
  updateAgentFields(true,a.permission,a.tools);
}
function updateAgentFields(changeHarness, initialMode, initialTools) {
  const form = $('form[data-kind="agent"]'), adapter = protocol(profile(form.elements.harnessId.value).adapter);
  const mode = form.elements.permission;
  form.querySelector('[type="submit"]').disabled = !adapter;
  if (!adapter) {
    mode.replaceChildren();
    $("#agent-tools").textContent = "当前版本不支持此协议，请更换编程工具。";
    return;
  }
  if (changeHarness) mode.innerHTML = adapter.modes.map(m => option(m.id,m.name,initialMode || adapter.modes[0].id)).join("");
  const previousTools = !changeHarness && $("#agent-tools .tool-choices") ?
    [...form.querySelectorAll("[name=tool]:checked")].map(input => input.value) : null;
  const choices = adapter.toolOptions[mode.value];
  $("#agent-tools").innerHTML = choices ? `<span>允许的工具</span><div class="tool-choices">${choices.map(t =>
    `<label><input name="tool" type="checkbox" value="${e(t)}" ${(initialTools || previousTools || choices).includes(t) ? "checked" : ""}> ${e(t)}</label>`).join("")}</div>` :
    `<span>工具范围</span><p class="form-help">${e(adapter.modes.find(m => m.id === mode.value).detail)}。此协议仅支持所选模式。</p>`;
}
