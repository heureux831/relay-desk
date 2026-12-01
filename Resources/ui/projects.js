"use strict";

function showProjectFolders(id) {
  const project = data.projects.find(p => p.id === id);
  if (!project) return;
  const rows = project.folders.map((path, index) => `<li class="folder-line">
    <span class="folder-glyph">${ico("folder")}</span><div class="folder-path"><strong>${e(path.split("/").pop() || path)}</strong><small>${e(path)}</small></div>
    ${index === 0 ? '<span class="scope-label">主文件夹</span>' : `<button class="text-btn" data-act="folder-primary" data-id="${e(path)}">设为主目录</button>
      <button class="icon-btn" data-act="folder-detach" data-id="${e(path)}" title="移出文件夹" aria-label="移出 ${e(path)}">${ico("close")}</button>`}</li>`).join("");
  modal(dialogHead("项目文件夹") + `<div id="folder-settings" data-project="${e(id)}">
    <p class="dialog-intro">${e(project.name)} · 从主文件夹启动对话和发现项目技能。移出文件夹会保留磁盘文件。</p>
    <ul class="folder-list">${rows}</ul><div class="form-actions"><button class="secondary" data-act="folder-attach">${ico("plus")}添加文件夹</button>
    <button class="primary" data-act="close">完成</button></div></div>`,true);
}
async function editProjectFolder(action, path) {
  const id = $("#folder-settings")?.dataset.project;
  if (!id) return;
  if (action === "folder-attach") {
    if (!await call("project.attach",{id})) return;
  } else await call(action === "folder-primary" ? "project.primary" : "project.detach",{id,path});
  await refresh();
  if ($("#folder-settings")?.dataset.project === id) showProjectFolders(id);
}
