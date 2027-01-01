//! SecureVault Mobile Rust Core (`securevault_core`)
//! 100% compatible with SecureVault Desktop v1.8.0 encryption, KDBX4, TOTP, and WebDAV protocols.
//! Exposes both native Rust functions and a C-ABI JSON FFI (`sv_invoke` / `sv_free_string`)
//! for Flutter (`dart:ffi` across Android, iOS, and HarmonyOS NEXT API 26).

mod bip39_words;
pub mod merge;
pub mod totp_import;

use aes_gcm::{
    aead::{Aead, KeyInit},
    Aes256Gcm, Nonce,
};
use argon2::{Algorithm::Argon2id, Argon2, Params, Version};
use base64::{engine::general_purpose::STANDARD as BASE64, Engine};
use pbkdf2::pbkdf2_hmac;
use rand::{seq::SliceRandom, Rng, RngCore};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use zeroize::{Zeroize, Zeroizing};
use std::ffi::{CStr, CString};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

// ============================================================
// 1. 核心密码学：Argon2id / PBKDF2-SHA256 + AES-256-GCM
// ============================================================

pub fn derive_master_key(password: &str, salt_b64: &str, kdf: Option<&str>) -> Result<String, String> {
    let salt = BASE64
        .decode(salt_b64)
        .map_err(|e| format!("ERR_SALT_B64: {}", e))?;
    if salt.len() < 16 {
        return Err("ERR_SALT_SHORT: salt must be at least 16 bytes".into());
    }

    let mut key = Zeroizing::new([0u8; 32]);

    match kdf {
        Some("pbkdf2") => {
            pbkdf2_hmac::<Sha256>(password.as_bytes(), &salt, 100_000, &mut *key);
        }
        _ => {
            let params = Params::new(65_536, 4, 4, Some(Params::DEFAULT_OUTPUT_LEN))
                .map_err(|e| format!("ERR_KDF: {}", e))?;
            let argon2 = Argon2::new(Argon2id, Version::V0x13, params);
            argon2
                .hash_password_into(password.as_bytes(), &salt, &mut *key)
                .map_err(|e| format!("ERR_KDF: {}", e))?;
        }
    }

    Ok(BASE64.encode(*key))
}

pub fn encrypt_vault(plaintext: &str, key_b64: &str) -> Result<String, String> {
    let key_bytes = Zeroizing::new(
        BASE64
            .decode(key_b64)
            .map_err(|e| format!("ERR_KEY_DECODE: {}", e))?,
    );

    if key_bytes.len() != 32 {
        return Err("ERR_KEY_SIZE: must be 32 bytes (256-bit)".into());
    }

    let key = aes_gcm::Key::<Aes256Gcm>::from_slice(&key_bytes);
    let cipher = Aes256Gcm::new(key);

    let mut nonce_bytes = [0u8; 12];
    rand::thread_rng().fill_bytes(&mut nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes);

    let ciphertext = cipher
        .encrypt(nonce, plaintext.as_bytes())
        .map_err(|e| format!("ERR_ENCRYPT: {}", e))?;

    let mut packed = Vec::with_capacity(12 + ciphertext.len());
    packed.extend_from_slice(&nonce_bytes);
    packed.extend_from_slice(&ciphertext);

    Ok(BASE64.encode(packed))
}

pub fn decrypt_vault(ciphertext_b64: &str, key_b64: &str) -> Result<String, String> {
    let key_bytes = Zeroizing::new(
        BASE64
            .decode(key_b64)
            .map_err(|e| format!("ERR_KEY_DECODE: {}", e))?,
    );
    let packed_bytes = BASE64
        .decode(ciphertext_b64)
        .map_err(|e| format!("ERR_CIPHERTEXT_B64: {}", e))?;

    if key_bytes.len() != 32 {
        return Err("ERR_KEY_SIZE".into());
    }
    if packed_bytes.len() < 12 {
        return Err("ERR_CIPHERTEXT_SHORT".into());
    }

    let key = aes_gcm::Key::<Aes256Gcm>::from_slice(&key_bytes);
    let cipher = Aes256Gcm::new(key);

    let nonce = Nonce::from_slice(&packed_bytes[..12]);
    let encrypted_data = &packed_bytes[12..];

    let decrypted_bytes = Zeroizing::new(
        cipher
            .decrypt(nonce, encrypted_data)
            .map_err(|e| format!("ERR_DECRYPT: {}", e))?,
    );

    std::str::from_utf8(&decrypted_bytes)
        .map(|s| s.to_string())
        .map_err(|e| format!("ERR_UTF8: {}", e))
}

pub fn generate_random_salt_b64() -> String {
    let mut salt = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut salt);
    BASE64.encode(salt)
}

pub fn compute_sha256(content: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(content.as_bytes());
    format!("{:x}", hasher.finalize())
}

// ============================================================
// 2. 本地沙箱文件原子存储（与桌面端 vault.enc / config.json 100% 兼容）
// ============================================================

fn ensure_data_dir(data_dir: &str) -> Result<PathBuf, String> {
    let p = PathBuf::from(data_dir);
    if !p.exists() {
        fs::create_dir_all(&p).map_err(|e| format!("ERR_DATA_DIR_CREATE: {}", e))?;
    }
    Ok(p)
}

fn vault_file_path(data_dir: &str) -> Result<PathBuf, String> {
    Ok(ensure_data_dir(data_dir)?.join("vault.enc"))
}

fn vault_base_file_path(data_dir: &str) -> Result<PathBuf, String> {
    Ok(ensure_data_dir(data_dir)?.join("vault.base.enc"))
}

fn config_file_path(data_dir: &str) -> Result<PathBuf, String> {
    Ok(ensure_data_dir(data_dir)?.join("config.json"))
}

fn atomic_write_bytes(file_path: &Path, bytes: &[u8]) -> Result<(), String> {
    let mut tmp_name = file_path
        .file_name()
        .map(|n| n.to_os_string())
        .unwrap_or_default();
    tmp_name.push(".tmp");
    let tmp_path = file_path.with_file_name(tmp_name);

    let mut opts = fs::OpenOptions::new();
    opts.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    let mut file = opts
        .open(&tmp_path)
        .map_err(|e| format!("ERR_TMP_CREATE: {}", e))?;
    if let Err(e) = (|| -> Result<(), String> {
        file.write_all(bytes)
            .map_err(|e| format!("ERR_TMP_WRITE: {}", e))?;
        file.flush().map_err(|e| format!("ERR_FLUSH: {}", e))?;
        file.sync_all().map_err(|e| format!("ERR_SYNC: {}", e))?;
        Ok(())
    })() {
        drop(file);
        let _ = fs::remove_file(&tmp_path);
        return Err(e);
    }
    drop(file);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&tmp_path, fs::Permissions::from_mode(0o600));
    }

    if let Err(e) = fs::rename(&tmp_path, file_path) {
        let _ = fs::remove_file(&tmp_path);
        return Err(format!("ERR_RENAME: {}", e));
    }
    Ok(())
}

pub fn save_vault_file(data_dir: &str, ciphertext_b64: &str) -> Result<(), String> {
    if ciphertext_b64.trim().is_empty() {
        return Err("ERR_EMPTY_CIPHERTEXT: refusing to overwrite vault with empty payload".into());
    }
    let file_path = vault_file_path(data_dir)?;
    atomic_write_bytes(&file_path, ciphertext_b64.as_bytes())
}

pub fn load_vault_file(data_dir: &str) -> Result<String, String> {
    let file_path = vault_file_path(data_dir)?;
    if !file_path.exists() {
        return Ok(String::new());
    }
    let mut file = File::open(file_path).map_err(|e| format!("ERR_STORAGE_OPEN: {}", e))?;
    let mut contents = String::new();
    file.read_to_string(&mut contents)
        .map_err(|e| format!("ERR_STORAGE_READ: {}", e))?;
    Ok(contents)
}

pub fn save_vault_base_file(data_dir: &str, ciphertext_b64: &str) -> Result<(), String> {
    if ciphertext_b64.trim().is_empty() {
        return Err("ERR_EMPTY_CIPHERTEXT: refusing to save empty baseline payload".into());
    }
    let file_path = vault_base_file_path(data_dir)?;
    atomic_write_bytes(&file_path, ciphertext_b64.as_bytes())
}

pub fn load_vault_base_file(data_dir: &str) -> Result<String, String> {
    let file_path = vault_base_file_path(data_dir)?;
    if !file_path.exists() {
        return Ok(String::new());
    }
    let mut file = File::open(file_path).map_err(|e| format!("ERR_STORAGE_OPEN: {}", e))?;
    let mut contents = String::new();
    file.read_to_string(&mut contents)
        .map_err(|e| format!("ERR_STORAGE_READ: {}", e))?;
    Ok(contents)
}

pub fn clear_vault_base_file(data_dir: &str) -> Result<(), String> {
    let file_path = vault_base_file_path(data_dir)?;
    if file_path.exists() {
        fs::remove_file(&file_path).map_err(|e| format!("ERR_STORAGE_REMOVE: {}", e))?;
    }
    Ok(())
}

pub fn write_export_file(path: &str, content: &str) -> Result<(), String> {
    let dest = Path::new(path);
    if let Some(parent) = dest.parent() {
        let _ = fs::create_dir_all(parent);
    }
    atomic_write_bytes(dest, content.as_bytes()).map_err(|e| format!("ERR_EXPORT_WRITE: {}", e))
}

