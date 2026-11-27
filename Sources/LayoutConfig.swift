import Foundation
import AppKit
import SwiftUI

struct ButtonAppearance:Codable,Equatable {
    var text:String;var icon:String;var fontSize:Double=10;var iconSize:Double=10
    var width:Double=78;var height:Double=28;var radius:Double=8
    var background:String="#FFF7E8";var border:String="#A86B402E";var borderWidth:Double=0.6
    var dx:Double=0;var dy:Double=0
}
struct EnergyAppearance:Codable,Equatable {
    var x:Double=0;var y:Double=79;var width:Double=78;var height:Double=5;var radius:Double=2.5
    var track:String="#80808026";var fill:String="#99B875"
    var showValue=true;var showText=false;var showIcon=true;var text="活力"
}
struct EnergyRules:Codable,Equatable {
    var hourlyDrain:Double=8;var foodGain:Double=15;var foodDailyLimit:Int=2
    var petGain:Double=2;var petDailyCap:Double=10;var lowThreshold:Double=20
    static let floor=10.0
}
struct LayoutConfig:Codable,Equatable {
    var version=1
    var feed=ButtonAppearance(text:"喂狗粮",icon:"circle.grid.2x2.fill")
    var pet=ButtonAppearance(text:"摸摸小狗",icon:"hand.draw.fill")
    var groupX:Double = -123;var groupY:Double=10.5;var gap:Double=7
    var energy=EnergyAppearance();var rules=EnergyRules()
    static let defaults=LayoutConfig()
    func center(_ item:LayoutItem)->CGPoint {
        switch item {
        case .feed:return CGPoint(x:groupX+feed.dx,y:groupY-(gap+pet.height)/2+feed.dy)
        case .pet:return CGPoint(x:groupX+pet.dx,y:groupY+(gap+feed.height)/2+pet.dy)
        case .energy:return CGPoint(x:energy.x,y:energy.y)
        }
    }
    var geometry:CompanionGeometry {CompanionGeometry(config:normalized())}
    func normalized()->Self {
        var c=self
        func limit(_ v:Double,_ low:Double,_ high:Double,_ fallback:Double)->Double {v.isFinite ? min(high,max(low,v)):fallback}
        func button(_ b:ButtonAppearance)->ButtonAppearance {
            var b=b;b.text=String(b.text.prefix(30));b.icon=String(b.icon.prefix(80))
            b.width=limit(b.width,32,160,78);b.height=limit(b.height,14,64,28)
            b.fontSize=limit(b.fontSize,7,24,10);b.iconSize=limit(b.iconSize,6,30,10)
            b.radius=limit(b.radius,0,32,8);b.borderWidth=limit(b.borderWidth,0,6,0.6)
            b.dx=limit(b.dx,-160,160,0);b.dy=limit(b.dy,-100,100,0)
            b.background=validHex(b.background) ? b.background:"#FFF7E8"
            b.border=validHex(b.border) ? b.border:"#A86B402E";return b
        }
        c.feed=button(c.feed);c.pet=button(c.pet)
        c.groupX=limit(c.groupX,-200,200,-123);c.groupY=limit(c.groupY,-100,100,10.5);c.gap=limit(c.gap,0,60,7)
        // Individual controls stay in a bounded workspace; window size follows its union.
        for item in [LayoutItem.feed,.pet] {
            let center=c.center(item);let x=limit(center.x,-200,200,0);let y=limit(center.y,-120,120,0)
            if item == .feed {c.feed.dx+=x-center.x;c.feed.dy+=y-center.y}
            else {c.pet.dx+=x-center.x;c.pet.dy+=y-center.y}
        }
        c.energy.x=limit(c.energy.x,-200,200,0);c.energy.y=limit(c.energy.y,-120,120,79)
        c.energy.width=limit(c.energy.width,30,220,78);c.energy.height=limit(c.energy.height,2,28,5)
        c.energy.radius=limit(c.energy.radius,0,14,2.5)
        c.energy.track=validHex(c.energy.track) ? c.energy.track:"#80808026"
        c.energy.fill=validHex(c.energy.fill) ? c.energy.fill:"#99B875"
        c.rules.hourlyDrain=limit(c.rules.hourlyDrain,0,30,8);c.rules.foodGain=limit(c.rules.foodGain,0,100,15)
        c.rules.foodDailyLimit=min(10,max(0,c.rules.foodDailyLimit));c.rules.petGain=limit(c.rules.petGain,0,10,2)
        c.rules.petDailyCap=limit(c.rules.petDailyCap,0,30,10);c.rules.lowThreshold=limit(c.rules.lowThreshold,10,50,20)
        return c
    }
}
enum LayoutItem:String,CaseIterable,Identifiable {case feed="喂狗粮",pet="摸摸小狗",energy="能量条";var id:String{rawValue}}
struct CompanionGeometry:Equatable {
    let bounds:CGRect
    var size:CGSize {bounds.size}
    var origin:CGPoint {CGPoint(x:-bounds.minX,y:-bounds.minY)}
    init(config:LayoutConfig) {
        var r=CGRect(x:-70,y:-92,width:140,height:180)
        for item in [LayoutItem.feed,.pet] {
            let b=item == .feed ? config.feed:config.pet,p=config.center(item)
            r=r.union(CGRect(x:p.x-b.width/2,y:p.y-b.height/2,width:b.width,height:b.height))
        }
        let e=config.energy;let extra=(e.showIcon ? 14.0:0)+(e.showText ? 26.0:0)+(e.showValue ? 25.0:0)
        r=r.union(CGRect(x:e.x-(e.width+extra)/2,y:e.y-max(12,e.height)/2,width:e.width+extra,height:max(12,e.height)))
        r=r.insetBy(dx:-18,dy:-18)
        if r.width<244 {r=r.insetBy(dx:-(244-r.width)/2,dy:0)}
        bounds=r
    }
}
func validHex(_ s:String)->Bool {s.range(of:"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$",options:.regularExpression) != nil}
extension Color {
    init(layoutHex:String) {
        let str=layoutHex.trimmingCharacters(in:CharacterSet(charactersIn:"#"));let n=UInt64(str,radix:16) ?? 0
        let alpha=str.count==8 ? Double(n&255)/255:1;let rgb=str.count==8 ? n>>8:n
        self.init(.sRGB,red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255,opacity:alpha)
    }
    var layoutHex:String {
        guard let c=NSColor(self).usingColorSpace(.sRGB) else{return "#FFFFFF"}
        return String(format:"#%02X%02X%02X%02X",Int((c.redComponent*255).rounded()),Int((c.greenComponent*255).rounded()),Int((c.blueComponent*255).rounded()),Int((c.alphaComponent*255).rounded()))
    }
}
@MainActor final class LayoutStore:ObservableObject {
    let url:URL
    @Published private(set) var saved:LayoutConfig
    @Published var draft:LayoutConfig {didSet{onChange?()}}
    @Published private(set) var editing=false
    @Published var selected:LayoutItem = .feed
    @Published var moveTogether=true
    @Published var guides=true
    @Published var testEnergy:Double=65
    @Published var previewAction="正常"
    @Published var previewCard=true
    @Published var message=""
    var onChange:(()->Void)?
    var onEditingChange:((Bool)->Void)?
    var onRulesChange:((EnergyRules)->Void)?
    var current:LayoutConfig {(editing ? draft:saved).normalized()}
    var panelHeight:Double {min(NSScreen.main?.visibleFrame.height ?? 900,max(650,current.geometry.size.height+426))}
    init(url:URL) {
        self.url=url
        let value=(try? Data(contentsOf:url)).flatMap{try? JSONDecoder().decode(LayoutConfig.self,from:$0)}
        let config=value?.version == 1 ? value!.normalized():.defaults
        saved=config;draft=config
    }
    func begin() {guard !editing else{return};draft=saved;message="";previewAction="正常";editing=true;onEditingChange?(true);onChange?()}
    func apply() throws {
        let config=draft.normalized();try JSONEncoder().encode(config).write(to:url,options:.atomic)
        saved=config;draft=config;editing=false;onRulesChange?(config.rules);onEditingChange?(false);onChange?()
    }
    func cancel() {guard editing else{return};draft=saved;editing=false;previewAction="正常";onEditingChange?(false);onChange?()}
    func reset() {draft = .defaults;message="已恢复改造前默认布局；保存后生效。"}
    func export(to path:URL)throws {let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys];try encoder.encode(draft.normalized()).write(to:path,options:.atomic)}
    func importConfig(from path:URL)throws {
        let data=try Data(contentsOf:path);guard data.count<=1_000_000 else{throw CocoaError(.fileReadTooLarge)}
        let config=try JSONDecoder().decode(LayoutConfig.self,from:data)
        guard config.version==1 else{throw CocoaError(.fileReadCorruptFile)}
        draft=config.normalized();message="已导入预览；点击保存并应用后持久生效。"
    }
    func move(_ item:LayoutItem,from config:LayoutConfig,translation:CGSize) {
        var next=config
        func snap(_ v:Double,_ targets:[Double])->Double {targets.first(where:{abs(v-$0)<4}) ?? v}
        if item == .energy {next.energy.x=snap(config.energy.x+translation.width,[0,config.groupX]);next.energy.y=snap(config.energy.y+translation.height,[0,70,79])}
        else if moveTogether {next.groupX=snap(config.groupX+translation.width,[0,-123]);next.groupY=snap(config.groupY+translation.height,[0,10.5])}
        else {
            let old=config.center(item),other=config.center(item == .feed ? .pet:.feed)
            let x=snap(old.x+translation.width,[0,other.x]),y=snap(old.y+translation.height,[0,other.y])
            if item == .feed {next.feed.dx+=x-old.x;next.feed.dy+=y-old.y}
            else {next.pet.dx+=x-old.x;next.pet.dy+=y-old.y}
        }
        draft=next.normalized()
    }
}
