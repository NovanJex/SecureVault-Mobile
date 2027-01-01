<p align="center">
  <img src="screenshots/hero-en.png" alt="SecureVault Mobile — 100% Native Cross-Platform Zero-Knowledge Password Manager" width="100%" />
</p>

<h1 align="center">SecureVault Mobile (锁匣)</h1>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.1.1-4F46E5.svg" alt="version" />
  <img src="https://img.shields.io/badge/HarmonyOS%20NEXT-ArkUI-0A59F7" alt="HarmonyOS NEXT" />
  <img src="https://img.shields.io/badge/Android-Jetpack%20Compose-3DDC84?logo=android&logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/iOS-SwiftUI-000000?logo=apple" alt="iOS" />
  <img src="https://img.shields.io/badge/Core-Rust%20🦀-orange?logo=rust" alt="Rust" />
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license" />
</p>

<p align="center">
  <b>Zero-Knowledge · Offline-First · 100% Native Cross-Platform Mobile Password Manager</b>
</p>

<p align="center">
  Built with <b>HarmonyOS ArkUI, Android Jetpack Compose, and iOS SwiftUI</b> on top of a shared <b>Rust core</b>:<br />
  <b>AES-256-GCM</b> encryption, <b>Argon2id / PBKDF2</b>, <b>KeePass (.kdbx)</b> interoperability, <b>TOTP 2FA</b>, and zero-knowledge <b>WebDAV</b> sync.<br />
  100% offline by default and fully compatible with SecureVault Desktop.
</p>

<p align="center">
  🌐 <a href="https://novanjex.github.io/SecureVault-Mobile/en/">Official Website</a> · 📖 <a href="README.md">中文文档</a> · 📋 <a href="CHANGELOG_EN.md">Changelog</a> · 🤝 <a href="CONTRIBUTING.md">Contributing</a> · 🖥️ <a href="https://github.com/NovanJex/SecureVault">Desktop Repo</a>
</p>

---

## 📱 Screenshots

<p align="center">
  <img src="screenshots/showcase-en.png" alt="SecureVault Mobile Screenshots: Offline Vault, Authenticator, Generator, and Preferences" width="100%" />
</p>

---

## 📥 Download & Install