pub fn read_export_file(path: &str) -> Result<String, String> {
    let meta = fs::metadata(path).map_err(|e| format!("ERR_IMPORT_READ: {}", e))?;
    if meta.len() > MAX_WEBDAV_DOWNLOAD_BYTES {
        return Err("ERR_IMPORT_TOO_LARGE: 导入文件超过 64 MB 大小限制".into());
    }
    let bytes = fs::read(path).map_err(|e| format!("ERR_IMPORT_READ: {}", e))?;
    let decoded = if let Ok(s) = std::str::from_utf8(&bytes) {
        s.to_string()
    } else {
        let (cow, _, had_errors) = encoding_rs::GBK.decode(&bytes);
        if !had_errors {
            cow.into_owned()
        } else {
            let (cow, _, had_errors) = encoding_rs::UTF_16LE.decode(&bytes);
            if !had_errors {
                cow.into_owned()
            } else {
                String::from_utf8_lossy(&bytes).into_owned()
            }
        }
    };
    Ok(decoded.strip_prefix('\u{FEFF}').unwrap_or(&decoded).to_string())
}

// ============================================================
// 3. TOTP 两步验证码（RFC 6238，兼容 80-bit 短密钥）
// ============================================================

fn default_totp_period() -> u64 {
    30
}

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct TotpResponse {
    pub code: String,
    pub remaining: u64,
    #[serde(default = "default_totp_period")]
    pub period: u64,
}

fn strip_prefix_ascii_ci<'a>(s: &'a str, prefix: &str) -> Option<&'a str> {
    let bytes = s.as_bytes();
    let p = prefix.as_bytes();
    if bytes.len() >= p.len() && bytes[..p.len()].eq_ignore_ascii_case(p) {
        Some(&s[p.len()..])
    } else {
        None
    }
}

pub fn normalize_totp_secret(secret: &str) -> String {
    secret
        .trim()
        .to_uppercase()
        .replace([' ', '-', '\t', '\n', '\r'], "")
        .trim_end_matches('=')
        .to_string()
}

fn url_encode(s: &str) -> String {
    s.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
                (b as char).to_string()
            } else {
                format!("%{:02X}", b)
            }
        })
        .collect()
}

const STEAM_CHARS: &[u8; 26] = b"23456789BCDFGHJKMNPQRTVWXY";

fn generate_steam_code_from_hmac(hmac: &[u8]) -> Result<String, String> {
    if hmac.len() < 20 {
        return Err("ERR_TOTP_GEN: invalid hmac length".to_string());
    }
    let offset = (hmac[19] & 0x0f) as usize;
    let mut full_code = ((hmac[offset] as u32 & 0x7f) << 24)
        | ((hmac[offset + 1] as u32 & 0xff) << 16)
        | ((hmac[offset + 2] as u32 & 0xff) << 8)
        | (hmac[offset + 3] as u32 & 0xff);
    let mut out = String::with_capacity(5);
    for _ in 0..5 {
        out.push(STEAM_CHARS[(full_code % 26) as usize] as char);
        full_code /= 26;
    }
    Ok(out)
}

pub fn generate_totp(secret: &str) -> Result<TotpResponse, String> {
    use totp_rs::{Algorithm, Secret, TOTP};

    let trimmed = secret.trim();
    let mut is_steam = false;
    let mut algo = Algorithm::SHA1;
    let mut digits: usize = 6;
    let mut period: u64 = 30;
    let raw_secret: String;

    if let Some(tail) = strip_prefix_ascii_ci(trimmed, "steam://") {
        is_steam = true;
        raw_secret = tail.split_once('?').map(|(s, _)| s).unwrap_or(tail).to_string();
    } else if let Some(rest) = strip_prefix_ascii_ci(trimmed, "otpauth://totp/") {
        let (_, query_part) = rest.split_once('?').unwrap_or((rest, ""));
        let mut s_val = String::new();
        let mut encoder = String::new();
        for pair in query_part.split('&') {
            if let Some((k, v)) = pair.split_once('=') {
                let decoded = url_decode_simple(v);
                match k.to_ascii_lowercase().as_str() {
                    "secret" => s_val = decoded,
                    "encoder" => encoder = decoded.trim().to_ascii_lowercase(),
                    "algorithm" => {
                        algo = match decoded.trim().to_ascii_uppercase().as_str() {
                            "SHA256" => Algorithm::SHA256,
                            "SHA512" => Algorithm::SHA512,
                            _ => Algorithm::SHA1,
                        };
                    }
                    "digits" => {
                        if let Ok(d) = decoded.trim().parse::<usize>() {
                            if d == 6 || d == 8 || d == 5 {
                                digits = d;
                            }
                        }
                    }
                    "period" => {
                        if let Ok(p) = decoded.trim().parse::<u64>() {
                            if (10..=120).contains(&p) {
                                period = p;
                            }
                        }
                    }
                    _ => {}
                }
            }
        }
        if encoder == "steam" || digits == 5 {
            is_steam = true;
            algo = Algorithm::SHA1;
            digits = 6;
            period = 30;
        }
        raw_secret = s_val;
    } else {
        raw_secret = trimmed.to_string();
    }

    let normalized = normalize_totp_secret(&raw_secret);
    if normalized.is_empty() {
        return Err("ERR_TOTP_EMPTY".to_string());
    }
    let secret_obj = Secret::Encoded(normalized);
    let bytes = secret_obj
        .to_bytes()
        .map_err(|e| format!("ERR_TOTP_KEY: {}", e))?;
    let totp = TOTP::new_unchecked(algo, digits, 0, period, bytes);
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|e| format!("ERR_TOTP_GEN: {}", e))?
        .as_secs();
    let remaining = period - (now % period);
    if is_steam {
        let hmac = totp.sign(now);
        let code = generate_steam_code_from_hmac(&hmac)?;
        return Ok(TotpResponse { code, remaining, period });
    }
    let code = totp.generate(now);

    Ok(TotpResponse { code, remaining, period })
}

// ============================================================
// 4. KeePass KDBX4 双向互操作
// ============================================================

fn parse_iso_dt(s: &str) -> Option<chrono::NaiveDateTime> {
    if s.is_empty() {
        return None;
    }
    let core_owned: String = s.chars().take(19).collect();
    let core = core_owned.as_str();
    chrono::NaiveDateTime::parse_from_str(core, "%Y-%m-%dT%H:%M:%S")
        .or_else(|_| chrono::NaiveDateTime::parse_from_str(core, "%Y-%m-%d %H:%M"))
        .or_else(|_| chrono::NaiveDateTime::parse_from_str(core, "%Y-%m-%dT%H:%M"))
        .ok()
}

