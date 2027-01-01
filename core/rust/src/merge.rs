//! Cross-platform 3-way / 2-way entry-level smart merge engine for SecureVault WebDAV sync.
//! Mirrors the Desktop merge contract 1:1.

use chrono::{DateTime, NaiveDate, NaiveDateTime, SecondsFormat, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

const TOMBSTONE_GC_MS: i64 = 90 * 86_400_000;
const MAX_PASSWORD_HISTORY: usize = 5;

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct MergeConflict {
    pub id: String,
    pub kind: String,
    pub local: Option<Value>,
    pub remote: Option<Value>,
    #[serde(default)]
    pub changed_fields: Vec<String>,
}

#[derive(Serialize, Deserialize, Debug, Clone, Default, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct MergeStats {
    pub auto_added_from_remote: usize,
    pub auto_updated_from_remote: usize,
    pub auto_deleted_from_remote: usize,
    pub local_only_kept: usize,
    pub conflict_count: usize,
}

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct MergeResult {
    pub merged_json: String,
    pub conflicts: Vec<MergeConflict>,
    pub stats: MergeStats,
}

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct ApplyResolutionsResult {
    pub final_json: String,
}

pub fn now_utc_iso() -> String {
    Utc::now().to_rfc3339_opts(SecondsFormat::Millis, true)
}

/// Parses RFC3339 / ISO-8601 UTC (with Z or offset) as well as legacy `YYYY-MM-DD HH:MM`.
pub fn parse_ts_ms(raw: &str) -> Option<i64> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }
    if let Ok(dt) = DateTime::parse_from_rfc3339(s) {
        return Some(dt.timestamp_millis());
    }
    const NAIVE_FORMATS: [&str; 6] = [
        "%Y-%m-%dT%H:%M:%S%.f",
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%d %H:%M:%S%.f",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%d %H:%M",
        "%Y-%m-%dT%H:%M",
    ];
    for fmt in NAIVE_FORMATS {
        if let Ok(ndt) = NaiveDateTime::parse_from_str(s, fmt) {
            return Some(ndt.and_utc().timestamp_millis());
        }
    }
    if let Ok(nd) = NaiveDate::parse_from_str(s, "%Y-%m-%d") {
        if let Some(ndt) = nd.and_hms_opt(0, 0, 0) {
            return Some(ndt.and_utc().timestamp_millis());
        }
    }
    None
}

pub fn normalize_folder_name(raw: Option<&str>) -> String {
    let trimmed = raw.unwrap_or("").trim();
    if trimmed.is_empty()
        || trimmed == "未分类"
        || trimmed == "未分组"
        || trimmed == "默认"
        || trimmed.eq_ignore_ascii_case("default")
        || trimmed.eq_ignore_ascii_case("uncategorized")
    {
        "默认".to_string()
    } else {
        trimmed.to_string()
    }
}

fn normalize_totp_secret(secret: &str) -> String {
    secret
        .trim()
        .to_uppercase()
        .replace([' ', '-', '\t', '\n', '\r'], "")
        .trim_end_matches('=')
        .to_string()
}

fn is_ignored_semantic_field(key: &str) -> bool {
    matches!(key, "strength" | "lastUsedAt" | "updatedAt" | "passwordHistory")
}

fn is_empty_semantic_value(key: &str, v: &Value) -> bool {
    match v {
        Value::Null => true,
        Value::String(s) => s.is_empty(),
        Value::Bool(false) => matches!(key, "isFavorite" | "favorite" | "ignoreSecurityWarning"),
        Value::Object(m) => m.is_empty() && key == "customFields",
        _ => false,
    }
}

fn canonical_field_value(key: &str, v: Option<&Value>) -> Value {
    if key == "folder" {
        let s = v.and_then(|val| val.as_str());
        return Value::String(normalize_folder_name(s));
    }
    match v {
        None => Value::Null,
        Some(val) if is_empty_semantic_value(key, val) => Value::Null,
        Some(val) => val.clone(),
    }
}

pub fn compute_changed_fields(a: &Value, b: &Value) -> Vec<String> {
    let obj_a = a.as_object();
    let obj_b = b.as_object();
    let mut keys: BTreeSet<&str> = BTreeSet::new();
    if let Some(m) = obj_a {
        for k in m.keys() {
            if !is_ignored_semantic_field(k) {
                keys.insert(k.as_str());
            }
        }
    }
    if let Some(m) = obj_b {
        for k in m.keys() {
            if !is_ignored_semantic_field(k) {
                keys.insert(k.as_str());
            }
        }
    }
    let mut changed = Vec::new();
    for k in keys {
        let va = canonical_field_value(k, obj_a.and_then(|m| m.get(k)));
        let vb = canonical_field_value(k, obj_b.and_then(|m| m.get(k)));
        if va != vb {
            changed.push(k.to_string());
        }
    }
    changed
}

pub fn item_semantic_eq(a: &Value, b: &Value) -> bool {
    compute_changed_fields(a, b).is_empty()
}

fn extract_history(item: &Value) -> Vec<(String, String)> {
    let mut out = Vec::new();
    if let Some(arr) = item.get("passwordHistory").and_then(|v| v.as_array()) {
        for entry in arr {
            let pw = entry
                .get("password")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if pw.is_empty() {
                continue;
            }
            let ts = entry
                .get("changedAt")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            out.push((pw, ts));
        }
    }
    out
}