Get the latest release from [GitHub Releases](https://github.com/NovanJex/SecureVault-Mobile/releases):

| Platform | Requirements | Release Artifact | Notes |
| --- | --- | --- | --- |
| **HarmonyOS NEXT** | HarmonyOS 5.0+ (API 12+) | `SecureVault_vX.X.X_HarmonyOS_Unsigned.hap` | Self-signed sideload or build with DevEco Studio (phone & tablet) |
| **Android** | Android 8.0+ (API 26+) | `SecureVault_vX.X.X_Android.apk` | Supports `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| **iOS** | iOS 15.0+ (iPhone & iPad) | `SecureVault_vX.X.X_iOS_Unsigned.ipa` | Sideloadable (AltStore / SideStore) or build via Xcode |

> 📦 **Unified Bundle / Application ID**: `com.novanjex.securevault` (`SecureVault` / `锁匣`)

---

## 🔄 Syncing with Desktop

SecureVault Mobile is **100% format-compatible** with SecureVault Desktop (Windows / macOS / Linux · [Download](https://github.com/NovanJex/SecureVault/releases)):

1. **Two-Way WebDAV Sync (Recommended)**: Configure the **same HTTPS WebDAV URL** (Nextcloud, NAS, Jianguoyun, etc.) and **same master password** on both desktop and mobile for automatic zero-knowledge sync (`vault.enc`).
2. **Offline File Transfer**: Export an encrypted **SecureVault Backup (`.json`)** (including items, folders & standalone 2FA) or **KeePass (`.kdbx`)** on one device and import it directly on the other.

---

## 🔒 Security Architecture

| Layer | Technology / Algorithm | Details |
| --- | --- | --- |
| Key Derivation | **Argon2id** (64 MiB) / **PBKDF2-SHA256** (100k) | Resistant to GPU/ASIC brute-force; desktop-compatible |
| Encryption | **AES-256-GCM** | Random 12-byte nonces, authenticated encryption |
| Integrity | **SHA-256** | Automatic checksum verification on encrypted backup import |
| Shared Core | **Rust `securevault_core`** | Native HarmonyOS N-API, Android JNI, and iOS C-ABI bridges |
| Hardware Custody | **HUKS / Android Keystore / iOS Keychain** | Protects quick-unlock keys; master password never stored in plaintext |
| Screen Privacy | **OS Privacy Flag + Native Blur** | HarmonyOS `setWindowPrivacyMode` + `foregroundBlurStyle`, Android `FLAG_SECURE`, iOS `.ultraThinMaterial` |
| Sync Transport | **HTTPS WebDAV (`rustls`)** | Uploads only locally encrypted `vault.enc`; zero-knowledge to storage providers |
| Privacy | **Offline-First** | No accounts, no official servers, no ads or telemetry |

---

## ✨ Features

- **🔐 Vault Management**: Login, Bank Card, Secure Note, and Identity templates; custom folders, favorites, expiry reminders, 5-entry password history with one-tap restore, custom fields, and Trash.
- **🛡️ 2FA Authenticator**: Built-in RFC 6238 TOTP generator with QR scanning (`otpauth://` & Google Authenticator `otpauth-migration://`), batch file import (Aegis / 2FAS / Ente Auth / FreeOTP+), and standalone 2FA entries (30s live countdown & one-tap copy).
- **🎲 Password Generator**: Random strong passwords (with ambiguous-character exclusion) and BIP39 2048-word passphrases with real-time entropy strength meter.
- **🔑 App Lock & Auto-Lock**: Face, Fingerprint, and Pattern lock (with 3-step modify flow), plus background timeout & foreground idle quiet auto-lock.
- **☁️ Zero-Knowledge WebDAV Sync**: Compatible with Nextcloud, Jianguoyun, NAS, Alist, etc.; silent offline retry, entry-level smart merge with 90-day deletion tombstones & conflict resolver, and automatic re-encryption on remote master password adoption.
- **📦 Multi-Format Import & Encrypted Export**: Encrypted JSON (with standalone 2FA), KeePass `.kdbx` (with optional keyfile unlock), and browser / Bitwarden / 1Password / LastPass `.csv` & `.json` (RFC 4180 multi-line & UTF-8 BOM support), with smart deduplication and automatic temp-file cleanup.
- **🎨 Native Polish**: Follows OS locale (English / Chinese), `Auto (System) / Light / Dark` appearance, classic & floating navigation bar styles, and silent & manual GitHub Releases update checking.

---

## 🛠️ Tech Stack & Structure

```text
SecureVault-Mobile/
├── .github/                 # CI/Release workflow & Issue templates
├── core/rust/               # Shared Rust core (securevault_core)
├── apps/
│   ├── harmonyos/           # HarmonyOS NEXT (ArkTS / ArkUI V2 + N-API)
│   ├── android/             # Android (Kotlin / Jetpack Compose + JNI)
│   └── ios/                 # iOS (Swift / SwiftUI + XcodeGen)
├── screenshots/             # App screenshots
├── README.md / README_EN.md
├── CHANGELOG.md / CHANGELOG_EN.md
├── CONTRIBUTING.md / SECURITY.md
└── LICENSE
```

> 🛠️ Looking to build from source or contribute? See [CONTRIBUTING.md](CONTRIBUTING.md).

---

## 📝 Release History

| Version | Date | Highlights |
| --- | --- | --- |
| `v1.1.1` | 2027-01-01 | KDBX4 64 MiB KDF & Steam/non-default TOTP export fixes, iOS non-Chinese launch crash fix, `gh3:` independent-salt gesture & hardware biometric hardening, WebDAV remote-salt merge & baseline alignment, Android 10+ background clipboard clear, HarmonyOS bio HUKS fallback & immediate-lock guards, async gesture unlock & Rust CI |
| `v1.1.0` | 2026-12-25 | WebDAV entry-level smart merge, batch 2FA import (Google Authenticator / Aegis / 2FAS / Ente Auth), KeePass keyfile support, 1Password/LastPass CSV parity, hardware-bound biometric unlock & FFI/file security hardening, bilingual official website & unified About UI |
| `v1.0.3` | 2026-12-18 | HarmonyOS standard `layered-image` launcher icon fix & shield ratio calibration, unified light lavender-white app icons across all three platforms, and symmetric bilingual Release Notes & `SECURITY.md` layout |
| `v1.0.2` | 2026-12-17 | Dynamic runtime version reading across all three platforms, 24h silent update checks with subtle `NEW` badges and comparison dialog, HarmonyOS lock-screen dialog cleanup, unified mobile brand icon, and iOS floating nav bar alignment |
| `v1.0.1` | 2026-12-16 | Cross-platform security hardening: zero plaintext key persistence with Keystore/HUKS hardware wrapping, Rust memory zeroizing & atomic writes, HarmonyOS HUKS quick-unlock fix, signed Android Release APK & JNI UTF-8 fix, iOS full-screen & adaptive sheets, and keyboard submit across password dialogs |
| `v1.0.0` | 2026-12-03 | Initial native three-platform release: Vault, 2FA Authenticator, Password Generator, App Lock & auto-lock, bidirectional WebDAV sync, JSON/KDBX/CSV import & export, Auto/Light/Dark themes, and GitHub update check |

---

## 💬 Feedback & License

- **Issues & Feedback**: [GitHub Issues](https://github.com/NovanJex/SecureVault-Mobile/issues) or `NovanJex@gmail.com` (never include passwords or sensitive screenshots)
- **License**: Released under the [MIT License](LICENSE).
