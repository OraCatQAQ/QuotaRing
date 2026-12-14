# 余量环 · QuotaRing

在 Mac 通知中心和手机通知栏展示 Codex、Antigravity、Grok 与 ZCode 订阅剩余百分比。电脑可将任务完成事件发送到已配对手机，任务提醒和静音额度摘要各自独立。详见 [使用说明](../使用说明.md)。

## 交付与结构

- `dist/` 包含 Mac 应用、Windows x64 命令行服务、Android APK、iPhone 模拟器压缩包及预览图。构建结果已从版本控制排除。
- `server/` 是 Go 额度采集和配对服务。同一套逻辑在 Mac 中由应用管理，在 Windows 中通过终端操作。Mac 使用标准输入输出和本机服务分离控制指令与可读快照。
- `apple/` 包含 SwiftUI 的 Mac、iPhone、两个 WidgetKit 扩展以及 iOS 集成测试。通过 XcodeGen 的 project.yml 维护工程。
- `android/` 是原生 Java Android 工程，使用 ZXing 识别二维码。JobScheduler 在系统许可时获取摘要，收起和展开均用 RemoteViews 展示四环。TaskService 用同一张额度卡片保持与电脑的连接，TaskAlerts 使用独立的有声通知类别。
- `scripts/` 包含各端的构建和验证命令。脚本从项目根目录加载 `tools-env.sh`。

## 构建

在 macOS 上安装 Go 1.24 或更高版本、Xcode、XcodeGen、Android Studio 和 Android SDK 36。脚本默认使用 Android Studio 自带的 JDK，允许覆盖 JAVA_HOME 与 ANDROID_HOME。Xcode 需已完成初次设置。运行测试脚本前请在项目根目录执行 `source tools-env.sh`。

```sh
source tools-env.sh
(cd server && go test -race -count=1 ./... && go vet ./...)
scripts/apple.sh mac
scripts/windows.sh
scripts/android.sh
scripts/apple.sh ios
scripts/apple.sh iphone
```

最后一条只验证未签名的 iPhone 真机目标。Windows 电脑可在 server 目录直接运行 `go build -trimpath -o QuotaRing-Windows.exe .`。Android Gradle 生成未签名 Release，`scripts/android.sh` 默认用本地测试证书输出 `dist/QuotaRing-Local.apk`。正式版需要在受信环境设置 `QR_KEYSTORE`、`QR_STORE_PASS` 和可选的 `QR_KEY_ALIAS`，默认别名为 quotaring。不要把密钥、密码或签名历史放入 Git。只将正式签名的 `QuotaRing-Android.apk` 作为公开更新源。

## 发布流程

- 同步更改 `server/release.go`、`apple/project.yml`、`android/app/build.gradle` 的版本，递增构建号。先运行测试并构建各端。提交更改后运行 `scripts/package.sh`，源码由 Git HEAD 导出，资产列表仅含 `QuotaRing-Mac.zip`、`QuotaRing-Android.apk`、`QuotaRing-Windows.zip` 和 `QuotaRing-Source.zip`。
- 新建 `vX.Y.Z` 的 GitHub 正式 Release，保留上述文件名并附 `SHA256SUMS`。客户端只识别三段式正式版本号。Mac、iPhone、Android 和 Windows 均只提醒，不自动安装。
- 若发布自己的分支，请调整 `apple/Updates/Release.swift`、`android/app/src/main/java/com/orzcat/quotaring/Updates.java`、`server/release.go` 中的发布仓库路径、应用标识、签名和下载链接。

## 手机与本机配置

- Mac 应用内置 Go 服务。若直接使用 Xcode 运行 Mac 目标，先执行 `scripts/apple.sh mac`，生成 .build/QuotaBridge。
- iPhone 真机可打开 `apple/QuotaRing.xcodeproj`，选择 QuotaRingPhone scheme，在 QuotaRingPhone、PhoneWidget 两个目标选择同一开发团队和可用的 Bundle ID，并为两个目标启用同一 App Group。如需更换组名，请同步修改 `apple/project.yml`、`apple/Shared/Quota.swift` 并运行 `(cd apple && xcodegen generate)`。准备好签名后选中手机运行。请保留应用和小组件标识的父子关系。
- 已安装并登录的 CLI 通过 PATH 和常用目录查找。可通过 `QUOTARING_CODEX_PATH`、`QUOTARING_AGY_PATH`、`QUOTARING_GROK_PATH` 指定可执行文件绝对路径。环境变量要传给服务进程。ZCode 中国区另支持 `ZHIPU_API_KEY`、`ZHIPUAI_API_KEY`、`GLM_API_KEY`。
- 诊断可运行 `dist/QuotaRing.app/Contents/MacOS/QuotaBridge --once`。只打印标准化的额度摘要。不要把真实配对码、账号令牌或日志提交到仓库。

## 任务提醒