fn merge_password_histories(
    primary: Vec<(String, String)>,
    secondary: Vec<(String, String)>,
) -> Vec<Value> {
    // Map password -> (changedAt, ts_ms, first_seen_order)
    let mut best: HashMap<String, (String, i64, usize)> = HashMap::new();
    let mut seq = 0usize;
    for (pw, ts) in primary.into_iter().chain(secondary.into_iter()) {
        if pw.is_empty() {
            continue;
        }
        let ms = parse_ts_ms(&ts).unwrap_or(i64::MIN);
        let order = seq;
        seq += 1;
        match best.get(&pw) {
            Some((_, prev_ms, _)) if *prev_ms >= ms => {}
            _ => {
                best.insert(pw, (ts, ms, order));
            }
        }
    }
    let mut entries: Vec<(String, String, i64, usize)> = best
        .into_iter()
        .map(|(pw, (ts, ms, order))| (pw, ts, ms, order))
        .collect();
    entries.sort_by(|a, b| b.2.cmp(&a.2).then_with(|| a.3.cmp(&b.3)));
    entries.truncate(MAX_PASSWORD_HISTORY);
    entries
        .into_iter()
        .map(|(pw, ts, _, _)| serde_json::json!({ "password": pw, "changedAt": ts }))
        .collect()
}

fn set_history_on_item(item: &mut Value, history: Vec<Value>) {
    if let Some(obj) = item.as_object_mut() {
        if history.is_empty() {
            obj.remove("passwordHistory");
        } else {
            obj.insert("passwordHistory".to_string(), Value::Array(history));
        }
    }
}

fn newer_ts_str(a: Option<&str>, b: Option<&str>) -> Option<String> {
    match (a.filter(|s| !s.trim().is_empty()), b.filter(|s| !s.trim().is_empty())) {
        (None, None) => None,
        (Some(x), None) => Some(x.to_string()),
        (None, Some(y)) => Some(y.to_string()),
        (Some(x), Some(y)) => {
            let mx = parse_ts_ms(x).unwrap_or(i64::MIN);
            let my = parse_ts_ms(y).unwrap_or(i64::MIN);
            if my > mx {
                Some(y.to_string())
            } else {
                Some(x.to_string())
            }
        }
    }
}

fn merge_equal_items(local: &Value, remote: &Value) -> Value {
    let mut merged = local.clone();
    if let (Some(l_obj), Some(r_obj)) = (merged.as_object_mut(), remote.as_object()) {
        // Preserve any unknown keys present on remote that local lacks
        for (k, v) in r_obj {
            if !l_obj.contains_key(k) {
                l_obj.insert(k.clone(), v.clone());
            }
        }
        if let Some(ts) = newer_ts_str(
            l_obj.get("updatedAt").and_then(|v| v.as_str()),
            r_obj.get("updatedAt").and_then(|v| v.as_str()),
        ) {
            l_obj.insert("updatedAt".to_string(), Value::String(ts));
        }
        if let Some(lu) = newer_ts_str(
            l_obj.get("lastUsedAt").and_then(|v| v.as_str()),
            r_obj.get("lastUsedAt").and_then(|v| v.as_str()),
        ) {
            l_obj.insert("lastUsedAt".to_string(), Value::String(lu));
        }
    }
    let hist = merge_password_histories(extract_history(local), extract_history(remote));
    set_history_on_item(&mut merged, hist);
    merged
}

fn item_id(v: &Value) -> Option<&str> {
    v.get("id")
        .and_then(|x| x.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
}

fn extract_items_map(root: &Value) -> (Vec<String>, HashMap<String, Value>) {
    let mut order = Vec::new();
    let mut map = HashMap::new();
    if let Some(arr) = root.get("items").and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(id) = item_id(item) {
                let id_owned = id.to_string();
                if !map.contains_key(&id_owned) {
                    order.push(id_owned.clone());
                }
                map.insert(id_owned, item.clone());
            }
        }
    }
    (order, map)
}

fn extract_tombstones(root: &Value) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    if let Some(obj) = root.get("tombstones").and_then(|v| v.as_object()) {
        for (k, v) in obj {
            if let Some(s) = v.as_str() {
                if !k.trim().is_empty() && !s.trim().is_empty() {
                    out.insert(k.clone(), s.to_string());
                }
            }
        }
    }
    out
}

fn record_tombstone(map: &mut BTreeMap<String, String>, id: &str, ts: &str) {
    let new_ms = parse_ts_ms(ts).unwrap_or(i64::MIN);
    match map.get(id) {
        Some(existing) if parse_ts_ms(existing).unwrap_or(i64::MIN) >= new_ms => {}
        _ => {
            map.insert(id.to_string(), ts.to_string());
        }
    }
}

fn folder_name_of(val: &Value) -> Option<String> {
    match val {
        Value::String(s) => Some(normalize_folder_name(Some(s))),
        Value::Object(obj) => obj
            .get("name")
            .and_then(|v| v.as_str())
            .map(|s| normalize_folder_name(Some(s))),
        _ => None,
    }
}

