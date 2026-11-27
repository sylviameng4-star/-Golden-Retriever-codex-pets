import Foundation

struct EnergyLedger:Codable,Equatable {
    var day:String
    var value:Double=100
    var foodCount=0
    var petRecovered:Double=0
    var lowNotified=false
    static func dayKey(_ date:Date)->String {let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.calendar=Calendar(identifier:.gregorian);f.timeZone=PublicSettings.timeZone;f.dateFormat="yyyy-MM-dd";return f.string(from:date)}
    mutating func newDay(_ date:Date) {let key=Self.dayKey(date);if key != day {self=EnergyLedger(day:key)}}
    mutating func advance(seconds:Double,at date:Date,rules:EnergyRules) {
        if day != Self.dayKey(date) {newDay(date);return}
        value=max(EnergyRules.floor,min(100,value-max(0,seconds)*rules.hourlyDrain/3600))
    }
    mutating func fed(at date:Date,rules:EnergyRules) {
        newDay(date)
        if foodCount<rules.foodDailyLimit {value=min(100,value+rules.foodGain)}
        foodCount+=1
    }
    mutating func petted(at date:Date,rules:EnergyRules) {
        newDay(date)
        let gain=min(min(rules.petGain,max(0,rules.petDailyCap-petRecovered)),max(0,100-value))
        value=min(100,value+gain);petRecovered+=gain
    }
}
