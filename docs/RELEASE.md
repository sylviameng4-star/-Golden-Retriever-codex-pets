# 构建、签名与发布

本仓库只含公共源码和角色素材。发布时用公共版的 bundle ID `io.maomao.companion`，它和作者日常版是隔离的；日常版的 `.app`、`Data`、钥匙串和自动任务 ID 不随仓库走。

## 本地开发构建

```sh
python3 scripts/check-public.py
python3 scripts/build.py --arch arm64
python3 scripts/package.py
```

Intel 机型把 `arm64` 换成 `x86_64`。不指定 identity 时不会施加任何本机签名身份；工具链可能补一个平台需要的临时签名，产物仍然只是开发构建，不是 Developer ID 签名或已公证的安装包。GitHub Actions 的产物同理。

## 面向普通用户的正式下载包

你需要的是一套属于你自己的 Developer ID Application 签名身份和 Apple 公证凭据。作者的机器自签身份不外借，密钥也不进仓库；按 Apple 官方说明把公证凭据存进你自己的 Keychain profile，然后：

```sh
python3 scripts/build.py --arch arm64 --identity 'Developer ID Application: YOUR NAME (TEAMID)'
python3 scripts/package.py
xcrun notarytool submit dist/Maomao-macOS.zip --keychain-profile YOUR_NOTARY_PROFILE --wait
```

状态变成 `Accepted` 之后再继续：

```sh
xcrun stapler staple dist/毛毛.app
xcrun stapler validate dist/毛毛.app
codesign --verify --deep --strict dist/毛毛.app
spctl --assess --type execute --verbose dist/毛毛.app
python3 scripts/package.py
```

最后一次 `package.py` 会把公证票据一起打进去并更新 `SHA256SUMS`。把 ZIP 按架构另存为 `Maomao-macOS-arm64.zip`（或 `x86_64`），重新生成校验和。公证完成之后别再改动 app 内部文件。公共 bundle ID 最好在第一次正式发行前定下来，之后保持签名与标识稳定，升级才不会断。

## 发布验收

拿真正的下载包，在独立的 macOS 用户或另一台电脑上走一遍：首次设置、确认没有作者数据、权限是主动请求的、拒绝权限后桌宠照常可用、重启后设置还在、日历能新建和导入当天日程、天气和 Codex 适配正常、邮件模板能产出摘要且标题在 Chrome 打开同一封邮件、退出后进程确实结束。没跑到的项目写进 release notes。

目前只验证了本机构建、纯逻辑测试和隐私扫描：没有你的 Developer ID 身份，未签名公证，也没在陌生电脑上验收过。所以这一版按源码预览发布，先不标稳定版。

## 发布到 GitHub

仓库放源码，Releases 放验证通过的 ZIP 和 `SHA256SUMS`。`Data`、`.build`、私人 prompt、证书、个人截图和整个工作目录都不进仓库。MIT 允许他人使用、修改、分发和商业使用——确认这符合你的开源意愿，再按下发布。

官方文档：

- [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
- [Customizing the notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)
- [Managing releases in a repository](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)
