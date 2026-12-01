# 项目、输入框与记忆

## 产品对照

| 产品 | 观察到的交互 | Relay Desk 的取舍 |
| --- | --- | --- |
| T3 Code | 侧栏组织会话；独立对话有自己的工作目录。输入框用斜杠调用技能，项目设置可以挂载外部仓库。[会话侧栏](https://github.com/pingdotgg/t3code/blob/main/docs/user/thread-sidebar.md) · [输入框](https://github.com/pingdotgg/t3code/blob/main/docs/user/composer.md) · [多仓库项目](https://github.com/pingdotgg/t3code/blob/main/docs/user/multi-repo-projects.md) | 侧栏将常用命令、项目和独立对话分组。项目行的加号新建对话，文件夹按钮打开项目设置。在输入框保留当前编程工具、权限和技能。[T3 Code 权限菜单](https://github.com/pingdotgg/t3code/blob/main/docs/user/permission-modes.md) |
| Codex | 项目菜单可添加文件夹、指定主目录。新对话从主目录启动，项目级技能等配置从主目录发现。[项目与对话](https://learn.chatgpt.com/docs/projects) | 项目拥有稳定 ID，文件夹配置与对话、自动任务的归属分开。主目录决定进程工作目录和项目技能来源，其他目录按所选工具的原生能力传入。 |
| Claude Code | 用户可以按范围维护长期指令，通过记忆入口查看、编辑已保存内容，也可控制自动记忆。[记忆文档](https://code.claude.com/docs/en/memory) | 在工具之间共享用户明确保存的记忆。输入框提供本轮预览和开关，修改一条记忆即可影响之后的适用对话。 |

## 工作区操作

- 侧栏的新建和搜索使用带快捷键的命令行样式。页面主按钮用于当前页的创建动作，行尾按钮只作用于该行。图标按钮提供名称、悬停提示和键盘焦点。
- 项目保留一个主文件夹，支持继续添加、设为主目录和移出。移出只更新工作台配置。独立聊天继续使用独立工作目录。
- 每轮启动前从当前项目解析目录。工具不能接收附加目录时展示实际使用范围。目录变更后重新建立原生会话，让下一轮使用新的目录配置。

## 记忆生命周期

- 记忆由用户录入或从一条消息中明确保存。个人记忆适用于所有对话，项目记忆适用于项目内所有对话，对话记忆只在对应对话中可用。
- 输入框可查看本轮将使用的条目、关闭本轮记忆。每条记忆可编辑、暂停、恢复或删除。条目保存在工作台的本地 SQLite 数据库，仅生效的条目随请求交给所选编程工具。
- 采用确定性选取，优先对话，其次项目、个人。预览和发送共用同一套范围和长度规则。记忆变化后刷新原生会话，既有聊天记录继续保留。
- 这些操作管理 Relay Desk 保存的记忆。每个编程工具自己的配置和历史仍由该工具管理。

## 各编程工具收到的目录

| 工具 | 附加目录如何生效 |
| --- | --- |
| Codex | 只读轮次传入路径并保留只读沙箱。工作区编辑模式为每个附加目录传一个显式可写参数。[CLI 参数](https://developers.openai.com/codex/cli/reference) |
| Claude Code | 逐个传入附加目录，所选工具白名单和原生权限继续生效。[CLI 参数](https://code.claude.com/docs/en/cli-reference) |
| Gemini CLI | 为每个附加目录单独传参，保留本轮模式。CLI 会拆分逗号，路径含逗号时发送前提示更换工具或调整目录。[配置](https://geminicli.com/docs/get-started/configuration/) |
| GitHub Copilot CLI | 逐个传入附加目录，原有工具授权继续生效。[CLI 参数](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference) |
| OpenCode、Cursor Agent、自定义命令 | 本版本通过工作目录传入主文件夹，多目录项目在输入框标明这一范围。 |
