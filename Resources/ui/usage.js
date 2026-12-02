"use strict";

let usageFilters = {}, usageOffset = 0, usageRevision = 0, detailRevision = 0;
const stateLabels = {done:"已完成",running:"运行中",stopped:"已停止",failed:"失败"};
const numberText = n => n == null ? "未提供" : Number(n).toLocaleString("zh-CN",{maximumFractionDigits:0});
const durationText = n => n == null ? "未知" : (n < 60 ? n.toFixed(1) + " 秒" : Math.floor(n / 60) + " 分 " + Math.floor(n % 60) + " 秒");
const money = n => n == null ? "未提供" : "$" + n.toLocaleString("en-US",{maximumFractionDigits:8});

function usageSelect(key,label,rows) {
  return `<label>${label}<select name="${key}">${option("","全部",usageFilters[key])}${rows.map(([id,name])=>option(id,name,usageFilters[key])).join("")}</select></label>`;
}
function renderUsage() {
  const pairs = items => items.map(row => [row.id,row.name]);
  const threads = data.threads.filter(t => !usageFilters.projectId || (t.projectId || "@solo") === usageFilters.projectId);
  const filters = `<label>起始日期<input type="date" name="from" value="${e(usageFilters.from)}"></label>
    <label>结束日期<input type="date" name="until" value="${e(usageFilters.until)}"></label>
    ${usageSelect("harnessId","编程工具",pairs(data.harnesses))}${usageSelect("agentId","Agent",pairs(data.agents))}
    ${usageSelect("projectId","项目",[["@solo","独立对话"],...pairs(data.projects)])}${usageSelect("threadId","对话",threads.map(t => [t.id,t.title]))}`;
  if (!$("#usage-filters")) {
    $("#surface").innerHTML = `<div class="page-scroll"><section class="page"><div class="page-title"><div><h1>用量</h1><p>按运行记录查看耗时和 CLI 返回的 Token。</p></div></div>
      <form id="usage-filters" class="usage-filters" aria-label="筛选运行"></form><div id="usage-results" aria-live="polite">正在读取…</div></section></div>`;
  }
  const form = $("#usage-filters");
  if (form.filterHTML !== filters) { form.innerHTML = filters; form.filterHTML = filters; }
  void loadUsage().catch(report);
}
async function loadUsage() {
  const rev = ++usageRevision, params = {...usageFilters,offset:usageOffset};
  for (const key of ["from","until"]) {
    if (!params[key]) continue;
    const d = new Date(params[key] + "T00:00:00");
    if (key === "until") d.setDate(d.getDate()+1);
    params[key] = d.getTime()/1000;
  }
  if (Number.isFinite(params.from) && Number.isFinite(params.until) && params.until <= params.from) {
    $("#usage-results").textContent = "结束日期应等于或晚于起始日期。"; return;
  }
  const {summary:s,runs} = await call("usage",params);
  if (page !== "usage" || rev !== usageRevision) return;
  const stat = (label,key,format) => `<div><small>${label}</small><strong>${format(s[key])}</strong>${s.runCount && key !== "runCount" && s[key+"Count"] < s.runCount ?
    `<small>${s[key+"Count"]} / ${s.runCount} 次有记录</small>` : ""}</div>`;
  const metrics = stat("运行次数","runCount",numberText)+stat("累计耗时","elapsed",durationText)+stat("输入 Token","inputTokens",numberText)+
    stat("输出 Token","outputTokens",numberText)+stat("缓存读取","cacheRead",numberText)+stat("缓存写入","cacheWrite",numberText);
  const rows = runs.map(r => `<button class="run-row" data-act="usage-detail" data-id="${r.messageId}">
    <span><strong>${e(r.agentName || r.harness)}</strong><small>${e(r.title)} · ${e(r.projectName || "独立对话")}</small></span>
    <span><strong>${e(stateLabels[r.status])}</strong><small>${e(dateTime(r.started))} · ${durationText(r.elapsed)}</small></span>${ico("chevron")}</button>`).join("");
  const paging = s.runCount > 50 ? `<div class="form-actions"><button class="secondary" data-act="usage-page" data-id="-50" ${usageOffset ? "" : "disabled"}>上一页</button>
    <span>${usageOffset+1}–${usageOffset+runs.length} / ${s.runCount}</span><button class="secondary" data-act="usage-page" data-id="50" ${usageOffset+runs.length < s.runCount ? "" : "disabled"}>下一页</button></div>` : "";
  $("#usage-results").innerHTML = `<div class="usage-stats">${metrics}</div><h2 class="run-heading">运行记录</h2>${rows || '<p class="empty-panel">当前范围没有运行记录。</p>'}${paging}`;
}
document.addEventListener("change",event => {
  if (!event.target.closest("#usage-filters")) return;
  usageFilters = Object.fromEntries(new FormData($("#usage-filters"))); usageOffset = 0;
  if (event.target.name === "projectId") usageFilters.threadId = "";
  renderUsage();
});
async function showRun(id) {
  const rev = ++detailRevision, nav = navVersion, r = await call("usage.run",{id});
  if (rev !== detailRevision || nav !== navVersion || page !== "usage") return;
  const snapshot = readRunSnapshot(r.agentSnapshot), a = snapshot || {};
  const detail = (label,val) => `<dt>${e(label)}</dt><dd>${e(val)}</dd>`;
  const items = [ ["执行者",r.agentName || "历史记录未提供"],["编程工具",r.harness],["指定模型",a.model || "CLI 默认或未知"],
    ["职责",a.remit || (a.builtin ? "无角色" : "未记录")],["工作边界",a.boundary || "—"],
    ["权限",modeName(r.permission)],["工具",Array.isArray(a.tools) ? a.tools.join("、") || "无" : "按原生模式"],
    ["启动审批",a.approval === "confirm" ? "已允许本轮" : a.approval === "direct" ? "直接运行" : "未知"],
    ["开始",dateTime(r.started)],["耗时",durationText(r.elapsed)],["状态",stateLabels[r.status]],["输入 / 输出 Token",numberText(r.inputTokens)+" / "+numberText(r.outputTokens)],
    ["缓存读取 / 写入",numberText(r.cacheRead)+" / "+numberText(r.cacheWrite)],["CLI 报告费用",money(r.reportedUSD)] ];
  const cacheHint = ["claude","opencode"].includes(a.adapter) ? "输入数与缓存读写分开报告。" :
    ["codex","gemini","copilot"].includes(a.adapter) ? "输入数已包含已报告的缓存输入。" : "缓存口径由 CLI 决定。";
  modal(dialogHead("运行详情") + `<p>${e(r.title)} · ${e(r.projectName || "独立对话")}</p><dl class="run-details">${items.map(([k,v])=>detail(k,v)).join("")}</dl>
    ${r.agentSnapshot && !snapshot ? '<p class="status">历史配置快照无法读取。</p>' : ""}
    <p class="form-help">${cacheHint} 费用采用 CLI 提供的美元金额。</p>${r.error ? `<p class="status error">${e(r.error)}</p>` : ""}
    <details class="estimate"><summary>按自定义单价估算费用</summary><p class="form-help">每百万 Token 的美元单价，缓存按普通输入计价。</p>
    <label>输入 <input type="number" min="0" step="any" id="input-rate"></label><label>输出 <input type="number" min="0" step="any" id="output-rate"></label>
    <output id="estimate-value">请输入单价</output></details>
    <div class="form-actions"><button class="secondary" data-act="close">关闭</button><button class="primary" data-act="usage-thread" data-message-id="${id}" data-id="${e(r.threadId)}">查看对应消息</button></div>`);
  $(".estimate").addEventListener("input",() => {
    const n = costEstimate(r,a.adapter,$("#input-rate").value,$("#output-rate").value);
    $("#estimate-value").textContent = n == null ? "单价或用量不完整" : "本地估算 " + money(n);
  });
}
