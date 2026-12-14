import CoreImage.CIFilterBuiltins
import ServiceManagement
import SwiftUI

enum Page { case home, pair, settings }

@main struct QuotaRingApp: App {
  @StateObject var monitor = Monitor()
  var body: some Scene {
    Window("余量环", id: "home") {
      Dashboard(monitor: monitor)
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in monitor.stop() }
        .onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
    }
    .windowResizability(.contentSize)
    .windowStyle(.hiddenTitleBar)
    MenuBarExtra("余量环", systemImage: "circle.dotted.circle") {
      MenuPanel(monitor: monitor)
    }.menuBarExtraStyle(.window)
  }
}

struct MenuPanel: View {
  @ObservedObject var monitor: Monitor
  @Environment(\.openWindow) private var openWindow
  var body: some View {
    VStack(spacing: 18) {
      HStack {
        Brand()
        Spacer()
        Text(monitor.state.busy ? "正在同步" : monitor.state.snapshot.timeLabel).foregroundStyle(
          Palette.muted)
      }
      UpdateLink()
      Summary(snapshot: monitor.state.snapshot, compact: true)
      Divider()
      HStack {
        Button("打开看板") {
          openWindow(id: "home")
          NSApp.activate(ignoringOtherApps: true)
        }
        Spacer()
        Button("刷新") { monitor.send("refresh") }.disabled(monitor.state.busy)
        Button("退出") {
          monitor.stop()
          NSApp.terminate(nil)
        }
      }
    }.buttonStyle(.plain).padding(20).frame(width: 352).background(Palette.background).task {await ReleaseCheck.shared.check()}
      .preferredColorScheme(.dark)
  }
}

