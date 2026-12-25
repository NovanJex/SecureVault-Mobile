//! Zero-dependency batch 2FA importer supporting:
//! - Google Authenticator migration QR (`otpauth-migration://offline?data=...`)
//! - Aegis Authenticator JSON (unencrypted)
//! - 2FAS Auth JSON / `.2fas` (unencrypted)
//! - Ente Auth / FreeOTP+ / generic `otpauth://` & `steam://` URI lists (`.txt`)
//! - Generic JSON token arrays (Raivo / custom exports)

use crate::{normalize_totp_secret, parse_otpauth_uri, url_decode_simple, ParsedOtpUri};
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashSet;

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct BatchTotpImportResult {
    pub source: String,
    pub tokens: Vec<ParsedOtpUri>,
    pub skipped_hotp: usize,
    pub skipped_invalid: usize,
}

const BASE32_ALPHABET: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

fn encode_base32_nopad(data: &[u8]) -> String {
    if data.is_empty() {
        return String::new();
    }
    let mut out = String::with_capacity((data.len() * 8 + 4) / 5);
    let mut buf: u32 = 0;
    let mut bits: u32 = 0;
    for &b in data {
        buf = (buf << 8) | (b as u32);
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            let idx = ((buf >> bits) & 0x1F) as usize;
            out.push(BASE32_ALPHABET[idx] as char);
        }
    }
    if bits > 0 {
        let idx = ((buf << (5 - bits)) & 0x1F) as usize;
        out.push(BASE32_ALPHABET[idx] as char);
    }
    out
}

fn read_varint(buf: &[u8], pos: &mut usize) -> Option<u64> {
    let mut result: u64 = 0;
    let mut shift: u32 = 0;
    while *pos < buf.len() && shift < 64 {
        let b = buf[*pos];
        *pos += 1;
        result |= ((b & 0x7F) as u64) << shift;
        if (b & 0x80) == 0 {
            return Some(result);
        }
        shift += 7;
    }
    None
}

fn read_len_delimited<'a>(buf: &'a [u8], pos: &mut usize) -> Option<&'a [u8]> {
    let raw_len = read_varint(buf, pos)?;
    let len = usize::try_from(raw_len).ok()?;
    let end = pos.checked_add(len)?;
    if end > buf.len() {
        return None;
    }
    let slice = &buf[*pos..end];
    *pos = end;
    Some(slice)
}

fn skip_wire_field(buf: &[u8], pos: &mut usize, wire_type: u64) -> Option<()> {
    match wire_type {
        0 => {
            read_varint(buf, pos)?;
            Some(())
        }
        1 => {
            let end = pos.checked_add(8)?;
            if end > buf.len() {
                return None;
            }
            *pos = end;
            Some(())
        }
        2 => {
            read_len_delimited(buf, pos)?;
            Some(())
        }
        5 => {
            let end = pos.checked_add(4)?;
            if end > buf.len() {
                return None;
            }
            *pos = end;
            Some(())
        }
        _ => None,
    }
}

fn format_stored_secret(
    clean_b32: &str,
    is_steam: bool,
    algo: &str,
    digits: usize,
    period: u64,
) -> Result<String, String> {
    if clean_b32.is_empty() {
        return Err("empty secret".into());
    }
    totp_rs::Secret::Encoded(clean_b32.to_string())
        .to_bytes()
        .map_err(|e| format!("ERR_TOTP_KEY: {}", e))?;

    if is_steam {
        return Ok(format!("steam://{}", clean_b32));
    }
    let algo_norm = match algo.trim().to_ascii_uppercase().as_str() {
        "SHA256" | "SHA-256" => "SHA256",
        "SHA512" | "SHA-512" => "SHA512",
        _ => "SHA1",
    };
    let digits_norm = if digits == 8 { 8 } else { 6 };
    let period_norm = if (10..=120).contains(&period) {
        period
    } else {
        30
    };
    if algo_norm != "SHA1" || digits_norm != 6 || period_norm != 30 {
        Ok(format!(
            "otpauth://totp/?secret={}&algorithm={}&digits={}&period={}",
            clean_b32, algo_norm, digits_norm, period_norm
        ))
    } else {
        Ok(clean_b32.to_string())
    }
}

