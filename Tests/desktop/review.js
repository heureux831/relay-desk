"use strict";
const el = s => document.querySelector(s);
const btn = name => el('[data-act="'+name+'"]');
const all = s => [...document.querySelectorAll(s)];
const fill = (input,v) => { input.value=v; input.dispatchEvent(new Event("input",{bubbles:true})); };
const wait = async (f,label) => {
  const end=Date.now()+8000;
  while (!f()) {
    if (Date.now()>end) throw Error(label+" / "+document.body.innerText.slice(-600));
    await new Promise(resolve=>setTimeout(resolve,20));
  }
};
const click = name => { const b=btn(name); if (!b || b.disabled) throw Error("无法点击 "+name); b.click(); };
const newChat = () => el(".new-chat").click();
const bridge = (action,input={})=>window.webkit.messageHandlers.desk.postMessage({action,input});
const chooseToolInForm = id => {
  const select = el('select[name="harnessId"]');
  select.value = id;
  select.dispatchEvent(new Event("change",{bubbles:true}));
};
await window.relayEvent("state",{});
newChat(); click("choose-harness");
el('[data-act="use-harness"][data-id="archived"]').click();
fill(el("#prompt"),"历史配置");
const toolbar = el("#composer-bar").getBoundingClientRect();
for (const action of ["choose-context","choose-harness","choose-perm","send"]) {
  const rect = btn(action).getBoundingClientRect();
  if (rect.left<toolbar.left-1 || rect.right>toolbar.right+1 || rect.width===0) throw Error("最小窗口输入控件超出边界 "+action);
}
if (!btn("send").disabled || !btn("choose-perm").disabled || !el("#delivery-issue").textContent.includes("不支持")) throw Error("未知协议的对话可恢复");
if (btn("choose-model")) throw Error("未知协议错误地提供了模型选择");
click("choose-harness");
el('[data-act="use-harness"][data-id="codex"]').click();
click("choose-model"); await wait(()=>el("#model-filter"),"最小窗口模型菜单");
const longModel = "local/" + "very-long-model-name-".repeat(9);
fill(el("#model-filter"),longModel);
click("use-model");
const modelBar = el("#composer-bar").getBoundingClientRect();
if (modelBar.right > innerWidth || modelBar.left < 0) throw Error("长模型名撑开了输入框");
for (const action of ["choose-context","choose-harness","choose-model","choose-perm","send"]) {
  const rect = btn(action).getBoundingClientRect();
  if (!rect.width || rect.left < modelBar.left-1 || rect.right > modelBar.right+1) throw Error("长模型名挤出了输入控件 "+action);
}
fill(el("#prompt"),"未安装时的草稿");
if (!btn("send").disabled || !el("#delivery-issue").textContent.includes("未找到")) throw Error("命令缺失反馈");
el("#delivery-issue button").click();
if (![...document.querySelectorAll(".tool-row")].some(row=>row.textContent.includes("历史工具配置") && row.textContent.includes("不支持"))) throw Error("设置标注历史协议");
newChat();
if (el("#prompt").value !== "未安装时的草稿" || !btn("choose-model").textContent.includes(longModel)) throw Error("修复配置时文本或模型草稿丢失");
click("choose-harness"); btn("use-agent").click();
const named = (await bridge("state")).agents.find(a=>!a.builtin);
await bridge("agent.toggle",{id:named.id,enabled:false}); await window.relayEvent("state",{});
if (!btn("send").disabled || !el("#delivery-issue").innerText.includes("已停用")) throw Error("停用接收者");
click("agents"); click("agent-edit");
chooseToolInForm("archived");
if (!el('form [type="submit"]').disabled || !el("#agent-tools").textContent.includes("不支持")) throw Error("历史协议的角色权限");
chooseToolInForm("copilot");
all('[name="tool"]').forEach(input=>input.checked=false); el('button[type="submit"]').click();
await wait(()=>el(".form-error")?.textContent.includes("至少需要"),"表单内权限错误");
click("close"); newChat(); click("choose-harness"); el('[data-act="use-harness"][data-id="slow"]').click();
fill(el("#prompt"),"检查停止按钮"); click("send");
await wait(()=>el(".assistant .body")?.innerText.includes("STOP_TEST_STARTED"),"运行中");
click("stop");
await wait(()=>el(".assistant .status")?.innerText.includes("已停止") && !btn("stop"),"停止生效");
fill(el("#prompt"),"停止后可继续编辑");
if (btn("send").disabled) throw Error("停止后无法继续");
click("project-toggle"); click("project-toggle");
click("tasks"); click("task-edit");
const taskTool = el('select[name="harnessId"]').value;
chooseToolInForm("archived");
if (!el('form [type="submit"]').disabled || !el("#schedule-help").textContent.includes("不支持")) throw Error("历史协议的日程权限");
chooseToolInForm(taskTool);
fill(el('[name="name"]'),"走查日程");
el('button[type="submit"]').click();
await wait(()=>el(".card h3")?.textContent === "走查日程","编辑日程");
click("task-delete"); click("close");
if (!btn("task-run")) throw Error("取消删除应保留日程");
click("task-delete"); click("task-confirm-delete");
await wait(()=>el(".empty-panel"),"删除后空态");
newChat(); click("choose-harness");
await wait(()=>el("#popover").dataset.positioned==="true","最小窗口浮层");
const optionList=all("#popover button");
optionList[0].dispatchEvent(new KeyboardEvent("keydown",{key:"End",bubbles:true}));
const last=optionList.at(-1);
if (document.activeElement!==last || last.getBoundingClientRect().bottom>innerHeight+1) throw Error("最后一项不可达 "+[document.activeElement?.dataset.act,last.dataset.act,last.getBoundingClientRect().bottom,innerHeight,el("#popover").getBoundingClientRect().top,el("#popover").scrollTop]);
last.dispatchEvent(new KeyboardEvent("keydown",{key:"Escape",bubbles:true}));
if (!el("#popover").hidden || document.activeElement!==btn("choose-harness")) throw Error("取消选择器焦点");

