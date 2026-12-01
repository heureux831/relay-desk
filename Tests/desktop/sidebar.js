const $one = s=>document.querySelector(s);
const item = (action,id) => $one(`[data-act="${action}"]${id ? `[data-id="${id}"]` : ""}`);
const until = async (fn,label) => {
  const end = Date.now()+8000;
  while (!fn()) {
    if (Date.now()>end) throw Error(label);
    await new Promise(resolve=>setTimeout(resolve,20));
  }
};
const echo=data.harnesses.find(h=>h.name==="本地回显").id, project=data.projects[0].id;
const created=[];
for (const text of ["核对排序甲","核对排序乙"]) {
  created.push(await call("send",{harnessId:echo,projectId:project,text}));
}
await until(()=>created.every(id=>item("thread",id) && !data.running.includes(id)),"项目测试会话");
const group = item("thread",created[0]).closest(".subtree");
const ids = () => [...item("thread",created[0]).closest(".subtree").querySelectorAll('[data-act="thread"]')].map(b=>b.dataset.id);
const before = ids(), older = before.at(-1), current = threadId;
item("thread-menu",older).click(); item("thread-pin",older).click();
await until(()=>ids()[0]===older && item("thread",older).querySelector(".pinned"),"置顶保留在项目分组");
if (threadId!==current || group===null) throw Error("整理另一会话更改了当前会话");
item("thread-menu",older).click(); item("thread-unpin",older).click();
await until(()=>ids().join()===before.join(),"取消置顶恢复顺序");
item("thread",older).click(); await until(()=>threadId===older,"打开待重命名对话");
item("thread-menu",older).click(); item("thread-rename",older).click();
const input=$one('form[data-kind="thread-title"] input');
input.value="游标 <边界> 验收"; input.form.requestSubmit();
await until(()=>$one("#bar").textContent.includes("游标 <边界> 验收") && !$one("#overlay").open,"标题同步到侧栏与会话");
item("search").click(); const find=$one("#find"); find.value="游标 <边界>"; find.dispatchEvent(new Event("input",{bubbles:true}));
await until(()=>$one(".result")?.dataset.id===older,"重命名后按新标题搜索"); item("close").click();
return "PASS  对话行内菜单、分组置顶、恢复顺序、重命名及搜索";
