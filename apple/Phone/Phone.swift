import AVFoundation
import BackgroundTasks
import CoreImage
import PhotosUI
import SwiftUI
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    BGTaskScheduler.shared.register(
      forTaskWithIdentifier: "com.orzcat.quotaring.phone.refresh", using: .main
    ) { task in
      let work = Task { @MainActor in
        let ok = await PhoneStore.shared.sync()
        task.setTaskCompleted(success: ok)
      }
      task.expirationHandler = { work.cancel() }
    }
    return true
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler(notification.request.content.threadIdentifier == "tasks" ? [.banner, .list, .sound] : [.list])
  }
}
@main struct PhoneApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
  var body: some Scene { WindowGroup { PhoneView() } }
}

struct PhoneView: View {
  @StateObject private var store = PhoneStore.shared
  @Environment(\.scenePhase) var phase
  @State private var scanner = false
  @State private var removing = false
  @State private var image: PhotosPickerItem?
  @State private var expanded: String?
  var body: some View {
    ZStack {
      Palette.background.ignoresSafeArea()
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Brand()
            Spacer()
            UpdateLink()
            if store.busy {
              ProgressView()
            } else if store.host != nil {
              Button {
                Task { await store.sync() }
              } label: {
                Label("同步", systemImage: "arrow.clockwise")
              }
              .buttonStyle(.bordered)
            }
          }
          if let host = store.host { dashboard(host) } else { welcome }
          UpdatesPanel()
          if !store.message.isEmpty {
            Text(store.message).font(.subheadline).foregroundStyle(.orange)
          }
        }.padding(22).frame(maxWidth: 580)
      }.refreshable { if store.host != nil { await store.sync() } }
    }.preferredColorScheme(.dark).tint(Palette.mint)
      .sheet(isPresented: $scanner) {
        ZStack {
          Camera { raw in
            scanner = false
            if let raw {
              Task { await store.sync(qr: raw) }
            } else {
              store.message = "相机不可用，请从相册选择配对码。"
            }
          }.ignoresSafeArea()
          VStack(spacing: 20) {
            Text("扫描电脑上的配对码").padding().background(.ultraThinMaterial, in: Capsule())
            Spacer()
            RoundedRectangle(cornerRadius: 26).stroke(Palette.mint, lineWidth: 3).frame(
              width: 248, height: 248)
            Spacer()
            Button("取消") { scanner = false }.buttonStyle(.borderedProminent).foregroundStyle(
              Palette.ink)
          }.padding(30)
        }
      }
      .task {
        await store.check()
        if store.host != nil { await store.sync() }
      }
      .task(id: phase == .active && store.alerts && store.notifications ? store.host : nil) {
        if phase == .active && store.alerts && store.notifications && store.host != nil {
          await store.listen()
        }
      }
      .task(id:phase) { if phase == .active {await ReleaseCheck.shared.check()} }
      .onChange(of: phase) { _, state in
        if state == .background { store.schedule() }
        if state == .active {
          Task {
            await store.check()
            if store.host != nil && store.snapshot.old { await store.sync() }
          }
        }
      }
      .onChange(of: image) { _, new in
        guard let new else { return }
        Task {
          defer { image = nil }
          guard let data = try? await new.loadTransferable(type: Data.self),
            let src = CIImage(data: data),
            let code =
              (CIDetector(ofType: CIDetectorTypeQRCode, context: nil)?.features(in: src)
              as? [CIQRCodeFeature])?.first?.messageString
          else {
            store.message = "无法识别图片，请选择清晰的配对码。"
            return
          }
          await store.sync(qr: code)
        }
      }
      .confirmationDialog("断开此手机与电脑的连接？", isPresented: $removing) {
        Button("断开连接", role: .destructive) { store.disconnect() }
      }
  }
  var welcome: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("连接你的电脑").font(.title.bold()).padding(.top, 20)
      Text("把四个 AI 订阅的剩余额度放进通知中心。").foregroundStyle(Palette.muted)
      VStack(alignment: .leading, spacing: 18) {
        Summary(snapshot: .empty, compact: true)
        Divider()
        ForEach(
          Array(["连接同一局域网或 Tailscale 网络", "在电脑端余量环点「连接手机」", "扫描屏幕上的一次性配对码"].enumerated()), id: \.offset
        ) { i, line in
          HStack(spacing: 10) {
            Text("\(i+1)").foregroundStyle(Palette.mint).frame(width: 28, height: 28).background(
              Palette.mint.opacity(0.12), in: Circle())
            Text(line).font(.subheadline)
          }
        }
      }.padding(18).glassPanel()
      Button {
        Task {
          if await AVCaptureDevice.requestAccess(for: .video) {
            scanner = true
          } else {
            store.message = "未允许访问相机，也可从相册选择配对码。"
          }
        }
      } label: {
        Label("扫描配对码", systemImage: "qrcode.viewfinder").font(.headline).frame(maxWidth: .infinity)
          .padding(.vertical, 9)
      }.buttonStyle(.borderedProminent).foregroundStyle(Palette.ink).disabled(store.busy)
      PhotosPicker(selection: $image, matching: .images) {
        Label("从相册识别", systemImage: "photo").frame(maxWidth: .infinity).padding(.vertical, 8)
      }.buttonStyle(.bordered).disabled(store.busy)
      Text("只同步额度和任务状态，不传对话内容。").font(.footnote).foregroundStyle(Palette.muted).frame(
        maxWidth: .infinity)
    }
  }
  func dashboard(_ host: String) -> some View {
    VStack(spacing: 18) {
      VStack(spacing: 20) {
        HStack {
          Text("订阅剩余").font(.headline)
          Spacer()
          Text(store.snapshot.timeLabel).font(.caption).foregroundStyle(Palette.muted)
        }
        Summary(snapshot: store.snapshot, compact: true)
      }.padding(17).glassPanel()
      VStack(spacing: 16) {
        ForEach(store.snapshot.providers) { p in
          Button {
            withAnimation { expanded = expanded == p.id ? nil : p.id }
          } label: {
            VStack(alignment: .leading) {
              ItemRow(item: p, expanded: expanded == p.id)
              if p.windows.isEmpty && expanded == p.id {
                Text("在电脑端打开额度来源设置，完成配置后再同步。").font(.caption).foregroundStyle(Palette.muted)
              }
            }
          }.buttonStyle(.plain)
          if p.id != store.snapshot.providers.last?.id { Divider() }
        }
      }.padding(17).glassPanel()
      VStack(alignment: .leading, spacing: 10) {
        Toggle("任务完成提醒", isOn: $store.alerts)
          .onChange(of: store.alerts) { _, enabled in
            if enabled { Task { await store.allow() } }
          }
        if store.alerts && !store.taskStatus.isEmpty {
          Text(store.taskStatus).font(.footnote).foregroundStyle(Palette.mint)
        }
        Text("打开应用时实时接收，后台在 iOS 安排刷新时补收。请在系统通知设置中允许声音。")
          .font(.footnote).foregroundStyle(Palette.muted)
      }.padding(17).glassPanel()
      if !store.notifications {
        Button("允许通知中心显示额度") { Task { await store.allow() } }.buttonStyle(.bordered)
      }
      HStack {
        Text("电脑 · " + host).foregroundStyle(Palette.muted)
        Spacer()
        Button("断开连接", role: .destructive) { removing = true }.disabled(store.busy)
      }.font(.subheadline)
      Text("下拉刷新。后台同步时间由 iOS 安排，也可添加「余量环」小组件。")
        .font(.footnote).foregroundStyle(Palette.muted).frame(
          maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct Camera: UIViewControllerRepresentable {
  let done: (String?) -> Void
  func makeUIViewController(context: Context) -> ScanController {
    let vc = ScanController()
    vc.done = done
    return vc
  }
  func updateUIViewController(_ uiViewController: ScanController, context: Context) {}
}
final class ScanController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
  var done: ((String?) -> Void)?
  let capture = AVCaptureSession()
  let worker = DispatchQueue(label: "quotaring.video")
  var preview: AVCaptureVideoPreviewLayer?
  override func viewDidLoad() {
    super.viewDidLoad()
    let output = AVCaptureMetadataOutput()
    guard let cam = AVCaptureDevice.default(for: .video),
      let input = try? AVCaptureDeviceInput(device: cam),
      capture.canAddInput(input), capture.canAddOutput(output)
    else {
      DispatchQueue.main.async { self.done?(nil) }
      return
    }
    capture.addInput(input)
    capture.addOutput(output)
    output.setMetadataObjectsDelegate(self, queue: .main)
    output.metadataObjectTypes = [.qr]
    let p = AVCaptureVideoPreviewLayer(session: capture)
    p.videoGravity = .resizeAspectFill
    view.layer.addSublayer(p)
    preview = p
    worker.async { [capture] in capture.startRunning() }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    preview?.frame = view.bounds
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    worker.async { [capture] in capture.stopRunning() }
  }
  func metadataOutput(
    _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
    from connection: AVCaptureConnection
  ) {
    if let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue {
      done?(text)
      done = nil
    }
  }
}
