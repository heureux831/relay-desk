const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const page = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, "../../Resources/ui/view.js"), "utf8"), page);

test("首次启动选择已安装的编程工具，后续沿用用户选择", () => {
  const profiles = [{id:"codex", available:false}, {id:"gemini", available:true}];
  assert.equal(page.defaultHarness(profiles, ""), "gemini");
  assert.equal(page.defaultHarness(profiles, "codex"), "codex");
  assert.equal(page.defaultHarness([{id:"archive",available:false,supported:false},...profiles],"archive"),"gemini");
});

test("工具列表优先展示可用命令，保留每组顺序和原始配置", () => {
  const tools = [{id:"c",available:false},{id:"a",available:true},{id:"b",available:true}];
  assert.deepEqual(Array.from(page.toolProfiles(tools), p => p.id), ["a","b","c"]);
  assert.equal(tools[0].id, "c");
});

test("模型列表支持名称和 ID 搜索、保留当前选择并允许自定义 ID", () => {
  const options = [{id:"vendor/model-v2",name:"Model Two",source:"本机目录"}];
  const choices = q => Array.from(page.modelChoices(options,"private/model","default-model",q));
  assert.deepEqual(choices("").map(item => item.id),["","private/model","vendor/model-v2"]);
  assert.equal(choices("")[0].source,"default-model");
  assert.equal(choices("MODEL TWO")[0].id,"vendor/model-v2");
  assert.deepEqual(choices("vendor/model-v2").map(item => item.id),["vendor/model-v2"]);
  assert.equal(choices("  other/model:v2  ")[0].id,"other/model:v2");
  assert.equal(choices("--help").length,0);
  assert.equal(choices("multi\nline").length,0);
});

test("Claude 计划模式区分 Haiku 别名和固定模型 ID", () => {
  assert.match(page.modelRoutingHint("claude","read","haiku"),/Sonnet/);
  assert.equal(page.modelRoutingHint("claude","read","claude-haiku-4-5-20251001"),"");
  assert.equal(page.modelRoutingHint("claude","edit","haiku"),"");
  assert.equal(page.modelRoutingHint("codex","read","haiku"),"");
});

test("文本、代码和链接标签都经过转义", () => {
  const html = page.markdown('# 标题\n- **事项**\n\n\x60\x60\x60js\n<img src=x>\n\x60\x60\x60\n[网页](https://example.com/?a=1&b=2)');
  assert.match(html, /<h2>标题<\/h2>/);
  assert.match(html, /<li><strong>事项<\/strong><\/li>/);
  assert.match(html, /<pre><code>&lt;img src=x&gt;/);
  assert.match(html, /data-act="open-link"/);
  assert.doesNotMatch(html, /<img|a=1&b/);
  assert.doesNotMatch(page.markdown("[链接](javascript:alert)"), /<a /);
});

test("每个消息独立关闭列表和未闭合的代码块", () => {
  assert.equal(page.markdown("1. a\n2. b\nc"), "<ol><li>a</li><li>b</li></ol><p>c</p>");
  assert.equal(page.markdown("\x60\x60\x60\n1 < 3"), "<pre><code>1 &lt; 3</code></pre>");
});

test("浮层方向键循环、首末项及空列表", () => {
  assert.equal(page.menuIndex(0, 4, "ArrowUp"), 3);
  assert.equal(page.menuIndex(3, 4, "ArrowDown"), 0);
  assert.equal(page.menuIndex(1, 4, "End"), 3);
  assert.equal(page.menuIndex(1, 4, "Home"), 0);
  assert.equal(page.menuIndex(0, 0, "Home"), -1);
});

test("只有首次实时消息入场，历史、重复消息和减弱动态效果立即呈现", () => {
  const seen = new Set();
  assert.equal(page.firstAppearance(seen,"A/1",true,false),true);
  assert.equal(page.firstAppearance(seen,"A/1",true,false),false);
  assert.equal(page.firstAppearance(seen,"A/2",false,false),false);
  assert.equal(page.firstAppearance(seen,"B/1",true,true),false);
  assert.equal(page.atBottom({scrollHeight:801,clientHeight:500,scrollTop:298}),true);
  assert.equal(page.atBottom({scrollHeight:801,clientHeight:500,scrollTop:235}),false);
});

test("@ 和 / 只在当前光标处识别，邮件和路径保留原文", () => {
  assert.equal(page.inlineTrigger("请处理，@后端 abc",7)?.query,"后端");
  assert.equal(page.inlineTrigger("dev@example",11),null);
  assert.equal(page.inlineTrigger("src/path",8),null);
  assert.equal(page.inlineTrigger("/code",5)?.kind,"/");
});

test("估算使用用户单价，区分缓存口径、真实零和缺字段", () => {
  const r = {inputTokens:100,outputTokens:50,cacheRead:20,cacheWrite:10};
  assert.equal(page.costEstimate(r,"claude",1,2),230/1e6);
  assert.equal(page.costEstimate(r,"codex",1,2),200/1e6);
  assert.equal(page.costEstimate(r,"codex","",2),null);
  assert.equal(page.costEstimate({...r,cacheRead:null},"claude",1,0),null);
  assert.equal(page.costEstimate(r,"codex",0,0),0);
});

