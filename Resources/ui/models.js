"use strict";

function selectedModel(tool) {
  return Object.hasOwn(modelOverrides,tool.id) ? modelOverrides[tool.id] : "";
}

function modelButton(tool, mode) {
  if (!tool || !protocol(tool.adapter) || tool.adapter === "stdio") return "";
  const id = selectedModel(tool) || tool.model;
  const hint = modelRoutingHint(tool.adapter,mode,id);
  const label = [`选择模型 · ${tool.name} · ${id || "跟随工具默认"}`,hint].filter(Boolean).join(" · ");
  return `<button class="chip-btn model-chip" data-act="choose-model" data-tool-id="${e(tool.id)}" data-mode="${e(mode)}" title="${e(label)}" aria-label="${e(label)}" aria-haspopup="listbox" aria-expanded="false">
    ${ico("model")}<span>模型</span><span class="model-value truncate">${e(id || "默认")}</span>${ico("down","down")}</button>`;
}

async function chooseModel(anchor) {
  if (popType === "choose-model") { hidePop(true); return; }
  hidePop();
  const version = popVersion, tool = receivingTool();
  const options = await call("models", {harnessId:tool.id});
  if (version !== popVersion || !anchor.isConnected || receivingTool()?.id !== tool.id) return;
  pop("choose-model",anchor,`<input class="filter" id="model-filter" aria-label="搜索 ${e(tool.name)} 模型或输入模型 ID" placeholder="搜索或输入模型 ID…" autocomplete="off" spellcheck="false">
    <div id="model-options" aria-label="${e(tool.name)} 模型"></div>`);
  anchor.setAttribute("aria-expanded","true");
  const filter = $("#model-filter"), list = $("#model-options"), selected = selectedModel(tool);
  function draw() {
    list.innerHTML = modelChoices(options,selected,tool.model,filter.value).map(item => {
      const hint = modelRoutingHint(tool.adapter,anchor.dataset.mode,item.id || tool.model);
      const detail = [item.id && item.name !== item.id ? item.id : "",item.source,hint].filter(Boolean).join(" · ");
      return menuItem("use-model",item.id,item.id ? "model" : "settings",item.name,detail,item.id === selected);
    }).join("") || '<div class="no-results">请输入有效的模型 ID</div>';
    resetOptions(list);
  }
  attachCombo(filter,list);
  filter.addEventListener("input",draw);
  draw(); filter.focus();
}