fn merge_folders(
    local_root: &Value,
    remote_root: &Value,
    base_root: Option<&Value>,
    merged_items: &[Value],
) -> Value {
    let mut referenced_folders: HashSet<String> = HashSet::new();
    for item in merged_items {
        let f = normalize_folder_name(item.get("folder").and_then(|v| v.as_str()));
        referenced_folders.insert(f);
    }

    let collect = |root: &Value| -> (Vec<String>, HashMap<String, Value>) {
        let mut order = Vec::new();
        let mut map = HashMap::new();
        if let Some(arr) = root.get("folders").and_then(|v| v.as_array()) {
            for f in arr {
                if let Some(norm) = folder_name_of(f) {
                    if !map.contains_key(&norm) {
                        order.push(norm.clone());
                        let mut rec = f.clone();
                        if let Some(obj) = rec.as_object_mut() {
                            obj.insert("name".to_string(), Value::String(norm.clone()));
                        } else if rec.is_string() {
                            rec = Value::String(norm.clone());
                        }
                        map.insert(norm, rec);
                    }
                }
            }
        }
        (order, map)
    };

    let (local_order, local_map) = collect(local_root);
    let (remote_order, remote_map) = collect(remote_root);
    let base_names: Option<HashSet<String>> = base_root.map(|b| {
        let (_, bm) = collect(b);
        bm.into_keys().collect()
    });

    let mut seen: HashSet<String> = HashSet::new();
    let mut out: Vec<Value> = Vec::new();

    for name in local_order.into_iter().chain(remote_order.into_iter()) {
        if !seen.insert(name.clone()) {
            continue;
        }
        let in_local = local_map.contains_key(&name);
        let in_remote = remote_map.contains_key(&name);

        if let Some(ref bn) = base_names {
            if bn.contains(&name) && (!in_local || !in_remote) && !referenced_folders.contains(&name)
            {
                // One side deleted this folder since base and no merged item references it
                continue;
            }
        }

        if let Some(rec) = local_map.get(&name).or_else(|| remote_map.get(&name)) {
            out.push(rec.clone());
        }
    }

    Value::Array(out)
}

