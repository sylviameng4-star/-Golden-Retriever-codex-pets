# 架构

AppKit悬浮NSPanel → SwiftUI卡片/角色 → Model本地状态。

- PublicSettings：首次设置、城市/时区/邮箱偏好；数据目录与安装目录分离。
- main.swift：待办合并、日历EventKit同步、一次性中午/午夜本地定时、卡片与单实例锁。
- TaskMonitor / FileChangeWatcher：只读Codex本地格式、FSEvents/DispatchSource触发更新；活动任务优先，最近3项完成记录。
- LocalDaily：本机天气辅助功能读取、本地穿衣建议。
- WebMail：邮件详情URL校验、显式Chrome跳转、邮件更新气泡；不包含网页爬取或认证代码。
- 独立Codex自动任务 → Chrome实际邮件正文与详情URL → 原子写入mail.json → 文件事件驱动刷新；模板在docs中，用户自行配置。
- ManualRefresh / TodoEditing：手动邮件请求状态、超时处理和任务编辑覆盖。
- EnergyLedger / PetInteraction：清醒陪伴时间记账、每日恢复、喂食/抚摸奖励。
- CompanionMotion / TailMotion / KeyboardMotion：连续尾部变形和缓存动作帧。
- LayoutConfig / LayoutDebugPanel：独立布局调试、真实状态隔离、持久化。

mail.json兼容messages/tasks，旧条目没有url时保留摘要与不可用提示。tasks按稳定ID与本地todos.json合并，保留用户完成状态。具体字段见examples/mail.example.json。配置/数据文件不存于.app中；更新应用不会覆盖它们。
