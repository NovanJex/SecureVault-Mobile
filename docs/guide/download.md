---
title: 下载与安装（Android / 鸿蒙 / iOS）
description: 直接下载锁匣手机版最新安装包（Android 正式签名 APK、HarmonyOS NEXT HAP、iOS IPA），附各平台安装步骤与首次使用建议。
---

# 下载与安装

点击下方对应设备的卡片即可**直接下载 <code>{{ $mobileVersion }}</code> 最新正式版安装包**，所有安装包均由公开源码自动构建。

<div class="gd-cards">
  <div class="gd-card">
    <div class="gd-card-os">Android</div>
    <div class="gd-card-req">Android 8.0 及以上</div>
    <div class="gd-card-desc">正式签名安装包，兼容主流 64/32 位手机，下载后点击即可直接安装。</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_Android.apk`">下载 Android APK</a>
  </div>
  <div class="gd-card">
    <div class="gd-card-os">HarmonyOS NEXT</div>
    <div class="gd-card-req">HarmonyOS 5.0 及以上</div>
    <div class="gd-card-desc">纯血鸿蒙原生安装包，适配手机与平板，支持自签侧载或开发工具安装。</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_HarmonyOS_Unsigned.hap`">下载鸿蒙 HAP</a>
  </div>
  <div class="gd-card">
    <div class="gd-card-os">iOS</div>
    <div class="gd-card-req">iOS 15.0 及以上</div>
    <div class="gd-card-desc">适配 iPhone 与 iPad，支持 AltStore / SideStore 自签安装或 Xcode 运行。</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_iOS_Unsigned.ipa`">下载 iOS IPA</a>
  </div>
</div>

## 各平台安装说明

### Android 安装（最简单）
1. 点击上方 **下载 Android APK**，等待下载完成。
2. 在手机文件管理或浏览器下载记录中点击 `.apk` 文件，按系统提示允许「安装未知来源应用」即可完成安装。

::: warning Android v1.0.0 老用户升级提醒
`v1.0.0` 使用的是早期测试签名，`v1.0.1` 及之后版本均采用长期正式签名。如果你之前装过 `v1.0.0`，请先在应用内导出加密备份或完成网盘同步，卸载旧版后再安装新版；之后再升级都可以直接覆盖安装。
:::

### HarmonyOS NEXT 安装
由于公益开源项目暂未上架应用市场，目前提供未签名 `.hap` 安装包，有两种方式装到手机上：
- **方式一（自签侧载）**：使用鸿蒙个人开发者签名工具对下载的 `.hap` 签名后直接安装到真机。
- **方式二（开发工具编译）**：在电脑上用 DevEco Studio 打开仓库中的 `apps/harmonyos` 工程，连接手机后自动签名并运行。

### iOS 安装
目前提供未签名 `.ipa` 安装包，同样支持两种常见方式：
- **方式一（AltStore / SideStore）**：在 iPhone 上使用 AltStore 或 SideStore，直接导入下载好的 `.ipa` 文件即可自动签名安装。
- **方式二（Xcode 免费账号）**：在 Mac 上打开仓库中的 `apps/ios` 工程，用个人 Apple ID 签名并直接安装到自己的 iPhone / iPad。

## 首次打开建议

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">第 1 步</span>
    <div class="gd-step-title">设置好记的强主密码</div>
    <div class="gd-step-body">主密码用于加密整个保险箱，没有任何服务器保存它。建议设置一个自己牢记的强密码，并在安全处做一份纸质记录。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">第 2 步</span>
    <div class="gd-step-title">开启快捷解锁</div>
    <div class="gd-step-body">进入「首选项 → 应用锁」，开启面容、指纹或九宫格手势解锁，日常使用抬手就能秒开。</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">第 3 步</span>
    <div class="gd-step-title">按需备份或同步</div>
    <div class="gd-step-body">如果想在换手机时不丢数据，可以花 2 分钟按 <a href="/SecureVault-Mobile/guide/webdav">多端同步指南</a> 绑定自己的网盘，或定期导出加密备份。</div>
  </div>
</div>

::: info 历史版本与源码编译
如需查找过往历史版本，可前往 [GitHub Releases](https://github.com/NovanJex/SecureVault-Mobile/releases)。如果你是开发者、希望从源码自行编译，请参阅 [CONTRIBUTING.md](https://github.com/NovanJex/SecureVault-Mobile/blob/main/CONTRIBUTING.md)（统一应用包名：`com.novanjex.securevault`）。
:::
