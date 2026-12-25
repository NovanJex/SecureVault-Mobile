---
title: 安全与隐私保护原理
description: 了解锁匣如何保护你的密码：无需账号、本地 AES-256-GCM 与 Argon2id 加密、系统硬件安全区托管密钥、防截屏与切后台自动模糊，以及全部 Rust 核心开源审计说明。
---

# 安全与隐私

锁匣从第一天起就坚持一条简单底线：**你的密码只属于你自己，连开发者和网盘服务商都看不到。**

- **不注册账号**：下载安装后直接就能用，不收集手机号、邮箱或设备识别码。
- **没有官方服务器**：所有密码默认 100% 加密保存在你手机的本地私有空间里，没有任何广告和统计埋点。
- **开源透明**：全部加解密与同步代码公开可查，不留后门。

## 日常使用中的隐私保护

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">解锁保护</span>
    <div class="gd-step-title">面容 / 指纹 / 手势</div>
    <div class="gd-step-body">支持系统面容、指纹与九宫格手势快捷解锁，并保留主密码兜底；生物识别凭据与硬件安全模块绑定，若设备指纹或面容变更将自动失效并需重新验证主密码，连续输错 5 次自动锁定。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">离开即锁</span>
    <div class="gd-step-title">自动上锁机制</div>
    <div class="gd-step-body">支持设置「切后台立即锁定 / 1 分钟 / 5 分钟 / 15 分钟」。无论是切去别的应用，还是屏幕亮着长时间没操作，都会自动静默上锁。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">公共防窥</span>
    <div class="gd-step-title">防截屏与切后台模糊</div>
    <div class="gd-step-body">默认禁止截屏与录屏；在地铁或办公室查完密码一滑切出应用，画面会瞬间触发系统级模糊遮挡，防止旁人窥屏。</div>
  </div>
</div>

## 大家最关心的两个问题

### 如果忘记主密码，能找回吗？
**不能。** 正因为锁匣没有官方服务器、也不保存任何用户的密码或密钥，一旦忘记主密码，连开发者也无法帮你解密。建议设置一个自己牢记的强密码，并在家里的安全位置手写备份一份。

### 如果手机丢了或换了新手机，密码会丢吗？
- **别人拿走你的手机**：打不开锁匣，数据以高强度密文存放在系统私有沙盒中，没有你的生物识别或主密码无法读取。
- **你自己换新手机**：只要之前开启了 [多端同步](/guide/webdav)（如坚果云或 NAS）或导出过加密备份文件，在新手机上安装锁匣并输入主密码，即可完整恢复所有账号密码和两步验证码。

## 给关注技术细节用户的加密规格

如果你熟悉密码学、想确认锁匣底层的加密与工程实现，以下是三端统一采用的安全方案：

| 安全层级 | 采用技术 / 算法 | 保护说明 |
| --- | --- | --- |
| **密钥派生** | Argon2id (64 MiB) / PBKDF2-SHA256 (10 万次) | 有效抵抗 GPU/ASIC 暴力破解，同时兼容桌面端历史密文 |
| **数据加密** | AES-256-GCM | 每次写入生成全新 12-byte 随机 Nonce，认证加密防篡改 |
| **完整性校验** | SHA-256 | 导入加密备份文件时自动校验摘要，防损坏与篡改 |
| **共享加密核心** | Rust `securevault_core` | 三端共用同一套 Rust 核心；启用 `zeroize` 内存清零、JNI/NAPI 参数缓冲区清零与 `0o600` 原子写盘 |
| **硬件密钥托管** | HUKS / Android Keystore / iOS Keychain | 快捷解锁密钥由系统硬件安全区门控绑定（指纹/面容变更自动失效），主密码永不落盘明文 |
| **手势与防爆破** | `gh2:` (PBKDF2 + 保险箱盐值) | 连续 5 次错误锁定次数持久化，防止重启应用绕过 |
| **防窥与防截屏** | 系统隐私窗口 + 原生后台模糊 | 鸿蒙 `setWindowPrivacyMode`、Android `FLAG_SECURE`、iOS `.ultraThinMaterial` |
| **同步传输** | HTTPS WebDAV (`rustls`) | 仅上传本地加密密文 `vault.enc`，禁止非本机明文 HTTP 与跨站重定向 |

## 开源许可与漏洞反馈

- 本项目基于 [MIT License](https://github.com/NovanJex/SecureVault-Mobile/blob/main/LICENSE) 完全开源，核心代码位于仓库的 `core/rust/` 目录，欢迎审阅。
- 若发现任何安全隐患，请参阅 [SECURITY.md](https://github.com/NovanJex/SecureVault-Mobile/blob/main/SECURITY.md) 与我们联系。
