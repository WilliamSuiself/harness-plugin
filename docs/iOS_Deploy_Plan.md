---
description: iOS 真机运行 + App Store 发布 + 云端服务 HTTPS 化（Cloudflare Tunnel）完整计划
---

# MemoryPets — iOS 发布计划

> 背景：当前在这台 Mac 上网络环境不稳定，需要回家后重新 `git clone` 到另一台电脑继续。
> 本文档记录截至目前的排查结论和后续要按顺序做的事，回家后按本文件逐条执行。

## 0. 先确认这次的安全修复有没有丢

在这台机器上，`flutter/lib/storage/app_prefs.dart` 里清空了两个硬编码的调试账号密码
（`defaultCloudUsername` / `defaultCloudPassword`，原值分别是 `jiajia` / `Ab1114234!`），
已经本地 commit（`fix: clear hardcoded default cloud credentials before release`），
但 **push 到 GitHub 失败**（网络问题：`Failed to connect to github.com port 443`）。

回家 clone 新环境后，**第一件事**：

```bash
git log --oneline -n 5
```

- 如果能看到 `fix: clear hardcoded default cloud credentials before release` 这条 commit，说明后来在这台机器上网络恢复后已经推送成功，不用管。
- 如果看不到，打开 `flutter/lib/storage/app_prefs.dart`，确认这两行：

```dart
static const String defaultCloudUsername = '';
static const String defaultCloudPassword = '';
```

如果不是空字符串（还是 `jiajia` / `Ab1114234!`），手动改成空字符串，重新 commit。这是发布前必须做的安全修复，防止真实账号密码被打包进 App 二进制里。

## 1. 版本一致性结论（本次排查记录）

- 本地 `main` 分支与 `origin/main` 一致，HEAD 在 `540db8e`（排查时）。
- `flutter/` 目录下的 iOS 工程（`ios/Runner.xcodeproj` 等）是完整的标准 Flutter 脚手架，无需重新 `flutter create`。
- `pubspec.yaml` 里的依赖（`provider`、`shared_preferences`、`cryptography`、`http`、`uuid`、`intl`）全部跨平台，`lib/` 下未发现 Android 专属代码（无 `Platform.isAndroid` / `MethodChannel` 分支）。
- 结论：**代码层面无需为 iOS 做额外适配**，唯一需要处理的是服务器地址从 HTTP 明文改为 HTTPS（见第 3 节）。

## 2. 新电脑环境准备

### 2.1 Clone 项目

```bash
git clone https://github.com/WilliamSuiself/harness-plugin.git
cd harness-plugin/flutter
flutter pub get
```

### 2.2 检查 Flutter 环境

```bash
flutter doctor -v
```

需要满足：

- **Xcode 完整安装**（不是只装 Command Line Tools，去 App Store 装完整版），然后：
  ```bash
  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
  sudo xcodebuild -runFirstLaunch
  ```
- **CocoaPods**：
  ```bash
  brew install cocoapods
  ```
- 用 USB 或同网段连上你的 iPhone，`flutter doctor` 的 "Connected device" 里应该能看到它。

### 2.3 真机跑起来（HTTPS 还没配好之前，可以先临时用 HTTP 验证界面/逻辑）

如果想在配置好 Cloudflare Tunnel 之前先跑起来看效果，需要重新给 `ios/Runner/Info.plist` 加回 ATS 例外（针对当前用的 IP `123.57.81.235`）：

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSExceptionDomains</key>
    <dict>
        <key>123.57.81.235</key>
        <dict>
            <key>NSExceptionAllowsInsecureHTTPLoads</key>
            <true/>
            <key>NSIncludesSubdomains</key>
            <false/>
        </dict>
    </dict>