- 手机通过与额度相同的 TLS 证书指纹和设备凭证访问 `GET /v1/tasks`。首次只取游标，之后带 `X-QuotaRing-Cursor`。可加 `X-QuotaRing-Wait: 1` 最多等 30 秒，发布事件后立即唤醒所有等待设备。最近一小时内最多 64 条事件保存在内存。配对撤销会中断等待，清空手机服务的队列。小组件端口没有任务接口。
- 有设备订阅时，电脑每两秒增量读取 `$CODEX_HOME/sessions`（默认 `~/.codex/sessions`）的主会话 `task_complete` 和 `~/.grok/sessions` 的 `turn_ended` 成功事件。不向手机发送会话标识、目录、回答或提示词。文件格式依赖本机应用版本，使用无历史记录模式时没有提醒。
- [Antigravity Stop](https://antigravity.google/docs/hooks/?tab=ide) 使用 `--hook antigravity`，过滤取消、错误、子任务与未完全空闲的事件。应用通过 `--antigravity on|off|status` 管理用户级同名条目。保持程序路径稳定。[ZCode Stop](https://zcode.z.ai/en/docs/hooks) 通过用户设置的 `--hook zcode` 接入。钩子仅向用户私有目录写入一个临时空文件，主进程消费后清理，不需要开放写入端口。
- 安卓的 [connectedDevice 前台服务](https://developer.android.com/develop/background-work/services/fgs/service-types) 用于持续连接配对电脑。清单声明系统要求的网络权限，应用不会修改网络配置。见 [自定义通知](https://developer.android.com/develop/ui/views/notifications/custom-notification) 和 [通知渠道](https://developer.android.com/develop/ui/views/notifications/channels)。iOS 在前台等待事件，后台刷新时尝试补收。没有使用云端推送。

## 验证

- 启动 Mac 应用后，`scripts/check-widgets.sh` 通过生产 WidgetKit 数据源读取本机摘要，再以 SwiftUI 渲染小号和中号视图。该预览没有经过系统通知中心合成。
- 测试服务监听独立端口 47982。用 `scripts/phone-test.sh` 在 iPhone 17 模拟器运行测试。可设置 SIMULATOR_NAME 指定其他模拟器。已有绑定的模拟器会跳过配对测试。测试桥只监听回环地址，使用临时证书与真实配对处理逻辑，不修改现有手机授权。
- 手动测试 Android 模拟器时，可在仓库根目录创建空目录 .build/emulator-test，再执行 `(cd server && QUOTARING_EMULATOR="$ROOT/.build/emulator-test" go test -count=1 -run TestEmulator -v)`。先加载 tools-env.sh 并保持 Mac 应用运行，手机服务端口须空闲。将生成的 QuotaRing-test.png 放入测试模拟器相册，或使用 camera.png 作为虚拟后置相机画面。二维码三分钟有效，创建 .build/emulator-test/stop 可提前停止测试。每次使用空目录。亦可设置 `QUOTARING_ADB_REVERSE=1` 并通过模拟器 `adb reverse tcp:47971 tcp:47981` 将测试流量送至独立回环端口。在测试目录创建 `test-alert` 文件即可触发一条测试提醒。
- 本次在 Apple 芯片 Mac 上运行了桌面应用和本机额度采集，检查了扩展注册和组件渲染。Android 16 模拟器验证相机扫码、相册识别、权限、通知折叠与展开、手动同步、强制触发的后台任务、离线缓存及解绑。iPhone 17 模拟器验证图片二维码解析、拒绝错误证书、凭证保存、读数请求和防重放。Windows 完成交叉编译及共用终端二维码算法测试。
- 1.1.0 在 Android 16 模拟器验证了覆盖升级、四环深浅色、窄屏与 145% 字体、离线、独立提醒开关、测试铃声和声音设置。用模拟完成事件验证四个来源、后台接收、去重、重连补收和系统的响铃振动记录。iPhone 17 模拟器验证首次订阅、长轮询与游标去重，真机目标通过未签名编译。
- 本机服务读取了 Codex、Antigravity、Grok 的真实订阅数据，ZCode 套餐解析使用样例验证。没有发起计费模型任务。未验证实体手机、iOS 后台调度和响铃、Windows 真机、长时间省电调度或每个上游应用真实完成一轮任务的全过程。
- 不在服务端调用模型生成内容。手机请求不会直接触发供应商查询。短时网络故障可在电脑端保留最多一小时的未过期历史读数，标为上次读数。手机脱机时会保留最后快照及其时间，已过重置时刻的窗口不再参与当前值计算。

- 1.2.0 在 Android 16 只读模拟器使用隔离测试服务和 ADB 端口映射，验证测试签名经轮换升级至公开签名、旧配对保留、允许分流的测试 VPN 下同步与接收任务提醒。未实测厂商 VPN、强制隧道或 Tailscale 跨公网连接。iPhone 的 Wi-Fi 回退已编译，模拟器集成测试使用回环地址。

## 实现依据和开源组件

- [Codex App Server](https://developers.openai.com/codex/app-server/) 的 account/rateLimits/read 与 [Antigravity CLI usage](https://antigravity.google/docs/cli/commands/usage/) 提供已登录账号的额度。
- Grok 采用 CLI 的 ACP 账单扩展及支持结构化输出时的 usage 命令。ZCode 读取对应的 [GLM Coding Plan](https://zcode.z.ai/en/docs/configuration) 个人用量。数据结构参考 CodexBar 的 [Grok](https://github.com/steipete/CodexBar/blob/main/docs/grok.md) 和 [Z.ai](https://github.com/steipete/CodexBar/blob/main/docs/zai.md) 适配说明。接口变化可能需要更新解析器。
- [WidgetKit 更新策略](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/)、[iOS 后台刷新](https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtask) 和 [Android 任务调度](https://developer.android.com/reference/android/app/job/JobInfo.Builder) 说明了系统调度约束。
- [go-qrcode](https://github.com/skip2/go-qrcode) 使用 MIT 许可，[ZXing](https://github.com/zxing/zxing) 使用 Apache 2.0 许可。许可证保存在 licenses 目录，并附在相应交付物中。
