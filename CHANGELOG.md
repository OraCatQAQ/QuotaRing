# 更新记录

## v1.2.0 · 2026-12-14

首个公开版本，包含 macOS 小组件、Windows x64 命令行服务、安卓客户端和 iPhone 源码。

- Mac、Android 与 iPhone 采用深色磨砂界面，四个圆环分别显示 Codex、Antigravity、Grok 与 ZCode 的剩余额度。
- 安卓的收起和展开通知均可显示圆环，任务完成提醒使用独立铃声。电脑只发送额度和完成状态。
- 手机针对配对电脑尝试局域网直连，支持通过 Tailscale 隧道地址重新配对。严格 VPN 策略仍需允许局域网访问。
- 支持从 GitHub Releases 检查新版本，可关闭自动提醒。
- Android 公开包使用专用签名。Mac 版本为 Apple Silicon 本地签名，未公证。Windows 服务未签名。iPhone 真机需自行签名，后台刷新可能延迟。
