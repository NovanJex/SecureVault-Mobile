# Changelog

All notable changes to **SecureVault Mobile** are documented in this file.

## v1.0.1 - 2026-12-16

### 🔒 Security
- **No Plaintext Key Persistence**: Removed plaintext key caching in local metadata on Android & HarmonyOS with automatic migration to Android Keystore / HUKS hardware wrapping; switched vault and metadata writes to atomic fsync+rename
- **Rust Core Hardening**: Added `zeroize` memory scrubbing for sensitive keys/plaintext, stricter salt/ciphertext validation, WebDAV non-localhost HTTP & redirect blocking, and 64 MiB download/export caps
- **App Lock & Pattern Hardening**: Upgraded pattern hashing to `gh2:` (PBKDF2 with vault salt, seamless migration from `gh1:`) with persistent 5-attempt lockout; immediate background lock when configured and idle-timer pause during modal editing

### 🐛 Fixes & Polish
- **Cross-Platform**: Wired keyboard Done/Submit actions across 7 password confirmation dialogs; unified unlock button loading label to "Unlocking..."
- **HarmonyOS NEXT**: Fixed HUKS key creation check (`hasKeyItem`) so fingerprint/face/pattern quick unlock works reliably; added address and custom fields to search; stabilized list `ForEach` keys
- **iOS**: Restored `Info.plist` launch screen to fix letterboxing and cleared all 21 compiler warnings; upgraded modal sheets to adaptive content height; improved QR scanner dismiss and detail view interactions
- **Android**: Switched release builds to signed Release APK; migrated JNI bridge to standard UTF-8 to fix Emoji corruption; prioritized `BIOMETRIC_STRONG` with automatic fallback on 2D-face-only devices

> ⚠️ **Android Upgrade Note**: `v1.0.0` used a debug signature while `v1.0.1+` uses a permanent release signature. Please back up your vault or sync via WebDAV, uninstall `v1.0.0`, and install `v1.0.1` (future upgrades will install in-place).

---

## v1.0.0 - 2026-12-03

### 🆕 New

**Native Three-Platform Apps (HarmonyOS NEXT / Android / iOS)**
- Powered by a shared Rust cryptographic core (Argon2id / PBKDF2-SHA256 + AES-256-GCM), offline-first, zero-knowledge, and 100% compatible with SecureVault Desktop
- Four native tabs: Vault, Authenticator (2FA), Password Generator, and Preferences
- Unified package identifier `com.novanjex.securevault` with automatic Chinese / English localization

**Security & Privacy**
- App Lock with Face, Fingerprint, and Pattern lock (3-step pattern change with master-password fallback)
- Foreground idle & background timeout auto-lock with quiet locking
- Screenshot blocking and native background blur privacy shield

**WebDAV Sync & Multi-Format Backup**
- Bidirectional HTTPS WebDAV sync (Jianguoyun / Nextcloud / NAS) with silent auto-sync
- Encrypted JSON (including standalone 2FA) & KeePass (`.kdbx`) import/export, plus CSV / Bitwarden JSON import with deduplication

**General**
- Appearance mode with Auto (System) / Light / Dark live tracking
- Classic & floating navigation bar styles, manual GitHub Releases update check, and About page

---
