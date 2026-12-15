# 抽象大乱斗 iOS 证书签名工程

版本 2.3.1.alpha，原生版本 2.3.1。服务器 https://game.crz1.com.cn/ 。Bundle ID 已按提供的描述文件设置为 app.peach1025.ursamajor9745。

## Windows 操作
1. 解压本工程，将全部文件（包括隐藏的 .github 文件夹）上传到自己的 GitHub 私有仓库。不要上传证书压缩包、密码或描述文件。
2. 在 PowerShell 中分别执行 `[Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\实际路径\证书.p12')) | Set-Clipboard` 和 `[Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\实际路径\描述文件.mobileprovision')) | Set-Clipboard`，每次执行后分别粘贴到仓库 Settings → Secrets and variables → Actions → New repository secret。
3. 建立 IOS_P12_BASE64、IOS_PROFILE_BASE64 两个对应的 Secret，以及 IOS_P12_PASSWORD（原始密码，不做 Base64）。
4. Actions → iOS build and UDID signing → Run workflow。完成后下载 Artifacts 中的 HuiBrawl-iOS。
5. signed.ipa 仅限描述文件授权设备；unsigned.ipa 需要自行签名。可用支持 IPA 安装的工具进行真机测试。

本工程保留原先的 Capacitor 远程网页封装方式，适合内部测试；不保证 App Store 审核通过。免费 Apple ID 不支持 TestFlight。证书撤销状态、密码及真实设备安装未验证。构建脚本会检查描述文件到期、应用标识和证书匹配。官网 OTA 需要实际 IPA 的 HTTPS 地址和 manifest，未修改服务器。
