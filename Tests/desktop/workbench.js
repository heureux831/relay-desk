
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
const done = (index, marker) => wait(() => cards()[index]?.innerText.includes(marker) && !cards()[index].querySelector(".status"),marker);
if (phase === "restore") {
  action("thread").click();
  await done(2,"RELAY_FIXTURE_OK");
  if (!cards()[1].innerText.includes("后端开发")) throw Error("重启后回复执行者丢失");
  action("agents").click();
  if (!el('[data-act="agent-edit"]')) throw Error("重启后岗位丢失");
  return "PASS  第二个 WKWebView 进程恢复角色及项目会话";
}
action("project-chat").click();
action("choose-harness").click();
el('[data-act="use-harness"][data-id="codex"]').click();
send("验收项目的基础 Agent");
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
send("RELAY_TOOL_CHECK 核对允许读取及拒绝写入");
await wait(() => action("approve-once"),"审批入口");
action("close",el("#overlay")).click();
await wait(() => !action("send").disabled,"拒绝后可重新发送");
if (cards().length !== 1 || !el("#prompt").value.includes("RELAY_TOOL_CHECK")) throw Error("拒绝应保留草稿");
action("send").click(); await wait(() => action("approve-once"),"重新确认");
action("approve-once").click();
await done(1,"RELAY_TOOLS_VERIFIED");
if (!cards()[1].querySelector("summary")?.textContent.includes("后端开发")) throw Error("工具缺少执行者");
if (el("#recipient").textContent) throw Error("接收者没有复位");
send("下一轮交给默认 Agent"); await done(2,"RELAY_FIXTURE_OK");
if (cards()[2].querySelector("strong").textContent !== "Codex") throw Error("实际路由未恢复");
return "PASS  原生窗口 · Codex 项目对话、Claude 任命、@、每轮拒绝和放行、工具范围、回到默认";
