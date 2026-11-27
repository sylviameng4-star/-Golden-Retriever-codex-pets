import AppKit
import SwiftUI

struct CompanionView:View {
    @ObservedObject var model:Model
    @ObservedObject var interaction:PetInteraction
    @ObservedObject var layout:LayoutStore
    @State private var dragConfig:LayoutConfig?
    @State private var dragMouse:CGPoint?
    @State private var cursorHidden=false
    private let cream=Color(red:1,green:0.97,blue:0.91)
    private let accent=Color(red:0.66,green:0.42,blue:0.25)
    private var config:LayoutConfig {layout.current}
    private var geometry:CompanionGeometry {config.geometry}
    private var displayPhase:CompanionPhase {
        guard layout.editing else{return interaction.phase}
        return ["落粮":CompanionPhase.pouring,"吃粮":.eating,"满足":.satisfied,"抚摸":.petting][layout.previewAction] ?? .normal
    }
    private var displayMode:String {
        guard layout.editing else{return model.animationMode}
        return ["正常":"idle","摇尾":"idle","敲键盘":"keyboard","前趴":"weather","叼信":"mail","庆祝":"celebration"][layout.previewAction] ?? "idle"
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            if layout.editing && layout.guides {guides}
            dog.position(x:geometry.origin.x,y:geometry.origin.y)
            control(.feed)
            control(.pet)
            energyControl
        }.frame(width:geometry.size.width,height:geometry.size.height)
            .coordinateSpace(name:"companionLayout")
            .onChange(of:interaction.phase) { _,phase in
                NSApp.windows.filter {$0 is PetPanel}.forEach {$0.isMovableByWindowBackground = !layout.editing && phase != .petting}
                if phase != .petting && cursorHidden {NSCursor.unhide();cursorHidden=false}
            }
            .onChange(of:layout.editing) { _,_ in if cursorHidden {NSCursor.unhide();cursorHidden=false} }
            .onDisappear {if cursorHidden {NSCursor.unhide();cursorHidden=false}}
            .contextMenu {
                Menu("开发") {
                    Button("布局调试…") {NSApp.sendAction(#selector(Delegate.debugLayout),to:NSApp.delegate,from:nil)}
                    if layout.editing {
                        Button("保存并退出调试") {do{try layout.apply()}catch{layout.message=error.localizedDescription}}
                        Button("取消本次修改并退出") {layout.cancel()}
                    }
                }
                if !layout.editing && interaction.phase == .petting {Button("结束摸摸") {interaction.togglePetting()}}
                Button("退出毛毛") {NSApp.terminate(nil)}
            }
    }
    private var dog:some View {
            TimelineView(.animation(minimumInterval:0.1,paused:!layout.editing && interaction.phase == .normal)) { context in
                let elapsed=max(0,context.date.timeIntervalSince(interaction.phaseStarted))
                let phase=displayPhase
                ZStack {
                    if phase == .normal {
                        TimelineView(.periodic(from:.now,by:0.18)) { c in
                            let mode=displayMode
                            let start=mode == "celebration" ? (model.celebrationStartedAt?.timeIntervalSince1970 ?? 0):0
                            let tick=max(0,Int((c.date.timeIntervalSince1970-start)/0.18))%4
                            let name=mode == "mail" ? "mail-mouth":"\(mode)-\(tick)"
                            frame(!layout.editing && name.hasPrefix("idle") && interaction.ledger.value<=layout.current.rules.lowThreshold ? "petting-enjoy":name)
                        }
                    } else {
                        if phase == .pouring || phase == .eating,let image=PetFrames.images["feeding-eat"] {
                            CompanionMotion(image:image,feeding:true,time:elapsed)
                        } else if phase == .petting,let image=PetFrames.images["petting-enjoy"] {
                            CompanionMotion(image:image,feeding:false,time:elapsed)
                        } else {frame("feeding-satisfied")}
                        if phase == .pouring {
                            ForEach(0..<7,id:\.self) { i in
                                let progress=(elapsed*1.8+Double(i)*0.14).truncatingRemainder(dividingBy:1)
                                Ellipse().fill(Color(red:0.58,green:0.34,blue:0.13)).frame(width:3.3,height:2.8)
                                    .rotationEffect(.degrees(Double(i)*37+elapsed*100))
                                    .position(x:55+sin(Double(i)*2)*3,y:60+progress*44)
                                    .opacity(progress>0.95 ? 0:1)
                            }
                        }
                        if phase == .petting {
                            ForEach(interaction.hearts) { heart in
                                let age=context.date.timeIntervalSince(heart.born)
                                if age>=0 && age<1.7 {
                                    Image(systemName:"heart.fill").font(.system(size:9)).foregroundStyle(Color(red:0.94,green:0.40,blue:0.53))
                                        .position(x:heart.origin.x+heart.drift*age,y:heart.origin.y-age*35)
                                        .opacity(max(0,1-age/1.7))
                                        .scaleEffect(0.75+min(age,0.4))
                                }
                            }
                            if layout.editing {
                                ForEach(0..<3,id:\.self) {i in
                                    let progress=(elapsed+Double(i)*0.5).truncatingRemainder(dividingBy:1.7)
                                    Image(systemName:"heart.fill").font(.system(size:9)).foregroundStyle(.pink).position(x:45+Double(i)*20,y:55-progress*25).opacity(1-progress/1.7)
                                }
                            }
                            if let palm=PetFrames.images["petting-back-hand"] {
                                Image(nsImage:palm).resizable().scaledToFit().frame(width:31,height:31)
                                    .shadow(color:.black.opacity(0.12),radius:0.6)
                                    .position(interaction.hand).allowsHitTesting(false)
                            }
                        }
                    }
                }.frame(width:140,height:140)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside && !layout.editing && interaction.phase == .petting && !cursorHidden {NSCursor.hide();cursorHidden=true}
                        else if !inside && cursorHidden {NSCursor.unhide();cursorHidden=false}
                    }
                    .onContinuousHover { hover in
                        if !layout.editing,case .active(let point)=hover {interaction.moveHand(point)}
                    }
                    .onTapGesture { if !layout.editing && interaction.phase != .petting {model.toggleCard()} }
                    .gesture(DragGesture(minimumDistance:0).onChanged { value in
                        interaction.stroke(CGPoint(x:min(134,max(6,value.location.x)),y:min(134,max(6,value.location.y))))
                    }.onEnded {_ in interaction.stopRubbing()},including:!layout.editing && interaction.phase == .petting ? .all:.subviews)
                    .allowsHitTesting(!layout.editing)
                    .accessibilityLabel(interaction.phase == .normal ? "毛毛":interaction.phase == .petting ? "毛毛享受抚摸，拖动鼠标摸摸小狗":interaction.phase == .eating ? "毛毛正在吃狗粮":interaction.phase == .pouring ? "狗粮正在落入狗碗":"毛毛吃饱啦")
            }
    }
    @ViewBuilder private func control(_ item:LayoutItem)->some View {
        let b=item == .feed ? config.feed:config.pet
        let point=config.center(item)
        let visual=HStack(alignment:.center,spacing:6) {
            if !b.icon.isEmpty {
                ZStack {
                    if ["bone","bone.fill","maomao.bone"].contains(b.icon) {
                        BoneIcon().fill(accent).rotationEffect(.degrees(-30)).scaleEffect(0.85).accessibilityLabel("骨头")
                    } else {Image(systemName:b.icon).resizable().scaledToFit()}
                }.frame(width:b.iconSize,height:b.iconSize,alignment:.center)
            }
            Text(item == .pet && !layout.editing && interaction.phase == .petting ? "结束摸摸":b.text).font(.system(size:b.fontSize,weight:.medium)).lineLimit(1).minimumScaleFactor(0.7)
        }.foregroundStyle(accent).frame(width:b.width,height:b.height)
            .background(Color(layoutHex:b.background),in:RoundedRectangle(cornerRadius:b.radius))
            .overlay {if b.borderWidth>0 {RoundedRectangle(cornerRadius:b.radius).stroke(Color(layoutHex:b.border),lineWidth:b.borderWidth)}}
        Group {
            if layout.editing {
                visual.overlay(selection(item,size:CGSize(width:b.width,height:b.height)))
                    .contentShape(Rectangle()).gesture(drag(item)).accessibilityLabel("拖动布局："+item.rawValue)
            } else {
                Button {if item == .feed {interaction.feed()} else {interaction.togglePetting()}} label:{visual}
                    .buttonStyle(.plain).disabled(interaction.eating).opacity(interaction.eating ? 0.5:1)
            }
        }.position(x:geometry.origin.x+point.x,y:geometry.origin.y+point.y)
    }
    private var energyControl:some View {
        let e=config.energy
        let value=layout.editing ? min(100,max(0,layout.testEnergy)):interaction.ledger.value
        let width=e.width+(e.showIcon ? 14:0)+(e.showText ? 26:0)+(e.showValue ? 25:0)
        return HStack(spacing:0) {
            if e.showIcon {Image(systemName:"bolt.heart.fill").font(.system(size:8)).foregroundStyle(accent).frame(width:14)}
            if e.showText {Text(e.text).font(.system(size:8)).foregroundStyle(accent).frame(width:26)}
            ZStack(alignment:.leading) {
                RoundedRectangle(cornerRadius:e.radius).fill(Color(layoutHex:e.track))
                RoundedRectangle(cornerRadius:e.radius).fill(Color(layoutHex:e.fill)).frame(width:e.width*value/100)
            }.frame(width:e.width,height:e.height)
            if e.showValue {Text("\(Int(value.rounded()))").font(.system(size:8,design:.rounded)).monospacedDigit().foregroundStyle(accent).frame(width:25)}
        }.frame(width:width,height:max(12,e.height))
            .overlay {if layout.editing {selection(.energy,size:CGSize(width:width,height:max(12,e.height)))}}
            .contentShape(Rectangle()).gesture(drag(.energy),including:layout.editing ? .all:.none)
            .position(x:geometry.origin.x+e.x,y:geometry.origin.y+e.y)
            .accessibilityElement(children:.ignore).accessibilityLabel((layout.editing ? "测试能量 ":"毛毛能量 ")+String(Int(value.rounded()))+"，满值100")
    }
    private func selection(_ item:LayoutItem,size:CGSize)->some View {
        ZStack(alignment:.topLeading) {
            Rectangle().stroke(layout.selected == item ? Color.blue:Color.blue.opacity(0.35),style:StrokeStyle(lineWidth:1,dash:[3,2]))
            if layout.guides {Text(item.rawValue+" ("+String(format:"%.0f",config.center(item).x)+", "+String(format:"%.0f",config.center(item).y)+")").font(.system(size:9)).foregroundStyle(.blue).offset(y:-12)}
        }.frame(width:size.width,height:size.height).allowsHitTesting(false)
    }
    private func drag(_ item:LayoutItem)->some Gesture {
        DragGesture(minimumDistance:0,coordinateSpace:.global).onChanged { value in
            guard layout.editing,let window=NSApp.windows.first(where:{$0 is PetPanel}) else{return}
            layout.selected=item
            let point=CGPoint(x:window.frame.minX+value.location.x,y:window.frame.maxY-value.location.y)
            if dragConfig == nil {dragConfig=layout.current;dragMouse=CGPoint(x:window.frame.minX+value.startLocation.x,y:window.frame.maxY-value.startLocation.y)}
            guard let initial=dragConfig,let mouse=dragMouse else{return}
            layout.move(item,from:initial,translation:CGSize(width:point.x-mouse.x,height:mouse.y-point.y))
        }.onEnded {_ in dragConfig=nil;dragMouse=nil}
    }
    private var guides:some View {
        ZStack(alignment:.topLeading) {
            Path {p in
                for x in [geometry.origin.x-70,geometry.origin.x,geometry.origin.x+70] {p.move(to:CGPoint(x:x,y:0));p.addLine(to:CGPoint(x:x,y:geometry.size.height))}
                for y in [geometry.origin.y-70,geometry.origin.y,geometry.origin.y+70] {p.move(to:CGPoint(x:0,y:y));p.addLine(to:CGPoint(x:geometry.size.width,y:y))}
            }.stroke(Color.blue.opacity(0.35),style:StrokeStyle(lineWidth:0.7,dash:[4,4]))
            Rectangle().stroke(Color.blue.opacity(0.5),lineWidth:0.5).frame(width:140,height:140).position(geometry.origin)
            Text("毛毛 140 × 140 · 间距 \(config.gap,specifier:"%.1f") pt").font(.system(size:9)).foregroundStyle(.blue).padding(2)
        }.allowsHitTesting(false)
    }
    @ViewBuilder private func frame(_ name:String)->some View {
        if name.hasPrefix("keyboard-"),let fixed=PetFrames.images["keyboard-1"],let moving=PetFrames.images[name] {
            KeyboardMotion(fixed:fixed,moving:moving)
        } else if let image=PetFrames.images[name] {Image(nsImage:image).resizable().scaledToFit().frame(width:140,height:140)}
    }
}

struct BoneIcon:Shape {
    func path(in r:CGRect)->Path {
        var p=Path()
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:r.minX+x*r.width,y:r.minY+y*r.height)}
        p.move(to:q(0.25,0.38))
        p.addCurve(to:q(0.02,0.32),control1:q(0.20,0.13),control2:q(0.02,0.12))
        p.addCurve(to:q(0.12,0.50),control1:q(0.02,0.42),control2:q(0.08,0.48))
        p.addCurve(to:q(0.14,0.80),control1:q(0.00,0.56),control2:q(0.00,0.80))
        p.addCurve(to:q(0.25,0.62),control1:q(0.23,0.80),control2:q(0.26,0.69))
        p.addLine(to:q(0.75,0.62))
        p.addCurve(to:q(0.98,0.67),control1:q(0.74,0.85),control2:q(0.98,0.88))
        p.addCurve(to:q(0.88,0.50),control1:q(0.98,0.58),control2:q(0.93,0.53))
        p.addCurve(to:q(0.86,0.20),control1:q(1.00,0.43),control2:q(1.00,0.19))
        p.addCurve(to:q(0.75,0.38),control1:q(0.76,0.20),control2:q(0.72,0.29))
        p.closeSubpath();return p
    }
}
