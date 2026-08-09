# 用 Codex Stop hook 验证朗读反馈能力

状态：accepted（spike）。

## 背景

逐句高亮原型已经验证了状态模型，但仍不知道 Windows Codex 宿主是否会向插件开放已渲染回复节点。需要一个最小真实插件边界，区分“插件收到回合文本”和“插件能改写宿主 DOM”。

## 决策

新增 `plugins/codex-sentence-feedback`，使用默认 `hooks/hooks.json` 注册一个 Windows Codex `Stop` hook。hook 读取 `last_assistant_message`，移除代码块、Markdown 装饰和链接 URL，按中英文标点生成句子映射，并写入插件的 `PLUGIN_DATA/sentence-feedback.json`。Windows 启动命令在 PowerShell 内通过 `PLUGIN_ROOT` 解析脚本路径，避免 Codex 经 `cmd.exe` 调用时把带引号的环境变量路径传给 `pwsh -File`。它返回不阻断回合的 `systemMessage`，用来验证 Codex 内的状态反馈通道。

这个 spike 明确把 `originalResponseDom` 标记为 `not-exposed-by-hook`。它不注入脚本、不扫描 Codex 窗口、不修改宿主回复节点，也不把 hook 输出误当成原文内高亮能力。原文内高亮仍是目标体验，WPF 朗读面板仍是正式回退。

## 后果

- 可以独立验证插件加载、hook 信任、回合文本输入、句子清理、句子映射和 Codex 状态反馈。
- hook 只写本地插件数据，不发起网络请求，也不阻断 Codex；它会短暂保留清理后的 assistant 文本，和现有 `speech-job.json` 一样需要按隐私边界处理。
- 当前 spike 不能完成逐句视觉高亮；要实现高亮，需要宿主提供 DOM/UI 扩展接口，或把映射连接到现有 WPF 面板。
- 如果 hook 在真实 Codex 桌面端可加载，下一步是把现有朗读 worker 的实际播放边界写入同一状态协议；如果宿主仍不提供原文 UI 接口，则直接推进 WPF 侧栏方案。
