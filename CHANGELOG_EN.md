# Changelog

All notable changes to **SecureVault Mobile** are documented in this file.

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
