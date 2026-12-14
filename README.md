<div align="center">
<img src="apple/Assets.xcassets/AppIcon.appiconset/Ring128.png" width="100" alt="QuotaRing">

# 余量环 · QuotaRing

**在通知中心看 AI 订阅余量，任务完成时让手机提醒你。**

Track AI quotas on macOS, Android and iPhone. Get completion alerts from your Mac or Windows computer.

[![Release](https://img.shields.io/github/v/release/OraCatQAQ/QuotaRing?color=3bc7a3&label=release)](https://github.com/OraCatQAQ/QuotaRing/releases/latest)
[![License](https://img.shields.io/badge/license-MIT-71baf7)](LICENSE)
[![Bridge](https://github.com/OraCatQAQ/QuotaRing/actions/workflows/bridge.yml/badge.svg)](https://github.com/OraCatQAQ/QuotaRing/actions/workflows/bridge.yml)

[下载](#download) · [快速开始](#setup) · [远程使用](#remote) · [English](docs/README.en.md) · [开发指南](docs/DEVELOPMENT.md)

<img src="docs/images/dashboard.png" width="400" alt="Mac 看板示例，四个圆环依次显示 Codex、Antigravity、Grok 和 ZCode 剩余百分比">
</div>

余量环从电脑上已登录的工具获取订阅额度，用四个圆环展示最先可能耗尽的周期。点开一项可查看其他模型组、周期和重置时间。手机通过二维码与电脑配对，AI 登录信息留在电脑上。

- **macOS** 菜单栏看板和两种尺寸的 WidgetKit 小组件，支持通知中心和桌面。
- **Android** 通知收起和展开都有四个圆环。任务完成时使用独立通知和提示音，额度刷新保持静音。
- **iPhone** 支持小组件、扫码配对和完成提醒。后台补收时间由 iOS 决定。
- **Windows** 提供 x64 命令行服务，可代替 Mac 为手机提供额度和任务状态。

<a id="download"></a>
## 下载

| 设备 | 最新版本 | 环境 |
| --- | --- | --- |
| Mac | [QuotaRing-Mac.zip](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Mac.zip) | Apple Silicon，macOS 14+，本地签名，未公证 |
| 安卓手机 | [QuotaRing-Android.apk](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Android.apk) | Android 8+，独立发布签名 |
| Windows | [QuotaRing-Windows.zip](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/QuotaRing-Windows.zip) | x64，命令行 |
| iPhone | [在 Xcode 中构建](#ios) | iOS 17+，需自己的开发签名 |
| 源码 | [GitHub Releases](https://github.com/OraCatQAQ/QuotaRing/releases/latest) | [校验文件](https://github.com/OraCatQAQ/QuotaRing/releases/latest/download/SHA256SUMS) |

Mac 属于未公证的开源构建，首次运行前请核对下载来源和 SHA-256。可参考 [Apple 关于打开第三方应用的说明](https://support.apple.com/zh-cn/102445)。请勿关闭系统安全保护。Android 发布证书 SHA-256 为 `221ab04f7e24ded63a5e10b7a4b869df4797d9911b6428276668e34b1d1e405f`。自行编译的应用使用不同的签名。

<a id="setup"></a>
## 快速开始

1. 在电脑安装需要的 AI 工具并登录。解压后，将 Mac 应用移到「应用程序」并打开，或在 Windows 启动 EXE 并保持终端运行。
2. 查看电脑看板。在 Mac 通知中心点「编辑小组件」，搜索「余量环」。空环表示暂未取得数据，数字 0% 才表示用尽。
3. 手机与电脑接入同一局域网。Mac 点「连接手机」，Windows 输入 `p` 回车。用手机端扫描三分钟内有效的一次性配对码。请勿分享二维码。
4. 允许发送通知。Android 端在「任务完成提醒」里点「测试铃声」。Mac 设置页点「发送测试提醒」或 Windows 输入 `t`，可验证电脑到手机的整条连接。

| 服务 | 订阅额度 | 任务完成提醒 |
| --- | --- | --- |
| Codex | 使用 ChatGPT 登录 Codex，读取主额度桶 | 自动识别本机主会话完成事件 |
| Antigravity | 登录 `agy`，用 `agy usage --json` 确认可查询 | 在 Mac 设置中启用 Stop 钩子，Windows 用 `a on` |
| Grok | 登录受支持的 Grok CLI | 自动识别本机 CLI 正常结束事件 |
| ZCode | 配置个人 GLM Coding Plan 密钥 | 在 ZCode 的 Hooks 中添加 Stop 命令 |

完成提醒表示一轮处理结束，具体结果请在原应用中查看。CLI 和记录格式可能随上游升级变化。完整说明见 [使用说明](使用说明.md)。

<a id="remote"></a>
## 在外连接和 VPN 排错

- 手机开启普通 VPN 时，余量环尝试让同网段的电脑请求通过 Wi-Fi 连接。若 VPN 阻止所有本地访问，请在 VPN 中允许局域网或将余量环加入分流规则。
- 远程使用时，将电脑和手机加入同一个 [Tailscale 网络](https://tailscale.com/kb/1151/what-is-tailscale)，只允许受信设备访问电脑 TCP 47971。在电脑配对页面选择隧道上的 `100.64.0.0/10` 地址，使用这个地址的二维码重新配对。原有 Wi-Fi 地址不会自动切换成远程地址。无需路由器公网转发。
- 电脑需要在线并保持唤醒。Android 系统省电策略、iOS 后台调度和 VPN 策略都可能延迟通知。

## 隐私与更新

电脑约每五分钟读取订阅状态。提醒启用后，本地读取任务结束记录或接收 Stop 事件。手机通过固定证书的 HTTPS 获取额度、来源、时间、耗时和去重编号。任务队列只在电脑内存中暂存一小时内的最近 64 条。手机不会收到对话正文、工作区路径或 AI 密钥。

应用默认检查 GitHub 正式版，只提示更新，不自动安装。可在 Mac 设置、安卓左上角版本号或 iPhone 页面底部关闭。Windows 可设置 `QUOTARING_NO_UPDATES=1`。更多信息见 [安全说明](SECURITY.md)。

<a id="ios"></a>
## iPhone 与开发

真机安装请用 Xcode 打开 `apple/QuotaRing.xcodeproj`，为 QuotaRingPhone 和 PhoneWidget 选择自己的开发团队、Bundle ID 和同一 App Group。按 [开发指南](docs/DEVELOPMENT.md) 更新配置和构建。模拟器包只适用于 Xcode。

```sh
cd server
go test -race ./...
go vet ./...
go build -o ../QuotaBridge .
```

欢迎提交 [问题](https://github.com/OraCatQAQ/QuotaRing/issues) 和 [贡献](CONTRIBUTING.md)。请先移除日志中的凭证和个人信息。

## 许可

项目使用 [MIT 许可证](LICENSE)。二维码生成使用 [go-qrcode](licenses/go-qrcode.txt)，安卓识别使用 [ZXing](licenses/zxing.txt)。各工具和商标归对应所有者所有。QuotaRing 为独立社区项目。