test("接收者停用、协议不支持、命令缺失和已就绪分别指向正确入口", () => {
  assert.equal(page.recipientIssue({enabled:false},{available:true}).action,"agents");
  assert.equal(page.recipientIssue({enabled:true},{available:false,executable:"missing"}).action,"tool-settings");
  const unsupported = {available:false,supported:false,executable:"/bin/cat"};
  assert.match(page.recipientIssue({enabled:true},unsupported).message,/不支持.*协议/);
  assert.match(page.recipientIssue({enabled:true},{available:true},unsupported).message,/不支持.*协议/);
  assert.equal(page.recipientIssue({enabled:true},{available:true}),null);
});

test("固定的新对话工具优先于最近选择，无效配置回退到最近工具", () => {
  const list = [{id:"local",available:true},{id:"second",available:false},{id:"old",supported:false}];
  assert.equal(page.defaultHarness(list,"local","second"),"second");
  assert.equal(page.defaultHarness(list,"local","old"),"local");
  assert.equal(page.defaultHarness(list,"local","removed"),"local");
});
test("三种发送键区分多行、换行键和输入法组合", () => {
  const key = {key:"Enter"};
  assert.ok(page.sendsPrompt(key,"enter","一\n二"));
  assert.ok(page.sendsPrompt(key,"multiline","单行"));
  assert.ok(!page.sendsPrompt(key,"multiline","一\r\n二"));
  assert.ok(!page.sendsPrompt(key,"command","单行"));
  for (const mode of ["enter","multiline","command"]) {
    assert.ok(page.sendsPrompt({...key,metaKey:true},mode,"一\n二"));
    for (const modifier of [{shiftKey:true},{altKey:true},{isComposing:true},{keyCode:229}])
      assert.ok(!page.sendsPrompt({...key,metaKey:true,...modifier},mode,"输入"));
  }
});

test("发送回执保留后写的草稿和新选项，已消费的单轮配置复位", () => {
  const sent = {text:"已提交",recipientId:"A",useMemory:false,skills:[{id:"one"}],permission:"read"};
  const next = {text:"下一条",recipientId:"B",useMemory:false,skills:[{id:"one"},{id:"two"}],permission:"edit"};
  const remaining = page.draftAfterSend(next,sent);
  assert.equal(remaining.text,"下一条");
  assert.equal(remaining.recipientId,"B");
  assert.equal(remaining.permission,"edit");
  assert.equal(remaining.useMemory,true);
  assert.deepEqual(Array.from(remaining.skills,s => s.id),["two"]);
  const unchanged = page.draftAfterSend(sent,sent);
  assert.equal(unchanged.text,""); assert.equal(unchanged.recipientId,""); assert.equal(unchanged.skills.length,0);
});

test("侧栏按项目分组，独立对话与同项目的最近消息顺序保持一致", () => {
  const rows = [{id:"a",projectId:"one"},{id:"b",projectId:null},{id:"c",projectId:"two"},{id:"d",projectId:"one"},{id:"e"}];
  const groups = page.threadsByProject(rows);
  assert.deepEqual(Array.from(groups.get(""),r => r.id),["b","e"]);
  assert.deepEqual(Array.from(groups.get("one"),r => r.id),["a","d"]);
  assert.equal(groups.get("two")[0].id,"c");
});

test("置顶优先于同组其他会话，两个分组内都保持各自的时间顺序", () => {
  const rows = [{id:"a",projectId:"p"},{id:"b"},{id:"c",projectId:"p",pinned:1},{id:"d",pinned:true},{id:"e",projectId:"p",pinned:1}];
  const groups=page.threadsByProject(rows);
  assert.deepEqual(Array.from(groups.get("p"),r=>r.id),["c","e","a"]);
  assert.deepEqual(Array.from(groups.get(""),r=>r.id),["d","b"]);
  assert.deepEqual(rows.map(r=>r.id),["a","b","c","d","e"]);
});
test("侧栏时间按本地日期显示，跨午夜改为月日", () => {
  const when = new Date(2025,0,2,13,5);
  assert.match(page.threadTime(when/1000,when),/13:05/);
  assert.equal(page.threadTime(when/1000,new Date(2025,0,3,0,0)),"1/2");
  assert.equal(page.threadTime(NaN),"");
});

test("菜单和 @ 同时按职责、名字和工具筛选启用的执行者", () => {
  const profiles=[{id:"cc",name:"Claude Code"}];
  const people=[{id:"a",name:"后端",remit:"维护 SQL",enabled:true,harnessId:"cc"},{id:"b",name:"旧后端",enabled:false,harnessId:"cc"}];
  for (const query of [" 后端 ","sql","CLAUDE",""]) assert.deepEqual(Array.from(page.matchingRecipients(people,profiles,query),a=>a.id),["a"]);
  assert.equal(page.matchingRecipients(people,profiles,"前端").length,0);
});

test("历史配置快照解析单独失败，合法快照继续提供模型和工具", () => {
  for (const raw of [null,"","{","null","[]","true"]) assert.equal(page.readRunSnapshot(raw),null);
  assert.equal(page.readRunSnapshot('{"model":"test","tools":[]}').model,"test");
});
