# PROTOTYPE — Codex 逐句跟读高亮

这是一次性 UI 原型，不是生产代码。它验证三个承载方案：

- `?variant=A`：模拟直接高亮 Codex 原回复。
- `?variant=B`：模拟 Codex 内部的阅读卡片回退。
- `?variant=C`：模拟原回复加 WPF/侧栏朗读面板回退。

直接双击 `index.html` 即可打开。底部切换器支持鼠标和左右方向键；播放、暂停、停止、上一句、下一句和手动滚动跟随均为内存模拟。

如需在浏览器自动化中检查，可在本目录运行 `node serve-prototype.js`，然后打开 `http://127.0.0.1:4173/index.html?variant=A`。

原型刻意声明了验证边界：它能验证句子映射和交互，不证明当前 Codex 插件可以修改真实宿主消息 DOM。
