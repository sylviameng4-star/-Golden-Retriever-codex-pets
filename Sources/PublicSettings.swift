import AppKit

// Preferences contain no credentials. Personal runtime files live outside the app/repository.
enum PublicSettings {
    static var city:String {UserDefaults.standard.string(forKey:"weatherCity") ?? "香港"}
    static var timeZone:TimeZone {TimeZone(identifier:UserDefaults.standard.string(forKey:"timeZone") ?? "Asia/Hong_Kong") ?? .current}
    @MainActor static func prepare() {
        if !UserDefaults.standard.bool(forKey:"setupComplete") {configure()}
    }
    @MainActor static func configure() {
        let alert=NSAlert();alert.messageText="欢迎认识毛毛";alert.informativeText="填写你自己的设置。邮箱无需密码；邮件总结需要另行配置 Codex 自动任务。天气需在本机天气中添加此城市，目前支持中文天气界面、摄氏度。修改时区后请重新打开毛毛。"
        let stack=NSStackView();stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=7
        let email=NSTextField(string:UserDefaults.standard.string(forKey:"mailAccount") ?? "");email.placeholderString="你的 Outlook 网页版邮箱"
        let cityField=NSTextField(string:city)
        let zone=NSTextField(string:timeZone.identifier)
        for (label,field) in [("邮箱（可留空）",email),("天气城市（与天气应用显示名一致）",cityField),("IANA 时区",zone)] {
            stack.addArrangedSubview(NSTextField(labelWithString:label));field.frame.size=NSSize(width:350,height:24);stack.addArrangedSubview(field)
        }
        stack.frame=NSRect(x:0,y:0,width:350,height:180);alert.accessoryView=stack;alert.addButton(withTitle:"保存");alert.addButton(withTitle:"稍后设置")
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        guard TimeZone(identifier:zone.stringValue) != nil,!cityField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            let error=NSAlert();error.messageText="请输入有效城市及 IANA 时区，例如 Asia/Hong_Kong。";error.runModal();return
        }
        UserDefaults.standard.set(email.stringValue,forKey:"mailAccount");UserDefaults.standard.set(cityField.stringValue,forKey:"weatherCity");UserDefaults.standard.set(zone.stringValue,forKey:"timeZone");UserDefaults.standard.set(true,forKey:"setupComplete")
    }
}
