# Agent 工作台开发设计

## 一手资料中的实际操作

| 产品 | 从入口到结果 | 中断后的处理 |
| --- | --- | --- |
| T3 Code | Welcome 或 Settings → Providers 配置本机已登录的 coding agent。New thread 在有多个项目时提供项目选择器；项目行有单独的新建入口。选 No project 会获得独立目录。输入框的 `/` 提供命令和技能，`$` 可直接查找技能。 | 缺少可用 provider 时先回 Providers 完成安装或登录；技能配置变动后可从命令面板重启 agent session。原会话仍可在侧栏打开。[安装](https://github.com/pingdotgg/t3code/blob/main/docs/user/install.md) · [项目与会话](https://github.com/pingdotgg/t3code/blob/main/docs/user/thread-sidebar.md) · [输入框](https://github.com/pingdotgg/t3code/blob/main/docs/user/composer.md) |
| Codex 桌面 | 在聊天输入框用斜杠打开命令，Search chats 可通过标题或支持的正文命中重新打开聊天。沙箱确定可访问的资源，审批策略决定额外操作向谁请求授权。桌面显示审批状态。 | 遇到沙箱外操作时，交互策略可发起授权请求；拒绝后该操作无法执行。非交互的 never 策略会保持既定沙箱。这里需要在 UI 上分别说明工具范围和审批时点。[桌面命令](https://developers.openai.com/codex/app/commands) · [审批与沙箱](https://developers.openai.com/codex/agent-approvals-security) |
| Claude Code Desktop | 新会话在输入框下选环境、项目、权限和模型；按 Enter 开始。输入框的加号能发现 skills。运行中可点停止并补充指令。 | 在权限提示中允许或拒绝具体动作，或在输入框附近调整后续权限模式。工具可见性、权限规则和执行环境各有作用。[Desktop 操作指南](https://code.claude.com/docs/en/desktop) · [权限规则](https://code.claude.com/docs/en/permissions) |
| Claude 自定义 subagent | 用户描述职责、范围和工具，Claude 可将定义写入个人或项目的 agent 文件。用户检查名称、描述、工具、模型及系统提示，然后按名称委派。 | 修改定义后重新选择 agent，核对当前作用域与生效配置。定义和主会话分开，子任务有自己的上下文。[官方创建与复核示例](https://code.claude.com/docs/en/sub-agents) |

## Relay Desk 的交互决定

1. 左栏保留独立对话与项目树，在固定导航提供搜索、Agent、自动任务、插件、用量。项目的展开与新建是两个按钮。⌘K 显示最近对话，输入查询后显示命中片段与项目名。取消时返回触发控件，选中结果后焦点进入聊天。
2. 使用本地 WebKit 的模态对话框、表单、按钮与可访问候选列表。方向键浏览，Enter 选择，Esc 返回；中文组字期间候选键交给输入法。缩小窗口时列表可滚动。消息按数据库 ID 更新，用户上翻时保存可见消息及其相对位置，底部用户随流式输出阅读。系统减弱动态效果时跳过位移动画。[组件和动效指南](ui-components-and-motion.md)
3. Agent 绑定一份具体的 Harness 配置。每个配置自带无角色基础 Agent。任命入口先收集自然语言岗位描述，再在本机生成可编辑草案；用户检查职责、边界、Harness、模式、工具和审批后保存。无需模型账户即可起草。停用保留历史，可重新启用。
4. 新对话的接收者按钮选择默认 Agent。输入 `@` 搜索、选择后显示本轮接收者；可在发送前移除。一次 @ 派单完成后，普通消息回到会话默认 Agent。角色文本加入指令，真正的权限由启动参数限制。缺少 CLI 时保留草稿，引导到设置修改路径。
5. 「每轮先确认」在创建 CLI 进程前展示接收者、工作目录和工具范围。拒绝或取消可返回草稿；每次同意仅对本次请求生效。默认 Agent 可以在输入框切换原生模式，任命 Agent 使用已保存配置。CLI 有额外拒绝权。自动任务继续使用其已保存的 Harness 和权限配置。

## 适配器与可执行边界

| 配置 | 执行模式 | 可承诺的工具范围 |
| --- | --- | --- |
| Codex | read-only / workspace-write，非交互禁止升级 | CLI 沙箱；逐工具编辑器关闭。[Codex exec](https://developers.openai.com/codex/noninteractive) |
| Claude Code | plan / acceptEdits | 使用 `--tools` 限制 Read、Glob、Grep、Edit、Write 的子集，禁用额外 MCP；只读模式排除写工具。[CLI 参数](https://code.claude.com/docs/en/cli-reference) |
| Gemini CLI | plan / auto_edit，显式选择是否信任本轮目录 | CLI 模式与目录信任。无法信任时提示切换已信任目录或明确选择信任选项。[无头运行](https://geminicli.com/docs/cli/headless/) |
| OpenCode | plan / build | 使用原生 agent 与本机规则。[CLI](https://opencode.ai/docs/cli/) |
| GitHub Copilot CLI | read / edit | 已知工具的子集映射到 available-tools 与对应的 allow-tool 权限。[程序化接口](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference) |
| Cursor Agent | ask / plan / agent | 使用 CLI 模式与本机规则。[CLI 参考](https://cursor.com/docs/cli/reference/output-format) |
| 自定义 stdio | CLI 自管 | 按字面值提供配置的启动参数。界面明确说明命令自行管理工具。 |

Swift 在保存和启动时共用能力校验。拒绝未知模式、未知工具和不支持的组合。授权绑定实际配置、请求内容和目标会话；进程启动前重新读取配置。切换角色、工具、权限、模型、可执行文件或 Skill 将使用新的原生上下文，交接只传可见对话正文。

## 持久化和计量

- SQLite 中 Agent 使用固定 ID 与 harnessId 关联。内置基础 Agent ID 由配置 ID 确定。会话保存 defaultAgentId；每次运行用助手消息 ID 唯一标识，记录实际执行者、配置快照、开始与结束、状态及指标。改名或停用使用原 ID，历史读取快照。
- 旧库采用事务内追加表、列和索引，按会话原有 harnessId 建立默认基础 Agent。旧回复已有的 Harness 名称、权限和内容保留；无法还原的执行人、耗时和 Token 显示未知。启动时中断的运行保留已落盘数据。
- 用量按开始时间、Harness 配置、Agent、项目和会话筛选，从单次运行可返回对话。指标以 CLI 的终态汇总或带稳定 ID 的独立步骤记录为准。重复终态覆盖相同运行、同一步只计一次。重试另开运行。缓存与供应商输入的包含关系列在详情。缺字段用未知，明确的 0 保留。供应商报告费用与用户按单价试算的金额分别标注。

## 可执行验收

| 场景 | 验收条件 |
| --- | --- |
| 键盘和快速切换 | 搜索与候选可使用方向键，组字 Enter 不发送，Esc 恢复焦点；旧异步结果无法覆盖新会话。 |
| 流式阅读 | 多次增量保留相同消息节点；历史不重新入场，滚动锚点误差不超过 2 CSS px，回到最新后持续跟随。 |
| 任命及迁移 | 新旧数据库都有每份配置的基础 Agent；草案可编辑、停用和恢复，重新打开库后仍可用。 |
| 实际派单 | Codex 项目对话里 @ 使用 Claude 的后端开发；检查真实子进程接收的角色、工具范围及审核结果。下轮回到 Codex，切换权限后无法复用旧授权。 |
| 计量 | 重复终态、没有指标、停止、重试与重启均有测试。用量筛选定位到实际运行，并回到对应会话。 |
| 交付 | 每项功能通过单元和集成测试后单独提交。桌面使用真实 WKWebView，已安装 CLI 接本机模型测试服务。日常运行源码；大版本完成后单独构建发布包。 |
