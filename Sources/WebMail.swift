import AppKit
import SwiftUI

// A syntactic safety gate; provenance is established by opening the actual mail
// in Chrome during collection, never by constructing item URLs in this app.
enum WebMailLink {
    static func validated(_ raw:String?)->URL? {
        guard let raw,raw.count<=8192,let c=URLComponents(string:raw),c.scheme?.lowercased()=="https",c.user==nil,c.password==nil,c.fragment==nil,
              let host=c.host?.lowercased(),["outlook.cloud.microsoft","outlook.office.com","outlook.office365.com","outlook.live.com"].contains(host) else{return nil}
        let forbidden:Set<String>=["token","access_token","id_token","refresh_token","code","client_secret","password","cookie","samlresponse","session_state","code_verifier","authorization"]
        guard !(c.queryItems ?? []).contains(where:{forbidden.contains($0.name.lowercased())}) else{return nil}
        let p=c.percentEncodedPath
        guard p.range(of:#"^/mail/(?:[^/]+/)?id/[^/]+/?$"#,options:.regularExpression) != nil || p.range(of:#"^/mail/deeplink/read/[^/]+/?$"#,options:.regularExpression) != nil else{return nil}
        return c.url
    }
}
@MainActor enum ChromeMailOpener {
    static func open(_ url:URL,completion:@escaping(String?)->Void) {
        guard WebMailLink.validated(url.absoluteString) != nil else {completion("原文链接暂不可用，请等待后续更新。");return}
        guard let chrome=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.Chrome") else {completion("未找到 Google Chrome，请先安装或打开 Chrome。");return}
        let config=NSWorkspace.OpenConfiguration();config.activates=true
        NSWorkspace.shared.open([url],withApplicationAt:chrome,configuration:config) { _,error in
            DispatchQueue.main.async {completion(error.map{"Chrome 未能打开这封邮件："+$0.localizedDescription})}
        }
    }
}
struct MailReadyBubble:View {
    let text:String
    let open:()->Void
    let close:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(alignment:.top,spacing:8) {
                Text("💌").font(.system(size:17))
                Button(action:open) {Text(text).font(.system(size:12,weight:.medium)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)}.buttonStyle(.plain)
                Spacer(minLength:0)
                Button(action:close) {Image(systemName:"xmark").font(.system(size:10))}.buttonStyle(.plain).accessibilityLabel("关闭邮件提醒")
            }
            Button("查看邮箱汇总",action:open).font(.system(size:10)).buttonStyle(.plain).foregroundStyle(Color(red:0.67,green:0.40,blue:0.23))
        }.padding(13).frame(width:230,height:102).background(Color(red:1,green:0.97,blue:0.91),in:RoundedRectangle(cornerRadius:18)).foregroundStyle(Color(red:0.30,green:0.24,blue:0.19))
            .accessibilityElement(children:.contain).accessibilityLabel("毛毛邮件提醒气泡")
    }
}
@MainActor final class MailNoticeController {
    private var panel:NSPanel?
    func hide() {panel?.orderOut(nil);panel=nil}
    func show(text:String,anchor:NSPanel,dogCenter:CGPoint,open:@escaping()->Void,close:@escaping()->Void) {
        hide()
        let p=NSPanel(contentRect:NSRect(x:0,y:0,width:230,height:102),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=true;p.level = .floating;p.hidesOnDeactivate=false
        p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        p.contentView=NSHostingView(rootView:MailReadyBubble(text:text,open:open,close:close))
        let screen=anchor.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        let left=dogCenter.x-330
        let x=left<screen.minX ? min(screen.maxX-230,dogCenter.x+85):left
        p.setFrameOrigin(CGPoint(x:max(screen.minX,x),y:max(screen.minY,min(screen.maxY-102,dogCenter.y+85))))
        panel=p;p.orderFrontRegardless()
    }
}
