import Foundation
import SwiftUI

struct Allowance: Codable, Hashable {
  let label: String
  let left: Int
  let reset: Int
  var isCurrent: Bool { reset == 0 || reset > Int(Date().timeIntervalSince1970) }
  var resetLabel: String {
    guard reset > 0 else { return "未提供重置时间" }
    let date = Date(timeIntervalSince1970: Double(reset))
    let cal = Calendar.current
    if date < Date() { return "等待更新" }
    let prefix =
      cal.isDateInToday(date) ? "今天" : (cal.isDateInTomorrow(date) ? "明天" : date.text("M 月 d 日"))
    return prefix + " " + date.text("HH:mm") + " 重置"
  }
}
struct Provider: Codable, Identifiable {
  let id, name, status, detail: String
  let windows: [Allowance]
  let checked: Int
  var main: Allowance? { windows.first(where: { $0.isCurrent }) }
  var value: String { main.map { "\($0.left)%" } ?? "—" }
  var stale: Bool {
    status == "stale" || (checked > 0 && Date().timeIntervalSince1970 - Double(checked) > 1200)
  }
  var caption: String {
    if let first = main {
      return stale ? "上次读数 · " + first.label : first.label
    }
    return windows.isEmpty ? detail : "等待更新"
  }
  var badge: String {
    switch status {
    case "auth": return "待登录"
    case "setup": return "待配置"
    case "loading": return "读取中"
    default: return "待更新"
    }
  }
  var color: Color {
    switch id {
    case "codex": return Palette.mint
    case "antigravity": return Color(red: 0.43, green: 0.75, blue: 1)
    case "grok": return Color(red: 1, green: 0.73, blue: 0.4)
    default: return Color(red: 0.78, green: 0.65, blue: 1)
    }
  }
  var symbol: String {
    switch id {
    case "codex": return "chevron.left.forwardslash.chevron.right"
    case "antigravity": return "mountain.2.fill"
    case "grok": return "sparkle"
    default: return "bolt.fill"
    }
  }
}

struct Snapshot: Codable {
  let updated: Int
  let providers: [Provider]
  var timeLabel: String {
    updated == 0 ? "等待同步" : Date(timeIntervalSince1970: Double(updated)).text("M/d HH:mm")
  }
  var old: Bool { updated > 0 && Date().timeIntervalSince1970 - Double(updated) > 1200 }
  static var empty: Snapshot {
    Snapshot(
      updated: 0,
      providers: ["Codex", "Antigravity", "Grok", "ZCode"].map {
        Provider(
          id: $0.lowercased(), name: $0, status: "loading", detail: "等待同步", windows: [], checked: 0)
      })
  }
  static let group = "group.com.orzcat.quotaring"
}
extension Date {
  func text(_ format: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = format
    return f.string(from: self)
  }
}
enum Palette {
  static let mint = Color(red: 0.36, green: 0.92, blue: 0.72)
  static let ink = Color(red: 0.053, green: 0.075, blue: 0.11)
  static let panel = Color.white.opacity(0.055)
  static let muted = Color(red: 0.68, green: 0.73, blue: 0.79)
  static var background: some View { GlassSky() }
}

struct GlassSky: View {
  var body: some View {
    GeometryReader { geo in
      let diameter=max(geo.size.width,geo.size.height)
      ZStack {
        LinearGradient(colors:[Color(red:0.035,green:0.067,blue:0.11),Color(red:0.03,green:0.046,blue:0.086)],startPoint:.top,endPoint:.bottom)
        RadialGradient(colors:[Color(red:0.02,green:0.65,blue:0.54).opacity(0.41),.clear],center:UnitPoint(x:0.03,y:0.06),startRadius:0,endRadius:diameter*0.67)
        RadialGradient(colors:[Color(red:0.17,green:0.39,blue:0.96).opacity(0.37),.clear],center:UnitPoint(x:1,y:0.34),startRadius:0,endRadius:diameter*0.61)
        RadialGradient(colors:[Color.purple.opacity(0.19),.clear],center:UnitPoint(x:0.30,y:1.08),startRadius:0,endRadius:diameter*0.6)
      }
    }.allowsHitTesting(false)
  }
}
struct Frost: ViewModifier {
  var radius: CGFloat
  @Environment(\.accessibilityReduceTransparency) var solid
  func body(content: Content) -> some View {
    let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
    content.background {
      if solid {shape.fill(Color(red:0.09,green:0.14,blue:0.19))}
      else {
        shape.fill(.ultraThinMaterial).opacity(0.58)
        shape.fill(LinearGradient(colors:[.white.opacity(0.115),.white.opacity(0.026),.white.opacity(0.066)],startPoint:.topLeading,endPoint:.bottomTrailing))
      }
    }.overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.30),.white.opacity(0.065),.white.opacity(0.18)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.9).allowsHitTesting(false))
    .shadow(color:.black.opacity(0.09),radius:12,y:5)
  }
}
extension View {
  func glassPanel(_ radius:CGFloat=22) -> some View { modifier(Frost(radius:radius)) }
}

