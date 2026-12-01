"use strict";

let settingsSection = "general", settingsReturn = "chat";
const settingsPages = [["general","settings","通用"],["tools","terminal","编程工具"]];
const sendChoices = [
  ["enter","Enter 发送","Shift + Enter 换行"],
  ["multiline","多行时用 ⌘ Enter 发送","单行消息仍用 Enter 发送"],
  ["command","始终用 ⌘ Enter 发送","Enter 始终换行"]
];

function openSettings(section) {
  if (page !== "settings") settingsReturn = page;
  settingsSection = section;
  changePage("settings");
}
function selectSettingsSection(section) {
  settingsSection = section;
  renderSettings();
  $('.settings-nav [aria-current="page"]').focus({preventScroll:true});
}
async function savePreference(control) {
  const key = control.dataset.pref, value = control.value;
  try { await call("preference.set",{key,value}); }
  finally { await refresh(); }
}
function generalSettings() {
  const {sendKey,newTool} = data.preferences;
  const profiles = toolProfiles(data.harnesses).filter(h => h.supported !== false);
  const missing = newTool && !profiles.some(h => h.id === newTool);
  return `<h2>通用</h2><section class="pref-group"><h3>新对话</h3>
    <div class="pref-row"><label for="default-tool"><strong>默认编程工具</strong><small>适用于新建的项目对话和独立对话。</small></label>
    <select id="default-tool" data-pref="newTool">${option("","沿用上次选择",newTool)}${missing ? `<option selected disabled>${e(profile(newTool)?.name || newTool)}（不可用）</option>` : ""}
    ${profiles.map(h=>option(h.id,h.name,newTool)).join("")}</select></div></section>
    <fieldset class="pref-group"><legend>发送快捷键</legend>${sendChoices.map(([id,label,detail])=>`<label class="pref-choice">
      <input type="radio" name="send-key" data-pref="sendKey" value="${id}" ${sendKey === id ? "checked" : ""}>
      <span><strong>${label}</strong><small>${detail}</small></span></label>`).join("")}</fieldset>`;
}
function toolSettings() {
  return `<div class="settings-heading"><h2>编程工具</h2><button class="secondary" data-act="harness-new">${ico("plus")}添加编程工具</button></div>
    <div class="tool-list">${toolProfiles(data.harnesses).map(h => `<article class="card tool-row">
      <span class="card-icon ${e(h.adapter)}">${ico(harnessIcon(h.adapter))}</span>
      <div class="card-text"><h3>${e(h.name)}</h3><p class="mono" title="${e(h.executable)}">${e(h.executable)}${h.model ? " · " + e(h.model) : ""}</p></div>
      <span class="tool-state"><i class="dot ${h.available ? "" : "off"}"></i>${toolStatus(h)}</span>
      <button class="secondary" data-act="harness-edit" data-id="${e(h.id)}" aria-label="编辑 ${e(h.name)}" ${h.supported === false ? "disabled" : ""}>编辑</button></article>`).join("")}</div>`;
}
function renderSettings() {
  const surface = $("#surface"), active = document.activeElement, key = active?.dataset.pref;
  const scroll = $(".settings-scroll")?.scrollTop || 0;
  const html = `<div class="page-scroll settings-scroll"><section class="settings-wrap"><h1>设置</h1><div class="settings-layout">
    <nav class="settings-nav" aria-label="设置分类">${settingsPages.map(([id,icon,label])=>`<button data-act="settings-section" data-id="${id}"
      ${id === settingsSection ? 'aria-current="page"' : ""}>${ico(icon)}${label}</button>`).join("")}</nav>
    <div class="settings-content">${settingsSection === "tools" ? toolSettings() : generalSettings()}</div>
    </div></section></div>`;
  if (surface.firstElementChild?.classList.contains("settings-scroll") && surface.lastSettings === html) return;
  surface.innerHTML = html; surface.lastSettings = html;
  $(".settings-scroll").scrollTop = scroll;
  if (key) $$("[data-pref]").find(el => el.dataset.pref === key && el.value === active.value)?.focus({preventScroll:true});
}
