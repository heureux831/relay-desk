
const el = s => document.querySelector(s);
const cards = () => [...document.querySelectorAll("article.message.assistant")];
const action = (name, parent = document) => parent.querySelector('[data-act="' + name + '"]');
const wait = async (check, label) => {
  const end = Date.now() + 40000;
  while (!check()) {
    if (Date.now() > end) throw Error(label + " / " + document.body.innerText.slice(-750));
    await new Promise(resolve => setTimeout(resolve,30));
  }
};
const fill = (field, value) => { field.value = value; field.dispatchEvent(new Event("input",{bubbles:true})); };
const send = text => { fill(el("#prompt"),text); action("send").click(); };
const pinnedHaiku = "claude-haiku-4-5-20251001";
async function chooseModelId(id) {
  action("choose-model").click();
  await wait(() => el("#model-filter"),"打开模型菜单");
  fill(el("#model-filter"),id);
  el("#model-filter").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",bubbles:true}));
  await wait(() => !el("#model-filter") && action("choose-model").innerText.includes(id),"键盘选择 " + id);
}
const done = (index, marker) => wait(() => {
  const card=cards()[index];
  if (!card || card.querySelector(".status:not(.error)")) return false;
  if (card.querySelector(".status.error") || /Unexpected native tool|Tool gate failed|Native Read failed/.test(card.textContent))
    throw Error(card.textContent);
  return card.innerText.includes(marker);
},marker);
async function verifyUsage() {
  action("usage").click();
  await wait(() => document.querySelectorAll(".run-row").length === 3,"恰好三次启动");
  const choose = (field,text) => {
    const select = el('#usage-filters [name="'+field+'"]');
    select.value = [...select.options].find(o => o.textContent.includes(text)).value;
    select.dispatchEvent(new Event("change",{bubbles:true}));
  };
  choose("projectId","测试项目"); choose("agentId","后端开发"); choose("harnessId","Claude"); choose("threadId","验收项目");
  await wait(() => document.querySelectorAll(".run-row").length === 1,"按执行者和项目筛选");
  action("usage-detail").click();
  await wait(() => el(".run-details"),"用量下钻");
  const dd = name => [...el(".run-details").querySelectorAll("dt")].find(t=>t.textContent===name).nextElementSibling.textContent;
  if (!/^\d[\d,]* \/ \d[\d,]*$/.test(dd("输入 / 输出 Token")) || dd("执行者")!=="后端开发" || dd("工具")!=="Read" || dd("耗时")==="未知" || dd("指定模型")!==pinnedHaiku)
    throw Error("运行指标或配置快照不完整 " + el(".run-details").innerText);
  action("usage-thread").click();
  await wait(() => cards().length === 3,"用量详情回到消息");
}
if (phase === "restore") {
  action("thread").click();
  await done(2,"RELAY_FIXTURE_OK");
  if (!action("choose-model").innerText.includes("gpt-5.4") || !cards()[1].querySelector(".msg-meta").innerText.includes(pinnedHaiku))
    throw Error("重启后会话模型或历史实际模型丢失");
  if (!cards()[1].innerText.includes("后端开发")) throw Error("重启后回复执行者丢失");
  action("agents").click();
  if (!el('[data-act="agent-edit"]')) throw Error("重启后岗位丢失");
  await verifyUsage();
  return "PASS  第二个 WKWebView 进程恢复角色、会话、权限快照与用量";
}
action("project-chat").click();
action("choose-harness").click();
el('[data-act="use-harness"][data-id="codex"]').click();
await chooseModelId("gpt-5.4");
send("验收项目的基础 Agent RELAY_MODEL_CHECK");
await done(0,"RELAY_FIXTURE_OK");
action("agents").click(); action("agent-new").click();
fill(el('[name="description"]'),"负责接口设计和数据库迁移的后端开发");
el('[name="harnessId"]').value = "claude";
el('form button[type="submit"]').click();
await wait(() => el('form[data-kind="agent"]'),"任命草案");
for (const box of document.querySelectorAll('[name="tool"]')) box.checked = box.value === "Read";
el('form button[type="submit"]').click();
await wait(() => action("agent-edit"),"保存岗位");
action("thread").click();
await wait(() => el("#prompt"),"回到项目");
fill(el("#prompt"),"@后端");
await wait(() => action("mention-agent"),"@ 候选");
el("#prompt").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",bubbles:true}));
if (!el("#recipient").innerText.includes("后端开发")) throw Error("缺少本轮接收者");
if (!action("choose-model").innerText.includes("sonnet")) throw Error("临时 Claude 接收者应从自己的工具配置取模型");
await chooseModelId("haiku");
if (!action("choose-model").title.includes("Sonnet")) throw Error("未说明计划模式的原生模型路由");
await chooseModelId(pinnedHaiku);
action("choose-context").click(); action("choose-skill").click();
await wait(() => document.querySelector("#skill-options button"),"选择本轮技能");
const skill = [...document.querySelectorAll("#skill-options button")].find(b => b.innerText.includes("review-changes"));
skill.click();
send("RELAY_TOOL_CHECK 核对允许读取及拒绝写入");
await wait(() => action("approve-once"),"审批入口");
if (!el("#overlay").innerText.includes("review-changes") || !el("#overlay").innerText.includes(pinnedHaiku)) throw Error("确认单缺少本轮的技能或模型");
action("close",el("#overlay")).click();
await wait(() => !action("send").disabled,"拒绝后可重新发送");
if (cards().length !== 1 || !el("#prompt").value.includes("RELAY_TOOL_CHECK")) throw Error("拒绝应保留草稿");
action("send").click(); await wait(() => action("approve-once"),"切换审批视图");
action("approve-once").dispatchEvent(new KeyboardEvent("keydown",{key:"k",metaKey:true,bubbles:true}));
await wait(() => el("#find"),"从审批打开搜索");
el("#find").dispatchEvent(new KeyboardEvent("keydown",{key:"Escape",bubbles:true}));
await wait(() => !action("send").disabled,"切换视图后撤销待审批任务");
action("send").click(); await wait(() => action("approve-once"),"重新确认");
action("approve-once").click();
await done(1,"RELAY_TOOLS_VERIFIED");
if (!cards()[1].querySelector("summary")?.textContent.includes("后端开发")) throw Error("工具缺少执行者");
if (el("#recipient").textContent) throw Error("接收者没有复位");
if (!action("choose-model").innerText.includes("gpt-5.4")) throw Error("派单后默认工具的模型丢失");
send("下一轮交给默认 Agent"); await done(2,"RELAY_FIXTURE_OK");
if (cards()[2].querySelector("strong").textContent !== "Codex") throw Error("实际路由未恢复");
await verifyUsage();
action("new").click();
if (action("choose-model").innerText.includes("gpt-5.4")) throw Error("对话选择泄漏至其他会话");
return "PASS  原生窗口及用量下钻 · Codex 项目对话、Claude 任命、@、每轮拒绝和放行、工具范围、回到默认";
