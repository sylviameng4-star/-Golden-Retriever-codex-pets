import Foundation

struct TodoOverride:Codable {var title:String;var due:String?}
struct TodoEdits:Codable {
    var deletedIDs:Set<String>=[]
    var overrides:[String:TodoOverride]=[:]
    func applying(to input:[Todo])->[Todo] {
        input.filter{!deletedIDs.contains($0.id)}.map { todo in
            var copy=todo
            if let edit=overrides[todo.id] {copy.title=edit.title;copy.due=edit.due}
            return copy
        }
    }
    mutating func edit(_ id:String,title:String,due:String?) {
        overrides[id]=TodoOverride(title:title,due:due)
    }
    mutating func remove(_ id:String) {deletedIDs.insert(id)}
    mutating func restore(_ id:String) {deletedIDs.remove(id)}
}
