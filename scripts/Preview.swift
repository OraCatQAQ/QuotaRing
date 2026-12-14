import AppKit
import SwiftUI

@main struct Preview {
  @MainActor static func main() throws {
    let rows=Snapshot.empty.providers.enumerated().map { index,p in
      Provider(id:p.id,name:p.name,status:"ready",detail:"",windows:[
        Allowance(label:["5 小时","Gemini · 每周","每周","GLM Coding Plan"][index],left:[86,64,32,75][index],reset:0)
      ],checked:0)
    }
    let snapshot=Snapshot(updated:0,providers:rows)
    let content=VStack(spacing:20) {
      HStack {
        Brand()
        Spacer()
        Label("连接手机",systemImage:"qrcode").font(.system(size:13,weight:.medium))
          .padding(.horizontal,13).padding(.vertical,8)
          .foregroundStyle(Palette.mint).background(Palette.mint.opacity(0.1),in:Capsule())
        Image(systemName:"gearshape").font(.system(size:17))
      }
      VStack(spacing:18) {
        HStack {
          Text("订阅剩余").font(.system(size:14,weight:.semibold))
          Spacer()
          Text("刚刚更新").font(.system(size:12)).foregroundStyle(Palette.muted)
          Image(systemName:"arrow.clockwise")
        }.padding(.horizontal,8)
        Summary(snapshot:snapshot)
      }.padding(.vertical,18).padding(.horizontal,9).glassPanel(26)
      VStack(spacing:0){
        ForEach(rows){row in
          ItemRow(item:row,expanded:false).padding(.horizontal,16).padding(.vertical,14)
          if row.id != rows.last?.id {Divider().padding(.leading,65).opacity(0.6)}
        }
      }.glassPanel(24)
      HStack {
        Circle().fill(Palette.mint).frame(width:6,height:6)
        Text("本机每 5 分钟更新")
        Spacer()
        Label("已连接 1 台",systemImage:"iphone")
      }.font(.system(size:12)).foregroundStyle(Palette.muted)
    }.padding(24).frame(width:502).background(Palette.background)
      .foregroundStyle(.white).environment(\.colorScheme,.dark)
      .clipShape(RoundedRectangle(cornerRadius:25))
    let r=ImageRenderer(content:content);r.scale=2
    guard let cg=r.cgImage else {fatalError("no image")}
    let bytes=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
    try bytes?.write(to:URL(fileURLWithPath:"docs/images/dashboard.png"))
  }
}
