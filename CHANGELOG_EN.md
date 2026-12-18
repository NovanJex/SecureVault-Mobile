# Changelog

All notable changes to **SecureVault Mobile** are documented in this file.

## v1.0.3 - 2026-12-18

### 🐛 Fixes
- **HarmonyOS Launcher & Recents Icon Sizing**: Replaced the flat single-layer PNG with a standard HarmonyOS NEXT `layered-image` (background + foreground layers) and calibrated shield proportions so the app icon matches native app sizes on the home screen and task switcher

### ✨ Visual & Documentation Polish
- **Unified Light Lavender-White App Icons**: Refined HarmonyOS, Android, and iOS launcher icons (and HarmonyOS splash icon) to a lighter lavender-white background with an indigo-violet shield for a cleaner look on light home screens
- **Bilingual Release Notes & Security Policy Layout**: Aligned GitHub Release Notes and `SECURITY.md` into clean, symmetric Chinese and English sections

---

## v1.0.2 - 2026-12-17

### 🐛 Fixes
- **Dynamic App Version Reading**: Fixed hardcoded `v1.0.0` display and false update prompts across HarmonyOS, Android, and iOS by reading the installed package version dynamically at runtime
- **HarmonyOS Lock-Screen Dialog Cleanup**: Fixed update and confirmation dialogs lingering over the unlock screen after auto-lock; all modal dialogs now dismiss automatically on lock

### ✨ Polish & Visual Updates
- **Silent Update Checks & Subtle Badges**: Added 24-hour throttled background update checks with local caching across all three platforms, featuring a minimal tab red dot, soft-red `NEW` micro-badges, and a refined version comparison card dialog; updated bilingual privacy policies to disclose version checks transparently
- **Unified Mobile Indigo-Violet App Icon**: Updated HarmonyOS, Android, and iOS launcher icons (and HarmonyOS splash icon) to the indigo-violet shield-lock gradient to match the in-app brand and distinguish mobile from desktop
- **iOS Floating Navigation Bar**: Aligned the iOS floating navigation bar styling with HarmonyOS and Android

---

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