fn decode_ga_otp_params(
    buf: &[u8],
    skipped_hotp: &mut usize,
    skipped_invalid: &mut usize,
) -> Option<ParsedOtpUri> {
    let mut pos = 0usize;
    let mut secret_bytes: Vec<u8> = Vec::new();
    let mut name = String::new();
    let mut issuer = String::new();
    let mut algorithm: u64 = 1; // SHA1
    let mut digits_enum: u64 = 1; // 6 digits
    let mut otp_type: u64 = 2; // TOTP

    while pos < buf.len() {
        let tag = read_varint(buf, &mut pos)?;
        let field_num = tag >> 3;
        let wire_type = tag & 0x07;
        match (field_num, wire_type) {
            (1, 2) => {
                let Some(slice) = read_len_delimited(buf, &mut pos) else {
                    *skipped_invalid += 1;
                    return None;
                };
                secret_bytes = slice.to_vec();
            }
            (2, 2) => {
                let Some(slice) = read_len_delimited(buf, &mut pos) else {
                    *skipped_invalid += 1;
                    return None;
                };
                name = String::from_utf8_lossy(slice).into_owned();
            }
            (3, 2) => {
                let Some(slice) = read_len_delimited(buf, &mut pos) else {
                    *skipped_invalid += 1;
                    return None;
                };
                issuer = String::from_utf8_lossy(slice).into_owned();
            }
            (4, 0) => {
                algorithm = read_varint(buf, &mut pos)?;
            }
            (5, 0) => {
                digits_enum = read_varint(buf, &mut pos)?;
            }
            (6, 0) => {
                otp_type = read_varint(buf, &mut pos)?;
            }
            _ => {
                skip_wire_field(buf, &mut pos, wire_type)?;
            }
        }
    }

    // type 1 == HOTP
    if otp_type == 1 {
        *skipped_hotp += 1;
        return None;
    }

    if secret_bytes.is_empty() {
        *skipped_invalid += 1;
        return None;
    }

    let b32 = encode_base32_nopad(&secret_bytes);
    let algo_str = match algorithm {
        2 => "SHA256",
        3 => "SHA512",
        _ => "SHA1",
    };
    let digits = if digits_enum == 2 { 8 } else { 6 };

    let stored_secret = match format_stored_secret(&b32, false, algo_str, digits, 30) {
        Ok(s) => s,
        Err(_) => {
            *skipped_invalid += 1;
            return None;
        }
    };

    let (parsed_issuer, account) = if let Some((iss, acc)) = name.split_once(':') {
        let final_iss = if issuer.trim().is_empty() {
            iss.trim().to_string()
        } else {
            issuer.trim().to_string()
        };
        (final_iss, acc.trim().to_string())
    } else {
        let final_iss = if issuer.trim().is_empty() {
            if name.trim().is_empty() {
                "两步验证".to_string()
            } else {
                name.trim().to_string()
            }
        } else {
            issuer.trim().to_string()
        };
        let acc = if final_iss == name.trim() {
            String::new()
        } else {
            name.trim().to_string()
        };
        (final_iss, acc)
    };

    Some(ParsedOtpUri {
        issuer: parsed_issuer,
        account,
        secret: stored_secret,
    })
}

fn decode_base64_flexible(raw: &str) -> Result<Vec<u8>, String> {
    let cleaned: String = raw
        .trim()
        .chars()
        .filter(|c| !c.is_whitespace())
        .map(|c| match c {
            '-' => '+',
            '_' => '/',
            other => other,
        })
        .collect();
    let pad = (4 - (cleaned.len() % 4)) % 4;
    let mut padded = cleaned;
    for _ in 0..pad {
        padded.push('=');
    }
    base64::engine::general_purpose::STANDARD
        .decode(padded.as_bytes())
        .map_err(|e| format!("ERR_OTP_MIGRATION_B64: {}", e))
}