</dict>
```

放在 `</dict>` 闭合标签（最后一个 `<dict>` 结束）之前，同级于 `UIApplicationSupportsIndirectInputEvents`。

**这个例外仅用于临时验证，正式发布前必须移除**（见第 4 节，配好 HTTPS 后要删掉）。

```bash
flutter run -d <你的iPhone设备名>
```

## 3. 服务端 HTTPS 化：Cloudflare Tunnel（阿里云服务器上执行）

### 3.0 已知坑（历史记录，别重蹈覆辙）

`flutter/lib/storage/app_prefs.dart` 里的注释记录了两次失败：

- `sync.example.com`：域名未备案，直接被阿里云拦截。
- `sync.citiestripcn.com`：走的是「域名 A 记录直接指向阿里云 EIP + Cloudflare 代理（橙色云朵）」，本质上流量仍落在阿里云公网 IP 的 80/443 端口，域名未备案被阿里云网络层拦成白屏。

**Cloudflare Tunnel 与上面两种方案的关键区别**：`cloudflared` 是从阿里云服务器**主动向外**连接 Cloudflare 边缘（走出站端口，不是 80/443 入站），阿里云 IP 完全不需要监听 80/443，理论上能绕开阿里云那套「未备案域名打 80/443」的拦截机制。**但仍建议先用手机蜂窝网络（关 WiFi）小范围测试确认可用，再继续。**

### 3.1 安装 cloudflared

```bash
curl -L https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -o /usr/local/bin/cloudflared
chmod +x /usr/local/bin/cloudflared
cloudflared login
```

`login` 会给一个链接，浏览器打开后选择 Cloudflare 账号下要用的域名并授权。

### 3.2 创建 Tunnel 并绑定域名

```bash
cloudflared tunnel create memorypets-sync
cloudflared tunnel route dns memorypets-sync sync.<你的域名>.com
```

记下输出里的 Tunnel ID 和 credentials json 路径。

### 3.3 配置 `/etc/cloudflared/config.yml`

```yaml
tunnel: <Tunnel ID>
credentials-file: /root/.cloudflared/<Tunnel ID>.json

ingress:
  - hostname: sync.<你的域名>.com
    service: http://127.0.0.1:8787
  - service: http_status:404
```

### 3.4 常驻服务

```bash
cloudflared service install
systemctl enable --now cloudflared

# cloud-sync relay 常驻（示例，生产建议用 systemd/pm2 而不是裸 npm start）
cd /path/to/harness-plugin/packages/cloud-sync
CLOUD_SYNC_PORT=8787 CLOUD_SYNC_HOST=127.0.0.1 CLOUD_SYNC_DATA_DIR=/var/lib/memorypets-sync npm start
```

`CLOUD_SYNC_HOST` 保持 `127.0.0.1`，不需要暴露公网。阿里云安全组**不需要**开放 8787 或 443。

### 3.5 验证

```bash
curl -i https://sync.<你的域名>.com/vault
```

手机切蜂窝网络（关 WiFi），浏览器或 App 里访问同一地址，确认没有被拦截、没有白屏。

## 4. 确认 HTTPS 可用后，切回代码里的正式配置

1. 删除第 2.3 节临时加的 `NSAppTransportSecurity` 例外（`ios/Runner/Info.plist`）。
2. 修改 `flutter/lib/storage/app_prefs.dart` 第 30 行：
   ```dart
   static const String defaultServerUrl = 'https://sync.<你的域名>.com';
   ```
   并更新上面的历史注释，加一行记录这次成功的方案。
3. App 内 Settings 页面里把服务器地址也改成新的 HTTPS 地址（如果之前手动填过 `http://123.57.81.235:8787`）。

## 5. App Store 发布清单

- [ ] 注册 Apple Developer Program（$99/年，个人或公司账号）。
- [ ] Xcode 里配置 Signing & Capabilities：选择你的 Team，确认 Bundle Identifier（当前模板默认值，建议改成如 `com.yourname.memorypets`，改动位置：`ios/Runner.xcodeproj` 的 target settings，或 Xcode GUI 里的 General 面板）。
- [ ] App 图标：`flutter/pubspec.yaml` 已配置 `flutter_launcher_icons`（`assets/icon.png` 为源图），改图后运行：
  ```bash
  dart run flutter_launcher_icons
  ```
- [ ] 在 App Store Connect 创建 App 记录：名称、分类、隐私政策 URL（这个 App 涉及账号/云同步，必须提供隐私政策）、截图、描述。
- [ ] 打包：
  ```bash
  flutter build ipa
  ```
- [ ] 用 Xcode Organizer 或 Transporter 上传生成的 `.ipa` 到 App Store Connect。
- [ ] 先内部走一遍 TestFlight 测试（同步、注册登录、编辑器 CRUD 等核心流程），确认在真实 HTTPS 服务器下没问题。
- [ ] 提交 App Review。

## 6. 未完成/需要额外注意的点（来自代码内注释，非本次新增）

- `flutter/README.md` 中列出的未实现项：生物识别解锁、"secure window"、修改主密码流程、桌面小组件、后台周期同步、Markdown 导出、session token 目前存 `shared_preferences`（建议上线前评估要不要换 `flutter_secure_storage`）。这些不阻塞发布，但发布前建议评估是否要在首个版本里补齐。
