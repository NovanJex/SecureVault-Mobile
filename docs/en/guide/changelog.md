---
title: Changelog
description: Release history of SecureVault Mobile across HarmonyOS NEXT, Android, and iOS, covering security hardening, UI updates, and bug fixes.
---

# Changelog

All notable changes to **SecureVault Mobile** are recorded here.

## v1.0.3 · 2026-12-18

### Fixes & Visual Polish
- **HarmonyOS Icon Sizing Fix**: Upgraded from a single-layer PNG to a standard HarmonyOS NEXT layered icon so the launcher and recents icon matches native system sizing.
- **Unified Light Lavender App Icons**: Refined HarmonyOS, Android, and iOS launcher icons to a lighter lavender-white backdrop with an indigo-violet shield for cleaner appearance on light home screens.
- **Release Notes & Security Docs**: Aligned bilingual Release Notes and `SECURITY.md` layout.

## v1.0.2 · 2026-12-17

### New & Polish
- **Quiet Update Checks**: Added daily throttled background update checks with a subtle red dot on Preferences and a clean version comparison card in About, with updated privacy disclosures.
- **Unified Mobile Icon Palette**: Refreshed all three mobile app icons with the indigo-violet shield to match the in-app visual identity and distinguish mobile from desktop.
- **iOS Floating Navigation Bar**: Aligned the iOS floating navigation bar styling with HarmonyOS and Android.

### Fixes
- **Dynamic App Version Reading**: Fixed hardcoded `v1.0.0` version display across all three platforms by reading the installed package version dynamically.
- **HarmonyOS Lock-Screen Dialog Cleanup**: Automatically dismisses open modals and confirmation dialogs when auto-lock engages.

## v1.0.1 · 2026-12-16

### Security Hardening
- **Hardware-Wrapped Quick Unlock**: Removed plaintext key caching on Android & HarmonyOS with automatic migration to Keystore / HUKS hardware wrapping, plus atomic vault writes.
- **Rust Core Hardening**: Added `zeroize` memory scrubbing, stricter validation, HTTPS-only WebDAV checks, and 64 MiB download/export caps.
- **App Lock & Pattern Hardening**: Upgraded pattern hashing with persistent 5-attempt lockout surviving restarts and immediate background locking.

### Fixes & Polish
- **Cross-Platform**: Wired keyboard Submit actions across password confirmation dialogs and unified unlocking states.
- **HarmonyOS NEXT**: Fixed initial HUKS key generation for quick unlock and expanded search to URLs and custom fields.
- **iOS**: Fixed launch-screen letterboxing, cleared compiler warnings, and upgraded sheets to adaptive content height.
- **Android**: Switched to permanently signed Release APKs, fixed Emoji UTF-8 handling, and improved biometric fallback compatibility.

::: warning Android v1.0.0 Upgrade Note
`v1.0.0` used a test signature while `v1.0.1+` uses a permanent release signature. Back up or sync your vault, uninstall `v1.0.0`, and install the latest version.
:::

## v1.0.0 · 2026-12-03

### Initial Native Release
- **Three Native Apps (HarmonyOS NEXT / Android / iOS)**: Shared local encryption core, offline-first, and 100% compatible with SecureVault Desktop.
- **Complete Daily Toolset**: Offline Vault (Logins, Bank Cards, Secure Notes, Identities), built-in 2FA Authenticator, Password & Passphrase Generator, App Lock, and screen privacy shield.
- **Sync & Portability**: Bidirectional HTTPS WebDAV sync plus encrypted JSON, KeePass (`.kdbx`), browser CSV, and Bitwarden JSON import/export.
