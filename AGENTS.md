# Project instructions

## Project identity

本项目维护 Windows Codex 通知、Edge Neural TTS 朗读和朗读打断方案。

## Working order

1. 修改事件流、朗读清理或播放流程前，先阅读 `docs/architecture.md`。
2. 修改用户操作、快捷键或设置项前，先阅读 `docs/operations.md`。
3. 项目 runtime 目录保存运行时源码；`%USERPROFILE%\.codex\notify` 是部署后的实际运行时目录。源码修改后通过 deploy-notify.ps1 部署。
4. 保留 Codex `notify` 的 JSON 单参数接口，并让通知失败不阻断 Codex 任务。
5. 在线 TTS 使用临时音频文件，播放完成或被打断后清理文件。
6. 公开源码和 settings.template.json 不得包含个人绝对路径；通过 `notify-paths.ps1` 自动发现本机依赖。

## Verification

完成修改后，至少验证 PowerShell 脚本语法、settings.template.json 和 settings.json JSON 解析、GUI 设置模型和 smoke test、一次短文本朗读。涉及打断逻辑时，验证播放器进程、speech.pid、speech-worker.pid 和 speech-job.json 都能被清理。

## Completion criteria

变更已写入运行时源文件，相关文档已同步，配置解析通过，朗读和打断测试均通过，并在最终说明中列出在线语音的隐私影响。
