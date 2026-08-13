# Codex 通知与在线朗读项目

[简体中文](README.md) | [English](README.en.md)

这是 Windows 上 Codex 通知、在线神经语音朗读和朗读打断功能的正式项目。

## 当前能力

- Codex 回合结束时发送 Windows 通知。
- 通知保留原有 JSON 单参数接口，并快速返回。
- 使用 Microsoft Edge Neural TTS 朗读 Codex 回复。
- 提供 WPF 图形设置界面，支持中英文切换、左右分栏、事件矩阵和短时过渡动效。
- WPF 基础页显示实时朗读状态、当前片段和片段进度，并可直接打断朗读。
- WPF 每次设置操作调用隐藏的 PowerShell 7 broker；不会弹出额外控制台窗口。
- 完整回复按段落和句子分成朗读片段，默认每片最多 600 字符，可在设置中调整。
- Edge TTS 播放当前片段时预取下一片，减少片段之间的网络等待。
- 声音、状态播报、回复朗读可按五类事件分别控制。
- WPF 基础页提供独立的“子 agent”三通道开关；默认不朗读子 agent，原生系统通知仍保留。
- 无法确认会话来源时，声音、状态播报和回复朗读严格静默；主线程确认后继续使用普通朗读设置。
- 新任务自动取消旧任务。
- Edge TTS 默认每个片段最多等待 30 秒，失败后重试一次；超时和重试次数可配置。
- 朗读前清理 Markdown 加粗、斜体、删除线、链接、列表标记和代码块。
- Ctrl+Alt+S 默认立即停止朗读；可在 WPF 基础页或 PowerShell 回退菜单中修改或禁用。
- Ctrl+Alt+Shift+S 退出快捷键监听器。

## 安装

完整的 WPF 安装需要 Windows、PowerShell 7 和 .NET 10 Desktop Runtime。Edge 在线语音默认启用，只有选择 Edge 引擎或运行在线语音测试时才需要 Python 和 `edge-tts`；选择系统语音时不需要这两项。播放优先使用 FFmpeg `ffplay`，未安装时自动回退到随项目部署的 Windows WPF `MediaPlayer`。设置窗口使用透明的 WPF 自绘玻璃背景（中性渐变、环境层、边缘高光和半透明面板）；Windows App SDK 1.8 不附着到 WPF 根窗口，避免外部 Desktop Acrylic 合成层覆盖界面内容。项目不会自动下载 Python 包；缺少依赖时，安装脚本和图形界面会显示说明。

## 快速开始

```powershell
git clone https://github.com/SuMuxi233/codex-notify-project.git
Set-Location .\codex-notify-project
```

如果使用 Edge 在线语音，请使用项目将要发现或配置的 Python 安装依赖：

```powershell
python -m pip install edge-tts
```

如果系统使用 `py` 启动器，可以将上面的 `python` 替换为 `py`。

先发布 WPF 设置界面，再安装运行时：

```powershell
pwsh -File .\build-notify-ui.ps1
```

```powershell
pwsh -File .\install-notifications.ps1
```

安装脚本会部署运行时、创建桌面快捷方式，并询问是否创建开始菜单入口。它会创建或保留用户设置，不会自动修改 Codex 的 `config.toml`。请按照 [操作说明](docs/operations.md) 手动确认 notify 配置。

卸载时运行：

```powershell
pwsh -File .\uninstall-notifications.ps1
```

卸载只删除项目管理的运行时文件，保留用户设置和备份。

## 注册 Codex notify

安装脚本不会覆盖你的 `%USERPROFILE%\.codex\config.toml`，因为其中可能已经包含 Codex 原生通知转发或其他用户自定义链路。首次安装后，请确认现有 `notify` 配置同时满足以下条件：

- 事件包含 `turn-ended`；
- 命令链最终调用 PowerShell 7 执行 `%USERPROFILE%\.codex\notify\codex-notify.ps1`；
- 原有的 native notification 转发仍由你的现有配置或项目设置保留。

可以先用下面的命令做字符串级检查；它不会修改配置：

```powershell
$config = Join-Path $env:USERPROFILE '.codex\config.toml'
Select-String -Path $config -Pattern 'turn-ended|codex-notify\.ps1'
```

`deploy-notify.ps1` 部署前也会检查 `config.toml` 是否仍指向 `turn-ended` 和 `codex-notify.ps1`。不同 Codex 版本的 `notify` TOML 结构可能不同，请保留本机现有的包装器和参数链，不要直接覆盖整个配置文件。