struct Dashboard: View {
  @ObservedObject var monitor: Monitor
  @State private var page: Page = .home
  @State private var expanded: String?
  var state: DesktopState { monitor.state }
  var body: some View {
    VStack(spacing: 20) {
      HStack(spacing: 12) {
        if page == .home {
          Brand()
          Spacer()
          UpdateLink()
          Button {
            page = .pair
          } label: {
            Label("连接手机", systemImage: "qrcode").font(.system(size: 13, weight: .medium)).padding(
              .horizontal, 13
            ).padding(.vertical, 8).foregroundStyle(Palette.mint).background(
              Palette.mint.opacity(0.1), in: Capsule())
          }
          Button {
            page = .settings
          } label: {
            Image(systemName: "gearshape").frame(width: 30, height: 30).font(.system(size: 17))
          }
          .help("设置额度来源和任务提醒")
        } else {
          Button {
            monitor.send("cancel")
            page = .home
          } label: {
            Label("返回", systemImage: "chevron.left").foregroundStyle(Palette.mint)
          }
          Spacer()
          Text(page == .pair ? "连接手机" : "设置").font(.system(size: 18, weight: .semibold))
          Spacer()
          Color.clear.frame(width: 44, height: 1)
        }
      }.frame(height: 36)
      if !monitor.error.isEmpty {
        Text(monitor.error).foregroundStyle(.orange)
        Button("重新启动") { monitor.start() }.foregroundStyle(Palette.mint)
      }
      switch page {
      case .home: home
      case .pair: PairPanel(monitor: monitor)
      case .settings: Sources(monitor: monitor)
      }
    }
    .buttonStyle(.plain).padding(.horizontal, 24).padding(.bottom, 22).padding(.top, 13)
    .frame(width: 502, height: 622, alignment: .top)
    .background(Palette.background.ignoresSafeArea())
    .foregroundStyle(.white).preferredColorScheme(.dark)
    .onAppear { NSApp.activate(ignoringOtherApps: true) }
    .task {
      while !Task.isCancelled {
        await ReleaseCheck.shared.check()
        try? await Task.sleep(for:.seconds(3600))
      }
    }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
    ) { _ in monitor.send("refresh") }
  }

  var home: some View {
    VStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text("订阅剩余").font(.system(size: 14, weight: .semibold))
          Spacer()
          Text(state.busy ? "正在读取" : state.snapshot.timeLabel + " 更新").font(.system(size: 12))
            .foregroundStyle(Palette.muted)
          Button {
            monitor.send("refresh")
          } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
          }.disabled(state.busy).help("重新读取额度")
        }.padding(.horizontal, 8)
        Summary(snapshot: state.snapshot)
      }
      .padding(.vertical, 18).padding(.horizontal, 9)
      .glassPanel(26)
      ScrollView {
        VStack(spacing: 0) {
          ForEach(state.snapshot.providers) { item in
            Button {
              if item.windows.isEmpty {
                page = .settings
                return
              }
              withAnimation(.easeInOut(duration: 0.18)) {
                expanded = expanded == item.id ? nil : item.id
              }
            } label: {
              ItemRow(item: item, expanded: expanded == item.id)
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            if item.id != state.snapshot.providers.last?.id {
              Divider().padding(.leading, 65).opacity(0.6)
            }
          }
        }.glassPanel(24)
      }.scrollIndicators(.hidden)
      HStack(spacing: 6) {
        Circle().fill(monitor.error.isEmpty ? Palette.mint : .orange).frame(width: 6, height: 6)
        Text("本机每 5 分钟更新")
        Spacer()
        Button {
          page = .pair
        } label: {
          Label("已连接 \(state.devices) 台", systemImage: "iphone")
        }
      }.font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 5)
    }
  }
}
struct PairPanel: View {
  @ObservedObject var monitor: Monitor
  @State private var selected = ""
  @State private var revoke = false
  var state: DesktopState { monitor.state }
  var body: some View {
    VStack(spacing: 15) {
      Text("同一局域网可直接扫码。远程使用时，选两端已接入的 Tailscale 地址。")
        .font(.system(size: 13)).foregroundStyle(Palette.muted)
      if !state.pairing.isEmpty, let image = qr(state.pairing) {
        Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
          .frame(width: 222, height: 222).padding(18).background(
            .white, in: RoundedRectangle(cornerRadius: 18))
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
          Text("一次性配对码  ·  \(max(0,state.expires-Int(ctx.date.timeIntervalSince1970))) 秒后过期")
            .monospacedDigit().foregroundStyle(Palette.mint)
        }
      } else {
        VStack(spacing: 15) {
          Image(systemName: state.message == "已连接新手机" ? "checkmark.circle" : "qrcode")
            .font(.system(size: 65, weight: .light)).foregroundStyle(Palette.mint)
          Text(
            state.message.isEmpty ? (state.hosts.isEmpty ? "未找到局域网地址" : "生成一次性配对码") : state.message)
        }.frame(width: 258, height: 258).glassPanel()
      }
      HStack {
        if !state.hosts.isEmpty {
          Picker("本机地址", selection: $selected) {
            ForEach(state.hosts, id: \.self) { Text(($0.hasPrefix("100.") ? "Tailscale · " : "") + $0).tag($0) }
          }.frame(maxWidth: 275).onChange(of: selected) { _, new in if !new.isEmpty { pair(new) } }
        }
        Button(state.pairing.isEmpty ? "生成配对码" : "换一个码") {
          monitor.send("status")
          pair(selected)
        }.foregroundStyle(Palette.mint)
      }
      Spacer()
      Divider()
      HStack {
        Label("已连接 \(state.devices) 台手机", systemImage: "lock.shield")
        Spacer()
        Button("断开全部连接") { revoke = true }.foregroundStyle(.orange).disabled(state.devices == 0)
      }.padding(.bottom, 5)
        .confirmationDialog("断开后，所有手机都需要重新扫码。", isPresented: $revoke) {
          Button("断开全部连接", role: .destructive) { monitor.send("revoke") }
          Button("取消", role: .cancel) {}
        }
    }
    .onAppear {
      monitor.send("status")
      selected = state.hosts.first ?? ""
    }
    .onChange(of: state.hosts) { _, hosts in
      if !hosts.contains(selected) { selected = hosts.first ?? "" }
    }
    .onDisappear { monitor.send("cancel") }
  }
  func pair(_ host: String) { if !host.isEmpty { monitor.send("pair", ["host": host]) } }
  func qr(_ value: String) -> NSImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(value.utf8)
    f.correctionLevel = "M"
    guard let c = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
      let img = CIContext().createCGImage(c, from: c.extent)
    else { return nil }
    return NSImage(cgImage: img, size: NSSize(width: c.extent.width, height: c.extent.height))
  }
}

struct Sources: View {
  @ObservedObject var monitor: Monitor
  @State private var region = "cn"
  @State private var key = ""
  @State private var feedback = ""
  @State private var saved = false
  @State private var loginItem = SMAppService.mainApp.status == .enabled
  @State private var startupMessage = ""
  @State private var confirmHook = false
  @State private var testSent = false
  @State private var copied = false

