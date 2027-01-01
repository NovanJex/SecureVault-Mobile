<p align="center">
  <img src="screenshots/hero-zh.png" alt="锁匣 · SecureVault Mobile — 三端纯原生零知识密码管理器" width="100%" />
</p>

<h1 align="center">锁匣 · SecureVault Mobile</h1>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.1.1-4F46E5.svg" alt="version" />
  <img src="https://img.shields.io/badge/HarmonyOS%20NEXT-ArkUI-0A59F7" alt="HarmonyOS NEXT" />
  <img src="https://img.shields.io/badge/Android-Jetpack%20Compose-3DDC84?logo=android&logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/iOS-SwiftUI-000000?logo=apple" alt="iOS" />
  <img src="https://img.shields.io/badge/Core-Rust%20🦀-orange?logo=rust" alt="Rust" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license" />
</p>

<p align="center">
  <b>零知识 · 离线优先 · 三端纯原生移动端密码管理器</b>
</p>

<p align="center">
  采用 <b>HarmonyOS ArkUI / Android Jetpack Compose / iOS SwiftUI</b> 三端纯原生界面，共用一套 <b>Rust 加密核心</b>：<br />
  <b>AES-256-GCM</b> 认证加密、<b>Argon2id / PBKDF2</b>、<b>KeePass（.kdbx）</b>双向互通、<b>TOTP 两步验证</b>与 <b>WebDAV</b> 零知识同步。<br />
  数据默认 100% 存储在设备本地私有沙盒，仅在你主动配置同步或手动检查更新时联网，与 SecureVault 桌面端数据格式 100% 互通。
</p>

<p align="center">
  🌐 <a href="https://novanjex.github.io/SecureVault-Mobile/">官方网站</a> · 📖 <a href="README_EN.md">English Documentation</a> · 📋 <a href="CHANGELOG.md">更新日志</a> · 🤝 <a href="CONTRIBUTING.md">开发与贡献指南</a> · 🖥️ <a href="https://github.com/NovanJex/SecureVault">桌面端仓库</a>
</p>

---

## 📱 界面预览

<p align="center">
  <img src="screenshots/showcase-zh.png" alt="锁匣 · SecureVault Mobile 四大核心界面预览：离线保险箱、两步验证器、密码生成器、安全与同步" width="100%" />
</p>

---

## 📥 下载与安装

