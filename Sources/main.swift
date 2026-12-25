import AppKit
import SwiftUI
import Darwin
import EventKit

let dataDir = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Maomao/Data",isDirectory:true)

struct Todo: Codable, Identifiable, Equatable { var id: String; var title: String; var done: Bool; var source: String; var due: String?; var createdAt: String? = nil; var scheduledDay: String? = nil; var calendarSourceID: String? = nil; var completedAt: String? = nil
    func visible(on day:String) -> Bool {
        if calendarSourceID != nil { return scheduledDay == day }
        if done { return String((completedAt ?? createdAt ?? "").prefix(10)) == day }
        return createdAt.map { String($0.prefix(10)) <= day } ?? true
    }
}
struct MailItem: Codable, Identifiable { var id:String; var time:String; var title:String; var summary:String; var subject:String; var url:String? = nil; var date:String? = nil }
struct Brief: Codable { var updatedAt: String; var title: String; var body: String; var tasks: [Todo]?; var messages:[MailItem]? = nil; var status:String? = nil; var windowEnd:String? = nil }
struct DailyMessage: Codable { var date: String; var text: String }
struct WeatherBrief: Codable { var minimum: Int? = nil; var maximum: Int? = nil; var summary: String?; var advice: String?; var updatedAt: String; var observation: String; var clothing: String; var umbrella: String; var sunscreen: String }

struct CalendarLink: Codable { var eventID: String; var day: String; var calendarID: String }
struct CalendarSyncState: Codable {
    var calendarID: String? = nil
    var links: [String:CalendarLink] = [:]
}

@MainActor final class CalendarBridge {
    let store=EKEventStore()
    var state=CalendarSyncState()
    let stateURL=dataDir.appendingPathComponent("calendar-sync.json")
    init() {
        if let d=try? Data(contentsOf:stateURL), let value=try? JSONDecoder().decode(CalendarSyncState.self,from:d) { state=value }
    }
    var authorized: Bool { EKEventStore.authorizationStatus(for:.event) == .fullAccess }
    func authorize() async -> Bool {
        if authorized { return true }
        guard EKEventStore.authorizationStatus(for:.event) == .notDetermined else { return false }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }
    func persist() throws { try JSONEncoder().encode(state).write(to:stateURL,options:.atomic) }
    func destination() throws -> EKCalendar {
        if let id=state.calendarID, let c=store.calendar(withIdentifier:id), c.allowsContentModifications { return c }
        // Reuse our calendar after a restored state file instead of creating a duplicate.
        if let c=store.calendars(for:.event).first(where:{$0.title == "毛毛待办" && $0.allowsContentModifications}) { state.calendarID=c.calendarIdentifier; try persist(); return c }
        guard let source=store.sources.first(where:{$0.sourceType == .local}) ?? store.defaultCalendarForNewEvents?.source else {
            throw NSError(domain:"MaomaoCalendar",code:1,userInfo:[NSLocalizedDescriptionKey:"没有可写入的日历账户"])
        }
        let c=EKCalendar(for:.event,eventStore:store); c.title="毛毛待办"; c.source=source
        c.cgColor=NSColor.systemOrange.cgColor
        try store.saveCalendar(c,commit:true);state.calendarID=c.calendarIdentifier;try persist();return c
    }
    static var hk: Calendar { var c=Calendar(identifier:.gregorian); c.timeZone=PublicSettings.timeZone; return c }
    static func date(_ key:String) -> Date? { Model.formatter("yyyy-MM-dd").date(from:key) }
    static func day(_ date:Date) -> String { Model.dayKey(date) }
    static func marker(_ id:String) -> String { "maomao://todo/" + id.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed)! }
    func event(for id:String) -> EKEvent? { store.event(withIdentifier:id) ?? (store.calendarItem(withIdentifier:id) as? EKEvent) }
    func sync(_ input:[Todo]) throws -> [Todo] {
        guard authorized else { return input }
        let calendar=try destination()
        var todos=input
        let today=Self.day(Date()); let start=Self.hk.startOfDay(for:Date()); let end=Self.hk.date(byAdding:.day,value:1,to:start)!
        // Only inspect events on writable personal calendars; subscriptions and birthdays stay out.
        let calendars=store.calendars(for:.event).filter{$0.allowsContentModifications && $0.type != .birthday}
        let events=store.events(matching:store.predicateForEvents(withStart:start,end:end,calendars:calendars))
        for i in todos.indices where todos[i].calendarSourceID == nil {
            let todo=todos[i]; let day=String((todo.createdAt ?? today).prefix(10))
            let marker=Self.marker(todo.id)
            var e=state.links[todo.id].flatMap { event(for:$0.eventID) }
            if e == nil, let dayDate=Self.date(day) {
                let next=Self.hk.date(byAdding:.day,value:1,to:dayDate)!
                e=store.events(matching:store.predicateForEvents(withStart:dayDate,end:next,calendars:[calendar])).first{$0.url?.absoluteString == marker}
            }
            if let existing=e {
                let title=(todo.done ? "✓ ":"")+todo.title
                let notes="来源：\(todo.source)"+(todo.due.map{"\n截止："+$0} ?? "")+"\n由毛毛待办同步"
                if existing.title != title || existing.notes != notes {existing.title=title;existing.notes=notes;try store.save(existing,span:.thisEvent,commit:true)}
                if let identifier=existing.eventIdentifier { state.links[todo.id]=CalendarLink(eventID:identifier,day:day,calendarID:existing.calendar.calendarIdentifier);try persist() }
                continue
            }
            // Never recreate a user-deleted event or export already-completed tasks.
            if state.links[todo.id] != nil || todo.done { continue }
            guard let date=Self.date(day) else { continue }
            let item=EKEvent(eventStore:store);item.calendar=calendar;item.title=todo.title;item.isAllDay=true
            item.startDate=date;item.endDate=Self.hk.date(byAdding:.day,value:1,to:date)!
            item.timeZone=PublicSettings.timeZone;item.url=URL(string:marker)
            item.notes="来源：\(todo.source)" + (todo.due.map{"\n截止："+$0} ?? "") + "\n由毛毛待办同步"
            try store.save(item,span:.thisEvent,commit:true)
            guard let id=item.eventIdentifier else { continue }
            state.links[todo.id]=CalendarLink(eventID:id,day:day,calendarID:calendar.calendarIdentifier);try persist()
        }
        // Calendar-derived rows belong to this date, and follow edits/removal in Calendar.
        var visibleIDs=Set<String>()
        for e in events where e.status != .canceled && e.url?.scheme != "maomao" {
            guard !(e.attendees?.contains(where:{$0.isCurrentUser && $0.participantStatus == .declined}) ?? false) else { continue }
            let sourceID=e.calendarItemIdentifier
            let id="calendar:"+sourceID+":"+today
            visibleIDs.insert(id)
            let time=e.isAllDay ? "全天" : Model.formatter("HH:mm").string(from:e.startDate)+"–"+Model.formatter("HH:mm").string(from:e.endDate)
            if let index=todos.firstIndex(where:{$0.id == id}) {
                todos[index].title=e.title ?? "日历日程";todos[index].due=time; todos[index].source="日历 · "+e.calendar.title
            } else {
                todos.append(Todo(id:id,title:e.title ?? "日历日程",done:false,source:"日历 · "+e.calendar.title,due:time,createdAt:today,scheduledDay:today,calendarSourceID:sourceID))
            }
        }
        todos.removeAll { $0.calendarSourceID != nil && $0.scheduledDay == today && !visibleIDs.contains($0.id) }
        return todos
    }
}

