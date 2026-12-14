import BackgroundTasks
import CryptoKit
import Foundation
import Security
import SwiftUI
import UserNotifications
import WidgetKit

struct Connection: Codable {
  let host, pin, token: String
  init(host: String, pin: String, token: String) {
    self.host = host
    self.pin = pin
    self.token = token
  }

  init(qr: String) throws {
    guard qr.count < 512, let u = URLComponents(string: qr), u.scheme == "qring", u.host == "pair",
      let q = u.queryItems
    else { throw LinkError.invalid }
    func field(_ s: String) -> String { q.first(where: { $0.name == s })?.value ?? "" }
    let ip = field("host")
    let chars = ip.split(separator: ".", omittingEmptySubsequences: false)
    let parts = chars.compactMap { UInt8($0) }
    guard parts.count == 4, chars.count == 4,
      parts.map({ String($0) }).joined(separator: ".") == ip,
      parts[0] == 10 || (parts[0] == 100 && (64...127).contains(parts[1])) || (parts[0] == 192 && parts[1] == 168)
        || (parts[0] == 172 && (16...31).contains(parts[1])),
      field("port") == "47971",
      field("pin").range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
      field("code").range(of: "^[a-zA-Z0-9_-]{32}$", options: .regularExpression) != nil
    else { throw LinkError.invalid }
    self.init(host: ip, pin: field("pin"), token: field("code"))
  }
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "com.orzcat.quotaring.phone", kSecAttrAccount as String: "computer",
  ]
  static func saved() -> Connection? {
    var query = self.query
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
      let data = value as? Data
    else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }
  static func clear() { SecItemDelete(query as CFDictionary) }
  func save() throws {
    var query = Self.query
    let data = try JSONEncoder().encode(self)
    query[kSecValueData as String] = data
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    var result = SecItemAdd(query as CFDictionary, nil)
    if result == errSecDuplicateItem {
      result = SecItemUpdate(
        Self.query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    }
    if result != errSecSuccess { throw LinkError.store }
  }
}
enum LinkError: String, Error {
  case invalid = "请使用电脑端余量环生成的配对码。"
  case update = "请将电脑端余量环升级到 1.1 或更高版本。"
  case store = "无法在此设备保存配对信息。"
  case expired = "配对码已使用或过期，请换一个码。"
  case revoked = "电脑已撤销连接，请重新扫码。"
  case offline = "请检查电脑连接。使用 VPN 时，请允许访问局域网。"
}
final class Pinned: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
  let connection: Connection
  private let port: Int
  init(_ config: Connection, port: Int = 47971) {
    connection = config
    self.port = port
  }
  func urlSession(
    _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    let p = challenge.protectionSpace
    guard p.host == connection.host, p.authenticationMethod == NSURLAuthenticationMethodServerTrust,
      let trust = p.serverTrust,
      let list = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
      let cert = list.first
    else {
      completionHandler(.cancelAuthenticationChallenge, nil)
      return
    }
    let bytes = SecCertificateCopyData(cert) as Data
    let pin = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    guard pin == connection.pin else {
      completionHandler(.cancelAuthenticationChallenge, nil)
      return
    }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }

  private func request(_ path: String, after: Int64 = 0, wait: Bool = false) async throws -> Data {
    let pair = path == "pair"
    guard let url = URL(string: "https://\(connection.host):\(port)/v1/" + path) else {
      throw LinkError.invalid
    }
    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = wait ? 39 : 8
    cfg.timeoutIntervalForResource = wait ? 44 : 12
    cfg.urlCache = nil
    cfg.httpShouldSetCookies = false
    let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var req = URLRequest(url: url)
    req.httpMethod = pair ? "POST" : "GET"
    req.setValue("Bearer " + connection.token, forHTTPHeaderField: "Authorization")
    if after > 0 { req.setValue(String(after), forHTTPHeaderField: "X-QuotaRing-Cursor") }
    if wait { req.setValue("1", forHTTPHeaderField: "X-QuotaRing-Wait") }
    let data: Data
    let status: Int
    do {
      let (body, response) = try await session.data(for: req)
      guard let code = (response as? HTTPURLResponse)?.statusCode else { throw LinkError.offline }
      data=body
      status=code
    } catch let e as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .timedOut].contains(e.code) && !connection.host.hasPrefix("100.") && !connection.host.hasPrefix("127.") {
      try Task.checkCancellation()
      (data,status) = try await WiFiRequest(connection,port:UInt16(port)).send(req,wait:wait)
    }
    if status == 401 { throw pair ? LinkError.expired : LinkError.revoked }
    if status == 404 && path == "tasks" { throw LinkError.update }
    guard status == 200, data.count < 64000 else { throw LinkError.offline }
    return data
  }

  func tasks(after: Int64, wait: Bool) async throws -> TaskPage {
    let data = try await request("tasks", after: after, wait: wait)
    let page = try JSONDecoder().decode(TaskPage.self, from: data)
    guard page.cursor > 0 else { throw LinkError.invalid }
    return page
  }

  func fetch(pair: Bool) async throws -> Snapshot {
    let data = try await request(pair ? "pair" : "quota")
    if pair {
      struct Paired: Decodable {
        let token: String
        let snapshot: Snapshot
      }
      let result = try JSONDecoder().decode(Paired.self, from: data)
      guard result.token.range(of: "^[a-zA-Z0-9_-]{32}$", options: .regularExpression) != nil,
        result.snapshot.providers.count == 4
      else { throw LinkError.invalid }
      try Connection(host: connection.host, pin: connection.pin, token: result.token).save()
      return result.snapshot
    }
    let result = try JSONDecoder().decode(Snapshot.self, from: data)
    guard result.providers.count == 4 else { throw LinkError.invalid }
    return result
  }
}

