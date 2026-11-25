# Codex 通用配置备份

来源：`~/.codex`。这里只保存可迁移的全局配置，不是当前配置目录的完整镜像。

包含：

- `config.toml`：模型、审批策略、功能、界面偏好、agent 注册、插件和公开/本地命令 MCP 定义。
- `AGENTS.md`、`agents/`、`rules/default.rules`：全局指令、自定义 agent 和通用命令规则。
- `hooks.json`、`hooks/`、`herdr-agent-state.sh`：已配置 hook 及其本地依赖，包括 GitNexus refresh guard 和测试。

排除：`projects`、hook 信任/启停记录、`auth.json`、会话、历史、记忆内容、数据库、缓存、插件安装产物、内置 skills，以及机器路径和本机 MCPM profile。

主目录引用已转换为 `$HOME`、`~` 或 `os.homedir()`；CCMux 状态目录支持 `XDG_CONFIG_HOME`。Edge 可执行路径、额外可写目录和 MCPM profile 需按机器补充。工作区约定仍是 `~/workspace`、`~/workspace.ord`。

恢复时只合并需要的设置，保留目标机器已有的 `projects` 和本地配置；不要直接覆盖运行中的完整 `config.toml`。本次仅备份，没有执行 Stow 或替换 `~/.codex`。后续执行 `ai` 包的 Stow 时也应先检查配置文件冲突。

新增 hook 需要在 Codex 的 Settings > Hooks（CLI：`/hooks`）中重新信任；历史信任状态不随备份迁移。CCMux/Herdr 集成依赖对应工具，未使用时可关闭这些 hook。

GitNexus guard 回归检查：

```sh
node --test ~/.codex/hooks/gitnexus-refresh-guard/guard.test.cjs
```
