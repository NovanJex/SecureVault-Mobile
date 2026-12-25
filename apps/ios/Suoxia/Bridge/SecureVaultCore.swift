import Foundation
import SecureVaultCoreFFI

enum RustCoreError: LocalizedError, Sendable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let msg): return msg
        }
    }
}

struct WebDavStat: Codable, Equatable, Sendable {
    let exists: Bool
    let size: UInt64
    let lastModified: String?
    let etag: String?

    enum CodingKeys: String, CodingKey {
        case exists
        case size
        case lastModified = "last_modified"
        case etag
    }
}

struct WebDavDownload: Sendable {
    let content: String
    let stat: WebDavStat
}

struct WebDavSavedConfig: Sendable {
    let url: String
    let username: String
    let passwordEnc: String
}

struct MergeStats: Equatable, Sendable {
    let autoAddedFromRemote: Int
    let autoUpdatedFromRemote: Int
    let autoDeletedFromRemote: Int
    let localOnlyKept: Int
    let conflictCount: Int
}

struct MergeConflict: Identifiable {
    let id: String
    let kind: String
    let local: [String: Any]?
    let remote: [String: Any]?
    let changedFields: [String]
    let rawDict: [String: Any]
}

struct MergeResult {
    let mergedJson: String
    let conflicts: [MergeConflict]
    let stats: MergeStats
}

struct BatchTotpToken: Identifiable, Sendable {
    let id = UUID().uuidString
    let issuer: String
    let account: String
    let secret: String
}

struct BatchTotpImportResult: Sendable {
    let source: String
    let tokens: [BatchTotpToken]
    let skippedHotp: Int
    let skippedInvalid: Int
}

final class SecureVaultCore {
    static func invoke(_ cmd: String, args: [String: Any] = [:]) throws -> Any? {
        let jsonData = try JSONSerialization.data(withJSONObject: args)
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"
        let rawPtr = cmd.withCString { cCmd in
            jsonStr.withCString { cArgs in
                sv_invoke(cCmd, cArgs)
            }
        }
        guard let ptr = rawPtr else {
            throw RustCoreError.message("ERR_NULL_PTR")
        }
        defer { sv_free_string(ptr) }
        let outStr = String(cString: ptr)
        guard let outData = outStr.data(using: .utf8),
              let envelope = try JSONSerialization.jsonObject(with: outData) as? [String: Any] else {
            throw RustCoreError.message("ERR_JSON_PARSE")
        }
        if let ok = envelope["ok"] as? Bool, !ok {
            throw RustCoreError.message((envelope["error"] as? String) ?? "ERR_RUST_CORE")
        }
        return envelope["data"]
    }

    // MARK: - Crypto & Vault Storage

    static func generateSalt() throws -> String {
        (try invoke("generate_salt") as? String) ?? ""
    }

    static func deriveMasterKey(password: String, saltB64: String, kdf: String = "argon2id") throws -> String {
        (try invoke("derive_master_key", args: ["password": password, "saltB64": saltB64, "kdf": kdf]) as? String) ?? ""
    }

    static func encryptVault(plaintext: String, keyB64: String) throws -> String {
        (try invoke("encrypt_vault", args: ["plaintext": plaintext, "keyB64": keyB64]) as? String) ?? ""
    }

    static func decryptVault(ciphertextB64: String, keyB64: String) throws -> String {
        (try invoke("decrypt_vault", args: ["ciphertextB64": ciphertextB64, "keyB64": keyB64]) as? String) ?? ""
    }

    static func computeSha256(_ content: String) throws -> String {
        (try invoke("compute_sha256", args: ["content": content]) as? String) ?? ""
    }

    static func saveVaultFile(dataDir: String, ciphertextB64: String) throws {
        _ = try invoke("save_vault_file", args: ["dataDir": dataDir, "ciphertextB64": ciphertextB64])
    }

    static func loadVaultFile(dataDir: String) throws -> String {
        (try invoke("load_vault_file", args: ["dataDir": dataDir]) as? String) ?? ""
    }

    static func saveVaultBaseFile(dataDir: String, ciphertextB64: String) throws {
        _ = try invoke("save_vault_base_file", args: ["dataDir": dataDir, "ciphertextB64": ciphertextB64])
    }

    static func loadVaultBaseFile(dataDir: String) throws -> String {
        (try invoke("load_vault_base_file", args: ["dataDir": dataDir]) as? String) ?? ""
    }

    static func clearVaultBaseFile(dataDir: String) throws {
        _ = try invoke("clear_vault_base_file", args: ["dataDir": dataDir])
    }

