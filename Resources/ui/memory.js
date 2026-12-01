"use strict";

const memoryScopes = {personal:"个人", project:"项目", thread:"对话"};
let memoryFilter = "all", memoryRows = [];

function memoryNote(row) {
  const owner = row.ownerName ? " · " + row.ownerName : "";
  return `<div class="memory-note"><small>${e(memoryScopes[row.scope] + owner)}</small><p>${e(row.body)}</p></div>`;
}

function renderMemories() {
  const missingOwner = memoryFilter === "project" && !data.projects.length ? "先添加一个项目，即可保存项目记忆。" :
    memoryFilter === "thread" && !data.threads.length ? "先发送一条消息创建对话，即可保存对话记忆。" : "";
  $("#surface").innerHTML = `<div class="page-scroll"><section class="page">
    ${pageHeader("记忆","保存个人偏好、项目约定和对话要点，可随时编辑或暂停。","memory-new","新增记忆")}
    <div class="memory-filters" role="group" aria-label="记忆范围">${Object.entries({all:"全部",...memoryScopes}).map(([key,label]) =>
      `<button data-act="memory-filter" data-id="${key}" aria-pressed="${key === memoryFilter}">${label}</button>`).join("")}</div>
    <div id="memory-list" aria-live="polite"></div></section></div>`;
  if (missingOwner) $('[data-act="memory-new"]').disabled = true;
  const list = $("#memory-list");
  call("memory.list").then(rows => {
    if (!list.isConnected) return;
    memoryRows = rows;
    const selected = rows.filter(r => memoryFilter === "all" || memoryFilter === r.scope);
    list.innerHTML = selected.map(r => `<article class="memory-row ${r.enabled ? "" : "paused"}">
      ${memoryNote(r)}<div class="memory-actions">${switchBtn("memory-toggle",r.id,r.enabled,(r.enabled ? "暂停记忆 · " : "启用记忆 · ") + r.body.slice(0,24))}
      <button class="text-btn" data-act="memory-edit" data-id="${e(r.id)}">编辑</button>
      <button class="icon-btn" data-act="memory-delete" data-id="${e(r.id)}" title="删除记忆" aria-label="删除记忆">${ico("trash")}</button></div></article>`).join("") ||
      `<div class="empty-panel">${ico("memory")}<h3>还没有${memoryFilter === "all" ? "" : memoryScopes[memoryFilter]}记忆</h3>
      <p>${e(missingOwner || "点「新增记忆」，也可以从对话中的一条消息保存。")}</p></div>`;
  }).catch(report);
}

async function showMemoryPreview() {
  modal(dialogHead("本轮记忆") + `<div class="memory-use"><strong>本轮带入记忆</strong>${switchBtn("memory-use","",useMemory,"本轮带入记忆")}</div>
    <div id="memory-preview" aria-live="polite"></div><div class="form-actions"><button class="text-btn" data-act="memory">管理记忆</button>
    <button class="secondary" data-act="memory-new">${ico("plus")}新增记忆</button><button class="primary" data-act="close">完成</button></div>`,true);
  const list = $("#memory-preview");
  const result = await call("memory.preview",{threadId,projectId,useMemory});
  if (!list.isConnected) return;
  const detail = result.entries.length ? `将随消息发送 ${result.entries.length} 条记忆` :
    useMemory ? "本轮没有适用的记忆" : "本轮已关闭记忆";
  list.innerHTML = `<p class="dialog-intro">${detail}${result.skipped ? `，另有 ${result.skipped} 条超出长度预算` : ""}</p>` + result.entries.map(memoryNote).join("");
}

function memoryForm(row, message = "") {
  const fromPreview = Boolean($("#memory-preview"));
  const contextual = page === "chat";
  const scope = row?.scope || (contextual ? (projectId ? "project" : threadId ? "thread" : "personal") :
    memoryScopes[memoryFilter] ? memoryFilter : "personal");
  const options = [["personal","个人 · 所有对话"]];
  if (data.projects.length) options.push(["project","项目 · 项目内的对话"]);
  if (data.threads.length) options.push(["thread","对话 · 仅指定对话"]);
  modal(dialogHead(row ? "编辑记忆" : "新增记忆") + `<form data-kind="memory" data-id="${e(row?.id || "")}" data-preview="${fromPreview}" class="form-grid">
    ${field("body","记忆内容",`<textarea name="body" required autofocus aria-describedby="memory-limit" placeholder="例如：该项目使用 pnpm 运行测试">${e(row?.body ?? message)}</textarea>`,true)}
    <p id="memory-limit" class="form-help">每条最多 1200 个字符。</p>
    ${field("scope","适用范围",`<select name="scope">${options.map(([k,v]) => option(k,v,scope)).join("")}</select>`)}
    ${field("ownerId","所属位置",'<select name="ownerId"></select>')}${buttons}</form>`,true);
  const form = $('form[data-kind="memory"]');
  function setOwners() {
    const project = form.elements.scope.value === "project";
    const personal = form.elements.scope.value === "personal";
    const current = project ? row?.projectId || projectId : row?.threadId || threadId;
    const owners = project ? data.projects : data.threads;
    form.elements.ownerId.innerHTML = personal ? "" : owners.map(o => option(o.id,o.name || o.title,current)).join("");
    form.elements.ownerId.disabled = personal;
    $("#field-ownerId").hidden = personal;
  }
  setOwners();
  form.elements.scope.addEventListener("change",setOwners);
}

async function submitMemory(form) {
  const value = Object.fromEntries(new FormData(form));
  const save = form.querySelector('[type="submit"]');
  save.disabled = true;
  try {
    await call("memory.save",{...value,id:form.dataset.id});
    if (!form.isConnected) return;
    if (form.dataset.preview === "true") await showMemoryPreview();
    else closeModal();
    if (page === "memory") renderMemories();
    toast("记忆已保存");
  } finally { save.disabled = false; }
}

async function memoryAction(action,id) {
  const row = memoryRows.find(r => r.id === id);
  switch (action) {
    case "memory-preview": await showMemoryPreview(); break;
    case "memory-use":
      useMemory = !useMemory; saveDraft(); updateComposer(); await showMemoryPreview();
      $('#overlay [data-act="memory-use"]')?.focus(); break;
    case "memory-new": memoryForm(null); break;
    case "memory-from-message": {
      const message = thread?.messages.find(m => String(m.id) === id);
      if (message?.body) memoryForm(null,message.body); else toast("这条消息还没有正文");
      break;
    }
    case "memory-filter": memoryFilter = id; renderMemories(); break;
    case "memory-edit": if (row) memoryForm(row); break;
    case "memory-toggle":
      if (row) { await call("memory.toggle",{id,enabled:!row.enabled}); if (page === "memory") renderMemories(); }
      break;
    case "memory-delete":
      if (row) modal(dialogHead("删除这条记忆？") + memoryNote(row) + `<div class="form-actions">
        <button class="secondary" data-act="close" autofocus>取消</button><button class="danger-btn" data-act="memory-confirm-delete" data-id="${e(id)}">删除记忆</button></div>`);
      break;
    case "memory-confirm-delete":
      await call("memory.delete",{id}); closeModal(); if (page === "memory") renderMemories(); break;
  }
}