fn parse_ga_migration_uri_into(
    uri: &str,
    tokens: &mut Vec<ParsedOtpUri>,
    skipped_hotp: &mut usize,
    skipped_invalid: &mut usize,
) -> Result<(), String> {
    let query = uri
        .split_once('?')
        .map(|(_, q)| q)
        .ok_or_else(|| "ERR_OTP_MIGRATION_URI: 缺少 data 参数".to_string())?;
    let mut data_val = String::new();
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=') {
            if k.eq_ignore_ascii_case("data") {
                data_val = url_decode_simple(v);
                break;
            }
        }
    }
    if data_val.trim().is_empty() {
        return Err("ERR_OTP_MIGRATION_URI: 迁移数据为空".to_string());
    }
    // Note: some QR scanners turn '+' into space in query strings
    let normalized_b64 = data_val.replace(' ', "+");
    let payload = decode_base64_flexible(&normalized_b64)?;

    let mut pos = 0usize;
    while pos < payload.len() {
        let Some(tag) = read_varint(&payload, &mut pos) else {
            break;
        };
        let field_num = tag >> 3;
        let wire_type = tag & 0x07;
        if field_num == 1 && wire_type == 2 {
            let Some(slice) = read_len_delimited(&payload, &mut pos) else {
                break;
            };
            if let Some(tok) = decode_ga_otp_params(slice, skipped_hotp, skipped_invalid) {
                tokens.push(tok);
            }
        } else if skip_wire_field(&payload, &mut pos, wire_type).is_none() {
            break;
        }
    }
    Ok(())
}

fn dedup_key(secret: &str) -> String {
    let s = secret.trim();
    if let Some(rest) = s
        .strip_prefix("steam://")
        .or_else(|| s.strip_prefix("STEAM://"))
    {
        return format!("steam:{}", normalize_totp_secret(rest));
    }
    if s.to_ascii_lowercase().starts_with("otpauth://") {
        if let Some((_, query)) = s.split_once('?') {
            for pair in query.split('&') {
                if let Some((k, v)) = pair.split_once('=') {
                    if k.eq_ignore_ascii_case("secret") {
                        return normalize_totp_secret(&url_decode_simple(v));
                    }
                }
            }
        }
    }
    normalize_totp_secret(s)
}

fn parse_aegis_entries(
    entries: &[Value],
    tokens: &mut Vec<ParsedOtpUri>,
    skipped_hotp: &mut usize,
    skipped_invalid: &mut usize,
) {
    for entry in entries {
        let typ = entry
            .get("type")
            .and_then(|v| v.as_str())
            .unwrap_or("totp")
            .to_ascii_lowercase();
        if typ == "hotp" {
            *skipped_hotp += 1;
            continue;
        }
        let is_steam = typ == "steam";
        if typ != "totp" && !is_steam {
            *skipped_invalid += 1;
            continue;
        }
        let info = entry.get("info").unwrap_or(entry);
        let raw_sec = info
            .get("secret")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        let clean = normalize_totp_secret(raw_sec);
        let algo = info.get("algo").and_then(|v| v.as_str()).unwrap_or("SHA1");
        let digits = info.get("digits").and_then(|v| v.as_u64()).unwrap_or(6) as usize;
        let period = info.get("period").and_then(|v| v.as_u64()).unwrap_or(30);

        match format_stored_secret(&clean, is_steam, algo, digits, period) {
            Ok(secret) => {
                let mut issuer = entry
                    .get("issuer")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_string();
                let account = entry
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_string();
                if issuer.is_empty() {
                    issuer = if account.is_empty() {
                        "两步验证".to_string()
                    } else {
                        account.clone()
                    };
                }
                tokens.push(ParsedOtpUri {
                    issuer: issuer.clone(),
                    account: if account == issuer { String::new() } else { account },
                    secret,
                });
            }
            Err(_) => *skipped_invalid += 1,
        }
    }
}

