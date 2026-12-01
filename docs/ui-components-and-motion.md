# Relay Desk 前端组件与动效开发指南

首个改造点建议选 **⌘K 对话搜索和输入框的 `/` Skill 选择器**。两者都需要保留输入焦点、用方向键浏览结果、按 Enter 提交。用 shadcn/ui 的 Command 组织界面，用 GitHub 的 `@github/combobox-nav` 处理候选项导航。弹窗交给 WebKit 原生 `<dialog>`，浮层定位交给 Floating UI。聊天动效单独处理，优先保证流式回复到来时，用户正在读的那一行停在原位。[shadcn Command](https://ui.shadcn.com/docs/components/radix/command) · [GitHub Combobox Navigation](https://github.com/github/combobox-nav) · [Floating UI DOM](https://floating-ui.com/docs/getting-started)

适用范围为 Relay Desk 的 macOS 13+ 本地 WKWebView 界面。以下选型和动效数值是开发建议。当前版本通过 `loadFileURL` 加载应用包里的 HTML、CSS 和 JavaScript，Swift 负责数据和 CLI 执行。[窗口实现](../Sources/Desktop.swift) · [前端入口](../Resources/ui/index.html) · [构建脚本](../build.sh)

## 三个值得借鉴的界面设计

| 参考 | 值得借鉴的细节 | 在 Relay Desk 中的用法 |
| --- | --- | --- |
| shadcn/ui 的 Command 和 Sidebar | 搜索框、结果组、空状态各有位置。侧栏把固定头部、可滚动内容和底部操作分开。 | ⌘K 打开时显示最近对话，输入后显示标题、正文命中片段和项目名。搜索、任务、插件始终可见，只有项目和会话列表滚动。[Command 示例](https://ui.shadcn.com/docs/components/radix/command) · [Sidebar 示例](https://ui.shadcn.com/docs/components/radix/sidebar) |
| GitHub Primer 的 ActionList | 一行可以有前置图标、主标签和独立的末尾操作。列表明确区分单选和多选。 | 项目名称用于展开，行尾 `+` 单独新建对话。Harness 和权限单选，已选项显示勾。Skill 可以选择多项并显示为可移除标签。键盘焦点用轮廓表示，已选状态用勾表示。[Primer ActionList](https://primer.style/product/components/action-list/) |
| Telegram Web A 的消息列表和页面切换 | 更新历史前记住一条消息及其屏幕位置，更新后用位置差修正滚动。切换动画结束时会核对当前页面标识。 | 用户向上读日志时保留原文位置。连续点击 A、B、C 三个会话，最终只能由 C 更新界面和焦点。Telegram Web A 的源码采用 GPLv3，这里借鉴交互规则。[消息锚点源码](https://github.com/Ajaxy/telegram-tt/blob/6002824b6532f3d913997ce496d9ab5f9b86bc22/src/components/middle/MessageList.tsx#L1191-L1192) · [切换源码](https://github.com/Ajaxy/telegram-tt/blob/6002824b6532f3d913997ce496d9ab5f9b86bc22/src/components/ui/Transition.tsx#L282) · [项目许可](https://github.com/Ajaxy/telegram-tt) |

## 组件和样式如何接入

| 组件 | 建议采用 | 开发要点 |
| --- | --- | --- |
| 搜索和编辑弹窗 | 原生 `<dialog>` | 由 `modal()` 调用 `showModal()`，由关闭或取消事件统一收尾。搜索框获得初始焦点。取消时回到触发控件，通过搜索打开会话时则将焦点交给新会话。WebKit 自 Safari 15.4 支持模态对话框。[WebKit 原生 Dialog](https://webkit.org/blog/12209/introducing-the-dialog-element/) · [WAI 模态焦点规则](https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/) |
| ⌘K 结果与 `/` 候选项 | `@github/combobox-nav` | 可绑定到 `input` 或 `textarea`。给结果列表和每个 `role="option"` 唯一 ID，打开时 `start()`，关闭时 `stop()`，替换输入节点前 `destroy()`。以 `combobox-commit` 作为选择入口，设置 `tabInsertsSuggestions: false` 保留 Tab 导航。SQLite 搜索、筛选和处理过期响应继续由应用负责。[用法与选项](https://github.com/github/combobox-nav/tree/v3.0.2#readme) · [WAI Combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/) |
| Harness、权限、Skill 浮层 | `@floating-ui/dom` | 替换 `pop()` 里的空间估算。输入框下方空间不足时用 `flip()` 翻到上方，`shift()` 留出窗口边距。仅在浮层打开时启动 `autoUpdate()`。关闭、换会话或触发按钮被重绘时调用它返回的清理函数。长列表在浮层内滚动。[翻转](https://floating-ui.com/docs/flip) · [边缘避让](https://floating-ui.com/docs/shift) · [定位生命周期](https://floating-ui.com/docs/autoupdate) |
| 通用操作图标 | Lucide Static | 在 `ico()` 的现有调用处接入搜索、文件夹、时钟、箭头等实际使用的 SVG。图标按钮保留中文可访问名称，装饰图标对读屏隐藏。发布时随资源附上 Lucide 及所用 Feather 衍生图标的许可。[静态资源](https://lucide.dev/guide/static) · [图标许可](https://lucide.dev/license) |
| 设置、插件和任务表单 | Basecoat 作为成套样式候选 | 提供普通 HTML 的 Command、Combobox 和表单样式，可按组件加载脚本，预编译文件也可本地分发。适合先选一个设置表单试装，观察它的全局样式是否影响输入框。若采用它的 Combobox，让该组件独占本控件的键盘与弹层事件。[安装与加载顺序](https://basecoatui.com/installation/) · [Combobox 示例](https://basecoatui.com/components/combobox/) |

**兼容性会影响组件选择。** Ventura 发布时搭载 Safari 16.1，Tailwind CSS v4 的官方测试下限是 Safari 16.4，HTML Popover API 则从 Safari 17.0 开始支持。Basecoat 的预编译 CSS 可以省去编译步骤，仍需验证旧 WebKit 的渲染。当前应用可先采用原生 Dialog、Floating UI 和已有 CSS。如果今后将前端迁入 React，再直接引入 shadcn/ui 的组件源码。[Ventura 的 WebKit 版本](https://webkit.org/blog/13399/webkit-features-in-safari-16-1/) · [Tailwind 兼容范围](https://tailwindcss.com/docs/compatibility) · [WebKit Popover 支持](https://webkit.org/blog/14445/webkit-features-in-safari-17-0/) · [shadcn/ui 源码分发方式](https://ui.shadcn.com/docs)

**输入框提示文字的对比度可以直接改善。** 按现有 CSS 色值计算，提示字 `#91958b` 在底色 `#fffefa` 上的对比度约为 **3.03∶1**。改用已有的 `--muted`（`#697068`）并设 `opacity: 1`，同一背景可达 **5.05∶1**，超过普通字号文本的 4.5∶1 门槛。后续可沿用 shadcn 的语义色思路，将正文、辅助文字、选中背景、焦点环分别映射到项目变量，避免菜单各选一种灰色。[当前颜色](../Resources/ui/styles.css) · [shadcn 主题变量](https://ui.shadcn.com/docs/theming) · [WCAG 文本对比度](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)

## 聊天滚动和动画库

**流式回复需要稳定的 DOM 节点。** 当前 `renderMessages()` 用“距底小于 64 px”判断是否跟随输出，并会用 `outerHTML` 替换正在更新的消息。若把入场动画绑定到每个新 DOM 节点，同一条回复会在流式输出时反复入场。建议按 `message.id` 保留外层节点，只更新正文、工具活动和状态。用 `threadId + message.id` 判断一条新消息是否已经播过入场动画。历史回放直接呈现。[当前渲染逻辑](../Resources/ui/app.js) · [Telegram 对底部状态的判断](https://github.com/Ajaxy/telegram-tt/blob/6002824b6532f3d913997ce496d9ab5f9b86bc22/src/components/middle/MessageList.tsx#L1045)

**滚动由阅读位置决定。** 在底部时跟随新增内容。在历史中阅读时，更新前记录首条可见消息的 ID 和顶部坐标，更新后将该消息的坐标差加回 `scrollTop`。这也适用于工具详情展开、较早的消息插入等导致内容增高的情况。此时出现“回到最新”按钮，用户激活后恢复跟随。[Telegram 的位置补偿](https://github.com/Ajaxy/telegram-tt/blob/6002824b6532f3d913997ce496d9ab5f9b86bc22/src/components/middle/MessageList.tsx#L1191-L1192)

以下数值是 Relay Desk 的首轮试用值，可在原生窗口中调整。

| 场景 | 建议动效 | 实现选择 |
| --- | --- | --- |
| 按钮悬停、项目选中 | 沿用 130 ms 颜色过渡，焦点环立即可见 | CSS transition |
| 菜单和搜索弹窗 | 打开时淡入并移动 4 px，约 140 ms。按 Esc 后立即恢复焦点 | 先用 CSS。需要快速反向、打断或接管未完成动画时采用 `motion/mini`，使用完整 `transform` 和 `opacity`。每个浮层保存独立播放句柄。[Motion animate](https://motion.dev/docs/animate) |
| 新消息和流式输出 | 新收到的消息首次出现时淡入约 120 ms。后续文字更新直接显示，停止按钮立即响应 | 按消息 ID 触发。工具执行进度更新文字，读屏状态仅在开始、结束或失败时播报 |
| 任务增删或侧栏排序 | 需要提示行位置变化时，可试用 150 ms 排列过渡 | `@formkit/auto-animate` 适合有稳定直接子节点的列表，默认尊重减少动态效果设置。先让列表行按 ID 复用，再选一个低频列表试用。[AutoAnimate 工作方式](https://auto-animate.formkit.com/) |

系统打开“减弱动态效果”时，CSS 通过 `prefers-reduced-motion` 直接呈现最终状态，JavaScript 通过 `matchMedia` 走相同路径。快速切换会话时取消旧动画，以当前会话 ID 核对完成回调。保存表单、显示错误和恢复焦点都在业务事件里完成，动画中途取消也能生效。[W3C 减弱动态效果](https://www.w3.org/WAI/WCAG22/Techniques/css/C39) · [Motion 播放控制](https://motion.dev/docs/animate#controls)

## 接入顺序与验收

第三方前端依赖建议锁定版本，在开发或构建时将选用模块打成浏览器普通脚本，随 `Resources/ui/` 一起打包。例如用 esbuild 输出 IIFE，通过本地 `<script defer>` 加载。这样沿用现有的本地文件读取范围及 `script-src 'self'`，安装后的界面可断网启动。选用包的版权和许可随产物分发。[应用入口和 CSP](../Resources/ui/index.html) · [esbuild 浏览器输出格式](https://esbuild.github.io/api/#format-iife)

| 建议提交顺序 | 单元测试 | 原生 WKWebView 集成验收 |
| --- | --- | --- |
| 1. 搜索弹窗和 Skill 候选 | 逆序返回两次搜索，只接受最新结果。输入法组字时按 Enter 保留候选，选定 Skill 的事件只处理一次。 | ⌘K 打开后输入框有焦点，方向键导航，Esc 回到原控件。输入 `/` 选中 Skill 后草稿仍在，未发送消息。用 VoiceOver 检查当前候选可读。 |
| 2. 浮层定位、图标和表单 | 校验选中值、停用原因和按钮名称。确认旧浮层关闭后定位订阅已释放。 | 在最小窗口 745 × 530、长列表和窗口缩放下操作，最后一个选项可达。仅用键盘可完成切换 Harness、权限和保存表单。 |
| 3. 消息锚点和动效 | 同一消息 ID 收到多次更新只入场一次。减少动态效果时直接进入最终状态。旧会话的完成回调无法改动新会话。 | 模拟 100 次流式更新。停在底部能看到末尾，向上阅读时同一行漂移目标 ≤ 2 CSS px。连续切换会话后可立即在最后一个会话输入。 |

每个功能分别运行 `./test.sh` 和 `./test.sh --desktop`，通过后提交。DOM 和状态用例放在现有前端测试旁，窗口级操作放进 `flow.js`。发布前用最低支持的 WebKit 和当前系统各走一遍搜索、浮层与流式阅读流程。[测试入口](../test.sh) · [前端单测](../Tests/desktop/view.test.cjs) · [原生窗口用例](../Tests/desktop/flow.js)
