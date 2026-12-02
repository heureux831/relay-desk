# Relay Desk

在一个 macOS 窗口里使用 Codex、Claude Code、Gemini CLI、OpenCode、GitHub Copilot CLI 和 Cursor Agent。每个项目可以有多段对话，临时问题可以开一段带独立工作目录的聊天。

![项目对话、工具栏及多个项目文件夹](docs/workspace.png)

截图来自原生窗口，使用本地演示项目和示例对话。[深色工作台](docs/workspace-dark.png) · [输入框菜单](docs/context-menu.png) · [外观设置](docs/appearance.png) · [通用设置](docs/settings-general.png) · [编程工具](docs/coding-tools.png) · [项目文件夹](docs/project-folders.png) · [本轮记忆](docs/memory-preview.png) · [记忆管理](docs/memory-library.png)

## 开始使用

开发版支持 macOS 13 或更新版本。在安装了 Xcode Command Line Tools 的 Mac 上，从仓库根目录运行以下命令即可打开桌面窗口。启动脚本用 Swift 解释执行源码，直接加载本地界面资源。模型执行需要至少一种已经安装并登录的 CLI。

```sh
./run.sh
```

1. 点「新建对话」开始独立聊天，或打开项目文件夹，点项目旁的 **＋**。输入框右下可选择执行者和权限。每份编程工具配置都自带一个无角色 Agent。
2. 在「Agent → 任命 Agent」中描述岗位，检查草案里的职责、边界、编程工具、工具和启动审批，保存后即可使用。输入 **@** 搜索岗位，选中后输入框上方会显示本轮接收者。下一轮普通消息仍交给对话的默认 Agent。
3. 点输入框左下的 **＋** 可指定本轮 Agent、选择技能、查看本轮记忆。输入 **/** 也可直接搜索技能。默认 **Enter** 发送、**Shift + Enter** 换行。启用「每轮启动前确认」的角色会先展示本轮权限、目录和技能，拒绝后保留草稿。
4. 对话行尾的 **···** 可以重命名，或将对话置顶在所属项目或独立对话分组。按 **⌘K** 可搜索标题和正文。侧栏「用量」可按日期、编程工具、Agent、项目和对话筛选。点一条运行能查看当时的角色、权限、耗时和 CLI 报告的 Token，也可跳到原消息。缺失值标为未提供，单价试算单独显示。

## 工作台设置

按 **⌘,** 或点侧栏底部的「设置」。在「通用」中指定新对话的默认编程工具，也可沿用上次选择。发送键有三种模式，可以让多行消息或所有消息都需要 **⌘ Enter** 才发送。返回对话会恢复当前草稿。

在「外观」中选择跟随系统、浅色或深色。跟随系统会随 macOS 外观即时变化。侧栏可以使用标准或紧凑间距。这些偏好保存在当前工作台，重启后继续生效。

## 项目文件夹

在侧栏「项目」旁点 **＋**，可在原生选择器中多选目录。项目行的 **···** 和对话顶部的文件夹按钮都可打开管理面板，继续添加、移出或切换主目录。主目录用于启动进程和发现项目技能。已有对话、日程保持原有项目归属，下一轮采用更新后的目录。一个文件夹可被多个项目附加，只能作为一个项目的主目录。

Codex 在只读模式收到目录路径并沿用只读沙箱，编辑模式显式挂载附加目录。Claude Code、Gemini CLI 和 GitHub Copilot CLI 使用各自的附加目录参数。OpenCode、Cursor Agent、自定义命令目前只传入主目录，输入框会显示实际范围。各工具自身还会应用本机的权限规则。[交互依据和设计](docs/workspace-design.md)

## 记忆

在侧栏「记忆」中新增一条，也可将鼠标移到消息上，点书签按钮「保存为记忆」，编辑后保存。个人记忆可跨项目使用，项目记忆在项目内共享，对话记忆仅随指定对话发送。记忆列表支持暂停、恢复、编辑和删除。

发送前点输入框 **＋ → 本轮记忆**，可预览实际条目或仅为本轮关闭。每条最多 1200 字，每轮最多 6000 字正文，按对话、项目、个人的顺序优先选取，同范围优先最近修改的完整条目。自动任务使用个人和所属项目的启用记忆。条目保存在本地数据库，发送时会交给接收这轮消息的编程工具。编辑或删除从后续轮次生效，已发送的历史和各 CLI 自带的记忆分别管理。

## 配置编程工具

打开「设置 → 编程工具」。输入框的工具菜单和缺少命令时的提示也可以直接打开这一页。每个配置独立保存 CLI 命令和可选模型，同一种 CLI 可以建立多份配置。绿色状态表示可执行文件已找到。模型账号、额度和登录由各 CLI 管理。

| 编程工具 | 默认命令 | 输入框可选的执行方式 |
| --- | --- | --- |
| Codex | `codex` | 只读沙箱、工作区写入沙箱 |
| Claude Code | `claude` | 读取和搜索工具，或增加编辑、写入工具 |
| Gemini CLI | `gemini` | Plan、Auto Edit，可额外选择在本次 CLI 进程信任目录 |
| OpenCode | `opencode` | Plan 或 Build agent，沿用 OpenCode 权限规则 |
| GitHub Copilot CLI | `copilot` | 限定为查看和搜索工具，或增加文件创建、编辑工具 |
| Cursor Agent | `cursor-agent` | Ask、Plan 或 Agent 模式，沿用 Cursor 的本机审批规则 |
| 自定义命令 | 自行填写 | 标准输入传入指令，标准输出作为回复，权限由该命令管理 |

如果从 Finder 启动后找不到命令，可在设置中填写终端里 `command -v 命令名` 显示的绝对路径。使用 `agent` 命令的 Cursor 安装也可在此指定。自定义命令的启动参数每行一个，按字面值传给程序。从终端启动 `./run.sh` 会将该终端环境传给 CLI。

Claude Code 和 Copilot 的任命表单可选择当前模式的工具子集。其余协议显示原生模式控制的范围。角色、职责和授权范围相同的连续运行可用原生会话 ID 续聊。切换编程工具、模型、权限或 Skill 组合时，工作台会把最近的用户和助手消息交给新进程，上限为 60 条、60,000 个字符。本地保存完整聊天记录。自定义命令每轮使用这种历史传递方式。

## Skills 和插件

工作台读取个人及项目目录里的 `SKILL.md`，包括 `.agents/skills` 和各编程工具的技能目录。随应用提供的「开发工作流」插件包含项目梳理、改动审阅和任务规划三个 Skills。

在「插件」中选择「导入插件」，可导入单个 Skill 目录或包含 `skills/<名称>/SKILL.md` 的本地插件包。支持读取 `plugin.json`、`.codex-plugin/plugin.json` 和 `.claude-plugin/plugin.json` 中的名称、描述。插件开关控制其技能是否出现在 Relay Desk 的选择器中。选中的技能正文和资源目录会一同交给本轮编程工具。当前插件入口支持 Skill 包。

## 自动任务和数据

在「自动任务」里设置指令、项目、编程工具、权限和本机时间。支持每小时、每天及周一至周五，可暂停、立即执行和查看上次记录。到点时会创建一段新对话。**调度器随应用运行**，退出期间错过的同一任务在下次打开时合并补跑一次。

会话、项目、插件配置和任务日程保存于 `~/Library/Application Support/Relay Desk/workspace.sqlite3`。独立聊天的工作目录位于同级 `workspaces/<会话 ID>/`，项目聊天直接使用选定的文件夹。模型请求由选中的 CLI 发送给其配置的服务。

## 测试

测试需要 Xcode Command Line Tools、Node.js 18+ 和 Python 3。

```sh
./test.sh              # 单元测试、SQLite 和 CLI 子进程集成测试
./test.sh --desktop    # 直接从源码资源验证原生 WKWebView 用户流程
./test.sh --installed  # 加测本机支持的客户端
./test.sh --installed opencode  # 单独验证指定的真实客户端
./test.sh --installed copilot   # 通过 Copilot 的本地模型端点验证
```

六个内置适配器都有参数映射、事件解析和子进程协议测试。`--installed` 使用临时配置，将真实 CLI 接到仅监听本机的模型测试服务，验证首轮对话与原生续聊。OpenCode（v1、v2）和 GitHub Copilot CLI 都会在第一轮收到随机口令，第二轮由新进程恢复同一会话，答对口令即验证历史已恢复。Copilot 使用自定义模型端点和离线模式，运行摘要缺少 Token 时，用量页显示未提供。指定单个客户端时，缺少可执行文件会使测试失败。同时安装 Codex 和 Claude 时，`--installed` 也会从原生窗口发起跨编程工具派单，验证工具实际放行与拒绝，再启动第二个进程检查用量和历史。每次推送和拉取请求都会在 GitHub Actions 中运行单元、集成和原生窗口测试。

## 大版本构建

大版本功能完成并通过测试后，在 GitHub Actions 中手动运行 **Build macOS milestone**。工作流会对选定版本重新运行测试，生成通用应用包，校验签名、架构和最低系统版本，并上传 `Relay-Desk-macOS.zip`。本地构建同一应用可在仓库目录运行 `./build.sh`，产物位于 `build/Relay Desk.app`。

设计决策、适配能力和迁移验收见开发文档。交互问题及其修复证据见体验走查。[工作台设计](docs/agent-workbench.md) · [桌面体验走查](docs/ux-review.md)

本轮分模块审查记录了权限、目录、记忆、调度和历史数据等边界的触发条件、修复结果及回归用例。[分模块代码审查](docs/module-review.md)

## 设计与协议参考

工作台借鉴了 T3 Code 的本地多编程工具组织方式及 Codex 的项目会话交互。[T3 Code](https://github.com/pingdotgg/t3code) · [Codex 桌面功能](https://developers.openai.com/codex/app/features)

各适配器使用官方的非交互接口。[Codex](https://developers.openai.com/codex/noninteractive) · [Claude Code](https://code.claude.com/docs/en/headless) · [Gemini CLI](https://geminicli.com/docs/cli/headless/) · [OpenCode](https://opencode.ai/docs/cli/commands) · [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference) · [Cursor Agent](https://prod.cursor.com/docs/cli/reference/output-format)
