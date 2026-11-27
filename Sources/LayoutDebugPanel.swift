import AppKit
import SwiftUI

struct LayoutDebugView:View {
    @ObservedObject var store:LayoutStore
    let close:()->Void
    var body:some View {
        VStack(spacing:10) {
            Text("毛毛 · 开发布局调试").font(.headline)
            Text("毛毛固定 140 pt；位置以毛毛中心为 (0, 0)，向右／向下为正。") .font(.caption).foregroundStyle(.secondary)
            TabView {
                ScrollView {layoutForm.padding()}.tabItem {Text("布局与外观")}
                ScrollView {rulesForm.padding()}.tabItem {Text("活力规则")}
                VStack(alignment:.leading,spacing:16) {
                    Text("以下仅为预览，不更改真实能量、任务状态或提醒。")
                    number("测试能量",$store.testEnergy)
                    Slider(value:$store.testEnergy,in:0...100)
                    Picker("动作预览",selection:$store.previewAction) {ForEach(["正常","摇尾","敲键盘","前趴","叼信","庆祝","落粮","吃粮","满足","抚摸"],id:\.self) {Text($0)}}
                    Toggle("展开主卡片预览",isOn:$store.previewCard)
                    Toggle("显示参考线及选中框",isOn:$store.guides)
                    Spacer()
                }.padding().tabItem {Text("无副作用预览")}
            }
            if !store.message.isEmpty {Text(store.message).font(.caption).foregroundStyle(.secondary)}
            HStack {
                Button("导入配置") {importFile()};Button("导出配置") {exportFile()};Spacer();Button("恢复默认") {store.reset()}
            }
            HStack {
                Button("取消本次修改") {store.cancel();close()}
                Spacer()
                Button("保存并应用") {do {try store.apply();close()}catch{store.message="保存失败："+error.localizedDescription}}.buttonStyle(.borderedProminent)
            }
        }.padding(16).frame(minWidth:430,minHeight:610)
    }
    var layoutForm:some View {
        VStack(alignment:.leading,spacing:14) {
            Picker("选中组件",selection:$store.selected) {ForEach(LayoutItem.allCases) {Text($0.rawValue).tag($0)}}
            Toggle("两个按钮一起移动",isOn:$store.moveTogether)
            Text("在实际悬浮窗口拖动框，或输入下方数值。拖动不执行操作。").font(.caption).foregroundStyle(.secondary)
            GroupBox("按钮组位置与间距") {
                VStack {number("组水平 X",$store.draft.groupX);number("组垂直 Y",$store.draft.groupY);number("按钮间距",$store.draft.gap)}.padding(5)
            }
            buttonForm("喂狗粮按钮",$store.draft.feed)
            buttonForm("摸摸小狗按钮",$store.draft.pet)
            GroupBox("能量条外观与位置") {
                VStack {
                    number("水平 X",$store.draft.energy.x);number("垂直 Y",$store.draft.energy.y)
                    number("轨道宽",$store.draft.energy.width);number("轨道高",$store.draft.energy.height);number("圆角",$store.draft.energy.radius)
                    color("轨道颜色",$store.draft.energy.track);color("填充颜色",$store.draft.energy.fill)
                    Toggle("显示数值",isOn:$store.draft.energy.showValue);Toggle("显示文字",isOn:$store.draft.energy.showText);Toggle("显示能量图标",isOn:$store.draft.energy.showIcon)
                    HStack {Text("能量文字");TextField("活力",text:$store.draft.energy.text)}
                }.padding(5)
            }
            let c=store.current
            ForEach(LayoutItem.allCases) {item in
                let p=c.center(item)
                Text("\(item.rawValue)：X \(p.x,specifier:"%.1f")，Y \(p.y,specifier:"%.1f")").font(.caption).monospacedDigit()
            }
            Text("轨道上边与毛毛底部间距：\(c.energy.y-c.energy.height/2-70,specifier:"%.1f") pt").font(.caption)
        }.textFieldStyle(.roundedBorder)
    }
    var rulesForm:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("真实活力规则（与外观分开）").font(.headline)
            Text("每日首次启动恢复100；最低保留10。仅计算毛毛运行且电脑清醒的陪伴时长。低活力不影响服务。") .font(.caption)
            number("每小时自然消耗",$store.draft.rules.hourlyDrain)
            number("每餐恢复",$store.draft.rules.foodGain)
            Stepper("每日有效喂食次数：\(store.draft.rules.foodDailyLimit)",value:$store.draft.rules.foodDailyLimit,in:0...10)
            number("每次有效抚摸恢复",$store.draft.rules.petGain)
            number("每日抚摸恢复上限",$store.draft.rules.petDailyCap)
            number("低活力提醒阈值",$store.draft.rules.lowThreshold)
            Text("只有保存并应用才改变规则；恢复默认会同时恢复本次要求的活力规则。").font(.caption).foregroundStyle(.secondary)
        }
    }
    func buttonForm(_ title:String,_ binding:Binding<ButtonAppearance>)->some View {
        GroupBox(title) {
            VStack {
                HStack {Text("文字");TextField("按钮文字",text:binding.text)}
                HStack {Text("SF Symbols 图标名");TextField("可留空",text:binding.icon)}
                number("字体大小",binding.fontSize);number("图标大小",binding.iconSize)
                number("宽度",binding.width);number("高度",binding.height);number("圆角",binding.radius)
                color("背景色",binding.background);color("边框颜色",binding.border);number("边框宽度",binding.borderWidth)
                number("单独水平偏移",binding.dx);number("单独垂直偏移",binding.dy)
            }.padding(5)
        }
    }
    func number(_ title:String,_ value:Binding<Double>)->some View {
        HStack {Text(title);Spacer();LayoutNumberField(title:title,value:value).frame(width:92)}
    }
    func color(_ title:String,_ value:Binding<String>)->some View {
        HStack {
            ColorPicker(title,selection:Binding(get:{Color(layoutHex:value.wrappedValue)},set:{value.wrappedValue=$0.layoutHex}),supportsOpacity:true)
            TextField("#RRGGBBAA",text:value).frame(width:100).accessibilityLabel(title+"十六进制")
        }
    }
    func importFile() {
        let panel=NSOpenPanel();panel.allowedContentTypes=[.json];panel.allowsMultipleSelection=false
        if panel.runModal() == .OK,let url=panel.url {do{try store.importConfig(from:url)}catch{store.message="导入失败："+error.localizedDescription}}
    }
    func exportFile() {
        let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="maomao-layout.json"
        if panel.runModal() == .OK,let url=panel.url {do{try store.export(to:url);store.message="已导出当前预览配置。"}catch{store.message="导出失败："+error.localizedDescription}}
    }
}
@MainActor final class LayoutDebugController:NSObject,NSWindowDelegate {
    private var window:NSWindow?
    let store:LayoutStore
    init(store:LayoutStore) {self.store=store}
    func show() {
        if let window,window.isVisible {window.makeKeyAndOrderFront(nil);return}
        store.begin()
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:460,height:690),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        w.title="毛毛 · 开发布局调试";w.isReleasedWhenClosed=false;w.delegate=self;w.level = .floating
        w.contentView=NSHostingView(rootView:LayoutDebugView(store:store,close:{[weak self] in self?.window?.close()}))
        w.center();w.setFrameAutosaveName("MaomaoLayoutDebug");window=w
        NSApp.activate(ignoringOtherApps:true);w.makeMain();w.makeKeyAndOrderFront(nil);w.orderFrontRegardless()
    }
    func dismiss() {window?.close()}
    func windowWillClose(_ notification:Notification) {store.cancel();window=nil}
}

struct LayoutNumberField:View {
    let title:String
    @Binding var value:Double
    @State private var text=""
    @FocusState private var focused:Bool
    private func rendered(_ number:Double)->String {let s=String(format:"%.1f",number);return s.hasSuffix(".0") ? String(s.dropLast(2)):s}
    var body:some View {
        TextField(title,text:$text).multilineTextAlignment(.trailing).focused($focused).accessibilityLabel(title)
            .onAppear {text=rendered(value)}
            .onChange(of:text) { _,input in if let n=Double(input.replacingOccurrences(of:",",with:".")),n.isFinite,value != n {value=n} }
            .onChange(of:value) { _,n in if Double(text.replacingOccurrences(of:",",with:".")) != n {text=rendered(n)} }
            .onChange(of:focused) { _,isFocused in if !isFocused {text=rendered(value)} }
    }
}
