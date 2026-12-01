// Executed inside the same WKWebView and native bridge as the shipping app.
const el = s => document.querySelector(s);
const click = s => {
  const button = el(s);
  if (!button || button.disabled) throw Error("无法点击 " + s);
  button.click();
};
const until = async (test, label) => {
  const deadline = Date.now() + 7000;
  while (!test()) {
    if (Date.now() > deadline) throw Error("等待失败 " + label + " / " + document.body.innerText.slice(-350));
    await new Promise(ok => setTimeout(ok, 25));
  }
};
const fill = (selector, text) => {
  const input = el(selector);
  input.value = text;
  input.dispatchEvent(new Event("input", {bubbles: true}));
};
const buttonWithText = (selector, text) => [...document.querySelectorAll(selector)].find(b => b.textContent.includes(text));
const save = () => click('.dialog button[type="submit"]');
const snapshot = await window.webkit.messageHandlers.desk.postMessage({action:"state",input:{}});
for (const adapter of snapshot.adapters.filter(a => a.id !== "stdio")) {
  click('[data-act="choose-harness"]');
  click('[data-act="use-harness"][data-id="' + adapter.id + '"]');
  click('[data-act="choose-perm"]');
  for (const mode of adapter.modes) {
    if (!el('[data-act="use-perm"][data-id="' + mode.id + '"]')) throw Error(adapter.name + " 缺少 " + mode.name);
  }
  click('[data-act="use-perm"][data-id="' + adapter.modes[0].id + '"]');
}
click('[data-act="settings"]');
click('[data-act="harness-new"]');
fill('[name="name"]', "本地回显");
el('[name="adapter"]').value = "stdio";
el('[name="adapter"]').dispatchEvent(new Event("change", {bubbles: true}));
fill('[name="executable"]', "/bin/cat");
save();
await until(() => buttonWithText(".card", "本地回显"), "保存自定义 Harness");
click('[data-act="project-chat"]');
click('[data-act="choose-harness"]');
buttonWithText("#popover button", "本地回显").click();
if (!el('[data-act="choose-perm"]').textContent.includes("CLI 自管")) throw Error("标准输入输出权限标签");
fill("#prompt", "/code-map");
await until(() => buttonWithText('#skill-options button', "code-map"), "斜杠 Skill");
el("#prompt").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",isComposing:true,bubbles:true}));
if (el(".skill-tag") || !el("#prompt").value.includes("/code-map")) throw Error("中文组字被提交");
el("#prompt").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",bubbles:true}));
if (!el(".skill-tag").textContent.includes("code-map")) throw Error("选中 Skill");
fill("#prompt", "界面测试消息");
click('[data-act="send"]');
await until(() => el(".message.assistant .body")?.textContent.includes("Current user request:"), "项目消息及 Skill 正文");
await until(() => !el(".send-btn.stop"), "完成状态");
if (!el(".subtree [data-act=thread]")) throw Error("项目会话树");
click('.new-chat');
fill("#prompt", "独立消息记录");
click('[data-act="send"]');
await until(() => el(".message.assistant .body")?.textContent.includes("独立消息记录"), "独立消息");
click('[data-act="search"]');
if (!el("#overlay").open || document.activeElement.id !== "find") throw Error("搜索焦点");
el("#find").dispatchEvent(new KeyboardEvent("keydown",{key:"Escape",bubbles:true}));
if (el("#overlay").open) throw Error("Esc 未关闭搜索");
el("#prompt").dispatchEvent(new KeyboardEvent("keydown",{metaKey:true,key:"k",bubbles:true}));
fill("#find", "Current user request");
await until(() => el('.result')?.textContent.includes("界面测试消息"), "检索回复正文");
el("#find").dispatchEvent(new KeyboardEvent("keydown", {key: "Enter", bubbles: true}));
await until(() => el("#bar")?.textContent.includes("界面测试消息"), "打开搜索结果");
click('[data-act="plugins"]');
click('[data-act="plugin-skills"]');
await until(() => el(".dialog")?.textContent.includes("review-changes"), "插件 Skill 清单");
click('[data-act="close"]');
click('[data-act="plugin-toggle"]');
await until(() => el('[data-act="plugin-toggle"]').getAttribute("aria-checked") === "false", "停用插件");
click('.new-chat');
click('[data-act="choose-skill"]');
await until(() => el("#skill-options")?.textContent.includes("没有匹配"), "停用后不出现在输入框");
document.dispatchEvent(new KeyboardEvent("keydown", {key: "Escape", bubbles: true}));
click('[data-act="tasks"]');
click('[data-act="task-new"]');
fill('[name="name"]', "界面日程");
fill('[name="prompt"]', "日程测试");
save();
await until(() => el('[data-act="task-run"]'), "保存日程");
click('[data-act="task-toggle"]');
await until(() => el('[data-act="task-toggle"]').getAttribute("aria-checked") === "false", "暂停日程");
click('[data-act="task-run"]');
await until(() => el(".message.assistant .body")?.textContent.includes("日程测试"), "手动执行及记录");
await until(() => !el(".send-btn.stop"), "运行已结束");
const article = el(".assistant"), scroller = el(".thread-scroll");
const runId = Number(article.dataset.message), activeId = el(".tree-row.selected").dataset.id;
const stream = (body) => window.relayEvent("progress",{threadId:activeId,id:runId,body,activity:[]});
await stream("可阅读的段落\n\n".repeat(120));
if (scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight > 3) throw Error("没有跟随底部");
scroller.scrollTop = 100;
const y = article.getBoundingClientRect().top;
for (let i = 0; i < 100; i++) await stream("可阅读的段落\n\n".repeat(120) + i);
if (el(".assistant") !== article || Math.abs(y - article.getBoundingClientRect().top) > 2) throw Error("流式阅读位置漂移");
click('[data-act="latest"]');
if (scroller.scrollHeight - scroller.scrollTop - scroller.clientHeight > 3) throw Error("回到最新失败");
click('[data-act="collapse"]');
if (!el("#app.collapsed")) throw Error("收起侧栏");
click('[data-act="collapse"]');
return "PASS  原生窗口、项目树、独立对话、Harness 设置、斜杠 Skill、权限、搜索、插件、自动任务";