pub fn export_kdbx(path: &str, items_json: &str, password: &str) -> Result<(), String> {
    use keepass::config::{DatabaseConfig, DatabaseVersion, KdfConfig};
    use keepass::db::{Database, Entry, Group, History, Value};
    use keepass::DatabaseKey;
    use secstr::SecStr;

    let data: serde_json::Value =
        serde_json::from_str(items_json).map_err(|e| format!("ERR_CRED_PARSE: {}", e))?;
    let items = data
        .get("items")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();

    let mut config = DatabaseConfig::default();
    config.version = DatabaseVersion::KDB4(1);
    let default_version = match DatabaseConfig::default().kdf_config {
        KdfConfig::Argon2 { version, .. } | KdfConfig::Argon2id { version, .. } => version,
        KdfConfig::Aes { .. } => unreachable!(),
    };
    config.kdf_config = KdfConfig::Argon2id {
        iterations: 4,
        memory: 64 * 1024 * 1024, // keepass 0.7 expects memory in bytes (64 MiB)
        parallelism: 4,
        version: default_version,
    };

    let mut db = Database::new(config);
    db.meta.database_name = Some("SecureVault 保险箱".to_string());

    let get_str = |item: &serde_json::Value, key: &str| -> String {
        item.get(key)
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string()
    };

    let mut folders: Vec<String> = Vec::new();
    for item in &items {
        if !get_str(item, "deletedAt").is_empty() {
            continue;
        }
        let f = get_str(item, "folder");
        let folder = if f.is_empty() {
            "KeePass 导出".to_string()
        } else {
            f
        };
        if !folders.contains(&folder) {
            folders.push(folder);
        }
    }

    const RESERVED: [&str; 16] = [
        "Title",
        "UserName",
        "Password",
        "URL",
        "Notes",
        "SecureVaultFavorite",
        "SecureVaultType",
        "otp",
        "持卡人",
        "卡号",
        "有效期",
        "CVV",
        "姓名",
        "邮箱",
        "电话",
        "地址",
    ];

    for folder in folders {
        let mut group = Group::new(&folder);
        for item in &items {
            if !get_str(item, "deletedAt").is_empty() {
                continue;
            }
            let f = get_str(item, "folder");
            let item_folder = if f.is_empty() {
                "KeePass 导出".to_string()
            } else {
                f
            };
            if item_folder != folder {
                continue;
            }

            let mut entry = Entry::new();
            entry
                .fields
                .insert("Title".into(), Value::Unprotected(get_str(item, "title")));
            entry.fields.insert(
                "UserName".into(),
                Value::Unprotected(get_str(item, "username")),
            );
            entry.fields.insert(
                "Password".into(),
                Value::Protected(SecStr::from(get_str(item, "password"))),
            );
            entry
                .fields
                .insert("URL".into(), Value::Unprotected(get_str(item, "url")));
            entry
                .fields
                .insert("Notes".into(), Value::Unprotected(get_str(item, "notes")));

            let item_type = get_str(item, "type");
            if !item_type.is_empty() {
                entry
                    .fields
                    .insert("SecureVaultType".into(), Value::Unprotected(item_type.clone()));
            }
            if item_type == "card" {
                let cn = get_str(item, "cardName");
                if !cn.is_empty() {
                    entry.fields.insert("持卡人".into(), Value::Unprotected(cn));
                }
                entry.fields.insert(
                    "卡号".into(),
                    Value::Unprotected(get_str(item, "cardNumber")),
                );
                entry.fields.insert(
                    "有效期".into(),
                    Value::Unprotected(get_str(item, "cardExpiry")),
                );
                entry.fields.insert(
                    "CVV".into(),
                    Value::Protected(SecStr::from(get_str(item, "cardCvv"))),
                );
            } else if item_type == "identity" {
                let i_name = get_str(item, "identityName");
                let i_email = get_str(item, "identityEmail");
                let i_phone = get_str(item, "identityPhone");
                let i_addr = get_str(item, "identityAddress");
                if !i_name.is_empty() {
                    entry.fields.insert("姓名".into(), Value::Unprotected(i_name));
                }
                if !i_email.is_empty() {
                    entry.fields.insert("邮箱".into(), Value::Unprotected(i_email));
                }
                if !i_phone.is_empty() {
                    entry.fields.insert("电话".into(), Value::Unprotected(i_phone));
                }
                if !i_addr.is_empty() {
                    entry.fields.insert("地址".into(), Value::Unprotected(i_addr));
                }
            }
            if item
                .get("isFavorite")
                .and_then(|v| v.as_bool())
                .unwrap_or(false)
            {
                entry
                    .fields
                    .insert("SecureVaultFavorite".into(), Value::Unprotected("1".into()));
            }
            if let Some(custom) = item.get("customFields").and_then(|v| v.as_object()) {
                for (k, v) in custom {
                    if RESERVED.contains(&k.as_str()) {
                        continue;
                    }
                    if let Some(s) = v.as_str() {
                        entry
                            .fields
                            .insert(k.clone(), Value::Unprotected(s.to_string()));
                    }
                }
            }
            let raw_otp = get_str(item, "otpSecret");
            let trimmed_otp = raw_otp.trim();
            if !trimmed_otp.is_empty() {
                let otp_url = if strip_prefix_ascii_ci(trimmed_otp, "otpauth://").is_some() {
                    trimmed_otp.to_string()
                } else if let Some(tail) = strip_prefix_ascii_ci(trimmed_otp, "steam://") {
                    let clean = normalize_totp_secret(tail.split_once('?').map(|(s, _)| s).unwrap_or(tail));
                    if clean.is_empty() {
                        String::new()
                    } else {
                        format!(
                            "otpauth://totp/{}?secret={}&issuer=Steam&digits=5&encoder=steam",
                            url_encode(&get_str(item, "title")),
                            clean
                        )
                    }
                } else {
                    let otp = normalize_totp_secret(trimmed_otp);
                    if otp.is_empty() {
                        String::new()
                    } else {
                        format!(
                            "otpauth://totp/{}?secret={}&issuer=SecureVault",
                            url_encode(&get_str(item, "title")),
                            otp
                        )
                    }
                };
                if !otp_url.is_empty() {
                    entry
                        .fields
                        .insert("otp".into(), Value::Protected(SecStr::from(otp_url)));
                }
            }
            let expires = get_str(item, "expiresAt");
            if !expires.is_empty() {
                if let Ok(dt) = chrono::NaiveDateTime::parse_from_str(
                    &format!("{}T00:00:00", expires),
                    "%Y-%m-%dT%H:%M:%S",
                ) {
                    entry.times.expires = true;
                    entry.times.set_expiry(dt);
                }
            }
            if let Some(hist) = item.get("passwordHistory").and_then(|v| v.as_array()) {
                if !hist.is_empty() {
                    let mut h = History::default();
                    for rec in hist.iter().rev() {
                        let pw = rec.get("password").and_then(|v| v.as_str()).unwrap_or("");
                        if pw.is_empty() {
                            continue;
                        }
                        let ts = rec.get("changedAt").and_then(|v| v.as_str()).unwrap_or("");
                        let mut old_entry = Entry::new();
                        old_entry.fields.insert(
                            "Title".into(),
                            Value::Unprotected(get_str(item, "title")),
                        );
                        old_entry.fields.insert(
                            "UserName".into(),
                            Value::Unprotected(get_str(item, "username")),
                        );
                        old_entry
                            .fields
                            .insert("Password".into(), Value::Protected(SecStr::from(pw)));
                        if let Some(dt) = parse_iso_dt(ts) {
                            old_entry.times.set_last_modification(dt);
                        }
                        h.add_entry(old_entry);
                    }
                    entry.history = Some(h);
                }
            }
            group.add_child(entry);
        }
        db.root.add_child(group);
    }

    let dest_path = Path::new(path);
    if let Some(parent) = dest_path.parent() {
        let _ = fs::create_dir_all(parent);
    }

    let key = DatabaseKey::new().with_password(password);
    let mut buf = Vec::new();
    db.save(&mut buf, key)
        .map_err(|e| format!("ERR_KDBX_SAVE: {}", e))?;
    atomic_write_bytes(dest_path, &buf)?;
    Ok(())
}

pub fn import_kdbx(path: &str, password: &str) -> Result<String, String> {
    import_kdbx_with_keyfile(path, password, None)
}

pub fn import_kdbx_with_keyfile(
    path: &str,
    password: &str,
    keyfile_path: Option<&str>,
) -> Result<String, String> {
    use keepass::db::{Database, Group, Value};
    use keepass::DatabaseKey;
    use std::collections::BTreeSet;

    const MAX_KEYFILE_BYTES: u64 = 1024 * 1024;
    let db_meta = fs::metadata(path).map_err(|e| format!("ERR_KDBX_OPEN: {}", e))?;
    if db_meta.len() > MAX_WEBDAV_DOWNLOAD_BYTES {
        return Err("ERR_KDBX_TOO_LARGE: KDBX 文件超过 64 MB 大小限制".into());
    }

    let kf_clean = keyfile_path.map(str::trim).filter(|s| !s.is_empty());
    let mut key = DatabaseKey::new();
    if !password.is_empty() || kf_clean.is_none() {
        key = key.with_password(password);
    }
    if let Some(kf_path) = kf_clean {
        let kf_meta =
            fs::metadata(kf_path).map_err(|e| format!("ERR_KDBX_KEYFILE_OPEN: {}", e))?;
        if kf_meta.len() > MAX_KEYFILE_BYTES {
            return Err("ERR_KDBX_KEYFILE_TOO_LARGE: KeePass 密钥文件超过 1 MB 大小限制".into());
        }
        let mut kf_file =
            File::open(kf_path).map_err(|e| format!("ERR_KDBX_KEYFILE_OPEN: {}", e))?;
        key = key
            .with_keyfile(&mut kf_file)
            .map_err(|e| format!("ERR_KDBX_KEYFILE: {}", e))?;
    }
    let mut file = File::open(path).map_err(|e| format!("ERR_KDBX_OPEN: {}", e))?;
    let db = Database::open(&mut file, key).map_err(|e| format!("ERR_KDBX_DECRYPT: {}", e))?;

    let mut items: Vec<serde_json::Value> = Vec::new();
    let mut folder_set: BTreeSet<String> = BTreeSet::new();

    fn get_field(fields: &std::collections::HashMap<String, Value>, key: &str) -> String {
        match fields.get(key) {
            Some(Value::Unprotected(s)) => s.clone(),
            Some(Value::Protected(b)) => String::from_utf8_lossy(b.unsecure()).into_owned(),
            Some(Value::Bytes(b)) => String::from_utf8_lossy(b).into_owned(),
            None => String::new(),
        }
    }

    fn walk(
        group: &Group,
        prefix: &str,
        depth: usize,
        items: &mut Vec<serde_json::Value>,
        folder_set: &mut BTreeSet<String>,
    ) {
        if depth >= 64 {
            return;
        }
        let is_root = prefix.is_empty() && group.name == "Root";
        let path = if is_root {
            String::new()
        } else if prefix.is_empty() {
            group.name.clone()
        } else {
            format!("{}/{}", prefix, group.name)
        };

        for entry in group.entries() {
            let fields = &entry.fields;
            let custom: serde_json::Map<String, serde_json::Value> = fields
                .iter()
                .filter(|(k, _)| {
                    !["Title", "UserName", "Password", "URL", "Notes", "SecureVaultFavorite"]
                        .contains(&k.as_str())
                })
                .map(|(k, v)| {
                    let s = match v {
                        Value::Unprotected(s) => s.clone(),
                        Value::Protected(b) => String::from_utf8_lossy(b.unsecure()).into_owned(),
                        Value::Bytes(b) => String::from_utf8_lossy(b).into_owned(),
                    };
                    (k.clone(), serde_json::Value::String(s))
                })
                .collect();

            let folder = if path.is_empty() {
                "KeePass 导入".to_string()
            } else {
                path.clone()
            };
            folder_set.insert(folder.clone());

            let expires_at = if entry.times.expires {
                entry
                    .times
                    .get_expiry()
                    .map(|dt| dt.format("%Y-%m-%d").to_string())
                    .unwrap_or_default()
            } else {
                String::new()
            };

            let mut pw_hist: Vec<serde_json::Value> = Vec::new();
            if let Some(h) = &entry.history {
                for he in h.get_entries() {
                    let pw = get_field(&he.fields, "Password");
                    if pw.is_empty() {
                        continue;
                    }
                    let ts = he
                        .times
                        .get_last_modification()
                        .map(|dt| dt.format("%Y-%m-%dT%H:%M:%SZ").to_string())
                        .unwrap_or_default();
                    pw_hist.push(serde_json::json!({ "password": pw, "changedAt": ts }));
                    if pw_hist.len() >= 5 {
                        break;
                    }
                }
            }

            items.push(serde_json::json!({
                "title": get_field(fields, "Title"),
                "username": get_field(fields, "UserName"),
                "password": get_field(fields, "Password"),
                "url": get_field(fields, "URL"),
                "notes": get_field(fields, "Notes"),
                "folder": folder,
                "favorite": get_field(fields, "SecureVaultFavorite") == "1",
                "expiresAt": expires_at,
                "custom": serde_json::Value::Object(custom),
                "passwordHistory": pw_hist,
            }));
        }

        for sub in group.groups() {
            walk(sub, &path, depth + 1, items, folder_set);
        }
    }

    walk(&db.root, "", 0, &mut items, &mut folder_set);

    Ok(serde_json::json!({
        "items": items,
        "folders": folder_set.into_iter().collect::<Vec<_>>(),
    })
    .to_string())
}

