# Relay Desk

在一个 macOS 窗口里使用 Codex、Claude Code、Gemini CLI、OpenCode、GitHub Copilot CLI 和 Cursor Agent。每个项目可以有多段对话，临时问题可以开一段带独立工作目录的聊天。

![Relay Desk 的中文桌面界面](docs/workspace.png)

## 开始使用

在 macOS 13 或更新版本上，将已构建的 `Relay Desk.app` 拖到「应用程序」中，安装并登录至少一种想使用的 CLI，再打开工作台。通用应用包支持 Apple Silicon 和 Intel Mac。

1. 点「新建对话」开始独立聊天，或点「打开项目文件夹」，再点项目旁的 **＋** 新建项目对话。
2. 在输入框底部选择 Harness 和权限。输入 **/** 或点 **Skill** 可搜索并附加多项技能。
3. 按 **Enter** 发送，**Shift + Enter** 换行。回复显示执行活动，运行期间可点击停止按钮。
4. 用 **⌘K** 搜索会话标题和消息正文，按方向键选结果，按 Enter 返回相应会话。

## 配置 Harness

打开左下角「Harness 设置」或按 **⌘,**。每个配置独立保存 CLI 命令和可选模型，也可以为同一种 CLI 建立多份配置。绿色状态表示可执行文件已找到。模型账号、额度和登录由各 CLI 管理。

| Harness | 默认命令 | 输入框可选的执行方式 |
| --- | --- | --- |
| Codex | `codex` | 只读沙箱、工作区写入沙箱 |
| Claude Code | `claude` | 读取和搜索工具，或增加编辑、写入工具 |
| Gemini CLI | `gemini` | Plan、Auto Edit，可额外选择在本次 CLI 进程信任目录 |
| OpenCode | `opencode` | Plan 或 Build agent，沿用 OpenCode 权限规则 |
| GitHub Copilot CLI | `copilot` | 限定为查看和搜索工具，或增加文件创建、编辑工具 |
| Cursor Agent | `cursor-agent` | Ask、Plan 或 Agent 模式，沿用 Cursor 的本机审批规则 |
| 自定义命令 | 自行填写 | 标准输入传入指令，标准输出作为回复，权限由该命令管理 |

如果从 Finder 启动后找不到命令，可在设置中填写终端里 `command -v 命令名` 显示的绝对路径。使用 `agent` 命令的 Cursor 安装也可在此指定。自定义命令的启动参数每行一个，按字面值传给程序。需要 shell 环境变量的 CLI 也可以从相同的终端启动 `"./build/Relay Desk.app/Contents/MacOS/RelayDesk"`。

同一配置会用原生会话 ID 续聊。切换 Harness、模型、权限或 Skill 组合时，工作台会把最近的用户和助手消息交给新进程，上限为 60 条、60,000 个字符。本地保存完整聊天记录。自定义命令每轮使用这种历史传递方式。

## Skills 和插件

工作台读取个人及项目目录里的 `SKILL.md`，包括 `.agents/skills` 和各 Harness 的技能目录。随应用提供的「开发工作流」插件包含项目梳理、改动审阅和任务规划三个 Skills。

在「插件」中选择「导入插件」，可导入单个 Skill 目录或包含 `skills/<名称>/SKILL.md` 的本地插件包。支持读取 `plugin.json`、`.codex-plugin/plugin.json` 和 `.claude-plugin/plugin.json` 中的名称、描述。插件开关控制其技能是否出现在 Relay Desk 的选择器中。选中的技能正文和资源目录会一同交给本轮 Harness。当前插件入口支持 Skill 包。

## 自动任务和数据

在「自动任务」里设置指令、项目、Harness、权限和本机时间。支持每小时、每天及周一至周五，可暂停、立即执行和查看上次记录。到点时会创建一段新对话。**调度器随应用运行**，退出期间错过的同一任务在下次打开时合并补跑一次。

会话、项目、插件配置和任务日程保存于 `~/Library/Application Support/Relay Desk/workspace.sqlite3`。独立聊天的工作目录位于同级 `workspaces/<会话 ID>/`，项目聊天直接使用选定的文件夹。模型请求由选中的 CLI 发送给其配置的服务。

## 测试

测试需要 Xcode Command Line Tools、Node.js 18+ 和 Python 3。

```sh
./test.sh              # 单元测试、SQLite 和 CLI 子进程集成测试
./test.sh --desktop    # 直接从源码资源验证原生 WKWebView 用户流程
./test.sh --installed  # 加测已安装的 Codex、Claude Code、Gemini CLI
```

六个内置适配器都有参数映射、事件解析和子进程协议测试。`--installed` 使用临时配置，将真实 CLI 接到仅监听本机的模型测试服务，验证首轮对话与原生续聊。每次推送和拉取请求都会在 GitHub Actions 中运行单元、集成和原生窗口测试。

## 大版本构建

大版本功能完成并通过测试后，在 GitHub Actions 中手动运行 **Build macOS milestone**。工作流会对选定版本重新运行测试，生成通用应用包，校验签名、架构和最低系统版本，并上传 `Relay-Desk-macOS.zip`。本地构建同一应用可在仓库目录运行 `./build.sh`，产物位于 `build/Relay Desk.app`。

## 设计与协议参考

工作台借鉴了 T3 Code 的本地多 Harness 组织方式及 Codex 的项目会话交互。[T3 Code](https://github.com/pingdotgg/t3code) · [Codex 桌面功能](https://developers.openai.com/codex/app/features)

各适配器使用官方的非交互接口。[Codex](https://developers.openai.com/codex/noninteractive) · [Claude Code](https://code.claude.com/docs/en/headless) · [Gemini CLI](https://geminicli.com/docs/cli/headless/) · [OpenCode](https://opencode.ai/docs/cli/commands) · [GitHub Copilot CLI](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference) · [Cursor Agent](https://prod.cursor.com/docs/cli/reference/output-format)
