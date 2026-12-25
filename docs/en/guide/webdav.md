---
title: Multi-Device Sync & Migration (WebDAV / KeePass)
description: Sync SecureVault Mobile privately across phones and desktop via HTTPS WebDAV with entry-level smart merge, or import from KeePass (.kdbx + keyfile), 2FA authenticators, browsers, Bitwarden, 1Password, and LastPass.
---

# Multi-Device Sync & Migration

SecureVault has no official cloud servers — your passwords stay on your phone by default. When you want to sync across **multiple phones** or between **mobile and desktop**, choose either option below.

## Option 1: Private WebDAV Sync (Recommended)

Enter the **same HTTPS WebDAV URL** and **same master password** on each device for automatic two-way encrypted sync.

::: tip Can my cloud storage provider read my passwords?
**No.** Everything is encrypted locally into a single ciphertext file (`vault.enc`) before upload. Without your master password, your storage provider cannot read anything inside.
:::

### Quick Setup in 3 Steps

<div class="gd-steps">
  <div class="gd-step">
    <span class="gd-step-num">Step 1</span>
    <div class="gd-step-title">Prepare an HTTPS WebDAV URL</div>
    <div class="gd-step-body">Use Nextcloud, ownCloud, your home NAS (Synology / fnOS / QNAP / Alist), or Jianguoyun with an app-specific password.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Step 2</span>
    <div class="gd-step-title">Connect in SecureVault</div>
    <div class="gd-step-body">Open Preferences → Cloud Sync, paste your folder URL (for example):<code>https://your-nas/dav/SecureVault</code>Then enter your WebDAV username and password.</div>
  </div>
  <div class="gd-step">
    <span class="gd-step-num">Step 3</span>
    <div class="gd-step-title">Test & Sync</div>
    <div class="gd-step-body">Run the connection test and save. Missing remote folders are created automatically; repeat on your desktop or second phone with the same master password.</div>
  </div>
</div>

### Everyday Sync Behavior
- **Edit offline freely**: Changes made without signal queue quietly and upload once you reconnect.
- **Entry-level smart merge**: Edits to different items across phone and desktop merge automatically; if the same item is edited concurrently offline, previous passwords are preserved in history and an interactive conflict resolver lets you pick which version to keep.
- **Encrypted transport only**: Sync requires HTTPS so credentials are never exposed in plaintext over the network.

## Option 2: Offline Backups & Importing from Other Apps

| Format | Best For | Details |
| --- | --- | --- |
| **SecureVault Encrypted Backup (`.json`)** | Device transfer & offline backup | Preserves logins, cards, custom fields, folders, and standalone 2FA tokens (excluding Trash) |
| **KeePass Database (`.kdbx`)** | Interoperability & portability | Full two-way import and export; import supports password-only, password + keyfile, and keyfile-only unlocking |
| **Browsers / Password Managers (`.csv` / `.json`)** | Moving from Chrome, Safari, Edge, Firefox, Bitwarden, 1Password, or LastPass | Previews new and duplicate entries before import; lets you skip duplicates, merge, or replace |
| **Batch 2FA Authenticators** | Migrating 2FA codes in bulk | Scan Google Authenticator migration QR codes (`otpauth-migration://`) or import Aegis JSON, 2FAS (`.2fas` / `.json`), and Ente Auth / FreeOTP+ (`.txt`) with selectable preview and deduplication |

::: info 100% Local Parsing
All import and export parsing happens offline on your device, and temporary files are cleaned up automatically when finished.
:::