// ============================================================
// 5. WebDAV 零知识同步（纯 Rust rustls-tls，跨三端无 OpenSSL 依赖）
// ============================================================

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct WebDavStat {
    pub exists: bool,
    pub size: u64,
    pub last_modified: Option<String>,
    pub etag: Option<String>,
}

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct WebDavDownload {
    pub content: String,
    pub stat: WebDavStat,
}

const MAX_WEBDAV_DOWNLOAD_BYTES: u64 = 64 * 1024 * 1024;

fn validate_webdav_url(url: &str) -> Result<(), String> {
    let u = url.trim();
    if u.is_empty() {
        return Err("ERR_WEBDAV_URL: 请填写服务器地址".to_string());
    }
    let parsed = reqwest::Url::parse(u)
        .map_err(|_| "ERR_WEBDAV_URL: 服务器地址格式无效".to_string())?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("ERR_WEBDAV_URL: 请勿在地址中内嵌账号或密码".to_string());
    }
    let host = parsed.host_str().unwrap_or("");
    if host.is_empty() {
        return Err("ERR_WEBDAV_URL: 服务器地址缺少主机名".to_string());
    }
    match parsed.scheme() {
        "https" => Ok(()),
        "http" if matches!(host, "localhost" | "127.0.0.1" | "::1" | "[::1]") => Ok(()),
        _ => Err("ERR_WEBDAV_URL: 仅支持 https:// 服务器地址（本地测试除外）".to_string()),
    }
}

/// 规范化 WebDAV 地址：若用户只填写了目录路径（未包含具体文件名），自动补全 `vault.enc`
pub fn normalize_webdav_url(url: &str) -> Result<String, String> {
    validate_webdav_url(url)?;
    let trimmed = url.trim();
    if trimmed.ends_with('/') {
        return Ok(format!("{}vault.enc", trimmed));
    }
    let after_scheme = trimmed
        .split_once("://")
        .map(|(_, rest)| rest)
        .unwrap_or(trimmed);
    match after_scheme.rfind('/') {
        None => Ok(format!("{}/vault.enc", trimmed)),
        Some(idx) => {
            let last_seg = &after_scheme[idx + 1..];
            if last_seg.is_empty() {
                Ok(format!("{}vault.enc", trimmed))
            } else if last_seg.contains('.') && !last_seg.contains('@') {
                Ok(trimmed.to_string())
            } else {
                Ok(format!("{}/vault.enc", trimmed))
            }
        }
    }
}

static WEBDAV_CLIENT: OnceLock<Result<reqwest::blocking::Client, String>> = OnceLock::new();

fn webdav_client() -> Result<&'static reqwest::blocking::Client, String> {
    WEBDAV_CLIENT
        .get_or_init(|| {
            reqwest::blocking::Client::builder()
                .connect_timeout(std::time::Duration::from_secs(15))
                .timeout(std::time::Duration::from_secs(45))
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .map_err(|e| format!("ERR_WEBDAV_CLIENT: {}", e))
        })
        .as_ref()
        .map_err(|e| e.clone())
}

fn etag_of(headers: &reqwest::header::HeaderMap) -> Option<String> {
    headers
        .get(reqwest::header::ETAG)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.trim_matches('"').to_string())
}

fn last_modified_of(headers: &reqwest::header::HeaderMap) -> Option<String> {
    headers
        .get(reqwest::header::LAST_MODIFIED)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_string())
}

fn map_webdav_status(code: u16, action: &str) -> String {
    if code == 401 || code == 403 {
        "ERR_WEBDAV_AUTH: 认证失败，请检查用户名与应用专用密码".to_string()
    } else {
        format!("ERR_WEBDAV_STATUS: {}失败，服务器返回 HTTP {}", action, code)
    }
}

pub fn webdav_test(url: &str, username: &str, password: &str) -> Result<String, String> {
    let target = normalize_webdav_url(url)?;
    let client = webdav_client()?;
    let resp = client
        .head(&target)
        .basic_auth(username, Some(password))
        .send()
        .map_err(|e| format!("ERR_WEBDAV_NET: {}", e))?;
    let code = resp.status().as_u16();
    match code {
        200..=299 => Ok(format!("HTTP {} · 文件已存在", code)),
        404 => Ok("HTTP 404 · 连接成功，服务器上尚无 vault.enc（首次同步将上传）".to_string()),
        _ => Err(map_webdav_status(code, "连接测试")),
    }
}

pub fn webdav_stat(url: &str, username: &str, password: &str) -> Result<WebDavStat, String> {
    let target = normalize_webdav_url(url)?;
    let client = webdav_client()?;
    let resp = client
        .head(&target)
        .basic_auth(username, Some(password))
        .send()
        .map_err(|e| format!("ERR_WEBDAV_NET: {}", e))?;
    let code = resp.status().as_u16();
    if code == 404 {
        return Ok(WebDavStat {
            exists: false,
            size: 0,
            last_modified: None,
            etag: None,
        });
    }
    if !(200..=299).contains(&code) {
        return Err(map_webdav_status(code, "读取服务器状态"));
    }
    Ok(WebDavStat {
        exists: true,
        size: resp.content_length().unwrap_or(0),
        last_modified: last_modified_of(resp.headers()),
        etag: etag_of(resp.headers()),
    })
}

pub fn webdav_upload(
    data_dir: &str,
    url: &str,
    username: &str,
    password: &str,
) -> Result<WebDavStat, String> {
    let target = normalize_webdav_url(url)?;
    let vault_path = vault_file_path(data_dir)?;
    if !vault_path.exists() {
        return Err("ERR_WEBDAV_EMPTY: 本地保险箱文件不存在，无法上传".to_string());
    }
    let content =
        fs::read_to_string(&vault_path).map_err(|e| format!("ERR_STORAGE_READ: {}", e))?;
    let uploaded_len = content.len() as u64;

    let client = webdav_client()?;
    let mut resp = client
        .put(&target)
        .basic_auth(username, Some(password))
        .header(reqwest::header::CONTENT_TYPE, "text/plain; charset=utf-8")
        .body(content)
        .send()
        .map_err(|e| format!("ERR_WEBDAV_NET: {}", e))?;
    let mut code = resp.status().as_u16();
    // RFC 4918: 409 Conflict (or 404 on some servers) indicates the parent folder does not exist yet.
    // Attempt a standard WebDAV MKCOL on the parent directory and retry PUT once.
    if code == 409 || code == 404 {
        if let Some(slash_idx) = target.rfind('/') {
            let parent_dir = &target[..=slash_idx];
            if parent_dir.len() > "https://".len() {
                if let Ok(mkcol_method) = reqwest::Method::from_bytes(b"MKCOL") {
                    if let Ok(mk_resp) = client
                        .request(mkcol_method, parent_dir)
                        .basic_auth(username, Some(password))
                        .send()
                    {
                        let mk_code = mk_resp.status().as_u16();
                        if (200..=299).contains(&mk_code) || mk_code == 405 {
                            let retry_content = fs::read_to_string(&vault_path)
                                .map_err(|e| format!("ERR_STORAGE_READ: {}", e))?;
                            resp = client
                                .put(&target)
                                .basic_auth(username, Some(password))
                                .header(reqwest::header::CONTENT_TYPE, "text/plain; charset=utf-8")
                                .body(retry_content)
                                .send()
                                .map_err(|e| format!("ERR_WEBDAV_NET: {}", e))?;
                            code = resp.status().as_u16();
                        }
                    }
                }
            }
        }
    }
    if !(200..=299).contains(&code) {
        return Err(map_webdav_status(code, "上传"));
    }

    let put_etag = etag_of(resp.headers());
    let put_last_mod = last_modified_of(resp.headers());

    match client
        .head(&target)
        .basic_auth(username, Some(password))
        .send()
    {
        Ok(stat_resp) if stat_resp.status().is_success() => Ok(WebDavStat {
            exists: true,
            size: stat_resp.content_length().unwrap_or(uploaded_len),
            last_modified: last_modified_of(stat_resp.headers()).or(put_last_mod),
            etag: etag_of(stat_resp.headers()).or(put_etag),
        }),
        _ => Ok(WebDavStat {
            exists: true,
            size: uploaded_len,
            last_modified: put_last_mod,
            etag: put_etag,
        }),
    }
}

