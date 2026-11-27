import AppKit
import SwiftUI

enum CompanionPhase:String { case normal,pouring,eating,satisfied,petting }
struct AffectionHeart:Identifiable { let id=UUID();let origin:CGPoint;let born:Date;let drift:Double }
@MainActor final class PetInteraction:ObservableObject {
    @Published private(set) var phase:CompanionPhase = .normal
    @Published private(set) var rubbing=false
    @Published private(set) var hand:CGPoint = CGPoint(x:70,y:40)
    @Published private(set) var hearts:[AffectionHeart]=[]
    @Published private(set) var phaseStarted=Date()
    @Published private(set) var ledger:EnergyLedger
    private var rules:EnergyRules
    private var active=true
    private var debugging=false
    private var lastTick:Double?
    private var tickTimer:Timer?
    private var observers:[NSObjectProtocol]=[]
    var onLowEnergy:(()->Void)?
    private var transition:DispatchWorkItem?
    private var heartCleanup:DispatchWorkItem?
    private var lastHeart=Date.distantPast
    private var strokeBegan:Date?
    private let defaults:UserDefaults
    private let timeSource:()->Double
    private let dateSource:()->Date
    private static func uptime()->Double {Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))/1_000_000_000}
    init(defaults:UserDefaults = .standard,rules:EnergyRules = EnergyRules(),observeSystem:Bool=true,timeSource:(()->Double)?=nil,dateSource:@escaping ()->Date=Date.init) {
        self.defaults=defaults;self.rules=rules
        let clock=timeSource ?? Self.uptime;self.timeSource=clock;self.dateSource=dateSource
        let now=dateSource()
        var saved=defaults.data(forKey:"maomao.energy.v2").flatMap{try? JSONDecoder().decode(EnergyLedger.self,from:$0)} ?? EnergyLedger(day:EnergyLedger.dayKey(now))
        saved.newDay(now);ledger=saved;lastTick=clock();persist()
        if observeSystem {
            tickTimer=Timer.scheduledTimer(withTimeInterval:30,repeats:true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            let center=NSWorkspace.shared.notificationCenter
            observers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in Task { @MainActor in self?.pause() } })
            observers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in Task { @MainActor in self?.resume() } })
            observers.append(NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main) { [weak self] _ in MainActor.assumeIsolated {self?.pause()} })
        }
    }
    var eating:Bool {[.pouring,.eating,.satisfied].contains(phase)}
    func energy(at date:Date=Date())->Double {ledger.value}
    private func persist() {if let data=try? JSONEncoder().encode(ledger) {defaults.set(data,forKey:"maomao.energy.v2")}}
    func tick() {
        guard active,!debugging else{return}
        let now=timeSource();let elapsed=max(0,now-(lastTick ?? now));lastTick=now
        ledger.advance(seconds:elapsed,at:dateSource(),rules:rules)
        if ledger.value<=rules.lowThreshold && !ledger.lowNotified {ledger.lowNotified=true;onLowEnergy?()}
        persist()
    }
    func pause() {if active {tick()};active=false;lastTick=nil;persist()}
    func resume() {guard !debugging else{return};ledger.newDay(dateSource());active=true;lastTick=timeSource();persist()}
    func setDebugging(_ value:Bool) {
        if value {pause();debugging=true;transition?.cancel();stopRubbing();hearts=[];setPhase(.normal)}
        else {debugging=false;resume()}
    }
    func changeRules(_ value:EnergyRules) {tick();rules=value}
    private func finishMeal() {guard !debugging else{return};tick();ledger.fed(at:dateSource(),rules:rules);persist()}
    private func setPhase(_ phase:CompanionPhase) {self.phase=phase;phaseStarted=Date()}
    private func after(_ delay:Double,_ action:@escaping @MainActor ()->Void) {
        transition?.cancel();let work=DispatchWorkItem {Task { @MainActor in action() }}
        transition=work;DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
    }
    func feed() {
        guard !debugging,!eating else{return}
        stopRubbing();hearts=[];setPhase(.pouring)
        after(1) { [weak self] in
            guard let self else{return};self.setPhase(.eating)
            self.after(4) { [weak self] in
                guard let self else{return};self.finishMeal();self.setPhase(.satisfied)
                self.after(2) { [weak self] in self?.setPhase(.normal) }
            }
        }
    }
    func togglePetting() {
        guard !debugging,!eating else{return}
        stopRubbing();hearts=[]
        setPhase(phase == .petting ? .normal:.petting)
    }
    func stroke(_ point:CGPoint,at date:Date=Date()) {
        guard !debugging,phase == .petting else{return}
        heartCleanup?.cancel()
        let moved = !rubbing || hypot(point.x-hand.x,point.y-hand.y)>1
        hand=point;rubbing=true
        guard moved else{return}
        if strokeBegan == nil {strokeBegan=date;tick();ledger.petted(at:date,rules:rules);persist()}
        if date.timeIntervalSince(lastHeart)>=0.14 {
            hearts.removeAll{date.timeIntervalSince($0.born)>1.7}
            hearts.append(AffectionHeart(origin:point,born:date,drift:Double.random(in:-18...18)))
            lastHeart=date
        }
    }
    func moveHand(_ point:CGPoint) {guard phase == .petting,!rubbing else{return};hand=point}
    func stopRubbing() {
        rubbing=false;strokeBegan=nil
        heartCleanup?.cancel()
        let work=DispatchWorkItem { [weak self] in if self?.rubbing == false {self?.hearts=[]} }
        heartCleanup=work;DispatchQueue.main.asyncAfter(deadline:.now()+1.8,execute:work)
    }
}