前往 [Releases](https://github.com/NovanJex/SecureVault-Mobile/releases) 页面获取最新版本：

| 平台 | 系统要求 | Release 产物 / 安装方式 | 说明 |
| --- | --- | --- | --- |
| **HarmonyOS NEXT** | HarmonyOS 5.0+ (API 12+) | `SecureVault_vX.X.X_HarmonyOS_Unsigned.hap` | 支持自签侧载安装或 DevEco Studio 构建，适配手机与平板 |
| **Android** | Android 8.0+ (API 26+) | `SecureVault_vX.X.X_Android.apk` | 支持 `arm64-v8a` / `armeabi-v7a` / `x86_64`，下载直接安装 |
| **iOS** | iOS 15.0+ (iPhone & iPad) | `SecureVault_vX.X.X_iOS_Unsigned.ipa` | 支持自签侧载（AltStore / SideStore）或 Xcode 真机运行 |

> 📦 **统一应用包名**：`com.novanjex.securevault`（中文桌面名 `锁匣`，英文桌面名 `SecureVault`）

---

## 🔄 与桌面端互通同步

移动端与 SecureVault 桌面端（Windows / macOS / Linux · [前往下载](https://github.com/NovanJex/SecureVault/releases)）数据格式 **100% 互通**，支持两种方式无缝协作：

1. **WebDAV 云端双向同步（推荐）**：在桌面端与手机端填写**相同的 WebDAV 服务器地址**（如 Nextcloud、坚果云、个人 NAS）并使用**相同主密码**，两端即可自动加密双向同步，云盘仅存密文 `vault.enc`。
2. **离线文件互导**：在任意一端导出**锁匣加密备份（`.json`）**或 **KeePass 数据库（`.kdbx`）**，直接在另一端导入即可（加密 `.json` 完整保留凭证、文件夹与独立 2FA 验证器）。

---

## 🔒 安全架构

| 层级 | 技术 / 算法 | 说明 |
| --- | --- | --- |
| 密钥派生 | **Argon2id** (64 MiB) / **PBKDF2-SHA256** (10 万次) | 抗 GPU/ASIC 暴力破解，自动兼容桌面端历史密文 |
| 数据加密 | **AES-256-GCM** | 12-byte 随机 Nonce，认证加密防篡改 |
| 完整性校验 | **SHA-256** | 导入加密备份文件时自动校验防篡改 |
| 共享核心 | **Rust `securevault_core`** | HarmonyOS N-API / Android JNI / iOS C-ABI 零拷贝原生桥接 |
| 硬件密钥托管 | **HUKS (鸿蒙) / Keystore (Android) / Keychain (iOS)** | 快捷解锁密钥由硬件安全区托管，主密码永不落盘明文 |
| 防窥与防截屏 | **系统级隐私窗口 + 原生后台模糊** | 鸿蒙 `setWindowPrivacyMode` + `foregroundBlurStyle` / Android `FLAG_SECURE` / iOS `.ultraThinMaterial` |
| 同步传输 | **HTTPS WebDAV（rustls）** | 仅上传本地加密后的 `vault.enc`，网盘/NAS 服务端零知识无法读取 |
| 隐私原则 | **默认完全离线** | 无账号注册、无官方服务器、无广告与统计埋点，卸载即彻底清除本地数据 |

---

## ✨ 核心功能

### 🔐 保险箱管理
- **四种凭证模板** — 登录账号、银行卡、安全备忘、身份信息，按类型展示专属字段与快捷复制
- **文件夹与收藏** — 自定义创建/删除文件夹、顶部快捷筛选、星标收藏置顶
- **密码历史与恢复** — 修改密码自动保留最近 5 条历史记录，支持随时查看、复制与一键恢复
- **自定义字段与到期提醒** — 支持为任意凭证添加自定义字段，支持到期日提醒与过期状态标识
- **回收站隔离** — 删除的凭证先移入回收站，可随时还原或二次确认彻底清空

### 🛡️ 两步验证器（2FA）
- **内置 RFC 6238 TOTP** — 自动聚合保险箱中带密钥的凭证与独立 2FA 令牌，30 秒实时倒计时
- **系统扫码与批量导入** — 鸿蒙调起系统托管扫码（无需额外相机权限）、Android/iOS 原生扫码，支持 `otpauth://`、Google Authenticator 迁移码（`otpauth-migration://`）以及 Aegis / 2FAS / Ente Auth / FreeOTP+ 批量导入与去重预览
- **一键复制** — 点击即可快速复制当前 6 位动态验证码

### 🎲 密码生成器
- **随机强密码** — 可自定义长度、大小写/数字/符号开关（防全关）、一键排除易混淆字符（`0/O/1/l/I`）
- **BIP39 助记词** — 内置标准 2048 英文词库，支持自定义词数、分隔符与首字母大写
- **实时强度评估** — 按真实熵值动态展示「弱 / 中等 / 高 / 极强」与色彩分级

### 🔑 应用锁与隐私保护
- **多方式快捷解锁** — 支持系统面容识别、指纹识别、九宫格手势密码与主密码兜底；开启/关闭及修改手势均有身份核验闭环（修改手势内置三步安全流程与主密码找回入口）
- **自动锁定（前后台双覆盖）** — 支持「切后台立即锁定 / 1 分钟 / 5 分钟 / 15 分钟」，同时覆盖切后台超时与前台无操作超时，前台闲置自动静默锁定，不干扰系统熄屏
- **防截屏与后台隐私保护** — 默认开启，禁止截屏/录屏，上滑进入多任务或切应用瞬间触发原生系统级模糊/遮挡

### ☁️ WebDAV 零知识同步（与桌面端 100% 互通）
- **广泛兼容** — 支持 Nextcloud、坚果云、群晖/飞牛/威联通 NAS、Alist 等任意标准 HTTPS WebDAV 服务，内置通用图文配置指引与常用服务预设
- **事件驱动双向同步** — 启动、切回前台与修改凭证后自动防抖同步；离线或弱网下自动保留待同步变更，网络恢复后静默补传
- **条目级智能合并与冲突闭环** — 基于本地基线与 90 天删除墓碑自动合并多端不同条目修改；并发编辑同一条目自动保留旧密码历史并弹出可视化冲突选择页；云端更换主密码后可平滑解密同步
- **路径自动规范化** — 填写目录即可自动补全 `/vault.enc` 并实时预览，远端目录不存在时自动 `MKCOL` 创建

### 📦 多格式导入与加密备份
- **三步引导导入** — 支持锁匣加密备份（`.json`，含独立 2FA 令牌）、KeePass 数据库（`.kdbx`，支持 Keyfile 密钥文件解锁与完整模板/自定义字段保留）、浏览器/第三方密码（Chrome / Edge / Safari / Firefox / Bitwarden / 1Password / LastPass `.csv` & `.json`，支持 RFC 4180 多行备注、UTF-8 BOM 与中英文表头）
- **智能去重与策略选择** — 预览识别/新增/重复统计，支持「合并并跳过重复项 / 全部合并 / 完全覆盖」三种策略；全程本地离线解析，临时文件用后自动清理
- **加密导出** — 一键导出锁匣加密备份（`.json`，自动排除回收站并包含独立 2FA）或自定义密码的 KeePass `.kdbx` 数据库

### 🎨 原生体验与通用设置
- **外观模式** — 支持 `自动（跟随系统） / 浅色 / 深色` 三态，实时响应系统深浅色切换
- **多语言自适应** — 跟随系统语言自动切换中文 / 英文
- **双导航栏样式** — 支持「经典」与「悬浮毛玻璃」两种底部导航栏风格
- **透明合规与版本检查** — 内置隐私政策、安全说明、开源许可与反馈入口，支持启动静默检查与手动检查 GitHub Releases 新版本

---

## 🛠️ 技术栈

| 平台 / 模块 | 技术栈 | 说明 |
| --- | --- | --- |
| **共享核心** | `Rust` (`argon2`, `aes-gcm`, `keepass`, `reqwest`, `rustls`, `serde`) | 统一加密、KDBX4、TOTP 与 WebDAV 协议实现 |
| **HarmonyOS NEXT** | `ArkTS` / `ArkUI V2` / `N-API (C++)` / `HUKS` / `UserAuthKit` / `ScanKit` | 纯原生鸿蒙界面与系统级安全能力 |
| **Android** | `Kotlin` / `Jetpack Compose` / `Material 3` / `JNI (C++)` / `BiometricPrompt` / `ML Kit` | 纯原生 Android 界面与 Keystore 托管 |
| **iOS** | `Swift 5.9` / `SwiftUI` / `C-ABI Static Lib` / `LocalAuthentication` / `Keychain` / `AVFoundation` | 纯原生 iOS 界面与毛玻璃隐私保护 |

---

## 📁 项目结构

```text
SecureVault-Mobile/
├── .github/
│   ├── ISSUE_TEMPLATE/                # 问题反馈与功能建议模板
│   └── workflows/release.yml          # 三端统一构建与 Release 流水线
├── core/rust/                         # 共享 Rust 核心库 (securevault_core)
│   ├── src/lib.rs                     # 加密、KDBX4、TOTP、WebDAV 与 C-ABI 导出
│   ├── src/bip39_words.rs             # BIP39 2048 词库
│   └── include/                       # C 头文件（供 iOS / JNI / N-API 桥接）
├── apps/
│   ├── harmonyos/                     # HarmonyOS NEXT 原生工程 (com.novanjex.securevault)
│   │   ├── AppScope/                  # 应用包名、图标与多语言名称
│   │   └── entry/src/main/ets/        # ArkUI 页面、弹窗、Store、HUKS/生物识别/扫码服务
│   ├── android/                       # Android 原生工程 (com.novanjex.securevault)
│   │   └── app/src/main/java/         # Compose 页面、ViewModel、Keystore/Biometric 与 JNI 桥接
│   └── ios/                           # iOS 原生工程 (com.novanjex.securevault)
│       ├── project.yml                # XcodeGen 工程描述
│       └── Suoxia/                    # SwiftUI 视图、VaultStore、Keychain、双语资源
├── screenshots/                       # 应用界面预览图
├── README.md / README_EN.md
├── CHANGELOG.md / CHANGELOG_EN.md
├── CONTRIBUTING.md / SECURITY.md
└── LICENSE
```

> 🛠️ 如需从源码自行编译或参与贡献，请参阅 [开发与贡献指南](CONTRIBUTING.md)。

---

## 📝 版本历史

| 版本 | 日期 | 说明 |
| --- | --- | --- |
| `v1.1.1` | 2027-01-01 | KDBX4 64 MiB 强度与 Steam/非默认 TOTP 导出修复、iOS 非中文启动崩溃修复、三端独立盐 `gh3:` 手势与硬件生物绑定加固、WebDAV 异盐合并与基线一致性对齐、Android 10+ 后台剪贴板清理、鸿蒙生物 HUKS 回退与即时锁屏防护、异步手势解锁与 Rust CI |
| `v1.1.0` | 2026-12-25 | WebDAV 条目级智能合并、2FA 验证码批量导入（Google Authenticator / Aegis / 2FAS / Ente Auth）、KeePass Keyfile 导入、1Password/LastPass CSV 对齐、三端硬件级生物识别门控与 FFI/文件安全加固、双语官网与关于页统一 |
| `v1.0.3` | 2026-12-18 | 鸿蒙桌面与多任务图标升级为标准 `layered-image` 分层图标并校准比例、三端统一淡紫轻盈启动图标、优化 Release Notes 与 `SECURITY.md` 中英对称排版 |
| `v1.0.2` | 2026-12-17 | 三端版本号动态读取修复、启动静默检查更新与分级 `NEW` 提醒、精装版本对比更新卡片、鸿蒙锁屏弹窗自动清场、三端统一柔紫品牌启动图标、iOS 悬浮导航栏对齐 |
| `v1.0.1` | 2026-12-16 | 三端安全加固与体验修订版：零明文密钥落盘与硬件密钥封装、Rust 内存清零与原子写盘、鸿蒙 HUKS 快捷解锁修复、Android 正式签名发布与 JNI UTF-8 修复、iOS 全屏与弹窗自适应高度、三端密码弹窗键盘确认提交 |
| `v1.0.0` | 2026-12-03 | 首个三端原生正式版发布：完整保险箱、2FA 验证器、密码生成器、应用锁与前后台自动锁定、WebDAV 双向加密同步、JSON/KDBX/CSV 导入导出、自动/浅/深色主题与 GitHub 检查更新 |

---

## 💬 反馈与开源许可

- **问题反馈与建议**：[GitHub Issues](https://github.com/NovanJex/SecureVault-Mobile/issues) 或发送邮件至 `NovanJex@gmail.com`（反馈时请勿附带主密码或敏感凭证截图）
- **开源协议**：本项目基于 [MIT License](LICENSE) 开源，核心加解密与同步代码完全公开透明，欢迎审阅与贡献。
