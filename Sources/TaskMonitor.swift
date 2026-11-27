import Foundation
import SQLite3

struct CodexTask: Identifiable, Equatable {
    let id: String
    let title: String
    let status: String
    let updatedAt: Date
    var active: Bool { status == "正在处理" || status == "等待操作" }
}
struct CodexSnapshot {
    var tasks: [CodexTask]
    var error: String?
    var watchPaths:[String]=[]
}
// Read-only adapter for local Codex metadata. A private serial queue owns the cache.
final class CodexTaskMonitor: @unchecked Sendable {
    private let lock=NSLock()
    struct Cursor {
        var offset: UInt64=0
        var remainder=Data()
        var status="状态未确认"
        var eventDate=Date.distantPast
        var modification=Date.distantPast
    }
    let database: URL
    private var cursors: [String:Cursor]=[:]
    init(database:URL=URL(fileURLWithPath:NSHomeDirectory()+"/.codex/state_5.sqlite")) { self.database=database }
    static let kinds: [String:String] = ["task_started":"正在处理","task_complete":"完成","turn_aborted":"已中断","error":"失败","approval_required":"等待操作","request_user_input":"等待操作"]
    private let fractional:ISO8601DateFormatter = { let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime,.withFractionalSeconds];return f }()
    private let standard=ISO8601DateFormatter()
    private func event(_ line:Data) -> (String,Date)? {
        guard let o=try? JSONSerialization.jsonObject(with:line) as? [String:Any],let payload=o["payload"] as? [String:Any] else{return nil}
        let status:String
        if o["type"] as? String == "event_msg",let kind=payload["type"] as? String,let mapped=Self.kinds[kind] {status=mapped}
        else if o["type"] as? String == "response_item",payload["role"] as? String == "assistant",["final_answer","final"].contains(payload["phase"] as? String ?? "") {status="完成"}
        else{return nil}
        let stamp=o["timestamp"] as? String ?? ""
        return (status,fractional.date(from:stamp) ?? standard.date(from:stamp) ?? .distantPast)
    }
    private func read(_ path:String) -> Cursor? {
        guard let attrs=try? FileManager.default.attributesOfItem(atPath:path), let size=(attrs[.size] as? NSNumber)?.uint64Value,let modification=attrs[.modificationDate] as? Date else { return nil }
        if let cached=cursors[path],cached.offset == size,cached.modification == modification { return cached }
        guard let file=FileHandle(forReadingAtPath:path) else { return nil }
        defer { try? file.close() }
        var cursor=cursors[path] ?? Cursor()
        if cursor.offset > size || (cursor.offset == size && cursor.modification != modification) { cursor=Cursor() }
        if cursor.offset == 0 {
            var end=size;var tail=Data()
            while end > 0 && tail.count < 16*1024*1024 {
                let start=end > 256*1024 ? end-256*1024:0
                try? file.seek(toOffset:start)
                guard let block=try? file.read(upToCount:Int(end-start)) else { break }
                tail.insert(contentsOf:block,at:0)
                if let found=tail.split(separator:10).reversed().compactMap({event(Data($0))}).first { cursor.status=found.0;cursor.eventDate=found.1;break }
                end=start
            }
            if let newline=tail.lastIndex(of:10) { cursor.remainder=Data(tail.suffix(from:tail.index(after:newline))) }
        } else if cursor.offset < size {
            try? file.seek(toOffset:cursor.offset)
            let bytes=(try? file.readToEnd()) ?? Data()
            var joined=cursor.remainder;joined.append(bytes)
            if let newline=joined.lastIndex(of:10) {
                let complete=joined.prefix(through:newline)
                for line in complete.split(separator:10) { if let found=event(Data(line)) { cursor.status=found.0;cursor.eventDate=found.1 } }
                cursor.remainder=Data(joined.suffix(from:joined.index(after:newline)))
            } else { cursor.remainder=joined }
        }
        cursor.offset=size;cursor.modification=modification;cursors[path]=cursor
        return cursor
    }
    func snapshot(now:Date=Date()) -> CodexSnapshot {
        lock.lock(); defer { lock.unlock() }
        var db:OpaquePointer?
        guard sqlite3_open_v2(database.path,&db,SQLITE_OPEN_READONLY|SQLITE_OPEN_NOMUTEX,nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }; return CodexSnapshot(tasks:[],error:"暂时无法读取 Codex 任务")
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db,500)
        let sql="SELECT id,COALESCE(NULLIF(name,''),title),rollout_path FROM threads WHERE archived=0 AND (thread_source IS NULL OR thread_source='user') AND source NOT LIKE '%subagent%' ORDER BY updated_at DESC"
        var statement:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK else { return CodexSnapshot(tasks:[],error:"Codex 本地记录格式已变化") }
        defer { sqlite3_finalize(statement) }
        var all:[CodexTask]=[];var paths=Set<String>();var taskPaths:[String:String]=[:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let a=sqlite3_column_text(statement,0),let b=sqlite3_column_text(statement,1),let c=sqlite3_column_text(statement,2) else { continue }
            let id=String(cString:a),title=String(cString:b),path=String(cString:c);paths.insert(path);taskPaths[id]=path
            guard let cursor=read(path),cursor.eventDate != .distantPast else { continue }
            var state=cursor.status
            // An interrupted client may leave a start event behind. Don't call it live forever.
            if (state == "正在处理" || state == "等待操作") && now.timeIntervalSince(cursor.modification) > 30*60 { state="等待更新" }
            all.append(CodexTask(id:id,title:title,status:state,updatedAt:cursor.eventDate))
        }
        cursors=cursors.filter{paths.contains($0.key)}
        let active=all.filter{$0.active}.sorted{$0.updatedAt > $1.updatedAt}
        let completed=all.filter{$0.status == "完成"}.sorted{$0.updatedAt > $1.updatedAt}
        let attention=all.filter{!$0.active && $0.status != "完成" && now.timeIntervalSince($0.updatedAt) < 24*3600}.sorted{$0.updatedAt > $1.updatedAt}
        let visible=active+Array(attention.prefix(3))+Array(completed.prefix(3))
        return CodexSnapshot(tasks:visible,error:nil,watchPaths:visible.compactMap{taskPaths[$0.id]})
    }
}