struct TaskPage: Decodable {
  struct Event: Decodable {
    let provider: String
    let id, at: Int64
    let seconds: Int?
    var source: String? {
      ["codex": "Codex", "antigravity": "Antigravity", "grok": "Grok", "zcode": "ZCode", "test": "测试"][provider]
    }
  }
  let cursor: Int64
  let events: [Event]
}

@MainActor final class PhoneStore: ObservableObject {
  static let shared = PhoneStore()
  static let taskID = "com.orzcat.quotaring.phone.refresh"
  private let group = UserDefaults(suiteName: Snapshot.group) ?? .standard
  @Published var snapshot = Snapshot.empty
  @Published var host = Connection.saved()?.host
  @Published var message = ""
  @Published var busy = false
  @Published var notifications = false
  @Published var taskStatus = ""
  @Published var alerts = UserDefaults.standard.bool(forKey: "alerts") {
    didSet {
      UserDefaults.standard.set(alerts, forKey: "alerts")
      if !alerts {
        taskStatus = ""
        UserDefaults.standard.removeObject(forKey: "taskCursor")
      }
    }
  }
  private var cursor: Int64 {
    get { (UserDefaults.standard.object(forKey: "taskCursor") as? NSNumber)?.int64Value ?? 0 }
    set { UserDefaults.standard.set(newValue, forKey: "taskCursor") }
  }
  init() {
    if host != nil, let bytes = group.data(forKey: "snapshot"),
      let snap = try? JSONDecoder().decode(Snapshot.self, from: bytes)
    {
      snapshot = snap
    }
  }
  func disconnect() {
    alerts = false
    Connection.clear()
    host = nil
    snapshot = .empty
    message = ""
    group.removeObject(forKey: "snapshot")
    group.removeObject(forKey: "offline")
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
    WidgetCenter.shared.reloadAllTimelines()
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
  }
  func schedule() {
    guard host != nil else { return }
    let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
    request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
    try? BGTaskScheduler.shared.submit(request)
  }
  func check() async {
    let config = await UNUserNotificationCenter.current().notificationSettings()
    notifications =
      config.authorizationStatus == .authorized || config.authorizationStatus == .provisional
  }
  func allow() async {
    let center = UNUserNotificationCenter.current()
    if await center.notificationSettings().authorizationStatus == .denied {
      if let url = URL(string: UIApplication.openSettingsURLString) {
        await UIApplication.shared.open(url)
      }
      return
    }
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
    await check()
    if notifications { await post() }
  }
  func post() async {
    guard notifications, host != nil else { return }
    let content = UNMutableNotificationContent()
    content.title =
      (snapshot.old || group.bool(forKey: "offline") ? "上次读数" : "订阅剩余") + " · " + snapshot.timeLabel
    content.body = snapshot.providers.enumerated().map { index, p in
      (index == 2 ? "\n" : (index == 0 ? "" : "    ")) + p.name + " " + p.value
    }.joined()
    content.interruptionLevel = .passive
    try? await UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: "subscriptions", content: content, trigger: nil))
  }
  private func receive(_ link: Connection, wait: Bool) async throws {
    let previous = cursor
    let page = try await Pinned(link).tasks(after: previous, wait: wait && previous > 0)
    guard !Task.isCancelled, alerts, notifications, host == link.host, previous == cursor else { return }
    taskStatus = "已连接，等待任务完成"
    cursor = page.cursor
    let events = page.events.filter { $0.id > previous && $0.source != nil }
    guard let event = events.last, let source = event.source, previous > 0 else { return }
    let content = UNMutableNotificationContent()
    content.title = events.count > 1 ? "\(events.count) 条任务提醒" :
      (event.provider == "test" ? "余量环 · 测试提醒" : source + " 任务完成")
    let time = Date(timeIntervalSince1970: TimeInterval(event.at)).formatted(date: .omitted, time: .shortened)
    content.body = events.count > 1 ? events.compactMap(\.source).suffix(6).joined(separator: "、") :
      (event.provider == "test" ? "手机已收到电脑发来的测试提醒" : time + " 完成")
    if events.count == 1, let seconds = event.seconds, seconds > 0 {
      content.body += " · 用时 " + Duration.seconds(seconds).formatted(.units(allowed: [.hours,.minutes,.seconds], width: .narrow))
    }
    content.sound = .default
    content.interruptionLevel = .active
    content.threadIdentifier = "tasks"
    try await UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: "task-\(event.id)", content: content, trigger: nil))
  }

  func listen() async {
    guard let link = Connection.saved(), link.host == host else { return }
    while !Task.isCancelled && alerts && notifications && link.host == host {
      do {
        try await receive(link, wait: true)
      } catch {
        if Task.isCancelled { return }
        if (error as? LinkError) == .revoked { disconnect(); return }
        taskStatus = (error as? LinkError) == .update ? LinkError.update.rawValue : "电脑离线，正在重连…"
        try? await Task.sleep(for: .seconds(10))
      }
    }
  }
  @discardableResult func sync(qr: String? = nil) async -> Bool {
    guard !busy else { return false }
    busy = true
    message = ""
    defer { busy = false }
    do {
      guard let link = try qr.map({ try Connection(qr: $0) }) ?? Connection.saved() else {
        return false
      }
      let latest = try await Pinned(link).fetch(pair: qr != nil)
      if qr != nil { cursor = 0 }
      host = link.host
      snapshot = latest
      group.set(try JSONEncoder().encode(latest), forKey: "snapshot")
      group.set(false, forKey: "offline")
      WidgetCenter.shared.reloadAllTimelines()
      schedule()
      await check()
      if qr != nil && !notifications { await allow() } else { await post() }
      if qr == nil && alerts && notifications && UIApplication.shared.applicationState != .active {
        try? await receive(link, wait: false)
      }
      return true
    } catch {
      let problem = (error as? LinkError) ?? .offline
      if problem == .revoked { disconnect() }
      message = problem.rawValue
      if host != nil {
        group.set(true, forKey: "offline")
        WidgetCenter.shared.reloadAllTimelines()
        await post()
        schedule()
      }
      return false
    }
  }
}
