import Foundation
import AppKit
import ApplicationServices

struct LocalDailyPolicy {
    static var calendar:Calendar { var c=Calendar(identifier:.gregorian);c.timeZone=PublicSettings.timeZone;return c }
    static func day(_ date:Date) -> String { let f=DateFormatter();f.timeZone=calendar.timeZone;f.dateFormat="yyyy-MM-dd";return f.string(from:date) }
    static func isDue(_ now:Date,lastDay:String?) -> Bool { calendar.component(.hour,from:now)>=12 && lastDay != day(now) }
    static func nextNoon(_ now:Date) -> Date {
        let today=calendar.date(bySettingHour:12,minute:0,second:0,of:now)!
        return today > now ? today:calendar.date(byAdding:.day,value:1,to:today)!
    }
}
struct LocalWeatherReading {
    var city:String
    var minimum:Int
    var maximum:Int
    var condition:String
    var advice:String {
        if minimum<=12 { return "穿保暖外套配长裤，早晚注意添衣。" }
        if minimum<=18 { return "长袖配薄外套，早晚注意添衣。" }
        if maximum>=28 { return "穿轻薄透气衣物，外出注意防晒。" }
        return "穿舒适长袖，带件薄外套方便增减。"
    }
    static func parse(_ lines:[String]) -> LocalWeatherReading? {
        let conditions=["雷阵雨","雷雨","大雨","阵雨","微雨","小雨","大部多云","局部多云","多云","阴","大部晴朗","晴朗无云","晴朗","晴","雾"]
        func number(_ pattern:String,_ text:String) -> Int? {
            guard let regex=try? NSRegularExpression(pattern:pattern),let match=regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),let range=Range(match.range(at:1),in:text) else{return nil};return Int(text[range])
        }
        for text in lines where text.localizedCaseInsensitiveContains(PublicSettings.city) {
            guard let high=number(#"最高(?:气温|温)?[：:]?\s*(-?\d+)"#,text),let low=number(#"最低(?:气温|温)?[：:]?\s*(-?\d+)"#,text),low<=high else{continue}
            let condition=conditions.first(where:{text.contains($0)}) ?? ""
            return LocalWeatherReading(city:PublicSettings.city,minimum:low,maximum:high,condition:condition)
        }
        return nil
    }
}
enum LocalWeatherError:LocalizedError {
    case permission,missingApp,notReady
    var errorDescription:String? {
        switch self {case .permission:return "需允许毛毛的辅助功能权限";case .missingApp:return "未找到本机天气应用";case .notReady:return "今日天气未能读取，保留上次观测"}
    }
}
final class LocalWeatherReader: @unchecked Sendable {
    private let queue=DispatchQueue(label:"maomao.local-weather",qos:.utility)
    static var authorized:Bool { AXIsProcessTrusted() }
    static func requestPermission() {
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _=AXIsProcessTrustedWithOptions(options)
    }
    private func collect(_ element:AXUIElement,depth:Int=0,budget:inout Int) -> [String] {
        guard depth<11,budget>0 else{return []};budget-=1
        var lines:[String]=[]
        for attribute in [kAXDescriptionAttribute,kAXValueAttribute,kAXTitleAttribute] {
            var value:CFTypeRef?
            if AXUIElementCopyAttributeValue(element,attribute as CFString,&value) == .success,let text=value as? String,!text.isEmpty { lines.append(text) }
        }
        var value:CFTypeRef?
        if AXUIElementCopyAttributeValue(element,kAXChildrenAttribute as CFString,&value) == .success,let children=value as? [AXUIElement] {
            for child in children where budget>0 { lines+=collect(child,depth:depth+1,budget:&budget) }
        }
        return lines
    }
    private func read(_ app:NSRunningApplication,completion:@escaping (Result<LocalWeatherReading,Error>)->Void) {
        queue.async { [weak self] in
            guard let self else{return}
            let element=AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element,1)
            // One daily visit, with a short bounded load window. No recurring polling.
            for delay in [0.0,0.7,1.3] {
                if delay>0 { Thread.sleep(forTimeInterval:delay) }
                var budget=600
                if let reading=LocalWeatherReading.parse(self.collect(element,budget:&budget)) {
                    DispatchQueue.main.async { completion(.success(reading)) };return
                }
            }
            DispatchQueue.main.async { completion(.failure(LocalWeatherError.notReady)) }
        }
    }
    func readToday(completion:@escaping (Result<LocalWeatherReading,Error>)->Void) {
        guard Self.authorized else{completion(.failure(LocalWeatherError.permission));return}
        if let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.weather").first { read(app,completion:completion);return }
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.weather") else { completion(.failure(LocalWeatherError.missingApp));return }
        let config=NSWorkspace.OpenConfiguration();config.activates=false
        NSWorkspace.shared.openApplication(at:url,configuration:config) { [weak self] app,error in
            guard let app else { DispatchQueue.main.async {completion(.failure(error ?? LocalWeatherError.missingApp))};return }
            self?.read(app,completion:completion)
        }
    }
}