pub fn webdav_download(url: &str, username: &str, password: &str) -> Result<WebDavDownload, String> {
    let target = normalize_webdav_url(url)?;
    let client = webdav_client()?;
    let resp = client
        .get(&target)
        .basic_auth(username, Some(password))
        .send()
        .map_err(|e| format!("ERR_WEBDAV_NET: {}", e))?;
    let code = resp.status().as_u16();
    if code == 404 {
        return Err("ERR_WEBDAV_NOT_FOUND: 服务器上不存在 vault.enc".to_string());
    }
    if !(200..=299).contains(&code) {
        return Err(map_webdav_status(code, "下载"));
    }
    if let Some(len) = resp.content_length() {
        if len > MAX_WEBDAV_DOWNLOAD_BYTES {
            return Err("ERR_WEBDAV_TOO_LARGE: 云端备份文件超过 64 MB 大小限制".to_string());
        }
    }
    let last_modified = last_modified_of(resp.headers());
    let etag = etag_of(resp.headers());
    let mut buf = Vec::new();
    resp.take(MAX_WEBDAV_DOWNLOAD_BYTES + 1)
        .read_to_end(&mut buf)
        .map_err(|e| format!("ERR_WEBDAV_READ: {}", e))?;
    if buf.len() as u64 > MAX_WEBDAV_DOWNLOAD_BYTES {
        return Err("ERR_WEBDAV_TOO_LARGE: 云端备份文件超过 64 MB 大小限制".to_string());
    }
    let size = buf.len() as u64;
    let content = String::from_utf8(buf).map_err(|e| format!("ERR_WEBDAV_UTF8: {}", e))?;
    let stat = WebDavStat {
        exists: true,
        size,
        last_modified,
        etag,
    };
    Ok(WebDavDownload { content, stat })
}

fn read_config_json(data_dir: &str) -> serde_json::Value {
    match config_file_path(data_dir) {
        Ok(p) if p.exists() => fs::read_to_string(&p)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_else(|| serde_json::json!({})),
        _ => serde_json::json!({}),
    }
}

pub fn get_webdav_config(data_dir: &str) -> Option<serde_json::Value> {
    read_config_json(data_dir).get("webdav").cloned()
}

pub fn save_webdav_config(
    data_dir: &str,
    url: &str,
    username: &str,
    password_enc: &str,
) -> Result<(), String> {
    let normalized = normalize_webdav_url(url)?;
    let cfg_path = config_file_path(data_dir)?;
    let mut cfg = read_config_json(data_dir);
    cfg["webdav"] = serde_json::json!({
        "url": normalized,
        "username": username,
        "passwordEnc": password_enc,
    });
    let serialized =
        serde_json::to_string_pretty(&cfg).map_err(|e| format!("ERR_CONFIG_SERIALIZE: {}", e))?;
    atomic_write_bytes(&cfg_path, serialized.as_bytes())
        .map_err(|e| format!("ERR_CONFIG_WRITE: {}", e))
}

pub fn clear_webdav_config(data_dir: &str) -> Result<(), String> {
    let cfg_path = config_file_path(data_dir)?;
    let mut cfg = read_config_json(data_dir);
    if let Some(obj) = cfg.as_object_mut() {
        obj.remove("webdav");
    }
    let serialized =
        serde_json::to_string_pretty(&cfg).map_err(|e| format!("ERR_CONFIG_SERIALIZE: {}", e))?;
    atomic_write_bytes(&cfg_path, serialized.as_bytes())
        .map_err(|e| format!("ERR_CONFIG_WRITE: {}", e))
}

// ============================================================
// 5b. 相机扫码 otpauth:// 解析 & CSPRNG 密码/BIP39 生成器
// ============================================================

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct ParsedOtpUri {
    pub issuer: String,
    pub account: String,
    pub secret: String,
}

fn url_decode_simple(s: &str) -> String {
    let mut out = Vec::with_capacity(s.len());
    let bytes = s.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(v) = u8::from_str_radix(hex, 16) {
                    out.push(v);
                    i += 3;
                    continue;
                }
            }
        } else if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

pub fn parse_otpauth_uri(uri: &str) -> Result<ParsedOtpUri, String> {
    let trimmed = uri.trim();
    if let Some(raw_tail) = strip_prefix_ascii_ci(trimmed, "steam://") {
        let secret_part = raw_tail.split_once('?').map(|(s, _)| s).unwrap_or(raw_tail);
        let clean = normalize_totp_secret(&url_decode_simple(secret_part));
        if clean.is_empty() {
            return Err("ERR_OTP_NO_SECRET: Steam 令牌中未包含有效密钥".to_string());
        }
        totp_rs::Secret::Encoded(clean.clone())
            .to_bytes()
            .map_err(|e| format!("ERR_TOTP_KEY: {}", e))?;
        return Ok(ParsedOtpUri {
            issuer: "Steam".to_string(),
            account: String::new(),
            secret: format!("steam://{}", clean),
        });
    }
    let rest = match strip_prefix_ascii_ci(trimmed, "otpauth://totp/") {
        Some(r) => r,
        None => return Err("ERR_OTP_URI: 仅支持 otpauth://totp/ 或 steam:// 格式二维码".to_string()),
    };
    let (label_part, query_part) = rest.split_once('?').unwrap_or((rest, ""));
    let decoded_label = url_decode_simple(label_part);
    let (mut issuer, account) = match decoded_label.split_once(':') {
        Some((iss, acc)) => (iss.trim().to_string(), acc.trim().to_string()),
        None => (String::new(), decoded_label.trim().to_string()),
    };

    let mut secret = String::new();
    let mut encoder = String::new();
    let mut digits = String::new();
    let mut algorithm = String::new();
    let mut period = String::new();
    for pair in query_part.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            match k.to_ascii_lowercase().as_str() {
                "secret" => secret = normalize_totp_secret(&url_decode_simple(v)),
                "issuer" if issuer.is_empty() => issuer = url_decode_simple(v).trim().to_string(),
                "encoder" => encoder = url_decode_simple(v).trim().to_ascii_lowercase(),
                "digits" => digits = url_decode_simple(v).trim().to_string(),
                "algorithm" => algorithm = url_decode_simple(v).trim().to_ascii_uppercase(),
                "period" => period = url_decode_simple(v).trim().to_string(),
                _ => {}
            }
        }
    }
    if secret.is_empty() {
        return Err("ERR_OTP_NO_SECRET: 二维码中未包含有效密钥".to_string());
    }
    totp_rs::Secret::Encoded(secret.clone())
        .to_bytes()
        .map_err(|e| format!("ERR_TOTP_KEY: {}", e))?;
    if issuer.is_empty() {
        issuer = if account.is_empty() { "两步验证".to_string() } else { account.clone() };
    }
    let is_steam = encoder == "steam" || (issuer.eq_ignore_ascii_case("steam") && digits == "5");
    if is_steam {
        secret = format!("steam://{}", secret);
    } else {
        let algo_norm = match algorithm.as_str() {
            "SHA256" => "SHA256",
            "SHA512" => "SHA512",
            _ => "SHA1",
        };
        let digits_norm: usize = match digits.parse::<usize>().ok() {
            Some(8) => 8,
            _ => 6,
        };
        let period_norm: u64 = match period.parse::<u64>().ok() {
            Some(p) if (10..=120).contains(&p) => p,
            _ => 30,
        };
        if algo_norm != "SHA1" || digits_norm != 6 || period_norm != 30 {
            secret = format!(
                "otpauth://totp/?secret={}&algorithm={}&digits={}&period={}",
                secret, algo_norm, digits_norm, period_norm
            );
        }
    }
    Ok(ParsedOtpUri { issuer, account, secret })
}

pub fn generate_random_password(
    length: usize,
    upper: bool,
    lower: bool,
    numbers: bool,
    symbols: bool,
    exclude_ambiguous: bool,
) -> Result<String, String> {
    let u = if exclude_ambiguous { "ABCDEFGHJKLMNPQRSTUVWXYZ" } else { "ABCDEFGHIJKLMNOPQRSTUVWXYZ" };
    let l = if exclude_ambiguous { "abcdefghijkmnopqrstuvwxyz" } else { "abcdefghijklmnopqrstuvwxyz" };
    let n = if exclude_ambiguous { "23456789" } else { "0123456789" };
    let s = "!@#$%^&*-_+=?";

    let mut sets: Vec<Vec<char>> = Vec::with_capacity(4);
    if upper { sets.push(u.chars().collect()); }
    if lower { sets.push(l.chars().collect()); }
    if numbers { sets.push(n.chars().collect()); }
    if symbols { sets.push(s.chars().collect()); }

    if sets.is_empty() {
        return Err("ERR_EMPTY_CHARSET: at least one character set must be enabled".to_string());
    }

    let pool: Vec<char> = sets.iter().flat_map(|set| set.iter().copied()).collect();
    let len = length.clamp(8, 64);
    let mut rng = rand::thread_rng();
    let mut out: Vec<char> = Vec::with_capacity(len);

    // Guarantee at least one character from each enabled set
    for set in &sets {
        let idx = rng.gen_range(0..set.len());
        out.push(set[idx]);
    }
    while out.len() < len {
        let idx = rng.gen_range(0..pool.len());
        out.push(pool[idx]);
    }
    out.shuffle(&mut rng);
    Ok(out.into_iter().collect())
}