const neighbor = (BigInt(oldRun)-1n).toString();
const nativeScroll = Element.prototype.scrollIntoView;
let scrollTarget;
try {
  Element.prototype.scrollIntoView = function(options) {
    if (this.matches("article[data-message]")) scrollTarget = this;
    return nativeScroll.call(this,options);
  };
  for (const [id,body,broken] of [[oldRun,"第二条历史消息",true],[neighbor,"第一条历史消息",false]]) {
    click("usage"); await wait(()=>el("#usage-results .run-row"),"运行记录");
    el('[data-act="usage-detail"][data-id="'+id+'"]').click();
    await wait(()=>el("#overlay [data-act=usage-thread]")?.dataset.messageId===id,"旧运行详情");
    if (el("#overlay").innerText.includes("历史配置快照无法读取")!==broken) throw Error("历史配置快照状态");
    scrollTarget = null;
    click("usage-thread");
    await wait(()=>scrollTarget?.dataset.message===id && scrollTarget.querySelector(".body").textContent===body,"用量定位到对应的大行号消息");
  }
} finally { Element.prototype.scrollIntoView = nativeScroll; }
click("usage"); await wait(()=>el("#usage-results .run-row"),"返回用量筛选");
const changeDate = (name,val) => { const input=el('#usage-filters [name="'+name+'"]'); input.value=val; input.dispatchEvent(new Event("change",{bubbles:true})); };
changeDate("from","2199-01-01");
await wait(()=>el("#usage-results .empty-panel"),"没有匹配用量");
changeDate("until","2000-01-01");
await wait(()=>el("#usage-results").textContent.includes("结束日期应"),"反向日期错误");
changeDate("from",""); changeDate("until",""); await wait(()=>el("#usage-results .run-row"),"日期错误恢复");
const records=(await bridge("state")).threads.slice(0,3);
const original=call;
const delayed=[];
try {
  call=async (action,input={})=>{
    const result=await original(action,input);
    if (action==="thread" || (action==="search" && input.query)) await new Promise(resolve=>delayed.push({key:input.id||input.query,resolve}));
    return result;
  };
  const select=id=>el('[data-act="thread"][data-id="'+id+'"]').click();
  records.forEach(t=>select(t.id));
  await wait(()=>delayed.length===3,"会话请求");
  for (const row of [...records].reverse()) delayed.find(x=>x.key===row.id).resolve();
  await wait(()=>el("#bar").textContent.includes(records[2].title),"末次选择生效");
  if (document.activeElement!==el("#prompt")) throw Error("快速切换后焦点");
  delayed.length=0;
  select(records[0].id); await wait(()=>delayed.length===1,"切换期间到达结束事件");
  const stale=window.relayEvent("finished",{threadId:records[2].id});
  await wait(()=>delayed.length===2,"旧会话刷新");
  delayed[0].resolve(); await wait(()=>el("#bar").textContent.includes(records[0].title),"新页面");
  delayed[1].resolve(); await stale;
  if (thread.id!==records[0].id || threadId!==records[0].id) throw Error("旧结束事件覆盖新会话");
  delayed.length=0;
  const prompt=el("#prompt"); prompt.focus();
  prompt.dispatchEvent(new KeyboardEvent("keydown",{key:"k",metaKey:true,bubbles:true}));
  fill(el("#find"),"独立消息"); fill(el("#find"),"界面测试消息");
  await wait(()=>delayed.length===2,"并发搜索");
  delayed.find(x=>x.key==="界面测试消息").resolve(); delayed.find(x=>x.key==="独立消息").resolve();
  await wait(()=>el(".result")?.innerText.includes("界面测试消息"),"搜索结果按最后查询");
  el("#find").dispatchEvent(new KeyboardEvent("keydown",{key:"Escape",bubbles:true}));
  if (document.activeElement!==prompt) throw Error("搜索取消焦点");
} finally { call=original; delayed.forEach(x=>x.resolve()); }
newChat(); click("choose-harness"); all("#popover button").find(b=>b.textContent.includes("本地回显")).click();
let acceptSend, releaseRecord, created, delayRecord = true;
try {
  call = async (action, input = {}) => {
    const result = await original(action,input);
    if (action === "send") { created = result; await new Promise(ok => { acceptSend = ok; }); }
    if (action === "thread" && delayRecord && input.id === created) {
      delayRecord = false;
      await new Promise(ok => { releaseRecord = ok; });
    }
    return result;
  };
  fill(el("#prompt"),"第一条已提交消息"); click("send");
  await wait(()=>acceptSend,"已发送，等待窗口回执");
  fill(el("#prompt"),"回执期间输入"); acceptSend();
  await wait(()=>releaseRecord,"等待新会话读取");
  fill(el("#prompt"),"会话加载期间补充的下一条"); releaseRecord();
  await wait(()=>threadId === created && !sending,"打开真实的新会话");
  if (el("#prompt").value !== "会话加载期间补充的下一条") throw Error("新会话覆盖在途草稿");
  const firstThread = created;
  newChat(); if (el("#prompt").value) throw Error("已转入会话的草稿留在项目空白页");
  acceptSend = null;
  fill(el("#prompt"),"另一条已发送消息"); click("send");
  await wait(()=>acceptSend,"另一个回执");
  newChat(); fill(el("#prompt"),"新页面自己的草稿"); click("plugins"); acceptSend();
  await wait(()=>!sending,"导航后收到旧回执"); newChat();
  if (el("#prompt").value !== "新页面自己的草稿") throw Error("旧回执清除了新草稿");
  await openThread(firstThread);
  if (el("#prompt").value !== "会话加载期间补充的下一条") throw Error("回到会话后草稿丢失");
} finally { call=original; acceptSend?.(); releaseRecord?.(); }
newChat();
fill(el("#prompt"),"[测试链接](https://example.invalid/relay-audit)"); click("send");
await wait(()=>el(".assistant [data-act=open-link]") && !btn("stop"),"可复制的回复");
el(".assistant [data-act=copy]").click(); el(".assistant [data-act=open-link]").click();
await wait(()=>el("#toast").textContent==="已复制","复制反馈");
return "PASS  最小窗口键盘、空态、CLI 缺失、停用角色、停止、任务编辑与取消、逆序搜索与快速切换";
