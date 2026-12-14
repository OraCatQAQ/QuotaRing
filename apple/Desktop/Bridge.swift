import Security
import SwiftUI
import WidgetKit

struct DesktopState: Decodable {
  let snapshot: Snapshot
  let hosts: [String]
  let pairing: String
  let expires, devices: Int
  let busy: Bool
  let message: String
  let agyHook: Bool
  let hookNote: String
  static let empty = DesktopState(
    snapshot: .empty, hosts: [], pairing: "", expires: 0, devices: 0, busy: true, message: "", agyHook: false, hookNote: "")
}
enum Vault {
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "com.orzcat.quotaring",
    kSecAttrAccount as String: "GLM Coding Plan",
  ]
  static func read() -> [String: String] {
    guard UserDefaults.standard.bool(forKey: "hasKey") else { return [:] }
    var request = query
    request[kSecReturnData as String] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else { return [:] }
    return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
  }
  static func set(_ key: String, region: String) -> Bool {
    let new = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if new.isEmpty {
      let status = SecItemDelete(query as CFDictionary)
      if status != errSecSuccess && status != errSecItemNotFound { return false }
      UserDefaults.standard.set(false, forKey: "hasKey")
      return true
    }
    let data = try! JSONEncoder().encode(["key": new, "region": region])
    var req = query
    req[kSecValueData as String] = data
    var status = SecItemAdd(req as CFDictionary, nil)
    if status == errSecDuplicateItem {
      status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    }
    if status == errSecSuccess { UserDefaults.standard.set(true, forKey: "hasKey") }
    return status == errSecSuccess
  }
}
@MainActor final class Monitor: ObservableObject {
  @Published var state = DesktopState.empty
  @Published var error = ""
  private var process: Process?
  private var input: FileHandle?
  private var buffer = Data()
  private var lastReload = 0
  init() { start() }
  func start() {
    if process?.isRunning == true { return }
    error = ""
    guard let folder = Bundle.main.executableURL?.deletingLastPathComponent() else { return }
    let p = Process()
    let reader = Pipe()
    let writer = Pipe()
    p.executableURL = folder.appendingPathComponent("QuotaBridge")
    p.arguments = ["--stdio"]
    var env = ProcessInfo.processInfo.environment
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    env["PATH"] =
      "\(home)/.local/bin:\(home)/.grok/bin:/opt/homebrew/bin:/usr/local/bin:"
      + (env["PATH"] ?? "/usr/bin:/bin")
    p.environment = env
    p.standardOutput = reader
    p.standardInput = writer
    p.standardError = FileHandle.nullDevice
    reader.fileHandleForReading.readabilityHandler = { [weak self] file in
      let bytes = file.availableData
      if bytes.isEmpty {
        file.readabilityHandler = nil
        return
      }
      DispatchQueue.main.async { self?.consume(bytes) }
    }
    p.terminationHandler = { [weak self] proc in
      DispatchQueue.main.async {
        self?.error = proc.terminationStatus == 2 ? "本机服务端口已占用，请关闭重复运行的余量环。" : "服务已停止，请重试。"
      }
    }
    do {
      try p.run()
      self.process = p
      self.input = writer.fileHandleForWriting
      send("setup", Vault.read())
    } catch { self.error = "无法启动本机服务。" }
  }
  private func consume(_ data: Data) {
    buffer.append(data)
    while let n = buffer.firstIndex(of: 10) {
      let line = buffer.prefix(upTo: n)
      if let s = try? JSONDecoder().decode(DesktopState.self, from: line) {
        state = s
        if !s.busy && s.snapshot.updated > lastReload {
          lastReload = s.snapshot.updated
          WidgetCenter.shared.reloadTimelines(ofKind: "QuotaRings")
        }
      }
      buffer.removeSubrange(...n)
    }
  }
  func send(_ action: String, _ values: [String: String] = [:]) {
    guard let input, process?.isRunning == true else { return }
    var req = values
    req["action"] = action
    if var data = try? JSONSerialization.data(withJSONObject: req) {
      data.append(10)
      do { try input.write(contentsOf: data) } catch { self.error = "无法与本机服务通信。" }
    }
  }
  func stop() {
    send("quit")
    try? input?.close()
  }
}