@MainActor final class Model: ObservableObject {
    @Published var calendarStatus = "连接 Mac 日历"
    private lazy var calendarBridge=CalendarBridge()
    private var calendarSyncing=false
    private var lastCalendarSync=Date.distantPast
    @Published var taskDay = Model.dayKey()
    var visibleTodos: [Todo] { todos.filter { $0.visible(on:taskDay) } }
    func connectCalendar() async {
        guard await calendarBridge.authorize() else { calendarStatus="请在系统设置允许日历访问"; return }
        syncCalendar()
    }
    func syncCalendar() {
        guard !calendarSyncing, calendarBridge.authorized else { return }
        calendarSyncing=true; defer { calendarSyncing=false }
        do {
            let result=todoEdits.applying(to:try calendarBridge.sync(todos))
            if result != todos { todos=result; save() }
            lastCalendarSync=Date();calendarStatus="日历已同步"
        } catch { calendarStatus="日历同步失败："+error.localizedDescription }
    }
    @Published var page = "首页"
    @Published var todos: [Todo] = []
    @Published var draft = ""
    @Published var showTaskHistory=false
    @Published var deletedTodo:Todo?
    private var todoEdits=TodoEdits()
    var displayedTodos:[Todo] {
        showTaskHistory ? todos.sorted{($0.createdAt ?? "")>($1.createdAt ?? "")}:visibleTodos
    }
    func editTodo(_ id:String) {
        guard let todo=todos.first(where:{$0.id==id}) else{return}
        let alert=NSAlert();alert.messageText="编辑任务"
        alert.informativeText=todo.calendarSourceID == nil ? "保存后保留原来的完成状态。":"修改只影响毛毛中的显示，原日历日程保留。"
        let stack=NSStackView();stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=6
        let title=NSTextField(string:todo.title),due=NSTextField(string:todo.due ?? "")
        for (label,field) in [("任务内容",title),("截止说明（可留空）",due)] {
            stack.addArrangedSubview(NSTextField(labelWithString:label));field.frame.size=NSSize(width:340,height:25);stack.addArrangedSubview(field)
        }
        stack.frame=NSRect(x:0,y:0,width:340,height:110);alert.accessoryView=stack
        alert.addButton(withTitle:"保存");alert.addButton(withTitle:"取消")
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        let value=title.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else{storageError="任务内容不能为空";return}
        let deadline=due.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        todoEdits.edit(id,title:value,due:deadline.isEmpty ? nil:deadline);save()
    }
    func deleteTodo(_ id:String) {
        guard let todo=todos.first(where:{$0.id==id}) else{return}
        let alert=NSAlert();alert.messageText="删除这条任务？";alert.informativeText=todo.title+"\n\n只从毛毛中移除，原邮件和日历日程保留。删除后可以撤销。"
        alert.addButton(withTitle:"取消");alert.addButton(withTitle:"删除")
        guard alert.runModal() == .alertSecondButtonReturn else{return}
        deletedTodo=todo;todoEdits.remove(id);save()
    }
    func undoDeleteTodo() {
        guard let todo=deletedTodo else{return}
        todoEdits.restore(todo.id)
        if !todos.contains(where:{$0.id==todo.id}) {todos.append(todo)}
        deletedTodo=nil;save()
    }
    @Published var taskName = "暂无运行任务"
    @Published var codexTasks: [CodexTask] = []
    private let taskMonitor=CodexTaskMonitor()
    private let taskQueue=DispatchQueue(label:"maomao.codex-monitor",qos:.utility)
    private var refreshingTasks=false
    private var needsTaskRefresh=false
    private var previousTasks: [String:String]=[:]
    @Published var status = "正在读取"
    @Published var detail = "自动跟踪本机 Codex 任务"
    @Published var bubble = "我在呢，今天想先看看什么？"
    let layout=LayoutStore(url:dataDir.appendingPathComponent("layout-config.json"))
    lazy var interaction=PetInteraction(rules:layout.saved.rules)
    let petSize: Double = 140
    // New reminders open the corresponding card directly; no speech bubble.
    func speak(_ text:String,page:String="首页") { bubble=text;guard !layout.editing else{return};dismissMailNotice();self.page=page;expanded=true }
    @Published var mailNotice:String? = nil
    @Published var mailOpenError=""
    var onMailNotice:((String?)->Void)?
    func dismissMailNotice() {mailNotice=nil;onMailNotice?(nil)}
    func notifyMail(_ text:String) {
        guard !layout.editing else{return}
        expanded=false;mailNotice=text;onMailNotice?(text)
    }
    func toggleCard() {
        if mailNotice != nil {dismissMailNotice();page="邮箱汇总";expanded=true}
        else {expanded.toggle()}
        if expanded {refreshTasks()}
    }
    func openMail(_ item:MailItem) {
        guard let url=WebMailLink.validated(item.url) else {mailOpenError="原文链接暂不可用，等待后续更新。";return}
        mailOpenError=""
        ChromeMailOpener.open(url) { [weak self] error in self?.mailOpenError=error ?? "" }
    }
    @Published var manualMailState=ManualMailState.idle
    private lazy var manualMailRefresh=ManualMailRefresh(directory:dataDir)
    func refreshMailManually() {
        guard !layout.editing else{return}
        dismissMailNotice();manualMailRefresh.request()
    }
    @Published var mail: Brief?
    @Published var weather: WeatherBrief?
    @Published var expanded = true
    @Published var storageError = ""
    @Published var dark = false
    @Published var dailyMessage = "毛毛陪你度过美好的一天！"
    @Published var celebrationStartedAt: Date?
    static func formatter(_ format:String) -> DateFormatter { let f=DateFormatter(); f.locale=Locale(identifier:"zh_CN"); f.timeZone=PublicSettings.timeZone; f.dateFormat=format; return f }
    static func dateLabel(_ date:Date) -> String { formatter("yyyy/MM/dd EEEE").string(from:date) }
    static func dayKey(_ date:Date=Date()) -> String { formatter("yyyy-MM-dd").string(from:date) }
    var homeWeather: String { weather?.summary ?? weather?.observation.components(separatedBy:"。").first?.replacingOccurrences(of:"本机「天气」· 香港",with:"") ?? "天气待更新" }
    var homeClothing: String { weather?.advice ?? weather?.clothing.components(separatedBy:"；").first?.replacingOccurrences(of:"毛毛建议：",with:"") ?? "出门前记得看看温度呀。" }
    var weatherStamp: String? {
        guard let w=weather else { return nil }
        guard w.updatedAt.hasPrefix(Self.dayKey()) else { return "上次观测 " + String(w.updatedAt.prefix(16)) }
        return nil
    }
    func updateDailyMessage() {
        let key=Self.dayKey()
        if let saved=read(DailyMessage.self,"daily-message.json"), saved.date == key { if dailyMessage != saved.text { dailyMessage=saved.text }; return }
        let openings=["毛毛陪你度过美好的一天！", "今天也和毛毛一起，慢慢向前走。", "新的一天，毛毛为你摇尾巴打气！", "今天的小进步，也值得毛毛为你开心。", "有毛毛陪着，今天也要对自己温柔一点。", "把今天过成喜欢的样子，毛毛陪你。", "不用着急，毛毛陪你一件件完成。", "今天也有值得期待的小美好，出发吧！", "勇敢迈出一小步，毛毛一直陪着你。", "好好吃饭，好好努力，也别忘了休息呀。", "今天的你也很棒，毛毛为你加油！", "愿今天的努力，都变成明天的小惊喜。"]
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=PublicSettings.timeZone
        let day=calendar.ordinality(of:.day,in:.era,for:Date()) ?? 0
        let text=openings[day % openings.count]
        dailyMessage=text
        if let data=try? JSONEncoder().encode(DailyMessage(date:key,text:text)) { try? data.write(to:dataDir.appendingPathComponent("daily-message.json"),options:.atomic) }
    }
    var animationMode: String {
        if let start=celebrationStartedAt, Date().timeIntervalSince(start) < 3 { return "celebration" }
        if expanded && page == "今日任务" { return "weather" }
        if expanded && page == "邮箱汇总" { return "mail" }
        if expanded && page == "任务进度" { return "keyboard" }
        if status == "正在处理" { return "keyboard" }
        return "idle"
    }
    var loadedBriefs = false
    var lastState = ""
    var lastMailData: Data?
    var lastWeatherData: Data?
    var lastReminder = UserDefaults.standard.string(forKey:"lastReminder") ?? ""
    var midnightTimer: Timer?
    private var noonTimer: Timer?
    private var eveningTimer: Timer?
    func scheduleEvening() {
        eveningTimer?.invalidate()
        let now=Date();let c=LocalDailyPolicy.calendar
        let today=c.date(bySettingHour:18,minute:0,second:0,of:now)!
        let next=today>now ? today:c.date(byAdding:.day,value:1,to:today)!
        eveningTimer=Timer.scheduledTimer(withTimeInterval:max(1,next.timeIntervalSinceNow),repeats:false) { [weak self] _ in
            Task { @MainActor in self?.remindEvening();self?.scheduleEvening() }
        }
    }
    func remindEvening() {
        let now=Date(),day=Self.dayKey()
        guard LocalDailyPolicy.calendar.component(.hour,from:now)>=18,UserDefaults.standard.string(forKey:"localMailReminderDay") != day else{return}
        UserDefaults.standard.set(day,forKey:"localMailReminderDay")
        if mail?.status != "read_failed",mail?.status != "partial",(mail?.windowEnd.map { $0.hasPrefix(day) } ?? mail?.updatedAt.hasPrefix(day)) == true { speak("晚安前来看看信吧～今天的邮箱汇总已经在这里啦！",page:"邮箱汇总") }
        else { speak("18点啦，到整理信件的时间了～汇总准备好后，毛毛再来叫你。",page:"邮箱汇总") }
    }
    private let localWeatherReader=LocalWeatherReader()
    @Published var localNoonPrompt=false
    @Published var localWeatherStatus=""
    @Published var readingWeather=false
    func scheduleNoon() {
        noonTimer?.invalidate()
        let delay=max(1,LocalDailyPolicy.nextNoon(Date()).timeIntervalSinceNow)
        noonTimer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.runLocalNoon();self?.scheduleNoon() }
        }
    }
    func enableLocalWeather() {
        if !LocalWeatherReader.authorized {
            LocalWeatherReader.requestPermission()
            localWeatherStatus="请在辅助功能中允许毛毛"
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
        } else { runLocalNoon(forceWeather:true) }
    }
    func runLocalNoon(forceWeather:Bool=false) {
        let now=Date(),day=Self.dayKey()
        if LocalDailyPolicy.isDue(now,lastDay:UserDefaults.standard.string(forKey:"localNoonReminderDay")) {
            UserDefaults.standard.set(day,forKey:"localNoonReminderDay")
            speak("午安呀，今天想完成什么？来写下今天的计划吧～",page:"今日任务")
        }
        guard !readingWeather,forceWeather || LocalDailyPolicy.isDue(now,lastDay:UserDefaults.standard.string(forKey:"localWeatherAttemptDay")) else{return}
        guard LocalWeatherReader.authorized else{localWeatherStatus="开启本机天气读取";return}
        UserDefaults.standard.set(day,forKey:"localWeatherAttemptDay");readingWeather=true;localWeatherStatus="正在读取本机天气…"
        localWeatherReader.readToday { [weak self] result in
            Task { @MainActor in
                guard let self else{return};self.readingWeather=false
                switch result {
                case .success(let reading):
                    UserDefaults.standard.set(Self.dayKey(),forKey:"localWeatherSuccessDay")
                    let stamp=Self.formatter("yyyy-MM-dd HH:mm").string(from:Date())+" · 本机天气"
                    let range="\(reading.minimum)–\(reading.maximum)°C"
                    let summary=reading.city+" · "+range+(reading.condition.isEmpty ? "":" · "+reading.condition)
                    let w=WeatherBrief(minimum:reading.minimum,maximum:reading.maximum,summary:summary,advice:reading.advice,updatedAt:stamp,observation:"本机天气："+summary,clothing:reading.advice,umbrella:reading.condition.contains("雨") ? "有雨，建议带伞。":"未读取降雨概率，出门前可按需要备伞。",sunscreen:"未读取紫外线指数，白天外出可做日常防晒。")
                    if let data=try? JSONEncoder().encode(w) { try? data.write(to:dataDir.appendingPathComponent("weather.json"),options:.atomic) }
                    self.weather=w;self.lastWeatherData=try? Data(contentsOf:dataDir.appendingPathComponent("weather.json"));self.localWeatherStatus="";if !forceWeather {self.speak("午安！"+summary+"。"+reading.advice+" 今天想做什么？毛毛帮你记下来～",page:"今日任务")}
                case .failure(let error):self.localWeatherStatus=error.localizedDescription+"；可点击重试";self.speak("今天的天气还没有更新，打开天气后可点击重试。",page:"首页")
                }
            }
        }
    }
    private let taskFileWatcher=TaskFileWatcher()
    private var taskWatcher: FileChangeWatcher?
    private var dataWatcher: FileChangeWatcher?
    func startWatching() {
        let codex=NSHomeDirectory()+"/.codex"
        taskWatcher=FileChangeWatcher(paths:[codex],accept:{ path in
            path.hasPrefix(codex+"/sessions/") || path == codex+"/sessions" || path == codex+"/state_5.sqlite" || path == codex+"/state_5.sqlite-wal"
        },onChange:{ [weak self] in self?.refreshTasks() })
        let watched=Set(["mail.json","weather.json","reminder.json","daily-message.json","mail-refresh.json"])
        dataWatcher=FileChangeWatcher(paths:[dataDir.path],accept:{ watched.contains(URL(fileURLWithPath:$0).lastPathComponent) },onChange:{ [weak self] in self?.poll() })
    }
    func scheduleMidnight() {
        midnightTimer?.invalidate()
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=PublicSettings.timeZone
        guard let tomorrow=calendar.date(byAdding:.day,value:1,to:calendar.startOfDay(for:Date())) else { return }
        midnightTimer=Timer.scheduledTimer(withTimeInterval:max(1,tomorrow.timeIntervalSinceNow+1),repeats:false) { [weak self] _ in
            Task { @MainActor in self?.poll();self?.refreshTasks();self?.scheduleMidnight();self?.scheduleNoon();self?.runLocalNoon();self?.scheduleEvening();self?.remindEvening() }
        }
    }
    init() {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true, attributes:[.posixPermissions:0o700])
        todoEdits = read(TodoEdits.self,"todo-edits.json") ?? TodoEdits()
        todos = todoEdits.applying(to:read([Todo].self, "todos.json") ?? [])
        for i in todos.indices {
            if todos[i].createdAt == nil { todos[i].createdAt=Self.dayKey() }
            if todos[i].done && todos[i].completedAt == nil { todos[i].completedAt=todos[i].createdAt }
        }
        Task { if calendarBridge.authorized { syncCalendar() } }
        NotificationCenter.default.addObserver(forName:.EKEventStoreChanged,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.syncCalendar() }
        }
        manualMailRefresh.onChange={ [weak self] state in self?.manualMailState=state }
        manualMailRefresh.reload();manualMailState=manualMailRefresh.state
        startWatching()
        poll();refreshTasks();scheduleMidnight();scheduleNoon();runLocalNoon();scheduleEvening();remindEvening()
        NotificationCenter.default.addObserver(forName:NSApplication.didBecomeActiveNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.runLocalNoon();self?.refreshTasks() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.bubble = "睡醒啦，我帮你看看有没有新消息～"; self?.poll();self?.refreshTasks();self?.scheduleMidnight();self?.scheduleNoon();self?.runLocalNoon();self?.scheduleEvening();self?.remindEvening() } }
    }
    func read<T: Decodable>(_ t: T.Type, _ name: String) -> T? { guard let d = try? Data(contentsOf: dataDir.appendingPathComponent(name)) else { return nil }; return try? JSONDecoder().decode(t, from:d) }
    func save() { do { todos=todoEdits.applying(to:todos);try JSONEncoder().encode(todoEdits).write(to:dataDir.appendingPathComponent("todo-edits.json"),options:.atomic); let d = try JSONEncoder().encode(todos); try d.write(to: dataDir.appendingPathComponent("todos.json"), options: .atomic); storageError = ""; Task { @MainActor [weak self] in self?.syncCalendar() } } catch { storageError = "清单保存失败：\(error.localizedDescription)" } }
    func add() { let lines = draft.split(separator:"\n").map { String($0).trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty }; for line in lines where !todos.contains(where:{$0.title == line && !$0.done}) { todos.append(Todo(id:UUID().uuidString,title:line,done:false,source:"自己添加",createdAt:Self.dayKey())) }; draft = ""; save() }
    func toggle(_ id: String) {
        guard let i=todos.firstIndex(where:{$0.id == id}) else { return }
        todos[i].done.toggle()
        todos[i].completedAt=todos[i].done ? Self.dayKey():nil
        if todos[i].done { celebrationStartedAt=Date() }
        save()
    }
    func openTask(_ id:String?=nil) {
        guard let target=id ?? codexTasks.first?.id else { openApp("com.openai.codex");return }
        if let u=URL(string:"codex://threads/"+target) { NSWorkspace.shared.open(u) }
    }
    func openApp(_ id: String) { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) { NSWorkspace.shared.openApplication(at:u, configuration:NSWorkspace.OpenConfiguration()) } else { bubble = "没有找到这个应用，请先确认安装位置。" } }
    func refreshTasks() {
        guard !refreshingTasks else { needsTaskRefresh=true;return };refreshingTasks=true
        let monitor=taskMonitor
        taskQueue.async { [weak self] in
            let snapshot=monitor.snapshot()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return };self.refreshingTasks=false
                defer { if self.needsTaskRefresh { self.needsTaskRefresh=false;self.refreshTasks() } }
                self.taskFileWatcher.update(paths:snapshot.watchPaths,onChange:{ [weak self] in self?.refreshTasks() })
                if let error=snapshot.error { self.codexTasks=[];self.taskName="状态不可用";self.status="状态不可用";self.detail=error;return }
                for task in snapshot.tasks {
                    if let old=self.previousTasks[task.id],old != task.status,["完成","失败","已中断","等待操作"].contains(task.status) {
                        self.speak(task.title+" · "+task.status,page:"任务进度")
                    }
                }
                self.previousTasks=Dictionary(uniqueKeysWithValues:snapshot.tasks.map{($0.id,$0.status)})
                if self.codexTasks != snapshot.tasks { self.codexTasks=snapshot.tasks }
                let running=snapshot.tasks.filter{$0.status == "正在处理"}
                let waiting=snapshot.tasks.filter{$0.status == "等待操作"}
                let primary=running.first ?? waiting.first ?? snapshot.tasks.first
                let status=running.isEmpty ? (waiting.isEmpty ? (primary?.status ?? "暂无运行任务"):"等待操作"):"正在处理"
                if self.status != status { self.status=status }
                if self.taskName != (primary?.title ?? "暂无运行任务") { self.taskName=primary?.title ?? "暂无运行任务" }
                self.detail="自动跟踪本机 Codex 任务"
            }
        }
    }
    func poll() {
        manualMailRefresh.reload()
        let day=Self.dayKey();if taskDay != day { taskDay=day }
        updateDailyMessage()
        if Date().timeIntervalSince(lastCalendarSync) > 60 { syncCalendar() }
        if let r = read([String:String].self,"reminder.json"), let id=r["id"], id != lastReminder { lastReminder=id; UserDefaults.standard.set(id,forKey:"lastReminder"); speak(r["body"] ?? "今天想做些什么？",page:"今日任务") }
        let md = try? Data(contentsOf:dataDir.appendingPathComponent("mail.json"))
        if md != lastMailData, let md, let b = try? JSONDecoder().decode(Brief.self,from:md) {
            mail = b; lastMailData = md
            for var t in b.tasks ?? [] where !todos.contains(where:{$0.id == t.id}) { t.createdAt=t.createdAt ?? Self.dayKey(); todos.append(t) }
            save();mailOpenError=""
            if loadedBriefs {
                if b.status == "partial" {notifyMail("邮件已部分补齐，暂未读取的正文已标注。 ")}
                else if b.status == "read_failed" {notifyMail("邮箱暂未更新，请在 Chrome 检查页面，旧汇总已保留。")}
                else if b.status == "login_required" {notifyMail("请在 Chrome 中完成邮箱登录或验证，再等待下次更新。")}
                else if !b.updatedAt.isEmpty {notifyMail("信封到啦！邮箱汇总已整理好，点这里看看吧～")}
            }
        }
        let wd = try? Data(contentsOf:dataDir.appendingPathComponent("weather.json"))
        if wd != lastWeatherData, let wd, let w = try? JSONDecoder().decode(WeatherBrief.self,from:wd) {
            weather = w; lastWeatherData = wd

        }
        loadedBriefs = true
    }

}

