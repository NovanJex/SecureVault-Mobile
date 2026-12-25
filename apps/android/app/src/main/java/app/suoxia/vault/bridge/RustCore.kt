package app.suoxia.vault.bridge

import org.json.JSONArray
import org.json.JSONObject

data class WebDavStat(
    val exists: Boolean,
    val size: Long,
    val lastModified: String?,
    val etag: String?
)

data class WebDavDownload(
    val content: String,
    val stat: WebDavStat
)

data class WebDavConfigRecord(
    val url: String,
    val username: String,
    val passwordEnc: String
)

data class MergeStats(
    val autoAddedFromRemote: Int,
    val autoUpdatedFromRemote: Int,
    val autoDeletedFromRemote: Int,
    val localOnlyKept: Int,
    val conflictCount: Int
)

data class MergeConflict(
    val id: String,
    val kind: String,
    val local: JSONObject?,
    val remote: JSONObject?,
    val changedFields: List<String>,
    val rawJson: JSONObject
)

data class MergeResult(
    val mergedJson: String,
    val conflicts: List<MergeConflict>,
    val stats: MergeStats
)

object RustCore {
    init {
        System.loadLibrary("suoxia_jni")
    }

    private external fun svInvokeBytes(cmd: ByteArray, argsJson: ByteArray): ByteArray

    fun invoke(cmd: String, args: Map<String, Any?> = emptyMap()): Any? {
        val jsonArgs = JSONObject(args).toString()
        val cmdBytes = cmd.toByteArray(Charsets.UTF_8)
        val argsBytes = jsonArgs.toByteArray(Charsets.UTF_8)
        var rawBytes: ByteArray? = null
        val raw = try {
            rawBytes = svInvokeBytes(cmdBytes, argsBytes)
            String(rawBytes, Charsets.UTF_8)
        } finally {
            cmdBytes.fill(0)
            argsBytes.fill(0)
            rawBytes?.fill(0)
        }
        val env = JSONObject(raw)
        if (!env.optBoolean("ok", false)) {
            throw IllegalStateException(env.optString("error", "ERR_RUST_CORE"))
        }
        val data = env.opt("data")
        return if (data == null || data == JSONObject.NULL) null else data
    }

    fun generateSalt(): String = invoke("generate_salt") as String

    fun deriveMasterKey(password: String, saltB64: String, kdf: String = "argon2id"): String =
        invoke("derive_master_key", mapOf("password" to password, "saltB64" to saltB64, "kdf" to kdf)) as String

    fun encryptVault(plaintext: String, keyB64: String): String =
        invoke("encrypt_vault", mapOf("plaintext" to plaintext, "keyB64" to keyB64)) as String

    fun decryptVault(ciphertextB64: String, keyB64: String): String =
        invoke("decrypt_vault", mapOf("ciphertextB64" to ciphertextB64, "keyB64" to keyB64)) as String

    fun computeSha256(content: String): String =
        invoke("compute_sha256", mapOf("content" to content)) as String

    fun saveVaultFile(dataDir: String, ciphertextB64: String) {
        invoke("save_vault_file", mapOf("dataDir" to dataDir, "ciphertextB64" to ciphertextB64))
    }

    fun loadVaultFile(dataDir: String): String =
        invoke("load_vault_file", mapOf("dataDir" to dataDir)) as String

    fun saveVaultBaseFile(dataDir: String, ciphertextB64: String) {
        invoke("save_vault_base_file", mapOf("dataDir" to dataDir, "ciphertextB64" to ciphertextB64))
    }

    fun loadVaultBaseFile(dataDir: String): String =
        invoke("load_vault_base_file", mapOf("dataDir" to dataDir)) as String

    fun clearVaultBaseFile(dataDir: String) {
        invoke("clear_vault_base_file", mapOf("dataDir" to dataDir))
    }