    static func mergeVaults(
        localJson: String,
        remoteJson: String,
        baseJson: String?,
        nowIso: String? = nil
    ) throws -> MergeResult {
        var args: [String: Any] = [
            "localJson": localJson,
            "remoteJson": remoteJson
        ]
        if let baseJson, !baseJson.isEmpty {
            args["baseJson"] = baseJson
        }
        if let nowIso, !nowIso.isEmpty {
            args["nowIso"] = nowIso
        }
        guard let dict = try invoke("merge_vaults", args: args) as? [String: Any] else {
            throw RustCoreError.message("ERR_MERGE_VAULTS")
        }
        let mergedJson = (dict["mergedJson"] as? String) ?? ""
        let rawConflicts = (dict["conflicts"] as? [[String: Any]]) ?? []
        let conflicts: [MergeConflict] = rawConflicts.map { c in
            MergeConflict(
                id: (c["id"] as? String) ?? "",
                kind: (c["kind"] as? String) ?? "both_modified",
                local: c["local"] as? [String: Any],
                remote: c["remote"] as? [String: Any],
                changedFields: (c["changedFields"] as? [String]) ?? [],
                rawDict: c
            )
        }
        let statsDict = (dict["stats"] as? [String: Any]) ?? [:]
        let intVal: (String) -> Int = { k in
            (statsDict[k] as? Int) ?? (statsDict[k] as? NSNumber)?.intValue ?? 0
        }
        let stats = MergeStats(
            autoAddedFromRemote: intVal("autoAddedFromRemote"),
            autoUpdatedFromRemote: intVal("autoUpdatedFromRemote"),
            autoDeletedFromRemote: intVal("autoDeletedFromRemote"),
            localOnlyKept: intVal("localOnlyKept"),
            conflictCount: intVal("conflictCount")
        )
        return MergeResult(mergedJson: mergedJson, conflicts: conflicts, stats: stats)
    }

    static func applyMergeResolutions(
        mergedJson: String,
        conflicts: [MergeConflict],
        choices: [String: String],
        nowIso: String? = nil
    ) throws -> String {
        var args: [String: Any] = [
            "mergedJson": mergedJson,
            "conflicts": conflicts.map { $0.rawDict },
            "choices": choices
        ]
        if let nowIso, !nowIso.isEmpty {
            args["nowIso"] = nowIso
        }
        guard let dict = try invoke("apply_merge_resolutions", args: args) as? [String: Any],
              let finalJson = dict["finalJson"] as? String else {
            throw RustCoreError.message("ERR_APPLY_MERGE_RESOLUTIONS")
        }
        return finalJson
    }

    // MARK: - File Import / Export & KDBX

    static func writeExportFile(path: String, content: String) throws {
        _ = try invoke("write_export_file", args: ["path": path, "content": content])
    }

    static func readExportFile(path: String) throws -> String {
        (try invoke("read_export_file", args: ["path": path]) as? String) ?? ""
    }

    static func exportKdbx(path: String, itemsJson: String, password: String) throws {
        _ = try invoke("export_kdbx", args: ["path": path, "itemsJson": itemsJson, "password": password])
    }

