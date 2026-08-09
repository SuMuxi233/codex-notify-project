# Codex Sentence Feedback

这是一个 Windows Codex 的最小能力探针，不是生产朗读运行时。

插件通过默认的 `hooks/hooks.json` 注册 `Stop` hook。Windows 命令通过 `PLUGIN_ROOT` 环境变量解析脚本路径，避免把带引号的路径传给 `pwsh -File`：

1. 读取 Codex 提供的 `last_assistant_message`。
2. 移除代码块、Markdown 装饰和链接 URL。
3. 按中英文标点生成句子记录。
4. 将最新映射写入 `PLUGIN_DATA\sentence-feedback.json`。
5. 用 `systemMessage` 报告 hook 已运行，但不阻断回合。

它不能访问 Codex 已渲染回复的 DOM，也不会扫描或修改 Codex 窗口。原文内逐句高亮仍需要宿主 UI 扩展；WPF 朗读面板是当前可用回退。

## 本地验证

从项目根目录运行：

```powershell
pwsh -File .\tests\codex-sentence-feedback-hook.ps1
```

将插件接入 Codex 后，先在 `/hooks` 中检查并信任当前 hook 定义，再开启一个新任务观察 `systemMessage`。插件源码不会自动修改用户的 `config.toml` 或个人 marketplace。
