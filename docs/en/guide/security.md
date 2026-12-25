---
title: Security & Privacy Architecture
description: "How SecureVault Mobile protects your passwords offline: AES-256-GCM & Argon2id encryption, hardware keystore custody, anti-screenshot blur, and open-source Rust core."
---

# Security & Privacy

SecureVault Mobile is built around one simple commitment: **your passwords belong only to you — neither the author nor your cloud storage provider can read them.**

- **No accounts**: Install and start using immediately with zero email, phone number, or telemetry collection.
- **No official servers**: Everything stays encrypted inside your device's private sandbox by default.
- **Open source**: All encryption and sync code is public and auditable.

## Everyday Privacy Protection

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">Quick Unlock</span>
    <div class="gd-step-title">Face, Fingerprint & Pattern</div>
    <div class="gd-step-body">Hardware-bound Face, Fingerprint, and Pattern unlock with master-password fallback; biometric keys invalidate automatically if enrolled biometrics change, with a persistent 5-attempt lockout.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Auto-Lock</span>
    <div class="gd-step-title">Background & Idle Lock</div>
    <div class="gd-step-body">Lock immediately on app switch or after 1 / 5 / 15 minutes of inactivity, quietly keeping your vault sealed.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Screen Privacy</span>
    <div class="gd-step-title">Anti-Screenshot & Blur</div>
    <div class="gd-step-body">Blocks screenshots by default and blurs your vault immediately when you open the app switcher in public.</div>
  </div>
</div>

## Two Questions Everyone Asks

### Can you reset my master password if I forget it?
**No.** Because SecureVault has no servers and no backdoors, nobody can decrypt your vault without your master password. Keep a written backup in a safe place.

### What if I lose or replace my phone?
- **If someone finds your phone**: Your vault stays encrypted inside the OS sandbox and cannot be opened without your unlock credentials.
- **When you get a new phone**: Install SecureVault, restore from your [WebDAV sync](/en/guide/webdav) or encrypted backup, and enter your master password to recover all logins and 2FA codes.

## Cryptographic & Technical Specifications

For security-minded readers reviewing the implementation:

| Layer | Technology / Algorithm | Details |
| --- | --- | --- |
| **Key Derivation** | Argon2id (64 MiB) / PBKDF2-SHA256 (100k) | Resistant to GPU/ASIC brute-force; compatible with desktop vaults |
| **Data Encryption** | AES-256-GCM | Fresh random 12-byte nonce per write with authenticated encryption |
| **Integrity Check** | SHA-256 | Automatic checksum verification on encrypted backup import |
| **Shared Crypto Core** | Rust `securevault_core` | Native N-API, JNI, and C-ABI bridges with `zeroize` & FFI buffer scrubbing and `0o600` atomic writes |
| **Hardware Custody** | HUKS / Android Keystore / iOS Keychain | Hardware-gated biometric wrapping (auto-invalidates when biometrics change); master password never stored in plaintext |
| **Pattern & Lockout** | `gh2:` (PBKDF2 + vault salt) | Persistent 5-attempt lockout surviving app restarts |
| **Screen Privacy** | OS Privacy Flag + Native Blur | HarmonyOS `setWindowPrivacyMode`, Android `FLAG_SECURE`, iOS `.ultraThinMaterial` |
| **Sync Transport** | HTTPS WebDAV (`rustls`) | Uploads only locally encrypted `vault.enc`; blocks non-localhost HTTP and credential-leaking redirects |

## License & Security Reporting

- Released under the [MIT License](https://github.com/NovanJex/SecureVault-Mobile/blob/main/LICENSE); core code lives in `core/rust/`.
- To report a vulnerability, see [SECURITY.md](https://github.com/NovanJex/SecureVault-Mobile/blob/main/SECURITY.md).
