# WPF 设置界面与 PowerShell broker

状态：accepted。

## 决策

将当前用户入口迁移到 WPF，目标框架为 `net10.0-windows`，发布为 `win-x64` framework-dependent 应用。安装前检查 .NET 10 Desktop Runtime；不把 .NET runtime 打包进应用，以保持安装和运行体积轻量。

WPF 界面只处理视觉层、交互、设置草稿和状态反馈。每次加载、保存、恢复默认、备份清理和在线朗读测试都启动一个隐藏且短生命周期的 PowerShell 7 broker。broker 复用现有 settings.json 合并、校验、备份、冲突和临时音频清理规则。

WPF 使用无原生标题栏的自定义标题区域与左侧固定导航；窗口仍保留系统拖动、缩放、最小化、最大化和关闭行为。Basic 页采用两栏布局，Advanced 页只滚动右侧内容区，底部状态/操作栏固定。动画使用短时 opacity/position 过渡和明确的状态反馈，并尊重减少动态效果设置。

## 原因

- WPF 的模板、数据绑定、DPI 和动画能力足以支撑更高的视觉与动效上限。
- framework-dependent 发布避免自包含 runtime 带来的体积增长。
- broker 让 UI 进程不直接拥有 settings.json 的持久化语义，也不触碰 Codex notify 的单 JSON 参数接口。
- 保留旧 WinForms 源码作为回退和行为参照，降低迁移期间的诊断成本；正式快捷方式指向 WPF。

## 后果

用户机器新增 .NET 10 Desktop Runtime 前置条件。WPF 的每次设置操作会产生一个隐藏的短时 `pwsh.exe` 进程，但不显示额外控制台窗口；取消在线朗读测试时必须同时清理 broker 记录的 Python、ffplay、临时 MP3 和 job 文件。
