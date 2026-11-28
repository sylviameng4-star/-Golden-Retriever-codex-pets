# 构建、签名与发布

本仓库只含公共源码和角色素材。不要将作者日常使用版的.app、Data、钥匙串或自动任务ID一起发布。公共版bundle ID为io.maomao.companion，与作者日常版隔离。

## 本地开发构建

```sh
python3 scripts/check-public.py
python3 scripts/build.py --arch arm64
python3 scripts/package.py
```

Intel使用x86_64。没有指定identity时，不施加作者的本机签名；工具链可能生成平台所需的临时签名，该产物仅为开发构建，不是Developer ID或已公证产品。Actions产物同理。

## 面向普通用户的正式下载包

需要你自己可用的Developer ID Application签名身份及Apple公证凭据。不要索要或提交原作者本机自签身份，不把密钥导出到仓库。先按Apple官方说明将公证凭据存入你自己的Keychain profile，再执行：

```sh
python3 scripts/build.py --arch arm64 --identity 'Developer ID Application: YOUR NAME (TEAMID)'
python3 scripts/package.py
xcrun notarytool submit dist/Maomao-macOS.zip --keychain-profile YOUR_NOTARY_PROFILE --wait
```

只有状态Accepted后继续：

```sh
xcrun stapler staple dist/毛毛.app
xcrun stapler validate dist/毛毛.app
codesign --verify --deep --strict dist/毛毛.app
spctl --assess --type execute --verbose dist/毛毛.app
python3 scripts/package.py
```

最后一次package会重新打包带公证票据的app并更新SHA256SUMS。将ZIP按架构另存为Maomao-macOS-arm64.zip（或x86_64），并相应重新生成校验和文件。不要在公证后改动app内部文件。要更改公共bundle ID，请在首次正式发行之前确定，后续保持签名与标识稳定。

## Release验收

在独立macOS用户/电脑上安装实际下载包，检查首次设置、无作者数据、权限主动请求、拒绝权限仍能使用桌宠、重启保存、日历新建/导入当日日程、天气和Codex适配、邮件模板产生摘要及标题在Chrome打开同一邮件、退出后进程停止。未跑的项目必须在release notes写明。

本次准备只验证本机构建、纯逻辑测试及隐私扫描；没有你的Developer ID身份，未签名公证，也未在陌生电脑验收。不要提前标成稳定版。

## GitHub

仓库放源码；Releases放验证通过的ZIP和SHA256SUMS。不要上传Data、.build、私人prompt、证书、个人截图或整个工作目录。MIT允许他人使用、修改、分发及商业使用；确认这符合你的开源意愿后发布。

官方文档：
- https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
- https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository

## 一条命令准备通用正式版

已安装自己的Developer ID证书及其私钥，并通过Apple官方步骤在钥匙串配置自己的notarytool profile后，可使用：

```sh
python3 scripts/release.py --identity 'Developer ID Application: YOUR NAME (TEAMID)' --profile YOUR_NOTARY_PROFILE --notarize
```

脚本先检查正式证书存在，再构建arm64/x86_64、合并通用二进制、签名、提交Apple、确认Accepted、附加票据、验证Gatekeeper并重打包。失败即停止，不会将未通过产物标成公证完成。输出为dist/Maomao-macOS-universal.zip和SHA256SUMS；不读取原日常版专用签名钥匙串。脚本不接收或保存密码，凭据由使用者在本机Keychain配置。

独立电脑按INDEPENDENT_MAC_TEST.md执行；脚本通过不代表跨电脑验收完成。