    fun mergeVaults(
        localJson: String,
        remoteJson: String,
        baseJson: String? = null,
        nowIso: String? = null
    ): MergeResult {
        val args = mutableMapOf<String, Any?>(
            "localJson" to localJson,
            "remoteJson" to remoteJson
        )
        if (!baseJson.isNullOrEmpty()) args["baseJson"] = baseJson
        if (!nowIso.isNullOrEmpty()) args["nowIso"] = nowIso
        val obj = invoke("merge_vaults", args) as JSONObject
        val mergedJson = obj.optString("mergedJson", "")
        val cArr = obj.optJSONArray("conflicts") ?: JSONArray()
        val conflicts = (0 until cArr.length()).mapNotNull { i ->
            val co = cArr.optJSONObject(i) ?: return@mapNotNull null
            val cfArr = co.optJSONArray("changedFields") ?: JSONArray()
            val fields = (0 until cfArr.length()).mapNotNull { j ->
                cfArr.optString(j, "").ifEmpty { null }
            }
            MergeConflict(
                id = co.optString("id", ""),
                kind = co.optString("kind", "both_modified"),
                local = if (co.isNull("local")) null else co.optJSONObject("local"),
                remote = if (co.isNull("remote")) null else co.optJSONObject("remote"),
                changedFields = fields,
                rawJson = co
            )
        }
        val st = obj.optJSONObject("stats") ?: JSONObject()
        val stats = MergeStats(
            autoAddedFromRemote = st.optInt("autoAddedFromRemote", 0),
            autoUpdatedFromRemote = st.optInt("autoUpdatedFromRemote", 0),
            autoDeletedFromRemote = st.optInt("autoDeletedFromRemote", 0),
            localOnlyKept = st.optInt("localOnlyKept", 0),
            conflictCount = st.optInt("conflictCount", conflicts.size)
        )
        return MergeResult(mergedJson = mergedJson, conflicts = conflicts, stats = stats)
    }

    fun applyMergeResolutions(
        mergedJson: String,
        conflicts: List<MergeConflict>,
        choices: Map<String, String>,
        nowIso: String? = null
    ): String {
        val cArr = JSONArray()
        conflicts.forEach { cArr.put(it.rawJson) }
        val choiceObj = JSONObject()
        choices.forEach { (k, v) -> choiceObj.put(k, v) }
        val args = mutableMapOf<String, Any?>(
            "mergedJson" to mergedJson,
            "conflicts" to cArr,
            "choices" to choiceObj
        )
        if (!nowIso.isNullOrEmpty()) args["nowIso"] = nowIso
        val obj = invoke("apply_merge_resolutions", args) as JSONObject
        return obj.getString("finalJson")
    }

    fun writeExportFile(path: String, content: String) {
        invoke("write_export_file", mapOf("path" to path, "content" to content))
    }

    fun readExportFile(path: String): String =
        invoke("read_export_file", mapOf("path" to path)) as String

    fun exportKdbx(path: String, itemsJson: String, password: String) {
        invoke("export_kdbx", mapOf("path" to path, "itemsJson" to itemsJson, "password" to password))
    }

    fun importKdbx(path: String, password: String, keyfilePath: String? = null): String {
        val args = mutableMapOf<String, Any>("path" to path, "password" to password)
        if (!keyfilePath.isNullOrBlank()) {
            args["keyfilePath"] = keyfilePath
        }
        return invoke("import_kdbx", args) as String
    }

    data class TotpResult(val code: String, val remaining: Int, val period: Int)

    fun generateTotp(secret: String): TotpResult {
        val obj = invoke("generate_totp", mapOf("secret" to secret)) as JSONObject
        val remaining = obj.optInt("remaining", obj.optInt("remainingSeconds", 30))
        val period = obj.optInt("period", 30).let { if (it > 0) it else 30 }
        return TotpResult(obj.getString("code"), remaining, period)
    }

    data class ParsedOtpUri(val issuer: String, val account: String, val secret: String)

    data class BatchTotpImportResult(
        val source: String,
        val tokens: List<ParsedOtpUri>,
        val skippedHotp: Int,
        val skippedInvalid: Int
    )