## 项目源码和部署

- 项目运行时源码：[runtime](runtime)
- WPF 设置界面源码：[ui-wpf](ui-wpf)
- WPF 发布脚本：[build-notify-ui.ps1](build-notify-ui.ps1)
- 部署脚本：[deploy-notify.ps1](deploy-notify.ps1)
- 领域术语：[CONTEXT.md](CONTEXT.md)
- 架构决策：[docs/adr](docs/adr)
- 许可证：[LICENSE](LICENSE)

## Codex 逐句反馈插件探针

`plugins/codex-sentence-feedback` 是独立的 hook-only spike：它验证 Codex 是否能把回合文本交给插件并在 UI 中显示状态反馈，同时生成本地句子映射。它不属于生产 notify/朗读部署路径，不修改 Codex 原回复 DOM，也不会自动改写用户的 marketplace。

运行探针测试：

```powershell
pwsh -File .\tests\codex-sentence-feedback-hook.ps1
```

设计结论见 [ADR 0009](docs/adr/0009-codex-plugin-hook-capability-probe.md)。

部署目标仍是用户级运行时目录：

`%USERPROFILE%\.codex\notify`

部署不会覆盖现有 `settings.json`，也不会自动修改 `%USERPROFILE%\.codex\config.toml`。

## 使用入口

- 配置窗口：安装脚本创建的 `Codex Notify Settings.lnk`，指向 WPF 设置界面
- 备用配置菜单：`%USERPROFILE%\.codex\notify\configure-notifications.cmd`；缺少 .NET 10 时回退到 PowerShell 菜单
- 手动停止朗读：`%USERPROFILE%\.codex\notify\stop-codex-speech.cmd`
- 启动快捷键监听器：`%USERPROFILE%\.codex\notify\start-codex-speech-hotkey.cmd`
- 停止快捷键监听器：`%USERPROFILE%\.codex\notify\stop-codex-speech-hotkey.cmd`

设置应用的基础页可以直接录制“朗读打断快捷键”。组合必须包含 Ctrl、Alt 或 Win；清除表示禁用，恢复默认会回到 `Ctrl+Alt+S`。保存时若组合已被其他程序占用，设置不会写入；正在运行的监听器会在保存后使用新键重启，原本停止的监听器不会被自动启动。固定的 `Ctrl+Alt+Shift+S` 始终用于退出监听器。

## 运行时位置

- 全局 Codex 配置：`%USERPROFILE%\.codex\config.toml`
- 通知适配器：`%USERPROFILE%\.codex\notify\codex-notify.ps1`
- 朗读工作器：`%USERPROFILE%\.codex\notify\codex-speech-worker.ps1`
- 设置界面：`%USERPROFILE%\.codex\notify\ui\CodexNotify.Settings.exe`
- 旧 WinForms 设置源码：`runtime\configure-notifications-gui.ps1`
- 隐藏设置 broker：`%USERPROFILE%\.codex\notify\configure-notifications-settings-broker.ps1`
- 用户设置：`%USERPROFILE%\.codex\notify\settings.json`
- 快捷键监听状态：`%USERPROFILE%\.codex\notify\hotkey-state.json`
- Edge TTS 辅助脚本：`%USERPROFILE%\.codex\notify\codex-edge-tts.py`

## 隐私提示

在线朗读会把清理后的朗读文本发送到 Microsoft Edge 在线语音服务。清理后的文本还会短暂写入用户目录中的 `speech-job.json`，以便后台工作器读取；播放中的当前片段会短暂写入 `speech-state.json`，供打开的 WPF 设置窗口显示。播放完成或被打断后，任务文件、状态中的文本和临时 MP3 都会清理。项目不收集遥测，也不自动检查 GitHub 更新。

## 公开仓库安全边界

仓库只提交 `runtime/settings.template.json`，不提交用户的 `settings.json`、备份、临时音频、PID 文件、`speech-state.json` 或本机绝对路径。运行时会自动发现 Python、ffplay/系统音频回退和 Codex native helper；native helper 缺失时只跳过原生转发，不阻断通知或朗读。

## 当前限制

外部 notify 事件主要覆盖 Codex 回合结束；需要回复、失败、取消、部分完成的识别在没有已知结构化状态时仍依赖最后一条回复文本。Codex 桌面应用自带的问题和权限通知仍应保持开启。
