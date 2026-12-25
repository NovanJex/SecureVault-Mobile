---
title: Download & Install (Android, HarmonyOS, iOS)
description: Direct download links for SecureVault Mobile latest release (signed Android APK, HarmonyOS NEXT HAP, iOS IPA) with step-by-step installation notes.
---

# Download & Install

Pick your device below to **download the latest <code>{{ $mobileVersion }}</code> release directly**. All packages are built automatically from public source.

<div class="gd-cards">
  <div class="gd-card">
    <div class="gd-card-os">Android</div>
    <div class="gd-card-req">Android 8.0 or later</div>
    <div class="gd-card-desc">Signed release APK supporting 64-bit & 32-bit devices. Tap to install directly.</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_Android.apk`">Download Android APK</a>
  </div>
  <div class="gd-card">
    <div class="gd-card-os">HarmonyOS NEXT</div>
    <div class="gd-card-req">HarmonyOS 5.0 or later</div>
    <div class="gd-card-desc">Native package for phones & tablets. Install via self-signing or DevEco Studio.</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_HarmonyOS_Unsigned.hap`">Download HAP</a>
  </div>
  <div class="gd-card">
    <div class="gd-card-os">iOS</div>
    <div class="gd-card-req">iOS 15.0 or later</div>
    <div class="gd-card-desc">Built for iPhone & iPad. Sideload with AltStore / SideStore or build via Xcode.</div>
    <a class="gd-card-btn" :href="`https://github.com/NovanJex/SecureVault-Mobile/releases/download/${$mobileVersion}/SecureVault_${$mobileVersion}_iOS_Unsigned.ipa`">Download iOS IPA</a>
  </div>
</div>

## Platform Installation Notes

### Android (Direct Install)
1. Tap **Download Android APK** above.
2. Open the downloaded `.apk` file and allow installing apps from your browser when prompted.

::: warning Upgrading from Android v1.0.0
`v1.0.0` used an early test signature while `v1.0.1+` uses a permanent release signature. Please back up your vault or sync via WebDAV, uninstall `v1.0.0`, and install the latest version (future updates install in-place).
:::

### HarmonyOS NEXT
- **Self-Signed Sideload**: Sign the downloaded `.hap` with your personal HarmonyOS developer certificate and install it to your device.
- **DevEco Studio**: Open `apps/harmonyos` from the source repository and run directly on your device.

### iOS
- **AltStore / SideStore**: Import the downloaded `.ipa` directly in AltStore or SideStore on your iPhone.
- **Xcode (Free Apple ID)**: Open `apps/ios` on a Mac, sign with your personal Apple ID, and run on your iPhone or iPad.

## First-Time Setup Checklist

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">Step 1</span>
    <div class="gd-step-title">Choose a strong master password</div>
    <div class="gd-step-body">Your master password encrypts the entire vault and is never sent anywhere. Keep a safe offline paper copy.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Step 2</span>
    <div class="gd-step-title">Enable quick unlock</div>
    <div class="gd-step-body">Open Preferences → App Lock to turn on Face, Fingerprint, or Pattern unlock for effortless daily access.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Step 3</span>
    <div class="gd-step-title">Set up backup or sync</div>
    <div class="gd-step-body">Follow the <a href="/SecureVault-Mobile/en/guide/webdav">Sync Guide</a> to connect your own WebDAV cloud or export an encrypted backup.</div>
  </div>
</div>

::: info Older Releases & Source Builds
Browse [GitHub Releases](https://github.com/NovanJex/SecureVault-Mobile/releases) for past versions. For building from source, see [CONTRIBUTING.md](https://github.com/NovanJex/SecureVault-Mobile/blob/main/CONTRIBUTING.md) (Bundle ID: `com.novanjex.securevault`).
:::
