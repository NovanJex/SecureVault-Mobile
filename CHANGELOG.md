# Changelog

All notable changes to **SecureVault Mobile (锁匣)** are documented in this file.

## [1.0.0] - 2026-12-03

### Added
- **Shared Rust Core (`core/rust` · `securevault_core`)**:
  - Argon2id / PBKDF2-SHA256 key derivation and AES-256-GCM authenticated encryption, 100% format-compatible with SecureVault Desktop.
  - RFC 6238 TOTP generation & `otpauth://` URI parsing.
  - KeePass KDBX4 import/export preserving card/identity/note types, custom fields, and 2FA secrets.
  - HTTPS WebDAV sync client (`reqwest` + `rustls`, 15s connect timeout / 45s read timeout, auto `MKCOL` parent directory creation).
- **Native Three-Platform Apps (`com.novanjex.securevault`)**:
  - **HarmonyOS NEXT** (`apps/harmonyos` · ArkTS / ArkUI + N-API): full 4-tab native experience, HUKS key wrapping, `setWindowPrivacyMode` + `windowStageEvent` native `foregroundBlurStyle` privacy blur, classic & floating bottom bar styles, tuned linear-motor haptics.
  - **Android** (`apps/android` · Kotlin / Jetpack Compose + JNI): Material 3 native UI, `BiometricPrompt` + Keystore custody, `FLAG_SECURE`, SAF import/export.
  - **iOS** (`apps/ios` · Swift / SwiftUI + C-ABI): Face ID / Touch ID + Keychain custody, `.ultraThinMaterial` background privacy shield, bilingual `InfoPlist.strings`.
- **Security, Sync & Backup**:
  - App Lock with Face, Fingerprint, and Pattern lock (3-step gesture modification with master-password fallback) and unified close feedback.
  - Auto-Lock supporting both background timeout and foreground idle timeout, with quiet lock (no auto-biometric loop).
  - WebDAV bidirectional sync with silent auto-sync offline tolerance, snapshot reset on URL change, unsaved-change guard, and friendly error localization.
  - Encrypted JSON (with standalone 2FA), KDBX4, and RFC 4180 CSV / Bitwarden JSON import & export with deduplication, trash exclusion, and automatic temporary file cleanup.
  - Appearance `Auto (System) / Light / Dark` with real-time OS dark-mode tracking, and manual GitHub Releases update checking.
- **CI/CD**:
  - Dedicated GitHub Actions workflows for Rust core (`ci-rust-core.yml`), Android (`ci-android.yml`), iOS (`ci-ios.yml`), HarmonyOS (`ci-harmonyos.yml`), and automated releases (`release.yml`).