  var alerts: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Label("任务完成提醒", systemImage: "bell.badge").font(.headline)
        Spacer()
        Button(testSent ? "已发送" : "发送测试提醒") {
          monitor.send("test")
          testSent = true
          Task {
            try? await Task.sleep(for: .seconds(3))
            testSent = false
          }
        }.foregroundStyle(Palette.mint).disabled(monitor.state.devices == 0 || testSent)
      }
      Text("在手机开启任务提醒后，自动识别本机 Codex 和 Grok CLI 的完成记录。只发送来源、完成时间和可用的耗时。")
        .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
      Toggle("Antigravity 任务完成提醒", isOn: Binding(
        get: { monitor.state.agyHook },
        set: { enabled in
          if enabled { confirmHook = true }
          else { monitor.send("agy-off") }
        }
      )).toggleStyle(.switch)
        .confirmationDialog("为 Antigravity 启用任务提醒？", isPresented: $confirmHook) {
          Button("启用提醒") { monitor.send("agy-on") }
          Button("取消", role: .cancel) {}
        } message: {
          Text("在 ~/.gemini/config/hooks.json 添加余量环的全局 Stop 命令，保留其他配置。可随时在这里关闭。")
        }
      if !monitor.state.hookNote.isEmpty {
        Text(monitor.state.hookNote).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Text("ZCode").font(.body)
        Spacer()
        Button(copied ? "已复制，在 ZCode 中添加 Stop 钩子" : "复制 Stop 命令") {
          guard let folder = Bundle.main.executableURL?.deletingLastPathComponent() else { return }
          let path = folder.appendingPathComponent("QuotaBridge").path
          NSPasteboard.general.clearContents()
          copied = NSPasteboard.general.setString(path + " --hook zcode", forType: .string)
        }.foregroundStyle(Palette.mint)
      }
    }.padding(14).glassPanel(20)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        alerts
        UpdatesPanel()
        ForEach(monitor.state.snapshot.providers.prefix(3)) { p in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(p.name).font(.headline)
              Spacer()
              Text(p.status == "ready" ? "已接入" : p.caption).foregroundStyle(
                p.status == "ready" ? Palette.mint : .orange)
            }
            Text(hint(p.id)).foregroundStyle(Palette.muted).textSelection(.enabled)
          }
          Divider()
        }
        HStack {
          Text("ZCode · GLM Coding Plan").font(.headline)
          Spacer()
          if saved { Text("已存入钥匙串").foregroundStyle(Palette.mint) }
        }
        Text("请填写与 ZCode 当前套餐对应的 API Key。密钥仅在本机用于查询额度。")
          .foregroundStyle(Palette.muted)
        Picker("区域", selection: $region) {
          Text("智谱中国").tag("cn")
          Text("Z.ai 国际").tag("global")
        }.pickerStyle(.segmented)
        SecureField(saved ? "输入新密钥以替换" : "Coding Plan API Key", text: $key).textFieldStyle(
          .roundedBorder)
        HStack {
          Button("保存并刷新") { save(key) }.disabled(
            key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          )
          .foregroundStyle(Palette.mint)
          if saved { Button("移除密钥") { save("") }.foregroundStyle(.orange) }
          Spacer()
          Text(feedback).foregroundStyle(Palette.muted)
        }
        Divider()
        Toggle("登录 Mac 时启动余量环", isOn: $loginItem).toggleStyle(.switch)
          .onChange(of: loginItem) { _, enabled in
            let app = SMAppService.mainApp
            guard (app.status == .enabled) != enabled else { return }
            do {
              if enabled { try app.register() } else { try app.unregister() }
              startupMessage = app.status == .requiresApproval ? "请在系统设置的登录项中允许余量环。" : ""
            } catch {
              startupMessage = "请把余量环移至应用程序目录后再试。"
              loginItem = app.status == .enabled
            }
          }
        if !startupMessage.isEmpty { Text(startupMessage).foregroundStyle(.orange) }
        Text("在通知中心底部点「编辑小组件」，搜索“余量环”或 QuotaRing。圆环显示剩余最少的周期，点开列表可查看所有周期。")
          .foregroundStyle(Palette.muted)
      }.font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
    }
    .onAppear {
      let cfg = Vault.read()
      saved = cfg["key"] != nil
      region = cfg["region"] ?? "cn"
    }
  }
  func hint(_ id: String) -> String {
    switch id {
    case "codex": return "使用 ChatGPT 登录 Codex，或在终端执行 codex login。"
    case "antigravity": return "使用 agy 1.5.22 或更高版本，在终端运行 agy 登录。"
    default: return "在终端运行 grok login 登录 Grok CLI，再回到看板刷新。"
    }
  }
  func save(_ value: String) {
    if Vault.set(value, region: region) {
      key = ""
      saved = !value.isEmpty
      feedback = saved ? "已保存，正在读取" : "已移除"
      monitor.send("setup", Vault.read())
    } else {
      feedback = "无法访问钥匙串"
    }
  }
}