@MainActor enum PetFrames {
    static let images: [String:NSImage] = {
        let names = ["mail-mouth","feeding-pour","feeding-eat","feeding-satisfied","petting-enjoy","petting-open-palm","petting-back-hand"] + ["idle","keyboard","weather","celebration"].flatMap { mode in (0..<4).map { "\(mode)-\($0)" } }
        var result: [String:NSImage] = [:]
        for name in names {
            if let image = NSImage(contentsOf:Bundle.main.resourceURL!.appendingPathComponent(name+".png")) { result[name]=image }
        }
        if let strip=NSImage(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("keyboard-fixed-strip.png")),let cg=strip.cgImage(forProposedRect:nil,context:nil,hints:nil) {
            for i in 0..<4 {
                let left=cg.width*i/4,right=cg.width*(i+1)/4
                if let cell=cg.cropping(to:CGRect(x:left,y:0,width:right-left,height:cg.height)) {result["keyboard-\(i)"]=NSImage(cgImage:cell,size:CGSize(width:cell.width,height:cell.height))}
            }
        }
        return result
    }()
}

struct PetView: View {
    @ObservedObject var m: Model
    @ObservedObject var interaction:PetInteraction
    @ObservedObject var layout:LayoutStore
    let accent = Color(red:0.70,green:0.43,blue:0.23)
    var isDark: Bool { m.dark || m.page == "任务进度" }
    var body: some View {
        VStack(spacing:0) {
            if layout.editing ? layout.previewCard:m.expanded {
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:6) {
                        if m.page == "首页" {
                            TimelineView(.periodic(from:.now,by:60)) { context in
                                Text(Model.dateLabel(context.date)).font(.system(size:13,weight:.semibold,design:.rounded))
                            }
                        } else {
                            Button { m.page="首页" } label:{ Image(systemName:"chevron.left") }.buttonStyle(.plain).accessibilityLabel("返回首页")
                            Text(emoji(m.page) + " " + m.page).font(.system(size:15,weight:.semibold))
                        }
                        Spacer(minLength:4)
                        Button { m.dark.toggle() } label:{ Image(systemName:m.dark ? "sun.max":"moon") }.accessibilityLabel("切换明暗")
                        Button { m.expanded=false } label:{ Image(systemName:"minus") }.accessibilityLabel("收起卡片")
                        Button { NSApplication.shared.terminate(nil) } label:{ Image(systemName:"xmark") }.accessibilityLabel("完全退出毛毛").help("退出毛毛，停止所有后台运行")
                    }.buttonStyle(.plain)
                    content
                    if !m.storageError.isEmpty { Text(m.storageError).font(.caption).foregroundStyle(.red) }
                }
                .padding(13).frame(width:230)
                .background(isDark ? Color(red:0.19,green:0.18,blue:0.17) : (m.page == "今日任务" ? Color(red:0.95,green:0.97,blue:0.92) : Color(red:1,green:0.97,blue:0.91)),in:RoundedRectangle(cornerRadius:22))
                .overlay(RoundedRectangle(cornerRadius:22).stroke(.white.opacity(0.5),lineWidth:1))
                .shadow(color:.black.opacity(0.12),radius:12,y:4)
                .environment(\.colorScheme,isDark ? .dark : .light)
                .allowsHitTesting(!layout.editing)
            }
            CompanionView(model:m,interaction:interaction,layout:layout)
        }.padding(18).frame(width:layout.current.geometry.size.width+36,height:layout.panelHeight,alignment:.bottom)

    }
    @ViewBuilder var content: some View {
        switch m.page {
        case "今日任务":
            HStack {
                Text(m.showTaskHistory ? "历史任务":String(m.taskDay.suffix(5)).replacingOccurrences(of:"-",with:"/") + " · ✅ \(m.visibleTodos.filter{$0.done}.count)/\(m.visibleTodos.count) 已完成").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(m.showTaskHistory ? "返回今天":"历史任务") {m.showTaskHistory.toggle()}.font(.caption2).buttonStyle(.plain)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    ForEach(m.displayedTodos) { t in
                        HStack(alignment:.top,spacing:8) {
                            Button { m.toggle(t.id) } label:{ Image(systemName:t.done ? "checkmark.square.fill":"square").foregroundStyle(Color(red:0.45,green:0.56,blue:0.40)) }.buttonStyle(.plain)
                            VStack(alignment:.leading,spacing:3) {
                                Text(t.title).font(.system(size:13)).strikethrough(t.done).foregroundStyle(t.done ? .secondary:.primary)
                                if let due=t.due { Text(due).font(.caption2).foregroundStyle(.secondary) }
                                if m.showTaskHistory,let day=t.createdAt {Text(String(day.prefix(10))).font(.system(size:9)).foregroundStyle(.secondary)}
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            Menu {
                                Button("编辑") {m.editTodo(t.id)}
                                Button("删除",role:.destructive) {m.deleteTodo(t.id)}
                            } label: {Image(systemName:"ellipsis").font(.system(size:11))}
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("管理任务："+t.title)
                        }.contextMenu {
                            Button("编辑") {m.editTodo(t.id)}
                            Button("删除",role:.destructive) {m.deleteTodo(t.id)}
                        }
                    }
                    if m.displayedTodos.isEmpty { Text("🌱 今天想做些什么？").font(.subheadline).foregroundStyle(.secondary) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:190)
            if m.deletedTodo != nil {
                HStack {Text("任务已删除").font(.caption2).foregroundStyle(.secondary);Button("撤销") {m.undoDeleteTodo()}.font(.caption2).buttonStyle(.plain);Spacer()}
            }
            HStack(spacing:6) {
                TextField("添加待办",text:$m.draft).textFieldStyle(.roundedBorder).onSubmit { m.add() }
                Button { m.add() } label:{ Image(systemName:"plus") }.buttonStyle(.bordered).accessibilityLabel("添加待办")
            }
            Button { Task { await m.connectCalendar() } } label: {
                Label(m.calendarStatus,systemImage:"calendar").font(.caption2)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        case "邮箱汇总":
            HStack {
                Text(m.manualMailState.busy ? "正在更新…":"手动更新").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                RefreshControl(busy:m.manualMailState.busy,label:"手动更新邮箱汇总",action:{m.refreshMailManually()})
            }
            if !m.manualMailState.message.isEmpty {Text(m.manualMailState.message).font(.caption2).foregroundStyle(.secondary)}
            if let b=m.mail {
                Text(b.updatedAt).font(.caption2).foregroundStyle(.secondary)
                if b.title.contains("验收") {Text(b.title).font(.caption2).foregroundStyle(.secondary)}
                if !b.updatedAt.hasPrefix(Model.dayKey()) {Text("上次更新："+String(b.updatedAt.prefix(16))).font(.caption2).foregroundStyle(.orange)}
                if b.status == "partial" {Text("部分正文未读取，详情已在对应摘要中标注。").font(.caption).foregroundStyle(.orange)}
                if b.status == "read_failed" {Text("本次读取未完成，以下为上次汇总。").font(.caption).foregroundStyle(.orange)}
                if b.status == "login_required" {Text("请在 Chrome 中完成邮箱登录或验证。").font(.caption).foregroundStyle(.orange)}
                ScrollView {
                    if let messages=b.messages,!messages.isEmpty {
                        VStack(alignment:.leading,spacing:12) {
                            ForEach(messages) { item in
                                VStack(alignment:.leading,spacing:4) {
                                    let time=(item.date.map{$0 == Model.dayKey() ? "":String($0.suffix(5))+" "} ?? "")+item.time
                                    if WebMailLink.validated(item.url) != nil {
                                        Button {m.openMail(item)} label:{Text(time+"｜"+item.title).font(.system(size:13,weight:.bold)).underline().multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel("在 Chrome 打开邮件原文："+item.title)
                                    } else {
                                        Text(time+"｜"+item.title).font(.system(size:13,weight:.bold)).underline().multilineTextAlignment(.leading).textSelection(.enabled)
                                        Text("原文链接暂不可用 · 等待后续更新").font(.system(size:10)).foregroundStyle(.secondary)
                                    }
                                    Text(item.summary).font(.system(size:13)).textSelection(.enabled)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                    } else { Text(formattedMail(b.body)).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled) }
                }.frame(maxHeight:200)
            } else { Text("📭 暂无汇总").font(.subheadline).foregroundStyle(.secondary) }
            if !m.mailOpenError.isEmpty {Text(m.mailOpenError).font(.caption2).foregroundStyle(.orange)}
        case "任务进度":
            if m.codexTasks.isEmpty {
                Text(m.status).font(.subheadline).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        ForEach(m.codexTasks) { task in
                            Button { m.openTask(task.id) } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(task.title).font(.system(size:13,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                                    HStack {
                                        Text((task.active ? "⌨️ ":(task.status == "完成" ? "✅ ":"⏸ "))+task.status)
                                        Spacer()
                                        Text(Model.formatter("MM/dd HH:mm").string(from:task.updatedAt))
                                    }.font(.system(size:10)).foregroundStyle(.secondary)
                                    if task.status == "正在处理" { ProgressView().progressViewStyle(.linear) }
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(maxHeight:250)
            }
        default:
            VStack(alignment:.leading,spacing:5) {
                HStack(alignment:.top,spacing:6) {
                    Text(m.homeWeather).font(.system(size:13,weight:.medium)).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    RefreshControl(busy:m.readingWeather,label:"手动更新天气",action:{m.enableLocalWeather()})
                }
                Text(m.homeClothing).font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if let stamp=m.weatherStamp { Text(stamp).font(.system(size:10)).foregroundStyle(.secondary) }
            }
            Text(m.dailyMessage).font(.system(size:13,weight:.medium,design:.rounded)).foregroundStyle(accent).fixedSize(horizontal:false,vertical:true).padding(.vertical,3)
            if !m.localWeatherStatus.isEmpty {
                Button(m.localWeatherStatus) { m.enableLocalWeather() }.font(.caption2).buttonStyle(.plain).foregroundStyle(.secondary)
            }
            VStack(spacing:6) {
                entry("今日任务","checklist")
                entry("邮箱汇总","envelope")
                entry("任务进度","chart.bar")
            }
        }
    }
    func formattedMail(_ body:String) -> AttributedString {
        var result=AttributedString()
        let cleaned=body.components(separatedBy:"覆盖范围").first ?? body
        let lines=cleaned.trimmingCharacters(in:.whitespacesAndNewlines).components(separatedBy:"\n")
        for (index,line) in lines.enumerated() {
            let heading=line.range(of:#"^\s*(?:\d{4}[-/]\d{1,2}[-/]\d{1,2}\s+)?[0-2]?\d:[0-5]\d\s*[｜|丨]"#,options:.regularExpression) != nil
            var part=AttributedString(line)
            part.font = .system(size:13,weight:heading ? .bold:.regular)
            result.append(part)
            if index < lines.count-1 { result.append(AttributedString("\n")) }
        }
        return result
    }
    func emoji(_ title:String) -> String {
        switch title { case "今日任务": return "📝"; case "邮箱汇总": return "💌"; case "任务进度": return "⌨️"; default: return "🐾" }
    }
    var weatherEmoji: String {
        let text=m.homeWeather
        if text.contains("雷") { return "⛈️" }
        if text.contains("雨") { return "🌧️" }
        if text.contains("雪") { return "🌨️" }
        if text.contains("云") || text.contains("阴") { return "☁️" }
        if text.contains("晴") { return "☀️" }
        return "🌡️"
    }
    func entry(_ title:String,_ icon:String) -> some View {
        Button { m.page=title;if title == "任务进度" {m.refreshTasks()} } label:{
            HStack(spacing:9) {
                Text(emoji(title)).frame(width:18)
                Text(title)
                Spacer()
                if title == "今日任务" && !m.visibleTodos.filter({!$0.done}).isEmpty { Text("\(m.visibleTodos.filter{!$0.done}.count)").font(.caption) }
                if title == "任务进度" { Circle().fill(m.status == "正在处理" ? .orange:.green).frame(width:6,height:6) }
                Image(systemName:"chevron.right").font(.system(size:10))
            }.font(.system(size:13,weight:.medium)).padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:32)
            .background(.white.opacity(isDark ? 0.08:0.65),in:RoundedRectangle(cornerRadius:10))
        }.buttonStyle(.plain).foregroundStyle(isDark ? .white:accent)
    }
}

final class PetPanel: NSPanel { override var canBecomeKey:Bool {true}; override var canBecomeMain:Bool {false} }
@MainActor final class Delegate:NSObject,NSApplicationDelegate {
    var panel:PetPanel!; var model:Model!; var item:NSStatusItem!
    var debugController:LayoutDebugController!
    let mailNoticeController=MailNoticeController()
    var lastGeometry:CompanionGeometry?
    func resizeLayout() {
        guard let panel,let model else{return}
        let geometry=model.layout.current.geometry
        let previous=lastGeometry ?? geometry
        let anchor=CGPoint(x:panel.frame.minX+18+previous.origin.x,y:panel.frame.minY+18+previous.size.height-previous.origin.y)
        let width=geometry.size.width+36
        let height=model.layout.panelHeight
        panel.setContentSize(NSSize(width:width,height:height))
        let visible=panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        panel.setFrameOrigin(CGPoint(x:max(visible.minX,min(visible.maxX-width,anchor.x-18-geometry.origin.x)),y:max(visible.minY,min(visible.maxY-height,anchor.y-18-geometry.size.height+geometry.origin.y))))
        panel.isMovableByWindowBackground = !model.layout.editing && model.interaction.phase != .petting
        lastGeometry=geometry
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        PublicSettings.prepare()
        model=Model()
        panel=PetPanel(contentRect:NSRect(x:0,y:0,width:280,height:650),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false; panel.backgroundColor = .clear; panel.hasShadow=false; panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]; panel.isMovableByWindowBackground=true; panel.hidesOnDeactivate=false
        panel.contentView=NSHostingView(rootView:PetView(m:model,interaction:model.interaction,layout:model.layout)); panel.setFrameAutosaveName("MaomaoPanel")
        if !panel.setFrameUsingName("MaomaoPanel"), let s=NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x:s.maxX-290,y:s.minY+10)) }
        lastGeometry=model.layout.current.geometry
        resizeLayout()
        model.onMailNotice={ [weak self] text in
            guard let self else{return}
            guard let text else{self.mailNoticeController.hide();return}
            let g=self.model.layout.current.geometry
            let center=CGPoint(x:self.panel.frame.minX+18+g.origin.x,y:self.panel.frame.minY+18+g.size.height-g.origin.y)
            self.mailNoticeController.show(text:text,anchor:self.panel,dogCenter:center,open:{[weak self] in
                self?.model.dismissMailNotice();self?.model.page="邮箱汇总";self?.model.expanded=true
            },close:{[weak self] in self?.model.dismissMailNotice()})
        }
        model.layout.onChange={ [weak self] in self?.resizeLayout() }
        model.layout.onEditingChange={ [weak self] editing in self?.model.interaction.setDebugging(editing);self?.resizeLayout();if editing {self?.model.dismissMailNotice()} else {self?.debugController?.dismiss()} }
        model.layout.onRulesChange={ [weak self] rules in self?.model.interaction.changeRules(rules) }
        model.interaction.onLowEnergy={ [weak self] in self?.model.speak("毛毛有点困啦，摸摸或喂点粮就好～",page:"首页") }
        debugController=LayoutDebugController(store:model.layout)
        panel.orderFrontRegardless()
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength); item.button?.title="毛毛"
        let menu=NSMenu();menu.addItem(withTitle:"使用设置…",action:#selector(settings),keyEquivalent:"");menu.addItem(withTitle:"重新读取本机天气",action:#selector(retryWeather),keyEquivalent:"");menu.addItem(withTitle:"显示毛毛",action:#selector(show),keyEquivalent:"");menu.addItem(withTitle:"隐藏毛毛",action:#selector(hide),keyEquivalent:"");menu.addItem(.separator());let developer=NSMenu(title:"开发");developer.addItem(withTitle:"布局调试…",action:#selector(debugLayout),keyEquivalent:"").target=self;let devItem=NSMenuItem(title:"开发",action:nil,keyEquivalent:"");devItem.submenu=developer;menu.addItem(devItem);menu.addItem(.separator());menu.addItem(withTitle:"退出毛毛",action:#selector(quit),keyEquivalent:"q"); for i in menu.items {i.target=self};item.menu=menu
    }
    @objc func settings(){PublicSettings.configure()}
    @objc func retryWeather(){model.runLocalNoon(forceWeather:true)}
    @objc func debugLayout(){debugController.show()}
    @objc func show(){panel.orderFrontRegardless()}; @objc func hide(){panel.orderOut(nil)}; @objc func quit(){NSApp.terminate(nil)}
}
// Headless checks do not initialize AppKit, request permissions or write personal data.
if CommandLine.arguments.contains("--self-test") {
    let sample="https://outlook.office.com/mail/inbox/id/example"
    precondition(WebMailLink.validated(sample) != nil)
    for bad in ["https://outlook.office.com/mail/inbox", "https://outlook.office.com/mail/search", sample+"?access_token=secret", "https://evil.invalid/mail/inbox/id/example"] {precondition(WebMailLink.validated(bad)==nil)}
    let text=PublicSettings.city+" 最低18° 最高26° 多云"
    precondition(LocalWeatherReading.parse([text])?.minimum==18)
    let old=Data("{\"updatedAt\":\"\",\"title\":\"\",\"body\":\"\",\"messages\":[],\"tasks\":[]}".utf8)
    precondition((try? JSONDecoder().decode(Brief.self,from:old)) != nil)
    precondition(dataDir.path.hasSuffix("Library/Application Support/Maomao/Data"))
    print("PASS: URL safety, configured-city weather parsing, legacy mail decoding, per-user data path")
    exit(0)
}
// Hold a process-wide lock so app and direct executable launches share one instance.
try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true, attributes:[.posixPermissions:0o700])
let instanceLock = Darwin.open(dataDir.appendingPathComponent(".instance.lock").path, O_CREAT | O_RDWR, mode_t(0o600))
guard instanceLock >= 0 else { exit(1) }
guard flock(instanceLock, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
MainActor.assumeIsolated {
 let app=NSApplication.shared
 let delegate=Delegate()
 app.delegate=delegate
 app.setActivationPolicy(.accessory)
 app.run()
}