pub fn generate_bip39_passphrase(words_count: usize, sep: &str, capitalize: bool) -> String {
    let words = bip39_words::BIP39_WORDS;
    let count = words_count.clamp(3, 12);
    let mut rng = rand::thread_rng();
    let picked: Vec<String> = words
        .choose_multiple(&mut rng, count)
        .map(|&w| {
            if capitalize {
                let mut ch = w.chars();
                match ch.next() {
                    Some(first) => first.to_uppercase().collect::<String>() + ch.as_str(),
                    None => String::new(),
                }
            } else {
                w.to_string()
            }
        })
        .collect();
    picked.join(sep)
}

// ============================================================
// 6. C-ABI 统一 JSON 路由入口（供 Flutter dart:ffi 跨平台调用）
// ============================================================

fn dispatch_command(cmd: &str, args: &serde_json::Value) -> Result<serde_json::Value, String> {
    let s = |k: &str| args.get(k).and_then(|v| v.as_str()).unwrap_or("");
    let s2 = |k1: &str, k2: &str| {
        args.get(k1)
            .or_else(|| args.get(k2))
            .and_then(|v| v.as_str())
            .unwrap_or("")
    };
    let s2_opt = |k1: &str, k2: &str| {
        args.get(k1)
            .or_else(|| args.get(k2))
            .and_then(|v| v.as_str())
    };
    match cmd {
        "derive_master_key" => {
            let kdf = args.get("kdf").and_then(|v| v.as_str());
            let key = derive_master_key(s("password"), s("saltB64"), kdf)?;
            Ok(serde_json::Value::String(key))
        }
        "generate_salt" => Ok(serde_json::Value::String(generate_random_salt_b64())),
        "encrypt_vault" => {
            let out = encrypt_vault(s("plaintext"), s("keyB64"))?;
            Ok(serde_json::Value::String(out))
        }
        "decrypt_vault" => {
            let out = decrypt_vault(s("ciphertextB64"), s("keyB64"))?;
            Ok(serde_json::Value::String(out))
        }
        "save_vault_file" => {
            save_vault_file(s("dataDir"), s("ciphertextB64"))?;
            Ok(serde_json::Value::Null)
        }
        "load_vault_file" => {
            let out = load_vault_file(s("dataDir"))?;
            Ok(serde_json::Value::String(out))
        }
        "save_vault_base_file" => {
            save_vault_base_file(s2("dataDir", "data_dir"), s2("ciphertextB64", "ciphertext_b64"))?;
            Ok(serde_json::Value::Null)
        }
        "load_vault_base_file" => {
            let out = load_vault_base_file(s2("dataDir", "data_dir"))?;
            Ok(serde_json::Value::String(out))
        }
        "clear_vault_base_file" => {
            clear_vault_base_file(s2("dataDir", "data_dir"))?;
            Ok(serde_json::Value::Null)
        }
        "merge_vaults" => {
            let res = merge::merge_vaults(
                s2("localJson", "local_json"),
                s2("remoteJson", "remote_json"),
                s2_opt("baseJson", "base_json"),
                s2_opt("nowIso", "now_iso"),
            )?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "apply_merge_resolutions" => {
            let merged_json = s2("mergedJson", "merged_json");
            let conflicts: Vec<merge::MergeConflict> = args
                .get("conflicts")
                .cloned()
                .map(serde_json::from_value)
                .transpose()
                .map_err(|e| format!("ERR_APPLY_CONFLICTS: {}", e))?
                .unwrap_or_default();
            let choices: std::collections::HashMap<String, String> = args
                .get("choices")
                .cloned()
                .map(serde_json::from_value)
                .transpose()
                .map_err(|e| format!("ERR_APPLY_CHOICES: {}", e))?
                .unwrap_or_default();
            let res = merge::apply_merge_resolutions(
                merged_json,
                &conflicts,
                &choices,
                s2_opt("nowIso", "now_iso"),
            )?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "write_export_file" => {
            write_export_file(s("path"), s("content"))?;
            Ok(serde_json::Value::Null)
        }
        "read_export_file" => {
            let out = read_export_file(s("path"))?;
            Ok(serde_json::Value::String(out))
        }
        "compute_sha256" => Ok(serde_json::Value::String(compute_sha256(s("content")))),
        "generate_totp" => {
            let res = generate_totp(s("secret"))?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "export_kdbx" => {
            export_kdbx(s("path"), s("itemsJson"), s("password"))?;
            Ok(serde_json::Value::Null)
        }
        "import_kdbx" => {
            let keyfile = s2_opt("keyfilePath", "keyfile_path");
            let out = import_kdbx_with_keyfile(s("path"), s("password"), keyfile)?;
            Ok(serde_json::Value::String(out))
        }
        "webdav_test" => {
            let out = webdav_test(s("url"), s("username"), s("password"))?;
            Ok(serde_json::Value::String(out))
        }
        "webdav_stat" => {
            let out = webdav_stat(s("url"), s("username"), s("password"))?;
            serde_json::to_value(out).map_err(|e| e.to_string())
        }
        "webdav_upload" => {
            let out = webdav_upload(s("dataDir"), s("url"), s("username"), s("password"))?;
            serde_json::to_value(out).map_err(|e| e.to_string())
        }
        "webdav_download" => {
            let out = webdav_download(s("url"), s("username"), s("password"))?;
            serde_json::to_value(out).map_err(|e| e.to_string())
        }
        "get_webdav_config" => Ok(get_webdav_config(s("dataDir")).unwrap_or(serde_json::Value::Null)),
        "save_webdav_config" => {
            save_webdav_config(s("dataDir"), s("url"), s("username"), s("passwordEnc"))?;
            Ok(serde_json::Value::Null)
        }
        "clear_webdav_config" => {
            clear_webdav_config(s("dataDir"))?;
            Ok(serde_json::Value::Null)
        }
        "parse_otpauth_uri" => {
            let res = parse_otpauth_uri(s("uri"))?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "parse_batch_totp_import" => {
            let res = totp_import::parse_batch_totp_import(s("content"))?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        }
        "generate_password" => {
            let b = |k: &str, d: bool| args.get(k).and_then(|v| v.as_bool()).unwrap_or(d);
            let len = args.get("length").and_then(|v| v.as_u64()).unwrap_or(18) as usize;
            let pwd = generate_random_password(
                len,
                b("upper", true),
                b("lower", true),
                b("numbers", true),
                b("symbols", true),
                b("excludeAmbiguous", true),
            )?;
            Ok(serde_json::Value::String(pwd))
        }
        "generate_bip39" => {
            let words = args.get("words").and_then(|v| v.as_u64()).unwrap_or(5) as usize;
            let sep = args.get("sep").and_then(|v| v.as_str()).unwrap_or("-");
            let cap = args.get("capitalize").and_then(|v| v.as_bool()).unwrap_or(true);
            Ok(serde_json::Value::String(generate_bip39_passphrase(words, sep, cap)))
        }
        _ => Err(format!("ERR_UNKNOWN_CMD: {}", cmd)),
    }
}

/// C-ABI Entrypoint for Flutter (`dart:ffi`).
/// Returns a newly allocated UTF-8 JSON string: `{"ok": true, "data": ...}` or `{"ok": false, "error": "..."}`.
/// Caller MUST free the returned pointer with `sv_free_string`.
#[no_mangle]
pub unsafe extern "C" fn sv_invoke(
    cmd_ptr: *const c_char,
    args_json_ptr: *const c_char,
) -> *mut c_char {
    let response = match (|| -> Result<serde_json::Value, String> {
        if cmd_ptr.is_null() {
            return Err("ERR_CMD_NULL".into());
        }
        let cmd = CStr::from_ptr(cmd_ptr)
            .to_str()
            .map_err(|_| "ERR_CMD_UTF8".to_string())?;
        let args_str = if args_json_ptr.is_null() {
            "{}"
        } else {
            CStr::from_ptr(args_json_ptr)
                .to_str()
                .map_err(|_| "ERR_ARGS_UTF8".to_string())?
        };
        let parsed_args: serde_json::Value = serde_json::from_str(args_str)
            .map_err(|e| format!("ERR_ARGS_JSON: {}", e))?;
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            dispatch_command(cmd, &parsed_args)
        })) {
            Ok(res) => res,
            Err(_) => Err("ERR_INTERNAL_PANIC".into()),
        }
    })() {
        Ok(data) => serde_json::json!({ "ok": true, "data": data }),
        Err(err) => serde_json::json!({ "ok": false, "error": err }),
    };

    let out_str = Zeroizing::new(response.to_string());
    CString::new(out_str.as_str())
        .unwrap_or_else(|_| CString::new(r#"{"ok":false,"error":"ERR_CSTRING"}"#).unwrap())
        .into_raw()
}

/// Frees a C string allocated by `sv_invoke`.
#[no_mangle]
pub unsafe extern "C" fn sv_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        let mut bytes = CString::from_raw(ptr).into_bytes();
        bytes.zeroize();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_kdf_and_aes_gcm_roundtrip() {
        let salt = generate_random_salt_b64();
        let key_argon = derive_master_key("MasterPass#2026", &salt, Some("argon2id")).unwrap();
        let key_pbkdf2 = derive_master_key("MasterPass#2026", &salt, Some("pbkdf2")).unwrap();
        assert_ne!(key_argon, key_pbkdf2);

        let secret_json = r#"{"items":[{"id":"1","title":"GitHub"}],"folders":[]}"#;
        let cipher = encrypt_vault(secret_json, &key_argon).unwrap();
        let plain = decrypt_vault(&cipher, &key_argon).unwrap();
        assert_eq!(plain, secret_json);
        assert!(decrypt_vault(&cipher, &key_pbkdf2).is_err());
    }

    #[test]
    fn test_totp_80bit_and_standard() {
        let r = generate_totp("MFRGGZDFMZTWQ2LK").unwrap();
        assert_eq!(r.code.len(), 6);
        assert!(r.code.chars().all(|c| c.is_ascii_digit()));
    }

    #[test]
    fn test_ffi_invoke_roundtrip() {
        let cmd = CString::new("compute_sha256").unwrap();
        let args = CString::new(r#"{"content":"securevault"}"#).unwrap();
        unsafe {
            let res_ptr = sv_invoke(cmd.as_ptr(), args.as_ptr());
            let res_str = CStr::from_ptr(res_ptr).to_str().unwrap().to_string();
            sv_free_string(res_ptr);
            let val: serde_json::Value = serde_json::from_str(&res_str).unwrap();
            assert_eq!(val["ok"], true);
            assert!(val["data"].as_str().unwrap().len() == 64);
        }
    }

    #[test]
    fn test_parse_otpauth_and_generators() {
        let parsed = parse_otpauth_uri("otpauth://totp/GitHub:novanjex?secret=jbswy3dpehpk3pxp&issuer=GitHub").unwrap();
        assert_eq!(parsed.issuer, "GitHub");
        assert_eq!(parsed.account, "novanjex");
        assert_eq!(parsed.secret, "JBSWY3DPEHPK3PXP");

        let steam_uri = parse_otpauth_uri("otpauth://totp/Steam:novanjex?secret=JBSWY3DPEHPK3PXP&issuer=Steam&digits=5&encoder=steam").unwrap();
        assert_eq!(steam_uri.issuer, "Steam");
        assert_eq!(steam_uri.account, "novanjex");
        assert_eq!(steam_uri.secret, "steam://JBSWY3DPEHPK3PXP");

        let steam_direct = parse_otpauth_uri("steam://jbsw y3dp ehpk 3pxp").unwrap();
        assert_eq!(steam_direct.issuer, "Steam");
        assert_eq!(steam_direct.secret, "steam://JBSWY3DPEHPK3PXP");

        let steam_code = generate_totp("steam://JBSWY3DPEHPK3PXP").unwrap();
        assert_eq!(steam_code.code.len(), 5);
        assert!(steam_code.code.bytes().all(|b| STEAM_CHARS.contains(&b)));
        assert!(steam_code.remaining >= 1 && steam_code.remaining <= 30);

        let pwd = generate_random_password(20, true, true, true, true, true).unwrap();
        assert_eq!(pwd.len(), 20);
        let phrase = generate_bip39_passphrase(5, "-", true);
        assert_eq!(phrase.split('-').count(), 5);
    }

    #[test]
    fn test_generate_random_password_constraints() {
        // All sets disabled must return an error instead of silently falling back
        assert!(generate_random_password(16, false, false, false, false, true).is_err());

        // Single set enabled must only contain characters from that set
        let digits_only = generate_random_password(32, false, false, true, false, false).unwrap();
        assert_eq!(digits_only.len(), 32);
        assert!(digits_only.chars().all(|c| c.is_ascii_digit()));

        // All sets enabled must guarantee at least one char from each set even at min length 8
        for _ in 0..30 {
            let p = generate_random_password(8, true, true, true, true, true).unwrap();
            assert_eq!(p.len(), 8);
            assert!(p.chars().any(|c| c.is_ascii_uppercase()));
            assert!(p.chars().any(|c| c.is_ascii_lowercase()));
            assert!(p.chars().any(|c| c.is_ascii_digit()));
            assert!(p.chars().any(|c| "!@#$%^&*-_+=?".contains(c)));
            assert!(!p.chars().any(|c| "0O1lI".contains(c)));
        }
    }

    #[test]
    fn test_normalize_webdav_url() {
        assert_eq!(
            normalize_webdav_url("https://dav.example.com/dav/SecureVault/").unwrap(),
            "https://dav.example.com/dav/SecureVault/vault.enc"
        );
        assert_eq!(
            normalize_webdav_url("https://dav.example.com/dav/SecureVault").unwrap(),
            "https://dav.example.com/dav/SecureVault/vault.enc"
        );
        assert_eq!(
            normalize_webdav_url("https://dav.example.com/dav/SecureVault/vault.enc").unwrap(),
            "https://dav.example.com/dav/SecureVault/vault.enc"
        );
        assert_eq!(
            normalize_webdav_url("https://dav.example.com").unwrap(),
            "https://dav.example.com/vault.enc"
        );
        assert_eq!(
            normalize_webdav_url("https://cloud.example.com/remote.php/dav/files/alice@example.com").unwrap(),
            "https://cloud.example.com/remote.php/dav/files/alice@example.com/vault.enc"
        );
        assert!(normalize_webdav_url("http://192.168.1.2/dav/").is_err());
    }

    #[test]
    fn test_totp_utf8_safety_and_non_default_params() {
        // Non-ASCII UTF-8 input must never panic on prefix slicing
        assert!(generate_totp("你好世界测试密钥").is_err());
        assert!(parse_otpauth_uri("你好世界不是合法二维码地址").is_err());

        // Multiline Base32 secret should normalize cleanly
        let multiline = generate_totp("JBSW Y3DP\r\nEHPK 3PXP\n").unwrap();
        assert_eq!(multiline.code.len(), 6);
        assert_eq!(multiline.period, 30);

        // Non-default SHA256 / 8-digit / 60s URI roundtrip
        let uri = "otpauth://totp/Corp:alice?secret=JBSWY3DPEHPK3PXP&algorithm=SHA256&digits=8&period=60";
        let parsed = parse_otpauth_uri(uri).unwrap();
        assert_eq!(parsed.issuer, "Corp");
        assert!(parsed.secret.starts_with("otpauth://totp/?"));
        let res = generate_totp(&parsed.secret).unwrap();
        assert_eq!(res.code.len(), 8);
        assert_eq!(res.period, 60);
        assert!(res.remaining <= 60);

        // BIP39 wordlist must have >= 2048 unique words and no duplicate words in a passphrase
        assert!(bip39_words::BIP39_WORDS.len() >= 2048);
        let phrase = generate_bip39_passphrase(10, "-", true);
        let parts: Vec<&str> = phrase.split('-').collect();
        assert_eq!(parts.len(), 10);
        let unique: std::collections::HashSet<&str> = parts.iter().copied().collect();
        assert_eq!(unique.len(), 10);
    }

    #[test]
    fn test_security_validations() {
        // PBKDF2 / Argon2 must reject empty or short salts (< 16 bytes)
        assert!(derive_master_key("secret", "", Some("pbkdf2")).is_err());
        assert!(derive_master_key("secret", &BASE64.encode([1u8; 8]), Some("pbkdf2")).is_err());

        // WebDAV URL validation must block prefix-spoofed HTTP hosts and embedded credentials
        assert!(validate_webdav_url("http://localhost.evil.com/dav/").is_err());
        assert!(validate_webdav_url("http://127.0.0.1.nip.io/dav/").is_err());
        assert!(validate_webdav_url("https://user:pass@dav.example.com/").is_err());
        assert!(validate_webdav_url("http://localhost:8080/dav/").is_ok());
        assert!(validate_webdav_url("http://127.0.0.1:8080/dav/").is_ok());

        // sv_invoke must reject invalid JSON instead of silently substituting "{}"
        let cmd = CString::new("save_vault_file").unwrap();
        let bad_json = CString::new("{invalid json").unwrap();
        unsafe {
            let ptr = sv_invoke(cmd.as_ptr(), bad_json.as_ptr());
            let resp: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(ptr).to_str().unwrap()).unwrap();
            sv_free_string(ptr);
            assert_eq!(resp["ok"], false);
            assert!(resp["error"].as_str().unwrap().starts_with("ERR_ARGS_JSON"));
        }

        // save_vault_file must refuse empty payload
        let tmp_dir = std::env::temp_dir().join("sv_test_empty_reject");
        assert!(save_vault_file(tmp_dir.to_str().unwrap(), "").is_err());
    }

    #[test]
    fn test_kdbx_roundtrip_and_utf8_edge_cases() {
        // Non-ASCII timestamp crossing byte 19 must not panic
        assert!(parse_iso_dt("2026年01月01日 12:00:00").is_none());
        assert!(parse_iso_dt("2026-01-01T12:34:56Z").is_some());

        // KDBX export + import roundtrip with non-ASCII history timestamp, 64 MiB Argon2id KDF, and Steam/SHA256 TOTP
        let kdbx_path = std::env::temp_dir().join("sv_test_roundtrip.kdbx");
        let payload = serde_json::json!({
            "items": [
                {
                    "title": "GitHub",
                    "username": "alice",
                    "password": "P@ssword123!",
                    "url": "https://github.com",
                    "folder": "工作",
                    "otpSecret": "JBSWY3DPEHPK3PXP",
                    "expiresAt": "2028-01-01",
                    "passwordHistory": [{ "password": "old", "changedAt": "2026年01月01日 12:00:00" }]
                },
                {
                    "title": "Steam",
                    "username": "gamer",
                    "password": "steam-pass",
                    "folder": "工作",
                    "otpSecret": "steam://JBSWY3DPEHPK3PXP"
                },
                {
                    "title": "Corp",
                    "username": "bob",
                    "password": "corp-pass",
                    "folder": "工作",
                    "otpSecret": "otpauth://totp/?secret=JBSWY3DPEHPK3PXP&algorithm=SHA256&digits=8&period=60"
                }
            ]
        })
        .to_string();
        export_kdbx(kdbx_path.to_str().unwrap(), &payload, "kdbx-pass").unwrap();

        // Verify KDBX4 header uses 64 MiB (67,108,864 bytes) for Argon2id
        {
            use keepass::config::KdfConfig;
            use keepass::{Database, DatabaseKey};
            let mut f = File::open(&kdbx_path).unwrap();
            let db = Database::open(&mut f, DatabaseKey::new().with_password("kdbx-pass")).unwrap();
            match db.config.kdf_config {
                KdfConfig::Argon2id { memory, .. } => assert_eq!(memory, 64 * 1024 * 1024),
                other => panic!("expected Argon2id KDF, got {:?}", other),
            }
        }

        let imported: serde_json::Value =
            serde_json::from_str(&import_kdbx(kdbx_path.to_str().unwrap(), "kdbx-pass").unwrap())
                .unwrap();
        let _ = fs::remove_file(&kdbx_path);
        assert_eq!(imported["items"][0]["title"], "GitHub");
        assert_eq!(imported["items"][0]["password"], "P@ssword123!");
        let otp0 = imported["items"][0]["custom"]["otp"].as_str().unwrap();
        let otp1 = imported["items"][1]["custom"]["otp"].as_str().unwrap();
        let otp2 = imported["items"][2]["custom"]["otp"].as_str().unwrap();
        assert_eq!(parse_otpauth_uri(otp0).unwrap().secret, "JBSWY3DPEHPK3PXP");
        assert_eq!(parse_otpauth_uri(otp1).unwrap().secret, "steam://JBSWY3DPEHPK3PXP");
        assert_eq!(
            parse_otpauth_uri(otp2).unwrap().secret,
            "otpauth://totp/?secret=JBSWY3DPEHPK3PXP&algorithm=SHA256&digits=8&period=60"
        );
        // Ensure all 3 roundtripped OTP URIs still generate valid codes
        assert_eq!(generate_totp(otp0).unwrap().code.len(), 6);
        assert_eq!(generate_totp(otp1).unwrap().code.len(), 5);
        assert_eq!(generate_totp(otp2).unwrap().code.len(), 8);

        // UTF-16LE BOM stripping in read_export_file
        let bom_path = std::env::temp_dir().join("sv_test_bom.txt");
        let mut utf16 = vec![0xFFu8, 0xFEu8];
        for ch in "hello".encode_utf16() {
            utf16.extend_from_slice(&ch.to_le_bytes());
        }
        fs::write(&bom_path, &utf16).unwrap();
        let text = read_export_file(bom_path.to_str().unwrap()).unwrap();
        let _ = fs::remove_file(&bom_path);
        assert_eq!(text, "hello");
    }

    #[test]
    fn test_kdbx_keyfile_import_password_plus_keyfile_and_keyfile_only() {
        use keepass::db::{Database, Entry, Node, Value};
        use keepass::DatabaseKey;

        let kf_path = std::env::temp_dir().join("sv_test_keyfile.key");
        let db1_path = std::env::temp_dir().join("sv_test_kf_and_pwd.kdbx");
        let db2_path = std::env::temp_dir().join("sv_test_kf_only.kdbx");
        fs::write(&kf_path, b"0123456789abcdef0123456789abcdef").unwrap();

        let make_db = || {
            let mut db = Database::new(Default::default());
            let mut e = Entry::new();
            e.fields.insert("Title".into(), Value::Unprotected("KeyfileItem".into()));
            e.fields.insert("Password".into(), Value::Protected("kf-secret".as_bytes().to_vec().into()));
            db.root.children.push(Node::Entry(e));
            db
        };

        // 1. Password + Keyfile
        let mut kf1 = File::open(&kf_path).unwrap();
        let key1 = DatabaseKey::new().with_password("combo-pass").with_keyfile(&mut kf1).unwrap();
        let mut f1 = File::create(&db1_path).unwrap();
        make_db().save(&mut f1, key1).unwrap();
        drop(f1);

        // Wrong: password only must fail
        assert!(import_kdbx_with_keyfile(db1_path.to_str().unwrap(), "combo-pass", None).is_err());
        // Right: password + keyfile must succeed
        let out1: serde_json::Value = serde_json::from_str(
            &import_kdbx_with_keyfile(db1_path.to_str().unwrap(), "combo-pass", Some(kf_path.to_str().unwrap())).unwrap()
        ).unwrap();
        assert_eq!(out1["items"][0]["title"], "KeyfileItem");

        // 2. Keyfile only (empty password)
        let mut kf2 = File::open(&kf_path).unwrap();
        let key2 = DatabaseKey::new().with_keyfile(&mut kf2).unwrap();
        let mut f2 = File::create(&db2_path).unwrap();
        make_db().save(&mut f2, key2).unwrap();
        drop(f2);

        let out2: serde_json::Value = serde_json::from_str(
            &import_kdbx_with_keyfile(db2_path.to_str().unwrap(), "", Some(kf_path.to_str().unwrap())).unwrap()
        ).unwrap();
        assert_eq!(out2["items"][0]["password"], "kf-secret");

        let _ = fs::remove_file(&kf_path);
        let _ = fs::remove_file(&db1_path);
        let _ = fs::remove_file(&db2_path);
    }

    #[test]
    fn test_webdav_local_roundtrip() {
        use std::io::{BufRead, BufReader};
        use std::net::TcpListener;
        use std::sync::{Arc, Mutex};

        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let stored: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
        let stored_srv = stored.clone();

        let srv = std::thread::spawn(move || {
            for _ in 0..4 {
                let (mut stream, _) = listener.accept().unwrap();
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut req_line = String::new();
                reader.read_line(&mut req_line).unwrap();
                let method = req_line.split_whitespace().next().unwrap_or("");
                let mut content_len: usize = 0;
                loop {
                    let mut line = String::new();
                    reader.read_line(&mut line).unwrap();
                    let t = line.trim();
                    if t.is_empty() {
                        break;
                    }
                    if let Some((k, v)) = t.split_once(':') {
                        if k.eq_ignore_ascii_case("content-length") {
                            content_len = v.trim().parse().unwrap_or(0);
                        }
                    }
                }
                let mut body = vec![0u8; content_len];
                if content_len > 0 {
                    reader.read_exact(&mut body).unwrap();
                }
                let resp = match method {
                    "PUT" => {
                        *stored_srv.lock().unwrap() = Some(String::from_utf8(body).unwrap());
                        "HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_string()
                    }
                    "HEAD" => {
                        let guard = stored_srv.lock().unwrap();
                        if let Some(ref s) = *guard {
                            format!("HTTP/1.1 200 OK\r\nETag: \"v1\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", s.len())
                        } else {
                            "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_string()
                        }
                    }
                    "GET" => {
                        let guard = stored_srv.lock().unwrap();
                        if let Some(ref s) = *guard {
                            format!("HTTP/1.1 200 OK\r\nETag: \"v1\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}", s.len(), s)
                        } else {
                            "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_string()
                        }
                    }
                    _ => "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_string(),
                };
                stream.write_all(resp.as_bytes()).unwrap();
            }
        });

        let tmp_dir = std::env::temp_dir().join("sv_test_webdav_local");
        let _ = fs::create_dir_all(&tmp_dir);
        save_vault_file(tmp_dir.to_str().unwrap(), "cipher-payload-v1").unwrap();

        let url = format!("http://{}/dav/", addr);
        let stat_before = webdav_stat(&url, "u", "p").unwrap();
        assert!(!stat_before.exists);

        let stat_up = webdav_upload(tmp_dir.to_str().unwrap(), &url, "u", "p").unwrap();
        assert!(stat_up.exists);
        assert_eq!(stat_up.etag.as_deref(), Some("v1"));

        let dl = webdav_download(&url, "u", "p").unwrap();
        assert_eq!(dl.content, "cipher-payload-v1");

        srv.join().unwrap();
        let _ = fs::remove_dir_all(&tmp_dir);
    }
}
