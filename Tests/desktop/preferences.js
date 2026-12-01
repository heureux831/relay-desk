const one = s => document.querySelector(s);
const click = (action,id) => one(`[data-act="${action}"]${id ? `[data-id="${id}"]` : ""}`).click();
const until = async (fn,label) => {
  const end = Date.now()+8000;
  while (!fn()) {
    if (Date.now()>end) throw Error(label);
    await new Promise(resolve=>setTimeout(resolve,20));
  }
};
const set = async (key,value) => {
  const control = one(`input[data-pref="${key}"][value="${value}"]`) || one(`select[data-pref="${key}"]`);
  if (control.type==="radio") control.click();
  else { control.value=value; control.dispatchEvent(new Event("change",{bubbles:true})); }
  await until(()=>data.preferences[key]===value && !pendingPreferences.has(key),"保存设置 "+key);
};
const write = text => {
  const area=one("#prompt"); area.value=text; area.dispatchEvent(new Event("input",{bubbles:true}));
};
const enter = metaKey => one("#prompt").dispatchEvent(new KeyboardEvent("keydown",{key:"Enter",metaKey,bubbles:true,cancelable:true}));
const current = threadId, currentTool = harnessId;
write("核对返回设置前的草稿");
one("#prompt").dispatchEvent(new KeyboardEvent("keydown",{key:",",metaKey:true,bubbles:true}));
click("settings-section","general");
await set("newTool","claude"); await set("sendKey","command");
click("settings-back");
await until(()=>one("#prompt")?.value==="核对返回设置前的草稿","从设置返回草稿");
if (threadId!==current || harnessId!==currentTool) throw Error("已有对话受默认工具影响");
click("new");
if (harnessId!=="claude") throw Error("新对话默认工具");
click("settings");
const echo = data.harnesses.find(h=>h.name==="本地回显").id;
const originalCall = call;
let release, staleState;
try {
  call = async (action,input) => {
    const result = await originalCall(action,input);
    if (action==="preference.set") await new Promise(resolve=>release=resolve);
    if (action==="state" && !staleState) await new Promise(resolve=>staleState=resolve);
    return result;
  };
  const olderRefresh = refresh();
  await until(()=>staleState,"先前的设置读取");
  const select = one("#default-tool"); select.value=echo; select.dispatchEvent(new Event("change",{bubbles:true}));
  await until(()=>release,"延迟保存回执");
  staleState(); await olderRefresh;
  click("new");
  if (harnessId!==echo) throw Error("回执尚未返回时新对话仍应采用最新选择");
} finally { call=originalCall; release?.(); }
write("键盘验证\n第二行");
if (!enter(false) || threadId) throw Error("普通回车应留给换行");
if (enter(true)) throw Error("⌘ Enter 未触发发送");
await until(()=>one(".assistant .body")?.textContent.includes("键盘验证") && !one(".send-btn.stop"),"快捷键驱动实际子进程");
click("settings"); await set("newTool",""); await set("sendKey","enter");
click("settings-section","appearance");
const rootStyle = () => getComputedStyle(document.documentElement);
await set("appearance","light"); await until(()=>rootStyle().colorScheme==="light","浅色控件和工作区");
const lightBg = rootStyle().backgroundColor;
await set("appearance","dark"); await until(()=>rootStyle().colorScheme==="dark","深色控件和工作区");
if (rootStyle().backgroundColor===lightBg || !matchMedia("(prefers-color-scheme: dark)").matches) throw Error("WebKit 深色未生效");
const rowHeight = () => one('.tree-row[data-act="thread"]').getBoundingClientRect().height;
const standard = rowHeight();
try {
  call = (action,input) => action==="preference.set" ? Promise.reject(Error("测试写入失败")) : originalCall(action,input);
  const select = one("#list-density"); select.focus(); select.value="compact";
  select.dispatchEvent(new Event("change",{bubbles:true}));
  await until(()=>one("#toast").textContent==="测试写入失败","设置写入失败的反馈");
  if (one("#list-density").value!=="standard" || document.activeElement!==one("#list-density") || rowHeight()!==standard)
    throw Error("写入失败后应恢复已保存的选择、行高和键盘焦点");
} finally { call=originalCall; }
await set("density","compact");
if (rowHeight()>=standard) throw Error("紧凑会话行高");
await set("density","standard"); await set("appearance","system");
click("settings-back"); await until(()=>one("#prompt"),"返回会话");
return "PASS  设置分类、工具默认值、草稿返回、发送键、深浅外观和侧栏间距";