fn totp_id(v: &Value) -> Option<String> {
    v.get("id")
        .and_then(|x| x.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn totp_norm_secret(v: &Value) -> String {
    v.get("secret")
        .and_then(|x| x.as_str())
        .map(normalize_totp_secret)
        .unwrap_or_default()
}

fn totp_eq(a: &Value, b: &Value) -> bool {
    let sa = totp_norm_secret(a);
    let sb = totp_norm_secret(b);
    let ia = a.get("issuer").and_then(|v| v.as_str()).unwrap_or("");
    let ib = b.get("issuer").and_then(|v| v.as_str()).unwrap_or("");
    let aa = a.get("account").and_then(|v| v.as_str()).unwrap_or("");
    let ab = b.get("account").and_then(|v| v.as_str()).unwrap_or("");
    sa == sb && ia == ib && aa == ab
}

fn merge_standalone_totps(
    local_root: &Value,
    remote_root: &Value,
    base_root: Option<&Value>,
) -> Option<Value> {
    let has_any = local_root.get("standaloneTotps").is_some()
        || remote_root.get("standaloneTotps").is_some();
    if !has_any {
        return None;
    }

    let collect = |root: &Value| -> (Vec<String>, HashMap<String, Value>, HashSet<String>) {
        let mut order = Vec::new();
        let mut by_id = HashMap::new();
        let mut secrets = HashSet::new();
        if let Some(arr) = root.get("standaloneTotps").and_then(|v| v.as_array()) {
            for t in arr {
                let sec = totp_norm_secret(t);
                if !sec.is_empty() {
                    secrets.insert(sec);
                }
                if let Some(id) = totp_id(t) {
                    if !by_id.contains_key(&id) {
                        order.push(id.clone());
                    }
                    by_id.insert(id, t.clone());
                }
            }
        }
        (order, by_id, secrets)
    };

    let (l_order, l_map, _) = collect(local_root);
    let (r_order, r_map, _) = collect(remote_root);
    let base_info = base_root.map(collect);

    let mut out: Vec<Value> = Vec::new();
    let mut seen_ids: HashSet<String> = HashSet::new();
    let mut seen_secrets: HashSet<String> = HashSet::new();

    for id in l_order.into_iter().chain(r_order.into_iter()) {
        if !seen_ids.insert(id.clone()) {
            continue;
        }
        let l_opt = l_map.get(&id);
        let r_opt = r_map.get(&id);
        let chosen: Option<&Value> = match (l_opt, r_opt) {
            (Some(l), Some(r)) => {
                if let Some((_, ref b_map, _)) = base_info {
                    if let Some(b) = b_map.get(&id) {
                        if totp_eq(l, b) && !totp_eq(r, b) {
                            Some(r)
                        } else {
                            Some(l)
                        }
                    } else {
                        Some(l)
                    }
                } else {
                    Some(l)
                }
            }
            (Some(l), None) => {
                if let Some((_, ref b_map, ref b_secrets)) = base_info {
                    let sec = totp_norm_secret(l);
                    let was_in_base = b_map.contains_key(&id)
                        || (!sec.is_empty() && b_secrets.contains(&sec));
                    if was_in_base {
                        None
                    } else {
                        Some(l)
                    }
                } else {
                    Some(l)
                }
            }
            (None, Some(r)) => {
                if let Some((_, ref b_map, ref b_secrets)) = base_info {
                    let sec = totp_norm_secret(r);
                    let was_in_base = b_map.contains_key(&id)
                        || (!sec.is_empty() && b_secrets.contains(&sec));
                    if was_in_base {
                        None
                    } else {
                        Some(r)
                    }
                } else {
                    Some(r)
                }
            }
            (None, None) => None,
        };

        if let Some(entry) = chosen {
            let sec = totp_norm_secret(entry);
            if !sec.is_empty() && !seen_secrets.insert(sec) {
                continue;
            }
            out.push(entry.clone());
        }
    }

    Some(Value::Array(out))
}

pub fn merge_vaults(
    local_json: &str,
    remote_json: &str,
    base_json: Option<&str>,
    now_iso: Option<&str>,
) -> Result<MergeResult, String> {
    let local_root: Value =
        serde_json::from_str(local_json).map_err(|e| format!("ERR_MERGE_LOCAL_JSON: {}", e))?;
    let remote_root: Value =
        serde_json::from_str(remote_json).map_err(|e| format!("ERR_MERGE_REMOTE_JSON: {}", e))?;
    if !local_root.is_object() || !remote_root.is_object() {
        return Err("ERR_MERGE_ROOT: vault JSON root must be an object".into());
    }

    let base_root: Option<Value> = base_json
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(|s| serde_json::from_str::<Value>(s).ok())
        .filter(|v| v.is_object());

    let now_str = now_iso
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(now_utc_iso);
    let now_ms = parse_ts_ms(&now_str).unwrap_or_else(|| Utc::now().timestamp_millis());

    let (local_order, local_map) = extract_items_map(&local_root);
    let (remote_order, remote_map) = extract_items_map(&remote_root);
    let base_map: Option<HashMap<String, Value>> =
        base_root.as_ref().map(|b| extract_items_map(b).1);

    let local_tombstones = extract_tombstones(&local_root);
    let remote_tombstones = extract_tombstones(&remote_root);

    let mut merged_tombstones: BTreeMap<String, String> = BTreeMap::new();
    for (k, v) in &local_tombstones {
        record_tombstone(&mut merged_tombstones, k, v);
    }
    for (k, v) in &remote_tombstones {
        record_tombstone(&mut merged_tombstones, k, v);
    }

    let mut merged_items: Vec<Value> = Vec::new();
    let mut conflicts: Vec<MergeConflict> = Vec::new();
    let mut stats = MergeStats::default();
    let mut seen_ids: HashSet<String> = HashSet::new();

    for id in local_order.into_iter().chain(remote_order.into_iter()) {
        if !seen_ids.insert(id.clone()) {
            continue;
        }
        let l_opt = local_map.get(&id);
        let r_opt = remote_map.get(&id);

        match (l_opt, r_opt) {
            (Some(l), Some(r)) => {
                if item_semantic_eq(l, r) {
                    merged_items.push(merge_equal_items(l, r));
                } else if let Some(ref b_map) = base_map {
                    if let Some(b) = b_map.get(&id) {
                        if item_semantic_eq(l, b) {
                            let mut taken = r.clone();
                            let hist = merge_password_histories(
                                extract_history(r),
                                extract_history(l),
                            );
                            set_history_on_item(&mut taken, hist);
                            merged_items.push(taken);
                            stats.auto_updated_from_remote += 1;
                        } else if item_semantic_eq(r, b) {
                            let mut taken = l.clone();
                            let hist = merge_password_histories(
                                extract_history(l),
                                extract_history(r),
                            );
                            set_history_on_item(&mut taken, hist);
                            merged_items.push(taken);
                        } else {
                            conflicts.push(MergeConflict {
                                id: id.clone(),
                                kind: "both_modified".to_string(),
                                local: Some(l.clone()),
                                remote: Some(r.clone()),
                                changed_fields: compute_changed_fields(l, r),
                            });
                            merged_items.push(l.clone());
                        }
                    } else {
                        conflicts.push(MergeConflict {
                            id: id.clone(),
                            kind: "both_modified".to_string(),
                            local: Some(l.clone()),
                            remote: Some(r.clone()),
                            changed_fields: compute_changed_fields(l, r),
                        });
                        merged_items.push(l.clone());
                    }
                } else {
                    // 2-way fallback: both present & semantically different -> conflict
                    conflicts.push(MergeConflict {
                        id: id.clone(),
                        kind: "both_modified".to_string(),
                        local: Some(l.clone()),
                        remote: Some(r.clone()),
                        changed_fields: compute_changed_fields(l, r),
                    });
                    merged_items.push(l.clone());
                }
            }
            (Some(l), None) => {
                if let Some(ref b_map) = base_map {
                    let in_base = b_map.get(&id);
                    if remote_tombstones.contains_key(&id) || in_base.is_some() {
                        if let Some(b) = in_base {
                            if !item_semantic_eq(l, b) {
                                conflicts.push(MergeConflict {
                                    id: id.clone(),
                                    kind: "remote_deleted_local_modified".to_string(),
                                    local: Some(l.clone()),
                                    remote: None,
                                    changed_fields: compute_changed_fields(l, b),
                                });
                                merged_items.push(l.clone());
                                continue;
                            }
                        }
                        // Remote delete wins
                        stats.auto_deleted_from_remote += 1;
                        let ts = remote_tombstones
                            .get(&id)
                            .map(|s| s.as_str())
                            .unwrap_or(&now_str);
                        record_tombstone(&mut merged_tombstones, &id, ts);
                    } else {
                        merged_items.push(l.clone());
                        stats.local_only_kept += 1;
                    }
                } else {
                    // 2-way fallback
                    if let Some(rt) = remote_tombstones.get(&id) {
                        let rt_ms = parse_ts_ms(rt);
                        let l_ms = l
                            .get("updatedAt")
                            .and_then(|v| v.as_str())
                            .and_then(parse_ts_ms)
                            .unwrap_or(0);
                        if rt_ms.map(|m| m >= l_ms).unwrap_or(false) {
                            stats.auto_deleted_from_remote += 1;
                            record_tombstone(&mut merged_tombstones, &id, rt);
                        } else {
                            merged_items.push(l.clone());
                            stats.local_only_kept += 1;
                        }
                    } else {
                        merged_items.push(l.clone());
                        stats.local_only_kept += 1;
                    }
                }
            }
            (None, Some(r)) => {
                if let Some(ref b_map) = base_map {
                    let in_base = b_map.get(&id);
                    if local_tombstones.contains_key(&id) || in_base.is_some() {
                        if let Some(b) = in_base {
                            if !item_semantic_eq(r, b) {
                                conflicts.push(MergeConflict {
                                    id: id.clone(),
                                    kind: "local_deleted_remote_modified".to_string(),
                                    local: None,
                                    remote: Some(r.clone()),
                                    changed_fields: compute_changed_fields(r, b),
                                });
                                // Provisionally keep local's deletion
                                continue;
                            }
                        }
                        // Local delete wins
                        let ts = local_tombstones
                            .get(&id)
                            .map(|s| s.as_str())
                            .unwrap_or(&now_str);
                        record_tombstone(&mut merged_tombstones, &id, ts);
                    } else {
                        merged_items.push(r.clone());
                        stats.auto_added_from_remote += 1;
                    }
                } else {
                    // 2-way fallback
                    if let Some(lt) = local_tombstones.get(&id) {
                        let lt_ms = parse_ts_ms(lt);
                        let r_ms = r
                            .get("updatedAt")
                            .and_then(|v| v.as_str())
                            .and_then(parse_ts_ms)
                            .unwrap_or(0);
                        if lt_ms.map(|m| m >= r_ms).unwrap_or(false) {
                            record_tombstone(&mut merged_tombstones, &id, lt);
                        } else {
                            merged_items.push(r.clone());
                            stats.auto_added_from_remote += 1;
                        }
                    } else {
                        merged_items.push(r.clone());
                        stats.auto_added_from_remote += 1;
                    }
                }
            }
            (None, None) => {}
        }
    }

    // Remove tombstones for items present in merged_items and GC entries > 90 days old
    let merged_id_set: HashSet<&str> = merged_items.iter().filter_map(item_id).collect();
    merged_tombstones.retain(|id, ts| {
        if merged_id_set.contains(id.as_str()) {
            return false;
        }
        if let Some(ts_ms) = parse_ts_ms(ts) {
            now_ms.saturating_sub(ts_ms) <= TOMBSTONE_GC_MS
        } else {
            true
        }
    });

    // Build root preserving unknown keys (remote first, then local overwrites)
    let mut out_root: Map<String, Value> = Map::new();
    if let Some(r_obj) = remote_root.as_object() {
        for (k, v) in r_obj {
            out_root.insert(k.clone(), v.clone());
        }
    }
    if let Some(l_obj) = local_root.as_object() {
        for (k, v) in l_obj {
            out_root.insert(k.clone(), v.clone());
        }
    }

    let merged_folders = merge_folders(&local_root, &remote_root, base_root.as_ref(), &merged_items);
    let merged_totps = merge_standalone_totps(&local_root, &remote_root, base_root.as_ref());

    out_root.insert("items".to_string(), Value::Array(merged_items));
    out_root.insert("folders".to_string(), merged_folders);
    if let Some(totps) = merged_totps {
        out_root.insert("standaloneTotps".to_string(), totps);
    }
    let tomb_map: Map<String, Value> = merged_tombstones
        .into_iter()
        .map(|(k, v)| (k, Value::String(v)))
        .collect();
    out_root.insert("tombstones".to_string(), Value::Object(tomb_map));

    stats.conflict_count = conflicts.len();

    let merged_json = serde_json::to_string(&Value::Object(out_root))
        .map_err(|e| format!("ERR_MERGE_SERIALIZE: {}", e))?;

    Ok(MergeResult {
        merged_json,
        conflicts,
        stats,
    })
}

pub fn apply_merge_resolutions(
    merged_json: &str,
    conflicts: &[MergeConflict],
    choices: &HashMap<String, String>,
    now_iso: Option<&str>,
) -> Result<ApplyResolutionsResult, String> {
    let mut root: Value =
        serde_json::from_str(merged_json).map_err(|e| format!("ERR_APPLY_MERGE_JSON: {}", e))?;
    let root_obj = root
        .as_object_mut()
        .ok_or_else(|| "ERR_APPLY_MERGE_ROOT: mergedJson must be an object".to_string())?;

    let now_str = now_iso
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(now_utc_iso);

    let mut items: Vec<Value> = root_obj
        .get("items")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();

    let mut tombstones: BTreeMap<String, String> = root_obj
        .get("tombstones")
        .and_then(|v| v.as_object())
        .map(|m| {
            m.iter()
                .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_string())))
                .collect()
        })
        .unwrap_or_default();

    let mut id_index: HashMap<String, usize> = items
        .iter()
        .enumerate()
        .filter_map(|(idx, it)| item_id(it).map(|id| (id.to_string(), idx)))
        .collect();
    let mut deleted_ids: HashSet<String> = HashSet::new();

    for conflict in conflicts {
        let choice = choices
            .get(&conflict.id)
            .map(|s| s.trim().to_ascii_lowercase())
            .unwrap_or_else(|| "local".to_string());

        let (winner_opt, loser_opt) = if choice == "remote" {
            (conflict.remote.clone(), conflict.local.clone())
        } else {
            (conflict.local.clone(), conflict.remote.clone())
        };

        if let Some(mut winner) = winner_opt {
            if let Some(loser) = loser_opt {
                let winner_pw = winner
                    .get("password")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                let loser_pw = loser
                    .get("password")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();

                let mut primary_hist: Vec<(String, String)> = Vec::new();
                if !loser_pw.is_empty() && loser_pw != winner_pw {
                    let loser_ts = loser
                        .get("updatedAt")
                        .and_then(|v| v.as_str())
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .unwrap_or(&now_str)
                        .to_string();
                    primary_hist.push((loser_pw, loser_ts));
                }
                primary_hist.extend(extract_history(&winner));
                let merged_hist = merge_password_histories(primary_hist, extract_history(&loser));
                set_history_on_item(&mut winner, merged_hist);
            }

            deleted_ids.remove(&conflict.id);
            if let Some(&pos) = id_index.get(&conflict.id) {
                items[pos] = winner;
            } else {
                let pos = items.len();
                items.push(winner);
                id_index.insert(conflict.id.clone(), pos);
            }
            tombstones.remove(&conflict.id);
        } else {
            deleted_ids.insert(conflict.id.clone());
            record_tombstone(&mut tombstones, &conflict.id, &now_str);
        }
    }

    if !deleted_ids.is_empty() {
        items.retain(|it| item_id(it).map(|id| !deleted_ids.contains(id)).unwrap_or(true));
    }

    // Ensure any non-default folder referenced by resolved items exists in root_obj["folders"]
    let mut folders_arr: Vec<Value> = root_obj
        .get("folders")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    let uses_object_folders = folders_arr.iter().any(|f| f.is_object());
    let mut existing_folders: HashSet<String> = folders_arr
        .iter()
        .filter_map(folder_name_of)
        .collect();
    for item in &items {
        let norm = normalize_folder_name(item.get("folder").and_then(|v| v.as_str()));
        if norm != "默认" && existing_folders.insert(norm.clone()) {
            if uses_object_folders {
                folders_arr.push(serde_json::json!({
                    "id": format!("folder_{}", folders_arr.len() + 1),
                    "name": norm,
                    "icon": "folder"
                }));
            } else {
                folders_arr.push(Value::String(norm));
            }
        }
    }
    root_obj.insert("folders".to_string(), Value::Array(folders_arr));

    root_obj.insert("items".to_string(), Value::Array(items));
    let tomb_map: Map<String, Value> = tombstones
        .into_iter()
        .map(|(k, v)| (k, Value::String(v)))
        .collect();
    root_obj.insert("tombstones".to_string(), Value::Object(tomb_map));

    let final_json = serde_json::to_string(&root)
        .map_err(|e| format!("ERR_APPLY_MERGE_SERIALIZE: {}", e))?;

    Ok(ApplyResolutionsResult { final_json })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn test_parse_ts_ms_iso_and_legacy() {
        let iso = parse_ts_ms("2026-12-25T04:03:00.123Z").unwrap();
        let offset = parse_ts_ms("2026-12-25T12:03:00.123+08:00").unwrap();
        assert_eq!(iso, offset);

        let legacy = parse_ts_ms("2026-12-25 04:03").unwrap();
        assert!(legacy < iso);
        assert!(parse_ts_ms("").is_none());
    }

    #[test]
    fn test_3way_auto_merge_disjoint_edits() {
        let base = json!({
            "items": [
                { "id": "1", "title": "GitHub", "password": "old", "updatedAt": "2026-12-20T00:00:00.000Z" },
                { "id": "2", "title": "Mail", "password": "m1", "updatedAt": "2026-12-20T00:00:00.000Z" }
            ],
            "folders": [{ "id": "f1", "name": "工作", "icon": "folder" }]
        });
        let local = json!({
            "items": [
                { "id": "1", "title": "GitHub", "password": "local_new", "updatedAt": "2026-12-24T00:00:00.000Z" },
                { "id": "2", "title": "Mail", "password": "m1", "updatedAt": "2026-12-20T00:00:00.000Z" },
                { "id": "3", "title": "LocalOnly", "password": "l3", "updatedAt": "2026-12-24T01:00:00.000Z" }
            ],
            "folders": [{ "id": "f1", "name": "工作", "icon": "folder" }],
            "autoLockTimeout": 300
        });
        let remote = json!({
            "items": [
                { "id": "1", "title": "GitHub", "password": "old", "updatedAt": "2026-12-20T00:00:00.000Z" },
                { "id": "2", "title": "Mail", "password": "remote_new", "updatedAt": "2026-12-25T00:00:00.000Z" },
                { "id": "4", "title": "RemoteOnly", "password": "r4", "updatedAt": "2026-12-25T01:00:00.000Z" }
            ],
            "folders": [{ "id": "f1", "name": "工作", "icon": "folder" }],
            "autoLockTimeout": 60,
            "desktopMeta": "keep-me"
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        assert!(res.conflicts.is_empty());
        assert_eq!(res.stats.auto_added_from_remote, 1);
        assert_eq!(res.stats.auto_updated_from_remote, 1);
        assert_eq!(res.stats.local_only_kept, 1);
        assert_eq!(res.stats.conflict_count, 0);

        let merged: Value = serde_json::from_str(&res.merged_json).unwrap();
        assert_eq!(merged["autoLockTimeout"], 300);
        assert_eq!(merged["desktopMeta"], "keep-me");
        let items = merged["items"].as_array().unwrap();
        assert_eq!(items.len(), 4);
        assert_eq!(items.iter().find(|i| i["id"] == "1").unwrap()["password"], "local_new");
        assert_eq!(items.iter().find(|i| i["id"] == "2").unwrap()["password"], "remote_new");
        assert!(items.iter().any(|i| i["id"] == "3"));
        assert!(items.iter().any(|i| i["id"] == "4"));
    }

    #[test]
    fn test_both_modified_conflict_and_password_history_cap_5() {
        let base = json!({
            "items": [{ "id": "1", "title": "Bank", "password": "p0", "notes": "n0" }]
        });
        let local = json!({
            "items": [{
                "id": "1",
                "title": "Bank",
                "password": "p_local",
                "notes": "n_local",
                "updatedAt": "2026-12-25T02:00:00.000Z",
                "passwordHistory": [
                    { "password": "h1", "changedAt": "2026-12-01T00:00:00.000Z" },
                    { "password": "h2", "changedAt": "2026-12-02T00:00:00.000Z" },
                    { "password": "h3", "changedAt": "2026-12-03T00:00:00.000Z" },
                    { "password": "h4", "changedAt": "2026-12-04T00:00:00.000Z" },
                    { "password": "h5", "changedAt": "2026-12-05T00:00:00.000Z" }
                ]
            }]
        });
        let remote = json!({
            "items": [{
                "id": "1",
                "title": "Bank",
                "password": "p_remote",
                "notes": "n_remote",
                "updatedAt": "2026-12-25T03:00:00.000Z"
            }]
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        assert_eq!(res.conflicts.len(), 1);
        assert_eq!(res.conflicts[0].kind, "both_modified");
        assert!(res.conflicts[0].changed_fields.contains(&"password".to_string()));
        assert!(res.conflicts[0].changed_fields.contains(&"notes".to_string()));

        let mut choices = HashMap::new();
        choices.insert("1".to_string(), "remote".to_string());
        let applied = apply_merge_resolutions(
            &res.merged_json,
            &res.conflicts,
            &choices,
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        let final_val: Value = serde_json::from_str(&applied.final_json).unwrap();
        let item = &final_val["items"][0];
        assert_eq!(item["password"], "p_remote");
        let hist = item["passwordHistory"].as_array().unwrap();
        assert_eq!(hist.len(), 5);
        assert_eq!(hist[0]["password"], "p_local");
        assert_eq!(hist[0]["changedAt"], "2026-12-25T02:00:00.000Z");
    }

    #[test]
    fn test_tombstone_delete_and_90day_gc() {
        let base = json!({
            "items": [
                { "id": "del1", "title": "Old", "password": "x" }
            ]
        });
        let local = json!({
            "items": [
                { "id": "del1", "title": "Old", "password": "x" }
            ],
            "tombstones": {
                "expired_tomb": "2026-01-01T00:00:00.000Z",
                "fresh_tomb": "2026-12-01T00:00:00.000Z"
            }
        });
        let remote = json!({
            "items": [],
            "tombstones": {
                "del1": "2026-12-25T01:00:00.000Z"
            }
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        assert!(res.conflicts.is_empty());
        assert_eq!(res.stats.auto_deleted_from_remote, 1);
        let merged: Value = serde_json::from_str(&res.merged_json).unwrap();
        assert!(merged["items"].as_array().unwrap().is_empty());
        let tombs = merged["tombstones"].as_object().unwrap();
        assert!(tombs.contains_key("del1"));
        assert!(tombs.contains_key("fresh_tomb"));
        assert!(!tombs.contains_key("expired_tomb"));
    }

    #[test]
    fn test_delete_vs_edit_conflicts() {
        let base = json!({
            "items": [
                { "id": "a", "title": "A", "password": "p1" },
                { "id": "b", "title": "B", "password": "p2" }
            ]
        });
        let local = json!({
            "items": [
                { "id": "a", "title": "A", "password": "p1_local_edit" }
            ],
            "tombstones": { "b": "2026-12-25T01:00:00.000Z" }
        });
        let remote = json!({
            "items": [
                { "id": "b", "title": "B", "password": "p2_remote_edit" }
            ],
            "tombstones": { "a": "2026-12-25T01:00:00.000Z" }
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        assert_eq!(res.conflicts.len(), 2);
        let ca = res.conflicts.iter().find(|c| c.id == "a").unwrap();
        let cb = res.conflicts.iter().find(|c| c.id == "b").unwrap();
        assert_eq!(ca.kind, "remote_deleted_local_modified");
        assert_eq!(cb.kind, "local_deleted_remote_modified");

        let mut choices = HashMap::new();
        choices.insert("a".to_string(), "remote".to_string()); // accept remote delete
        choices.insert("b".to_string(), "remote".to_string()); // keep remote modified
        let applied = apply_merge_resolutions(
            &res.merged_json,
            &res.conflicts,
            &choices,
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();
        let final_val: Value = serde_json::from_str(&applied.final_json).unwrap();
        let items = final_val["items"].as_array().unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0]["id"], "b");
        assert!(final_val["tombstones"].get("a").is_some());
        assert!(final_val["tombstones"].get("b").is_none());
    }

    #[test]
    fn test_2way_fallback_with_legacy_timestamps() {
        let local = json!({
            "items": [
                { "id": "1", "title": "DeletedRemotely", "password": "x", "updatedAt": "2026-12-20 10:00" },
                { "id": "2", "title": "EditedNewerLocally", "password": "y", "updatedAt": "2026-12-25 12:00" }
            ]
        });
        let remote = json!({
            "items": [],
            "tombstones": {
                "1": "2026-12-24T00:00:00.000Z",
                "2": "2026-12-21T00:00:00.000Z"
            }
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            None,
            Some("2026-12-25T15:00:00.000Z"),
        )
        .unwrap();

        assert!(res.conflicts.is_empty());
        assert_eq!(res.stats.auto_deleted_from_remote, 1);
        assert_eq!(res.stats.local_only_kept, 1);
        let merged: Value = serde_json::from_str(&res.merged_json).unwrap();
        let items = merged["items"].as_array().unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0]["id"], "2");
    }

    #[test]
    fn test_last_used_at_only_not_conflict_and_preserves_totps_and_unknown_keys() {
        let base = json!({
            "items": [{ "id": "1", "title": "SSH", "password": "pw", "strength": "weak", "lastUsedAt": "2026-12-01T00:00:00.000Z", "customMeta": 1 }],
            "standaloneTotps": [{ "id": "t1", "issuer": "GitHub", "account": "a", "secret": "JBSWY3DPEHPK3PXP" }]
        });
        let local = json!({
            "items": [{ "id": "1", "title": "SSH", "password": "pw", "strength": "strong", "lastUsedAt": "2026-12-24T00:00:00.000Z", "customMeta": 1 }],
            "standaloneTotps": [
                { "id": "t1", "issuer": "GitHub", "account": "a", "secret": "JBSWY3DPEHPK3PXP" },
                { "id": "t2", "issuer": "AWS", "account": "b", "secret": "MFRGGZDFMZTWQ2LK" }
            ],
            "localOnlyRootKey": "local-val"
        });
        let remote = json!({
            "items": [{ "id": "1", "title": "SSH", "password": "pw", "strength": "weak", "lastUsedAt": "2026-12-25T00:00:00.000Z", "customMeta": 1 }],
            "standaloneTotps": [
                { "id": "t1", "issuer": "GitHub", "account": "a", "secret": "JBSWY3DPEHPK3PXP" },
                { "id": "t3", "issuer": "AWS", "account": "b", "secret": "mfrg gzdf mztw q2lk" }
            ],
            "remoteOnlyRootKey": "remote-val"
        });

        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();

        assert!(res.conflicts.is_empty());
        let merged: Value = serde_json::from_str(&res.merged_json).unwrap();
        let item = &merged["items"][0];
        assert_eq!(item["lastUsedAt"], "2026-12-25T00:00:00.000Z");
        assert_eq!(item["customMeta"], 1);
        assert_eq!(merged["localOnlyRootKey"], "local-val");
        assert_eq!(merged["remoteOnlyRootKey"], "remote-val");
        // t2 and t3 share the same normalized secret -> deduplicated to 2 total TOTPs
        assert_eq!(merged["standaloneTotps"].as_array().unwrap().len(), 2);
    }

    #[test]
    fn test_base_file_and_ffi_merge_roundtrip() {
        let dir = std::env::temp_dir().join("sv_test_base_file_merge");
        let dir_str = dir.to_str().unwrap();
        let _ = crate::clear_vault_base_file(dir_str);
        assert_eq!(crate::load_vault_base_file(dir_str).unwrap(), "");
        crate::save_vault_base_file(dir_str, "salt123:cipher456").unwrap();
        assert_eq!(crate::load_vault_base_file(dir_str).unwrap(), "salt123:cipher456");
        crate::clear_vault_base_file(dir_str).unwrap();
        assert_eq!(crate::load_vault_base_file(dir_str).unwrap(), "");
    }

    #[test]
    fn test_apply_merge_resolutions_restores_pruned_folder() {
        let base = json!({
            "items": [
                { "id": "1", "title": "VPN", "password": "old", "folder": "秘密目录", "updatedAt": "2026-12-20T00:00:00.000Z" }
            ],
            "folders": [{ "id": "f_secret", "name": "秘密目录", "icon": "folder" }]
        });
        let local = json!({
            "items": [],
            "folders": [],
            "tombstones": { "1": "2026-12-24T00:00:00.000Z" }
        });
        let remote = json!({
            "items": [
                { "id": "1", "title": "VPN", "password": "new_remote", "folder": "秘密目录", "updatedAt": "2026-12-25T00:00:00.000Z" }
            ],
            "folders": [{ "id": "f_secret", "name": "秘密目录", "icon": "folder" }]
        });
        let res = merge_vaults(
            &local.to_string(),
            &remote.to_string(),
            Some(&base.to_string()),
            Some("2026-12-25T04:00:00.000Z"),
        )
        .unwrap();
        assert_eq!(res.conflicts.len(), 1);
        let mut choices = HashMap::new();
        choices.insert("1".to_string(), "remote".to_string());
        let applied = apply_merge_resolutions(
            &res.merged_json,
            &res.conflicts,
            &choices,
            Some("2026-12-25T04:01:00.000Z"),
        )
        .unwrap();
        let final_root: Value = serde_json::from_str(&applied.final_json).unwrap();
        assert_eq!(final_root["items"].as_array().unwrap().len(), 1);
        let has_folder = final_root["folders"]
            .as_array()
            .unwrap()
            .iter()
            .any(|f| folder_name_of(f).as_deref() == Some("秘密目录"));
        assert!(has_folder, "restored remote item's folder must be restored in folders");
    }
}