    fun parseOtpauthUri(uri: String): ParsedOtpUri {
        val obj = invoke("parse_otpauth_uri", mapOf("uri" to uri)) as JSONObject
        return ParsedOtpUri(obj.getString("issuer"), obj.getString("account"), obj.getString("secret"))
    }

    fun parseBatchTotpImport(content: String): BatchTotpImportResult {
        val obj = invoke("parse_batch_totp_import", mapOf("content" to content)) as JSONObject
        val arr = obj.optJSONArray("tokens") ?: JSONArray()
        val list = mutableListOf<ParsedOtpUri>()
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            list.add(
                ParsedOtpUri(
                    issuer = item.optString("issuer", ""),
                    account = item.optString("account", ""),
                    secret = item.optString("secret", "")
                )
            )
        }
        return BatchTotpImportResult(
            source = obj.optString("source", "uri_list"),
            tokens = list,
            skippedHotp = obj.optInt("skippedHotp", 0),
            skippedInvalid = obj.optInt("skippedInvalid", 0)
        )
    }

    fun generatePassword(
        length: Int,
        upper: Boolean,
        lower: Boolean,
        numbers: Boolean,
        symbols: Boolean,
        excludeAmbiguous: Boolean
    ): String = invoke(
        "generate_password",
        mapOf(
            "length" to length,
            "upper" to upper,
            "lower" to lower,
            "numbers" to numbers,
            "symbols" to symbols,
            "excludeAmbiguous" to excludeAmbiguous
        )
    ) as String

    fun generateBip39(words: Int, sep: String, capitalize: Boolean): String =
        invoke("generate_bip39", mapOf("words" to words, "sep" to sep, "capitalize" to capitalize)) as String

    fun webdavTest(url: String, username: String, password: String): String =
        invoke("webdav_test", mapOf("url" to url, "username" to username, "password" to password)) as String

    fun webdavStat(url: String, username: String, password: String): WebDavStat {
        val obj = invoke("webdav_stat", mapOf("url" to url, "username" to username, "password" to password)) as JSONObject
        return parseStat(obj)
    }

    fun webdavUpload(dataDir: String, url: String, username: String, password: String): WebDavStat {
        val obj = invoke(
            "webdav_upload",
            mapOf("dataDir" to dataDir, "url" to url, "username" to username, "password" to password)
        ) as JSONObject
        return parseStat(obj)
    }

    fun webdavDownload(url: String, username: String, password: String): WebDavDownload {
        val obj = invoke(
            "webdav_download",
            mapOf("url" to url, "username" to username, "password" to password)
        ) as JSONObject
        return WebDavDownload(
            content = obj.getString("content"),
            stat = parseStat(obj.getJSONObject("stat"))
        )
    }

    fun getWebdavConfig(dataDir: String): WebDavConfigRecord? {
        val obj = invoke("get_webdav_config", mapOf("dataDir" to dataDir)) as? JSONObject ?: return null
        val url = obj.optString("url", "")
        if (url.isBlank()) return null
        return WebDavConfigRecord(
            url = url,
            username = obj.optString("username", ""),
            passwordEnc = obj.optString("passwordEnc", "")
        )
    }

    fun saveWebdavConfig(dataDir: String, url: String, username: String, passwordEnc: String) {
        invoke(
            "save_webdav_config",
            mapOf("dataDir" to dataDir, "url" to url, "username" to username, "passwordEnc" to passwordEnc)
        )
    }

    fun clearWebdavConfig(dataDir: String) {
        invoke("clear_webdav_config", mapOf("dataDir" to dataDir))
    }

    private fun parseStat(obj: JSONObject): WebDavStat {
        val lm = if (obj.isNull("last_modified")) null else obj.optString("last_modified", "").ifEmpty { null }
        val etag = if (obj.isNull("etag")) null else obj.optString("etag", "").ifEmpty { null }
        return WebDavStat(
            exists = obj.optBoolean("exists", false),
            size = obj.optLong("size", 0L),
            lastModified = lm,
            etag = etag
        )
    }
}