struct QuotaRing: View {
  let item: Provider
  var diameter: CGFloat
  var body: some View {
    let amount = item.main
    let width = max(4, diameter * 0.091)
    ZStack {
      Circle().strokeBorder(item.color.opacity(amount == nil ? 0.15 : 0.18), lineWidth: width)
      if let amount, amount.left > 0 {
        Circle().inset(by: width / 2).trim(from: 0, to: CGFloat(amount.left) / 100)
          .stroke(
            AngularGradient(colors: [item.color.opacity(0.72), item.color, item.color.opacity(0.94),item.color],center:.center),
            style: StrokeStyle(lineWidth: width, lineCap: .round)
          )
          .rotationEffect(.degrees(-90)).opacity(item.stale ? 0.56 : 1).shadow(color:item.color.opacity(0.34),radius:diameter*0.06)
      }
      if amount == nil {
        Image(systemName: item.symbol).font(.system(size: diameter * 0.31, weight: .semibold))
          .foregroundStyle(item.color.opacity(0.8))
      } else {
        Text(item.value).font(.system(size: diameter * 0.265, weight: .bold, design: .rounded))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72).foregroundStyle(.white)
          .frame(width: diameter * 0.72)
      }
    }
    .frame(width: diameter, height: diameter)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      item.name + " " + (amount == nil ? item.caption : item.caption + "剩余 " + item.value))
  }
}
struct Brand: View {
  var body: some View {
    HStack(spacing: 9) {
      ZStack {
        Circle().trim(from: 0, to: 0.79).stroke(
          Palette.mint, style: .init(lineWidth: 3.3, lineCap: .round)
        ).rotationEffect(.degrees(-90))
        Circle().inset(by: 6).trim(from: 0, to: 0.62).stroke(
          Color.cyan, style: .init(lineWidth: 3, lineCap: .round)
        ).rotationEffect(.degrees(90))
      }.frame(width: 23, height: 23).shadow(color:Palette.mint.opacity(0.55),radius:6)
      Text("余量环").font(.system(size: 22, weight: .bold, design:.rounded))
    }.foregroundStyle(.white)
  }
}
struct Summary: View {
  let snapshot: Snapshot
  var compact = false
  var body: some View {
    HStack(spacing: 0) {
      ForEach(snapshot.providers) { p in
        VStack(spacing: 9) {
          QuotaRing(item: p, diameter: compact ? 56 : 72)
          Text(p.name).font(.system(size: compact ? 11 : 13, weight: .semibold))
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
      }
    }
  }
}
struct ItemRow: View {
  let item: Provider
  var expanded: Bool
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        Image(systemName: item.symbol)
          .font(.system(size: 15, weight: .semibold))
          .frame(width: 36, height: 36)
          .background(item.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
          .foregroundStyle(item.color)
        VStack(alignment: .leading, spacing: 4) {
          Text(item.name).font(.system(size: 15, weight: .semibold))
          Text(item.caption).font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(2)
        }
        Spacer(minLength: 2)
        if let w = item.main {
          VStack(alignment: .trailing, spacing: 4) {
            Text(item.value).font(.system(size: 16, weight: .bold, design: .rounded))
              .foregroundStyle(item.color)
            if w.reset > 0 {
              Text(w.resetLabel).font(.system(size: 11)).foregroundStyle(Palette.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            }
          }
        } else {
          Text(item.badge).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
        }
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
          .foregroundStyle(Palette.muted).rotationEffect(.degrees(expanded ? 90 : 0))
      }
      if expanded {
        ForEach(Array(item.windows.enumerated()), id: \.offset) { _, w in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(w.label)
              Spacer()
              Text(w.resetLabel).foregroundStyle(Palette.muted)
              Text(w.isCurrent ? "\(w.left)%" : "—").foregroundStyle(item.color)
            }.font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
            ProgressView(value: w.isCurrent ? Double(w.left) : 0, total: 100).tint(item.color)
          }
        }.padding(.leading, 4)
        if item.checked > 0 {
          Text("读取于 " + Date(timeIntervalSince1970: Double(item.checked)).text("M 月 d 日 HH:mm"))
            .font(.caption).foregroundStyle(Palette.muted).frame(
              maxWidth: .infinity, alignment: .leading)
        }
      }
    }.foregroundStyle(.white).contentShape(Rectangle())
  }
}