    static func importKdbx(path: String, password: String, keyfilePath: String? = nil) throws -> String {
        var args: [String: Any] = ["path": path, "password": password]
        if let kf = keyfilePath, !kf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args["keyfilePath"] = kf
        }
        return (try invoke("import_kdbx", args: args) as? String) ?? ""
    }

    // MARK: - TOTP & Generators

    static func generateTotp(secret: String) throws -> (code: String, remaining: Int, period: Int) {
        guard let dict = try invoke("generate_totp", args: ["secret": secret]) as? [String: Any] else {
            return ("------", 30, 30)
        }
        let code = (dict["code"] as? String) ?? "------"
        let rem = (dict["remaining"] as? Int)
            ?? (dict["remaining"] as? NSNumber)?.intValue
            ?? (dict["remainingSeconds"] as? Int)
            ?? 30
        let rawPeriod = (dict["period"] as? Int)
            ?? (dict["period"] as? NSNumber)?.intValue
            ?? 30
        let period = rawPeriod > 0 ? rawPeriod : 30
        return (code, rem, period)
    }

    static func parseOtpauthUri(_ uri: String) throws -> (issuer: String, account: String, secret: String) {
        guard let dict = try invoke("parse_otpauth_uri", args: ["uri": uri]) as? [String: Any] else {
            throw RustCoreError.message("ERR_OTP_PARSE")
        }
        return (
            (dict["issuer"] as? String) ?? "",
            (dict["account"] as? String) ?? "",
            (dict["secret"] as? String) ?? ""
        )
    }

    static func parseBatchTotpImport(content: String) throws -> BatchTotpImportResult {
        guard let dict = try invoke("parse_batch_totp_import", args: ["content": content]) as? [String: Any] else {
            throw RustCoreError.message("ERR_TOTP_PARSE")
        }
        let source = (dict["source"] as? String) ?? "uri_list"
        let rawTokens = (dict["tokens"] as? [[String: Any]]) ?? []
        let tokens = rawTokens.map { t in
            BatchTotpToken(
                issuer: (t["issuer"] as? String) ?? "",
                account: (t["account"] as? String) ?? "",
                secret: (t["secret"] as? String) ?? ""
            )
        }
        let skippedHotp = (dict["skippedHotp"] as? Int) ?? (dict["skippedHotp"] as? NSNumber)?.intValue ?? 0
        let skippedInvalid = (dict["skippedInvalid"] as? Int) ?? (dict["skippedInvalid"] as? NSNumber)?.intValue ?? 0
        return BatchTotpImportResult(
            source: source,
            tokens: tokens,
            skippedHotp: skippedHotp,
            skippedInvalid: skippedInvalid
        )
    }

    static func generatePassword(length: Int, upper: Bool, lower: Bool, numbers: Bool, symbols: Bool, excludeAmbiguous: Bool) throws -> String {
        (try invoke("generate_password", args: [
            "length": length, "upper": upper, "lower": lower,
            "numbers": numbers, "symbols": symbols, "excludeAmbiguous": excludeAmbiguous
        ]) as? String) ?? ""
    }

    static func generateBip39(words: Int, sep: String, capitalize: Bool) throws -> String {
        (try invoke("generate_bip39", args: ["words": words, "sep": sep, "capitalize": capitalize]) as? String) ?? ""
    }

    // MARK: - WebDAV Sync

    static func normalizeWebDavUrl(_ raw: String) -> String {
        let u = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return "" }
        if u.hasSuffix("/") { return u + "vault.enc" }
        let afterScheme: String
        if let range = u.range(of: "://") {
            afterScheme = String(u[range.upperBound...])
        } else {
            afterScheme = u
        }
        guard let slashIdx = afterScheme.lastIndex(of: "/") else {
            return u + "/vault.enc"
        }
        let lastSeg = String(afterScheme[afterScheme.index(after: slashIdx)...])
        if lastSeg.isEmpty { return u + "vault.enc" }
        return lastSeg.contains(".") ? u : u + "/vault.enc"
    }

    private static func parseWebDavStat(_ obj: Any?) -> WebDavStat {
        guard let dict = obj as? [String: Any] else {
            return WebDavStat(exists: false, size: 0, lastModified: nil, etag: nil)
        }
        let exists = (dict["exists"] as? Bool) ?? false
        let size = (dict["size"] as? UInt64) ?? (dict["size"] as? NSNumber)?.uint64Value ?? 0
        let lastModified = dict["last_modified"] as? String
        let etag = dict["etag"] as? String
        return WebDavStat(exists: exists, size: size, lastModified: lastModified, etag: etag)
    }

    static func webdavTest(url: String, username: String, password: String) throws -> String {
        (try invoke("webdav_test", args: ["url": url, "username": username, "password": password]) as? String) ?? ""
    }

    static func webdavStat(url: String, username: String, password: String) throws -> WebDavStat {
        let res = try invoke("webdav_stat", args: ["url": url, "username": username, "password": password])
        return parseWebDavStat(res)
    }

    static func webdavUpload(dataDir: String, url: String, username: String, password: String) throws -> WebDavStat {
        let res = try invoke("webdav_upload", args: ["dataDir": dataDir, "url": url, "username": username, "password": password])
        return parseWebDavStat(res)
    }

    static func webdavDownload(url: String, username: String, password: String) throws -> WebDavDownload {
        guard let dict = try invoke("webdav_download", args: ["url": url, "username": username, "password": password]) as? [String: Any] else {
            throw RustCoreError.message("ERR_WEBDAV_DOWNLOAD")
        }
        let content = (dict["content"] as? String) ?? ""
        let stat = parseWebDavStat(dict["stat"])
        return WebDavDownload(content: content, stat: stat)
    }

    static func getWebdavConfig(dataDir: String) throws -> WebDavSavedConfig? {
        guard let dict = try invoke("get_webdav_config", args: ["dataDir": dataDir]) as? [String: Any] else {
            return nil
        }
        guard let url = dict["url"] as? String, !url.isEmpty else { return nil }
        return WebDavSavedConfig(
            url: url,
            username: (dict["username"] as? String) ?? "",
            passwordEnc: (dict["passwordEnc"] as? String) ?? ""
        )
    }

    static func saveWebdavConfig(dataDir: String, url: String, username: String, passwordEnc: String) throws {
        _ = try invoke("save_webdav_config", args: [
            "dataDir": dataDir,
            "url": url,
            "username": username,
            "passwordEnc": passwordEnc
        ])
    }

    static func clearWebdavConfig(dataDir: String) throws {
        _ = try invoke("clear_webdav_config", args: ["dataDir": dataDir])
    }
}
