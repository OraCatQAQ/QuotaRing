import SwiftUI

@MainActor final class ReleaseCheck: ObservableObject {
  static let shared = ReleaseCheck()
  static let url = URL(string:"https://github.com/OraCatQAQ/QuotaRing/releases/latest")!
  let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.2.0"
  @Published var checking = false
  @Published var result = ""
  @Published var latest = UserDefaults.standard.string(forKey:"releaseTag") ?? ""
  @Published var automatic = UserDefaults.standard.object(forKey:"automaticUpdates") as? Bool ?? true {
    didSet {UserDefaults.standard.set(automatic,forKey:"automaticUpdates")}
  }
  var available: Bool {
    Self.isNewer(latest,than:current)
  }
  static func isNewer(_ tag:String,than current:String) -> Bool {
    guard tag.range(of:"^v?[0-9]{1,6}\\.[0-9]{1,6}\\.[0-9]{1,6}$",options:.regularExpression) != nil else {return false}
    let a = tag.drop(while:{$0=="v"}).split(separator:".").compactMap{Int($0)}
    let b = current.split(separator:".").compactMap{Int($0)}
    return b.lexicographicallyPrecedes(a)
  }
  func check(_ manual:Bool = false) async {
    let prefs = UserDefaults.standard
    let due = Date().timeIntervalSince1970 >= prefs.double(forKey:"releaseNext")
    guard !checking, manual || (automatic && due) else {return}
    checking = true
    defer { checking = false }
    struct Info:Decodable {let tag_name:String;let draft,prerelease:Bool}
    do {
      let url = URL(string:"https://api.github.com/repos/OraCatQAQ/QuotaRing/releases/latest")!
      var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:9)
      request.setValue("QuotaRing/"+current,forHTTPHeaderField:"User-Agent")
      let session=URLSession(configuration:.ephemeral)
      defer {session.invalidateAndCancel()}
      let (bytes,response)=try await session.data(for:request)
      guard (response as? HTTPURLResponse)?.statusCode==200, response.url?.host=="api.github.com", bytes.count<1048576 else {throw URLError(.badServerResponse)}
      let r=try JSONDecoder().decode(Info.self,from:bytes)
      guard !r.draft && !r.prerelease, r.tag_name.range(of:"^v?[0-9]{1,6}\\.[0-9]{1,6}\\.[0-9]{1,6}$",options:.regularExpression) != nil else {throw URLError(.badServerResponse)}
      latest = r.tag_name
      prefs.set(latest,forKey:"releaseTag")
      prefs.set(Date().addingTimeInterval(86400).timeIntervalSince1970,forKey:"releaseNext")
      result = available ? "发现新版本 "+latest : "已是最新版"
    } catch {
      prefs.set(Date().addingTimeInterval(3600).timeIntervalSince1970,forKey:"releaseNext")
      result = manual ? "暂时无法访问 GitHub，请稍后再试" : ""
    }
  }
}

struct UpdatesPanel: View {
  @ObservedObject private var release = ReleaseCheck.shared
  var body: some View {
    VStack(alignment:.leading,spacing:11){
      HStack {
        Text("QuotaRing  "+release.current).font(.headline)
        Spacer()
        Button(release.checking ? "检查中…" : "检查更新"){ Task {await release.check(true)} }
          .disabled(release.checking).foregroundStyle(Palette.mint)
      }
      Toggle("每天检查 GitHub 新版本",isOn:$release.automatic).toggleStyle(.switch)
      if release.available {
        Link("查看 "+release.latest+" 版本说明", destination:ReleaseCheck.url).foregroundStyle(Palette.mint)
      } else if !release.result.isEmpty {Text(release.result).foregroundStyle(Palette.muted)}
    }.font(.system(size:13)).padding(16).glassPanel()
  }
}
struct UpdateLink: View {
  @ObservedObject private var release = ReleaseCheck.shared
  var body: some View {
    if release.available {
      Link(destination:ReleaseCheck.url) {
        Label("可更新 "+release.latest,systemImage:"arrow.down.circle.fill").font(.caption.bold())
      }.foregroundStyle(Palette.mint)
    }
  }
}
