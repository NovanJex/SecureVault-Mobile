# Changelog

All notable changes to **SecureVault Mobile** are documented in this file.

## v1.1.1 - 2027-01-01

> 🎉 **Happy New Year 2027!** Thank you to everyone who trusts and uses **SecureVault**. Wishing you a peaceful, healthy, and joyful year ahead—may SecureVault continue quietly safeguarding every secret and credential you care about.

### 🔒 Security Hardening
- **KDBX4 Export KDF Fix**: Fixed the Argon2id memory unit bug in `.kdbx` export from 64 KiB to the full **64 MiB**, with atomic `0o600` writes
- **Independent-Salt Pattern Hash (`gh3:`)**: Upgraded iOS and Android gesture hashes to independent random-salt `gh3:` (matching HarmonyOS, with seamless migration from `gh2:`) so changing the master password or adopting a remote-salt vault no longer breaks pattern unlock
- **Hardware-Bound Biometrics with Pattern Enabled**: Fixed iOS and Android downgrading hardware biometric key binding when both Biometrics and Pattern Lock are enabled
- **Memory & Clipboard Hardening**: Zeroized Rust FFI return buffers before freeing; switched export file writes to atomic `0o600`; fixed Android 10+ background 60s sensitive clipboard auto-clear being silently skipped

### 🐛 Sync & Cross-Platform Fixes
- **WebDAV Remote-Salt Merge & Baseline Consistency**: Fixed all three platforms silently overwriting unsynced local edits when syncing a remote vault with a rotated master password/salt (now runs smart merge after decrypting); cleared stale `vault.base.enc` after master password change across all three platforms; refreshed `updatedAt` on items moved by folder deletion across all three platforms; restored pruned folders when resolving merge conflicts; fell back to `PUT` `ETag`/`Last-Modified` headers when post-upload `HEAD` fails; fixed Nextcloud email-username directory URL normalization
- **KDBX Export 2FA Fix**: Fixed double-wrapping of Steam (`steam://`) and non-default (`SHA256` / 8-digit / 60s) `otpauth://` secrets during KDBX export
- **iOS**: Fixed launch crash on non-Chinese locales caused by duplicate keys in `AppI18n` and added missing English translations; added `sessionEpoch` guards to prevent in-flight WebDAV syncs from repopulating items after lock; prevented immediate auto-lock from triggering Face ID in the background; paused hidden floating-tab TOTP timers and serialized QR camera session start/stop
- **Android**: Fixed `changeMasterPassword` write ordering and background-thread state mutations; added `isBusy` guards for remote-salt and import decryption; removed biometric unlock delay race; offloaded gallery QR decoding off the main thread and completed missing English translations
- **HarmonyOS**: Fixed biometric HUKS unwrap availability checks, Face → Fingerprint fallback, and `BUSY` retries; prevented immediate auto-lock from aborting QR scan and system file pickers; added HUKS `abortSession` cleanup, tombstones for 30-day trash auto-purge, per-second TOTP caching on Detail view, and missing English translations
- **Performance & CI**: Switched pattern unlock across all three platforms to single off-main async PBKDF2 verification; added Rust Core CI on `main`/PRs and enforced `--locked` builds plus version/changelog checks in the release workflow

---

## v1.1.0 - 2026-12-25

### 🆕 New Features
- **WebDAV Entry-Level Smart Merge**: Upgraded sync to three-way/two-way entry-level merging with a local baseline (`vault.base.enc`) and 90-day deletion tombstones; edits to different items merge automatically across phone and desktop, while concurrent edits to the same item preserve previous passwords in history and prompt an interactive conflict resolver
- **Batch 2FA Import**: Added Google Authenticator migration QR (`otpauth-migration://`) scanning and batch file import for Aegis JSON, 2FAS (`.2fas` / `.json`), Ente Auth / FreeOTP+ (`.txt`), and generic JSON lists with selectable preview and automatic deduplication
- **KeePass Keyfile Support**: `.kdbx` import now supports password-only, password + keyfile, and keyfile-only unlocking with automatic temporary file cleanup
- **1Password / LastPass CSV Parity**: Added `OTPAuth` / `totp`, vault/group, favorite, and entry type parsing to match SecureVault Desktop
- **Bilingual Website & About Links**: Launched the bilingual official website and added unified Website & GitHub footer links in About across all three platforms

### 🔒 Security Hardening
- **Hardware-Bound Biometric Unlock**: Upgraded iOS Keychain (`.biometryCurrentSet`), Android Keystore (`BIOMETRIC_STRONG` + RSA-OAEP), and HarmonyOS HUKS to hardware-gated keys that automatically invalidate when enrolled biometrics change
- **FFI Memory & File Boundary Protection**: Zeroized sensitive argument buffers immediately after JNI / NAPI calls; enforced `0o600` permissions and `.tmp` cleanup on Rust atomic writes; upgraded KDBX exported card CVV and 2FA `otp` fields to protected values; added KDBX (64 MB) and keyfile (1 MB) size limits plus checked arithmetic in Protobuf parsing
- **Tighter Locking & Platform Hardening**: Raised KDBX export password minimum to 8 characters with confirmation; prevented bottom sheets from pausing idle auto-lock and cleared transient import previews on lock; disabled Android cloud/device data extraction and cleartext HTTP; scoped CI workflow permissions to least privilege

### ✨ Polish & Fixes
- **Unified About Footer & Security Guide**: Aligned About footer icons, typography, opacity, and bottom spacing across iOS, Android, and HarmonyOS (adding native `SymbolGlyph` icons on HarmonyOS), and updated in-app Security Info copy
- **Cleaner WebDAV UI & Fixes**: Removed the redundant desktop banner from the WebDAV sheet; fixed HarmonyOS post-merge upload failure dirty-flag/conflict rollback and an Android theme token reference error
- **Release-Gated Docs Deployment**: Updated the GitHub Pages workflow to deploy only after a GitHub Release is published

---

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
