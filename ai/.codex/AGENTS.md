# 浏览器偏好

- 浏览器操作默认使用 Microsoft Edge。任务明确要求其他浏览器时按任务执行；Edge 不可用时说明原因。
- Playwright 使用 `channel: "msedge"`，Playwright MCP 使用 `--browser=msedge`；Puppeteer/CDP 使用已安装的 Edge 可执行文件。截图和浏览器检查脚本沿用 Codex 注入的 `ARCHIFY_CHROME`、`CHROME_PATH`、`PUPPETEER_EXECUTABLE_PATH`。
- OpenCLI 使用已验证的 Edge profile：`--profile edge`（Codex 命令环境已设置 `OPENCLI_PROFILE=edge`）。连接失败时恢复 Edge 扩展连接；不自动切换到其他浏览器的登录态。
- skill 中泛称的 Chrome/Chromium 按上述 Edge 偏好执行；`chrome.*` 扩展 API、Chrome DevTools Protocol 和命令名称保持原样。
- 视频下载使用 Edge Cookie；直接调用 yt-dlp 时显式指定 `--cookies-from-browser edge`。OpenCLI 视频下载助手缺少有效 Cookie 文件时会回退到 Chrome Cookie，应使用已授权的 Edge Cookie 文件或直接调用 yt-dlp。

# GitNexus 索引维护

- 在 `$HOME/workspace.ord`、`$HOME/workspace` 内刷新本地 GitNexus 索引时，首次 `exec_command` 就使用 `sandbox_permissions: "require_escalated"`，运行 `bunx gitnexus@latest analyze --index-only`，`workdir` 指向需要更新的实际仓库或 worktree。沿用现有 `auto_review.extra_policy`，无需再次询问用户。
- 普通沙箱出现 `EPERM`、`PermissionDenied`、Bun tempdir 或 `~/.gitnexus/registry-lock` 写入失败时，改用上述自动审批路径重试；自动审批明确拒绝时如实报告原因，遵守拒绝决定。
- 刷新结束后核对该 worktree 的 `.gitnexus/gitnexus.json`（兼容 `meta.json`）：`repoPath` 指向当前仓库，`lastCommit` 等于当前 `git rev-parse HEAD`，才可报告刷新成功。后台运行或仅退出码为零都不能替代该检查。
- `GitNexus refresh guard` 的 Stop 提醒表示结束前仍缺索引更新：按上述路径完成并核对。持续外部故障要明确报告，不能伪造索引元数据；用户明确要求跳过或停止时遵从用户指令。