fn parse_2fas_services(
    services: &[Value],
    tokens: &mut Vec<ParsedOtpUri>,
    skipped_hotp: &mut usize,
    skipped_invalid: &mut usize,
) {
    for svc in services {
        let otp = svc.get("otp");
        let token_type = otp
            .and_then(|o| o.get("tokenType"))
            .and_then(|v| v.as_str())
            .unwrap_or("TOTP")
            .to_ascii_uppercase();
        if token_type == "HOTP" {
            *skipped_hotp += 1;
            continue;
        }
        let is_steam = token_type == "STEAM";
        let raw_sec = svc
            .get("secret")
            .and_then(|v| v.as_str())
            .or_else(|| otp.and_then(|o| o.get("secret")).and_then(|v| v.as_str()))
            .unwrap_or("");
        let clean = normalize_totp_secret(raw_sec);
        let algo = otp
            .and_then(|o| o.get("algorithm"))
            .and_then(|v| v.as_str())
            .unwrap_or("SHA1");
        let digits = otp
            .and_then(|o| o.get("digits"))
            .and_then(|v| v.as_u64())
            .unwrap_or(6) as usize;
        let period = otp
            .and_then(|o| o.get("period"))
            .and_then(|v| v.as_u64())
            .unwrap_or(30);

        match format_stored_secret(&clean, is_steam, algo, digits, period) {
            Ok(secret) => {
                let svc_name = svc
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim();
                let otp_issuer = otp
                    .and_then(|o| o.get("issuer"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim();
                let account = otp
                    .and_then(|o| o.get("account"))
                    .and_then(|v| v.as_str())
                    .or_else(|| otp.and_then(|o| o.get("label")).and_then(|v| v.as_str()))
                    .unwrap_or("")
                    .trim()
                    .to_string();
                let issuer = if !svc_name.is_empty() {
                    svc_name.to_string()
                } else if !otp_issuer.is_empty() {
                    otp_issuer.to_string()
                } else if !account.is_empty() {
                    account.clone()
                } else {
                    "两步验证".to_string()
                };
                tokens.push(ParsedOtpUri {
                    issuer: issuer.clone(),
                    account: if account == issuer { String::new() } else { account },
                    secret,
                });
            }
            Err(_) => *skipped_invalid += 1,
        }
    }
}

fn parse_generic_json_array(
    arr: &[Value],
    tokens: &mut Vec<ParsedOtpUri>,
    skipped_hotp: &mut usize,
    skipped_invalid: &mut usize,
) {
    for entry in arr {
        if let Some(uri) = entry.as_str() {
            if uri.to_ascii_lowercase().starts_with("otpauth://hotp/") {
                *skipped_hotp += 1;
            } else if let Ok(tok) = parse_otpauth_uri(uri) {
                tokens.push(tok);
            } else {
                *skipped_invalid += 1;
            }
            continue;
        }
        let kind = entry
            .get("kind")
            .or_else(|| entry.get("type"))
            .and_then(|v| v.as_str())
            .unwrap_or("totp")
            .to_ascii_lowercase();
        if kind == "hotp" {
            *skipped_hotp += 1;
            continue;
        }
        if let Some(uri) = entry.get("uri").and_then(|v| v.as_str()) {
            if uri.to_ascii_lowercase().starts_with("otpauth://hotp/") {
                *skipped_hotp += 1;
            } else if let Ok(tok) = parse_otpauth_uri(uri) {
                tokens.push(tok);
            } else {
                *skipped_invalid += 1;
            }
            continue;
        }
        let raw_sec = entry
            .get("secret")
            .or_else(|| entry.get("otpSecret"))
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if raw_sec.trim().to_ascii_lowercase().starts_with("otpauth://")
            || raw_sec.trim().to_ascii_lowercase().starts_with("steam://")
        {
            if let Ok(tok) = parse_otpauth_uri(raw_sec) {
                tokens.push(tok);
            } else {
                *skipped_invalid += 1;
            }
            continue;
        }
        let clean = normalize_totp_secret(raw_sec);
        let algo = entry
            .get("algorithm")
            .or_else(|| entry.get("algo"))
            .and_then(|v| v.as_str())
            .unwrap_or("SHA1");
        let digits = entry
            .get("digits")
            .and_then(|v| v.as_u64())
            .unwrap_or(6) as usize;
        let period = entry
            .get("period")
            .or_else(|| entry.get("timer"))
            .and_then(|v| v.as_u64())
            .unwrap_or(30);

        match format_stored_secret(&clean, kind == "steam", algo, digits, period) {
            Ok(secret) => {
                let issuer = entry
                    .get("issuer")
                    .or_else(|| entry.get("name"))
                    .or_else(|| entry.get("title"))
                    .or_else(|| entry.get("service"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_string();
                let account = entry
                    .get("account")
                    .or_else(|| entry.get("username"))
                    .or_else(|| entry.get("label"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .trim()
                    .to_string();
                let final_issuer = if issuer.is_empty() {
                    if account.is_empty() {
                        "两步验证".to_string()
                    } else {
                        account.clone()
                    }
                } else {
                    issuer
                };
                tokens.push(ParsedOtpUri {
                    issuer: final_issuer.clone(),
                    account: if account == final_issuer {
                        String::new()
                    } else {
                        account
                    },
                    secret,
                });
            }
            Err(_) => *skipped_invalid += 1,
        }
    }
}

pub fn parse_batch_totp_import(content: &str) -> Result<BatchTotpImportResult, String> {
    let trimmed = content.trim_start_matches('\u{feff}').trim();
    if trimmed.is_empty() {
        return Err("ERR_TOTP_EMPTY: 导入内容为空".to_string());
    }

    let mut raw_tokens: Vec<ParsedOtpUri> = Vec::new();
    let mut skipped_hotp = 0usize;
    let mut skipped_invalid = 0usize;
    let source: String;

    // 1. Google Authenticator migration URI (single or multi-line)
    if trimmed
        .to_ascii_lowercase()
        .starts_with("otpauth-migration://")
    {
        source = "google_migration".to_string();
        for line in trimmed.lines() {
            let l = line.trim();
            if l.is_empty() {
                continue;
            }
            if l.to_ascii_lowercase().starts_with("otpauth-migration://") {
                parse_ga_migration_uri_into(
                    l,
                    &mut raw_tokens,
                    &mut skipped_hotp,
                    &mut skipped_invalid,
                )?;
            } else if l.to_ascii_lowercase().starts_with("otpauth://hotp/") {
                skipped_hotp += 1;
            } else if let Ok(tok) = parse_otpauth_uri(l) {
                raw_tokens.push(tok);
            } else {
                skipped_invalid += 1;
            }
        }
    } else if trimmed.starts_with('{') || trimmed.starts_with('[') {
        // 2. JSON formats (Aegis / 2FAS / Generic)
        let root: Value = serde_json::from_str(trimmed)
            .map_err(|e| format!("ERR_TOTP_JSON: JSON 解析失败 ({})", e))?;

        if let Some(obj) = root.as_object() {
            // Encrypted Aegis check
            if obj.get("db").and_then(|v| v.as_str()).is_some()
                && obj
                    .get("header")
                    .and_then(|h| h.get("slots"))
                    .is_some()
            {
                return Err(
                    "ERR_TOTP_ENCRYPTED: 该 Aegis 备份已加密，请在原应用中选择「明文 JSON」导出后再导入"
                        .to_string(),
                );
            }
            // Encrypted 2FAS check
            if obj
                .get("servicesEncrypted")
                .and_then(|v| v.as_str())
                .map(|s| !s.trim().is_empty())
                .unwrap_or(false)
                && obj
                    .get("services")
                    .and_then(|v| v.as_array())
                    .map(|a| a.is_empty())
                    .unwrap_or(true)
            {
                return Err(
                    "ERR_TOTP_ENCRYPTED: 该 2FAS 备份已加密，请在原应用中导出无密码备份后再导入"
                        .to_string(),
                );
            }

            if let Some(entries) = obj
                .get("db")
                .and_then(|db| db.get("entries"))
                .and_then(|v| v.as_array())
                .or_else(|| obj.get("entries").and_then(|v| v.as_array()))
            {
                source = "aegis".to_string();
                parse_aegis_entries(entries, &mut raw_tokens, &mut skipped_hotp, &mut skipped_invalid);
            } else if let Some(services) = obj.get("services").and_then(|v| v.as_array()) {
                source = "2fas".to_string();
                parse_2fas_services(services, &mut raw_tokens, &mut skipped_hotp, &mut skipped_invalid);
            } else if let Some(arr) = obj
                .get("standaloneTotps")
                .or_else(|| obj.get("tokens"))
                .or_else(|| obj.get("accounts"))
                .or_else(|| obj.get("items"))
                .and_then(|v| v.as_array())
            {
                source = "json".to_string();
                parse_generic_json_array(arr, &mut raw_tokens, &mut skipped_hotp, &mut skipped_invalid);
            } else {
                return Err("ERR_TOTP_FORMAT: 未识别到支持的 2FA JSON 结构".to_string());
            }
        } else if let Some(arr) = root.as_array() {
            source = "json".to_string();
            parse_generic_json_array(arr, &mut raw_tokens, &mut skipped_hotp, &mut skipped_invalid);
        } else {
            return Err("ERR_TOTP_FORMAT: 不支持的 JSON 根节点".to_string());
        }
    } else {
        // 3. Plain text URI list (Ente Auth / FreeOTP+ / Aegis .txt)
        source = "uri_list".to_string();
        for line in trimmed.lines() {
            let l = line.trim();
            if l.is_empty() || l.starts_with('#') {
                continue;
            }
            let lower = l.to_ascii_lowercase();
            if lower.starts_with("otpauth-migration://") {
                if parse_ga_migration_uri_into(
                    l,
                    &mut raw_tokens,
                    &mut skipped_hotp,
                    &mut skipped_invalid,
                )
                .is_err()
                {
                    skipped_invalid += 1;
                }
            } else if lower.starts_with("otpauth://hotp/") {
                skipped_hotp += 1;
            } else if let Ok(tok) = parse_otpauth_uri(l) {
                raw_tokens.push(tok);
            } else {
                skipped_invalid += 1;
            }
        }
    }

    // Deduplicate within batch by normalized secret
    let mut seen: HashSet<String> = HashSet::new();
    let mut tokens: Vec<ParsedOtpUri> = Vec::new();
    for tok in raw_tokens {
        let k = dedup_key(&tok.secret);
        if !k.is_empty() && seen.insert(k) {
            tokens.push(tok);
        }
    }

    if tokens.is_empty() {
        if skipped_hotp > 0 {
            return Err(format!(
                "ERR_TOTP_ONLY_HOTP: 仅包含 {} 个计数器型（HOTP）令牌，暂仅支持时间型 TOTP",
                skipped_hotp
            ));
        }
        return Err("ERR_TOTP_EMPTY: 未在内容中识别到有效的 2FA 令牌".to_string());
    }

    Ok(BatchTotpImportResult {
        source,
        tokens,
        skipped_hotp,
        skipped_invalid,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encode_varint(mut v: u64, out: &mut Vec<u8>) {
        loop {
            let mut b = (v & 0x7F) as u8;
            v >>= 7;
            if v != 0 {
                b |= 0x80;
            }
            out.push(b);
            if v == 0 {
                break;
            }
        }
    }

    fn push_bytes_field(field_num: u64, data: &[u8], out: &mut Vec<u8>) {
        encode_varint((field_num << 3) | 2, out);
        encode_varint(data.len() as u64, out);
        out.extend_from_slice(data);
    }

    fn push_varint_field(field_num: u64, val: u64, out: &mut Vec<u8>) {
        encode_varint(field_num << 3, out);
        encode_varint(val, out);
    }

    #[test]
    fn test_google_migration_uri_parsing_and_hotp_skip() {
        // Build OtpParameters #1: TOTP SHA1 6-digit ("Hello!" -> JBSWY3DPEHPK3PXP? wait: b"12345678901234567890" -> GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ)
        let mut p1 = Vec::new();
        push_bytes_field(1, b"12345678901234567890", &mut p1);
        push_bytes_field(2, b"GitHub:dev@example.com", &mut p1);
        push_bytes_field(3, b"GitHub", &mut p1);
        push_varint_field(4, 1, &mut p1); // SHA1
        push_varint_field(5, 1, &mut p1); // 6 digits
        push_varint_field(6, 2, &mut p1); // TOTP

        // Build OtpParameters #2: TOTP SHA256 8-digit
        let mut p2 = Vec::new();
        push_bytes_field(1, b"ABCDEFGHIJ", &mut p2);
        push_bytes_field(2, b"ops@cloud.io", &mut p2);
        push_bytes_field(3, b"Cloudflare", &mut p2);
        push_varint_field(4, 2, &mut p2); // SHA256
        push_varint_field(5, 2, &mut p2); // 8 digits
        push_varint_field(6, 2, &mut p2); // TOTP

        // Build OtpParameters #3: HOTP (should be skipped)
        let mut p3 = Vec::new();
        push_bytes_field(1, b"HOTPSECRET", &mut p3);
        push_bytes_field(2, b"legacy", &mut p3);
        push_varint_field(6, 1, &mut p3); // HOTP

        let mut payload = Vec::new();
        push_bytes_field(1, &p1, &mut payload);
        push_bytes_field(1, &p2, &mut payload);
        push_bytes_field(1, &p3, &mut payload);

        let b64 = base64::engine::general_purpose::STANDARD.encode(&payload);
        let encoded = b64.replace('+', "%2B").replace('/', "%2F").replace('=', "%3D");
        let uri = format!("otpauth-migration://offline?data={}", encoded);

        let res = parse_batch_totp_import(&uri).unwrap();
        assert_eq!(res.source, "google_migration");
        assert_eq!(res.tokens.len(), 2);
        assert_eq!(res.skipped_hotp, 1);
        assert_eq!(res.tokens[0].issuer, "GitHub");
        assert_eq!(res.tokens[0].account, "dev@example.com");
        assert_eq!(res.tokens[0].secret, "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ");
        assert_eq!(res.tokens[1].issuer, "Cloudflare");
        assert!(res.tokens[1].secret.contains("algorithm=SHA256&digits=8"));
    }

    #[test]
    fn test_aegis_and_2fas_and_txt_import() {
        let aegis = r#"{
            "version": 1,
            "db": {
                "version": 2,
                "entries": [
                    { "type": "totp", "name": "alice@test.com", "issuer": "AWS", "info": { "secret": "JBSWY3DPEHPK3PXP", "algo": "SHA1", "digits": 6, "period": 30 } },
                    { "type": "steam", "name": "gamer", "issuer": "Steam", "info": { "secret": "MFRGGZDFMZTWQ2LK", "algo": "SHA1", "digits": 5, "period": 30 } },
                    { "type": "hotp", "name": "old", "issuer": "Old", "info": { "secret": "JBSWY3DPEHPK3PXP", "algo": "SHA1", "digits": 6 } }
                ]
            }
        }"#;
        let r1 = parse_batch_totp_import(aegis).unwrap();
        assert_eq!(r1.source, "aegis");
        assert_eq!(r1.tokens.len(), 2);
        assert_eq!(r1.skipped_hotp, 1);
        assert!(r1.tokens[1].secret.starts_with("steam://"));

        let twofas = r#"{
            "services": [
                { "name": "Discord", "secret": "JBSWY3DPEHPK3PXP", "otp": { "account": "tim#1234", "tokenType": "TOTP", "algorithm": "SHA1", "digits": 6, "period": 30 } }
            ]
        }"#;
        let r2 = parse_batch_totp_import(twofas).unwrap();
        assert_eq!(r2.source, "2fas");
        assert_eq!(r2.tokens.len(), 1);
        assert_eq!(r2.tokens[0].issuer, "Discord");
        assert_eq!(r2.tokens[0].account, "tim#1234");

        let txt = "otpauth://totp/GitHub:dev?secret=JBSWY3DPEHPK3PXP&issuer=GitHub\nsteam://MFRGGZDFMZTWQ2LK\notpauth://hotp/Test?secret=JBSWY3DPEHPK3PXP\n";
        let r3 = parse_batch_totp_import(txt).unwrap();
        assert_eq!(r3.source, "uri_list");
        assert_eq!(r3.tokens.len(), 2);
        assert_eq!(r3.skipped_hotp, 1);

        let encrypted_aegis = r#"{ "header": { "slots": [] }, "db": "encrypted_blob" }"#;
        assert!(parse_batch_totp_import(encrypted_aegis)
            .unwrap_err()
            .contains("ERR_TOTP_ENCRYPTED"));
    }

    #[test]
    fn test_google_migration_malformed_varint_length_no_panic() {
        // Craft a payload with field 1 wire_type 2 and length = u64::MAX (0xFF..0x01)
        let mut malformed = Vec::new();
        malformed.push((1 << 3) | 2);
        encode_varint(u64::MAX, &mut malformed);
        malformed.extend_from_slice(b"abc");
        let b64 = base64::engine::general_purpose::STANDARD.encode(&malformed);
        let uri = format!("otpauth-migration://offline?data={}", b64);
        assert!(parse_batch_totp_import(&uri).is_err());
    }
}
