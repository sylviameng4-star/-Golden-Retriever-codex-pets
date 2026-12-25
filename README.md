# 毛毛 Maomao

一只安静陪你工作的 macOS 小金毛桌宠。摇尾巴、敲键盘、叼信、喂食和摸摸，让待办与工作进度更有陪伴感。

<img src="Resources/idle-0.png" alt="毛毛" width="180">

**发布状态：源码预览版。** 当前提供可编译源码与开发构建流程；正式 Developer ID 签名、公证的下载版尚未发布。不要将 GitHub Actions 的开发构建称为“已公证安装包”。

## 功能

| 功能 | 是否独立运行 | 使用条件 |
| --- | --- | --- |
| 悬浮桌宠、姿态动画、喂粮、抚摸与能量 | 是 | macOS 15+ |
| 今日计划、编辑删除、历史查看、勾选庆祝与未完成事项保留 | 是 | 本地持久化 |
| 日历双向同步 | 是 | 用户主动连接并授权 Mac 日历 |
| 每日12:00天气与计划提醒 | 是 | 本机天气、辅助功能权限；中文界面与摄氏度 |
| Codex 活动任务及最近3条完成记录 | 需 Codex | 兼容的本地 Codex 数据格式；事件驱动，无定时轮询 |
| 天气与邮件手动刷新 | 分别需要系统权限或 Codex 配置 | 天气首页、邮箱汇总页 |
| 每日18:00重点邮件摘要及原文链接 | 需另行配置 | Codex 自动任务 + Chrome 已登录 Outlook 网页版 |
| 开发布局调试、保存/取消、配置导入导出 | 是 | 从菜单栏“毛毛 → 开发”打开 |

**没有内置云端 AI 或邮箱服务。** 邮件由使用者自己的 Codex 自动任务读取网页，再写入本地数据文件。安装毛毛不会自动创建该任务或接入任何人的邮箱；未安装 Codex 时，桌宠、手动待办和日历等功能仍可使用。AI 邮件任务使用使用者自己的 Codex 额度。应用退出、电脑睡眠或关机时不保证定时执行。

## 从源码运行

需要 macOS 15+、Xcode Command Line Tools（或 Xcode）、Python 3.9+。`mail-prompt.py` 需要 Python 3.9+ 的 zoneinfo；推荐 Python 3.13。

1. 下载本仓库源代码并解压，或用 Git 克隆。
2. 在仓库根目录运行：

```sh
xcode-select --install
python3 scripts/check-public.py
python3 scripts/build.py --arch arm64
open dist/毛毛.app
```

Intel Mac 将 `arm64` 改为 `x86_64`。不要从别人的教程复制并信任本机自签证书。开发构建未做 Developer ID 签名和公证，适合开发者自行构建验证；正式分发流程见 [发布说明](docs/RELEASE.md)。不要关闭 Gatekeeper 或批量删除隔离属性。

首次打开填写自己的天气城市、IANA 时区和可选邮箱；之后从菜单栏“毛毛 → 使用设置…”修改。城市名称必须与天气应用显示一致；更改时区后重启毛毛。日历从“今日任务”页主动连接，辅助功能从天气授权入口打开系统设置。用户可以拒绝权限，相关功能会提示未连接。

## 邮件总结配置

运行 `python3 scripts/mail-prompt.py`，输入自己的邮箱和时区。脚本在本机 Application Support 中生成私人提示词文件；将内容粘贴到自己的 Codex 每日18:00自动任务。手动刷新可运行 `python3 scripts/configure-manual-mail.py` 绑定自己的 Codex 会话。详细步骤见 [邮件与权限配置](docs/SETUP.md)。邮件标题仅打开实际采集的 Outlook 网页版原文链接，明确使用 Chrome；不启动桌面 Outlook。

## 数据与隐私

个人运行数据保存在 `~/Library/Application Support/Maomao/Data/`，不写到安装目录和仓库。偏好设置属于 `io.maomao.companion`。仓库不含作者的邮箱、邮件摘要、待办、日历标识、Codex聊天记录、权限数据库或签名私钥。详见 [隐私说明](PRIVACY.md)。

邮件、日历、天气和 Codex 状态适配器依赖各自界面或本地数据格式，版本变化可能需要更新；现阶段中文界面适配更完整，尚未承诺所有语言和平台兼容。当前不支持 Windows/Linux。

## 开发与反馈

源码为 Swift/AppKit/SwiftUI，动画使用本地 PNG 与缓存帧，日历使用 EventKit。无第三方运行时包依赖，无内置追踪/广告/远端日志上传。

- [架构](docs/ARCHITECTURE.md)
- [安装与设置](docs/SETUP.md)
- [构建与正式签名公证](docs/RELEASE.md)
- [版本说明](CHANGELOG.md)
- [贡献说明](CONTRIBUTING.md)
- [素材来源](ASSETS.md)

代码按 [MIT](LICENSE) 提供。请勿在 Issue 中上传真实邮件、个人日历、完整 Codex 日志或认证信息。
