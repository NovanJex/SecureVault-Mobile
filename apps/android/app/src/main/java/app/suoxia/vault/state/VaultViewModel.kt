package app.suoxia.vault.state

import android.app.Application
import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import androidx.biometric.BiometricPrompt
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.security.MessageDigest
import app.suoxia.vault.bridge.MergeConflict
import app.suoxia.vault.bridge.MergeStats
import app.suoxia.vault.bridge.RustCore
import app.suoxia.vault.bridge.WebDavStat
import app.suoxia.vault.i18n.t
import app.suoxia.vault.i18n.tf
import app.suoxia.vault.model.*
import app.suoxia.vault.security.BiometricAndKeystoreManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class VaultViewModel(application: Application) : AndroidViewModel(application) {
    private val appCtx = application.applicationContext
    private val dataDir = application.filesDir.absolutePath
    private val cacheDir = application.cacheDir
    private val metaFile = File(dataDir, "suoxia_meta.json")

    var screen by mutableStateOf(AppScreen.ONBOARDING)
    val hasVault: Boolean get() = screen != AppScreen.ONBOARDING
    var isBusy by mutableStateOf(false)
    var activeTab by mutableStateOf(HomeTab.VAULT)
    var items by mutableStateOf<List<VaultItem>>(emptyList())
    var folders by mutableStateOf<List<String>>(emptyList())
    var standaloneTotps by mutableStateOf<List<StandaloneTotp>>(emptyList())
    var genRandomHistory by mutableStateOf<List<String>>(emptyList())
    var genBip39History by mutableStateOf<List<String>>(emptyList())

    var activeCat by mutableStateOf("all")
    var activeFolder by mutableStateOf(ALL_FOLDERS)
    var searchQuery by mutableStateOf("")
    var totpSearch by mutableStateOf("")

    var requireUnlock by mutableStateOf(false)
    var bioFaceOn by mutableStateOf(false)
    var bioFingerOn by mutableStateOf(false)
    var gestureOn by mutableStateOf(false)
    var gestureFailCount by mutableStateOf(0)
    val isGestureLockedOut: Boolean get() = gestureFailCount >= 5
    var gesturePattern by mutableStateOf("")
    var autoLock by mutableStateOf("5 分钟")
    var privacyMask by mutableStateOf(true)
    var isDark by mutableStateOf(false)
    var themePref by mutableStateOf("system")
    var navStyle by mutableStateOf("classic")
    var latestReleaseVersion by mutableStateOf("")
    var latestReleaseUrl by mutableStateOf("")
    private var lastUpdateCheckAt: Long = 0L
    private var updateCheckInFlight: Boolean = false
    private var systemDark: Boolean = false

    fun currentAppVersion(): String = runCatching {
        appCtx.packageManager.getPackageInfo(appCtx.packageName, 0).versionName?.trim()?.takeIf { it.isNotEmpty() }
    }.getOrNull() ?: "1.0.0"

    private fun isRemoteVersionNewer(remoteRaw: String, localRaw: String): Boolean {
        val rParts = remoteRaw.trim().removePrefix("v").removePrefix("V").substringBefore("-").split(".").map { it.toIntOrNull() ?: 0 }
        val lParts = localRaw.trim().removePrefix("v").removePrefix("V").substringBefore("-").split(".").map { it.toIntOrNull() ?: 0 }
        for (idx in 0 until maxOf(rParts.size, lParts.size)) {
            val rv = rParts.getOrElse(idx) { 0 }
            val lv = lParts.getOrElse(idx) { 0 }
            if (rv != lv) return rv > lv
        }
        return false
    }

    suspend fun checkForUpdates(force: Boolean = false): Triple<String, String, String>? {
        if (updateCheckInFlight) return null
        val now = System.currentTimeMillis()
        val cooldownMs = 24L * 60L * 60L * 1000L
        if (!force && lastUpdateCheckAt > 0L && now - lastUpdateCheckAt < cooldownMs) {
            return null
        }
        updateCheckInFlight = true
        val appVersion = currentAppVersion()
        val fallbackUrl = "https://github.com/NovanJex/SecureVault-Mobile/releases"
        return try {
            val outcome = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                runCatching {
                    val conn = java.net.URL("https://api.github.com/repos/NovanJex/SecureVault-Mobile/releases/latest")
                        .openConnection() as java.net.HttpURLConnection
                    conn.requestMethod = "GET"
                    conn.connectTimeout = 10_000
                    conn.readTimeout = 10_000
                    conn.setRequestProperty("Accept", "application/vnd.github+json")
                    conn.setRequestProperty("User-Agent", "SecureVault-Mobile/$appVersion")
                    try {
                        val code = conn.responseCode
                        if (code == 404) return@runCatching Triple("UP_TO_DATE", "v$appVersion", fallbackUrl)
                        if (code !in 200..299) return@runCatching Triple("ERROR", "", fallbackUrl)
                        val body = conn.inputStream.bufferedReader().use { it.readText() }
                        val obj = org.json.JSONObject(body)
                        val tag = obj.optString("tag_name", "").trim()
                        val url = sanitizeReleaseUrl(obj.optString("html_url", fallbackUrl))
                        val newer = tag.isNotEmpty() && isRemoteVersionNewer(tag, appVersion)
                        Triple(if (newer) "UPDATE" else "UP_TO_DATE", tag, url)
                    } finally {
                        conn.disconnect()
                    }
                }.getOrElse { Triple("ERROR", "", fallbackUrl) }
            }
            when (outcome.first) {
                "UPDATE" -> {
                    val displayVer = if (outcome.second.startsWith("v", ignoreCase = true)) {
                        outcome.second
                    } else {
                        "v${outcome.second}"
                    }
                    latestReleaseVersion = displayVer
                    latestReleaseUrl = outcome.third
                    lastUpdateCheckAt = System.currentTimeMillis()
                    saveMeta()
                }
                "UP_TO_DATE" -> {
                    latestReleaseVersion = ""
                    latestReleaseUrl = ""
                    lastUpdateCheckAt = System.currentTimeMillis()
                    saveMeta()
                }
            }
            outcome
        } finally {
            updateCheckInFlight = false
        }
    }

    fun updateSystemDark(dark: Boolean) {
        systemDark = dark
        applyResolvedTheme()
    }

    fun setThemePreference(pref: String) {
        themePref = pref
        applyResolvedTheme()
        saveMeta()
    }

    fun setNavStylePreference(style: String) {
        navStyle = if (style == "floating") "floating" else "classic"
        saveMeta()
    }

    private fun applyResolvedTheme() {
        isDark = when (themePref) {
            "dark" -> true
            "light" -> false
            else -> systemDark
        }
    }

    // WebDAV state
    var webdavConfigured by mutableStateOf(false)
    var webdavUrl by mutableStateOf("")
    var webdavUser by mutableStateOf("")
    var webdavHasSavedPass by mutableStateOf(false)
    var webdavAutoSync by mutableStateOf(true)
    var webdavLastSync by mutableStateOf("")
    var webdavSyncing by mutableStateOf(false)
    var showWebdavConflictSheet by mutableStateOf(false)
    var pendingMergeConflicts by mutableStateOf<List<MergeConflict>>(emptyList())
    var showRemoteSaltPwdDialog by mutableStateOf(false)

    var toastMsg by mutableStateOf<String?>(null)
    var toastWarn by mutableStateOf(false)
    var toastError by mutableStateOf(false)

    private var saltB64 = ""
    private var masterKeyB64 = ""
    private fun sanitizeReleaseUrl(raw: String): String {
        val fallback = "https://github.com/NovanJex/SecureVault-Mobile/releases"
        val trimmed = raw.trim()
        return if (trimmed.startsWith("https://github.com/NovanJex/SecureVault-Mobile/")) trimmed else fallback
    }

    private fun copyInputBounded(input: InputStream, dest: File, maxBytes: Long, tooLargeMsg: String) {
        var total = 0L
        val buf = ByteArray(8192)
        try {
            dest.outputStream().use { out ->
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    total += n
                    if (total > maxBytes) {
                        throw IllegalStateException(tooLargeMsg)
                    }
                    out.write(buf, 0, n)
                }
            }
        } catch (e: Exception) {
            dest.delete()
            throw e
        }
    }

    private fun readInputBounded(input: InputStream, maxBytes: Long, tooLargeMsg: String): ByteArray {
        val baos = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        var total = 0L
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            total += n
            if (total > maxBytes) {
                throw IllegalStateException(tooLargeMsg)
            }
            baos.write(buf, 0, n)
        }
        return baos.toByteArray()
    }

    private fun sweepStagedTempFiles() {
        runCatching {
            cacheDir.listFiles()?.forEach { f ->
                val name = f.name
                if (f.isFile && (name.startsWith("import_") || name.startsWith("keyfile_") || name.startsWith("export_"))) {
                    f.delete()
                }
            }
        }
    }

    private var bioWrappedKeyB64 = ""

    private var wrappedKeyB64 = ""
    private var rawRootJson: JSONObject = JSONObject()
    private var tombstones: MutableMap<String, String> = mutableMapOf()
    private var folderRecords: MutableList<FolderRecord> = mutableListOf()
    private var localDirty: Boolean = false
    private var webdavSnapshot: WebDavSnapshot? = null
    private var debounceSyncJob: Job? = null
    private var backgroundedAtMs: Long = 0L
    private var kdfType: String = "argon2id"
    var hasActiveModalSheet: Boolean = false
    private var skipNextBackgroundLockAtMs: Long = 0L
    var skipNextBackgroundLock: Boolean = false
        set(value) {
            field = value
            skipNextBackgroundLockAtMs = if (value) System.currentTimeMillis() else 0L
        }

    private var pendingRemoteContent: String? = null
    private var pendingRemoteStat: WebDavStat? = null
    private var pendingRemoteNeedsMerge: Boolean = false
    private var pendingMergedJson: String = ""

    enum class GestureUnlockResult {
        UNLOCKED, WRONG_PATTERN, KEY_UNAVAILABLE, LOCKED_OUT
    }

    init {
        sweepStagedTempFiles()
        loadInitialState()
    }

    private fun loadInitialState() {
        if (!metaFile.exists()) {
            screen = AppScreen.ONBOARDING
            return
        }
        try {
            val meta = JSONObject(metaFile.readText())
            if (!meta.optBoolean("hasVault", false)) {
                screen = AppScreen.ONBOARDING
                return
            }
            saltB64 = meta.optString("saltB64", "")
            kdfType = if (meta.optString("kdfType", "argon2id") == "pbkdf2") "pbkdf2" else "argon2id"
            requireUnlock = meta.optBoolean("requireUnlock", false)
            bioFaceOn = meta.optBoolean("bioFaceOn", false)
            bioFingerOn = meta.optBoolean("bioFingerOn", false)
            gestureOn = meta.optBoolean("gestureOn", false)
            gesturePattern = meta.optString("gesturePattern", "")
            gestureFailCount = meta.optInt("gestureFailCount", 0)
            var upgradedLegacyGesture = false
            if (gesturePattern.length >= 4 && !BiometricAndKeystoreManager.isHashedGesturePattern(gesturePattern)) {
                gesturePattern = BiometricAndKeystoreManager.hashGesturePattern(gesturePattern)
                upgradedLegacyGesture = true
            }
            autoLock = meta.optString("autoLock", "5 分钟")
            privacyMask = meta.optBoolean("privacyMask", true)
            val savedPref = meta.optString("themePref", "")
            themePref = when (savedPref) {
                "system", "light", "dark" -> savedPref
                else -> if (meta.optBoolean("isDark", false)) "dark" else "system"
            }
            applyResolvedTheme()
            navStyle = if (meta.optString("navStyle", "classic") == "floating") "floating" else "classic"
            lastUpdateCheckAt = meta.optLong("lastUpdateCheckAt", 0L)
            val cachedVer = meta.optString("latestReleaseVersion", "").trim()
            val cachedUrl = meta.optString("latestReleaseUrl", "").trim()
            if (cachedVer.isNotEmpty() && isRemoteVersionNewer(cachedVer, currentAppVersion())) {
                latestReleaseVersion = cachedVer
                latestReleaseUrl = sanitizeReleaseUrl(cachedUrl)
            } else {
                latestReleaseVersion = ""
                latestReleaseUrl = ""
            }
            webdavAutoSync = meta.optBoolean("webdavAutoSync", true)
            webdavLastSync = meta.optString("webdavLastSync", "")
            localDirty = meta.optBoolean("localDirty", false)
            meta.optJSONObject("webdavSnapshot")?.let { snap ->
                webdavSnapshot = WebDavSnapshot(
                    etag = snap.optString("etag", "").ifEmpty { null },
                    lastModified = snap.optString("lastModified", "").ifEmpty { null },
                    size = snap.optLong("size", 0L)
                )
            }
            loadWebDavConfigMeta()

            wrappedKeyB64 = meta.optString("wrappedKeyB64", "")
            bioWrappedKeyB64 = meta.optString("bioWrappedKeyB64", "")
            val legacyCachedKey = meta.optString("cachedKeyB64", "")
            val unwrappedKey = if (wrappedKeyB64.isNotEmpty()) {
                BiometricAndKeystoreManager.unwrapKey(appCtx, wrappedKeyB64).orEmpty()
            } else ""
            val autoKey = unwrappedKey.ifEmpty { legacyCachedKey }
            val needsMetaMigration = upgradedLegacyGesture || legacyCachedKey.isNotEmpty()
            if (!requireUnlock && autoKey.isNotEmpty()) {
                masterKeyB64 = autoKey
                try {
                    decryptLocalVault()
                    if (needsMetaMigration) {
                        saveMeta()
                    }
                    screen = AppScreen.HOME
                    onUnlockedTriggerSync()
                } catch (_: Exception) {
                    masterKeyB64 = ""
                    if (needsMetaMigration) {
                        saveMeta()
                    }
                    screen = AppScreen.UNLOCK
                }
            } else {
                if (needsMetaMigration) {
                    saveMeta()
                }
                screen = AppScreen.UNLOCK
            }
        } catch (_: Exception) {
            screen = AppScreen.ONBOARDING
        }
    }

    private fun loadWebDavConfigMeta() {
        runCatching { RustCore.getWebdavConfig(dataDir) }.getOrNull()?.let { cfg ->
            webdavConfigured = true
            webdavUrl = normalizeWebDavUrlPreview(cfg.url)
            webdavUser = cfg.username
            webdavHasSavedPass = cfg.passwordEnc.isNotEmpty()
        } ?: run {
            webdavConfigured = false
            webdavUrl = ""
            webdavUser = ""
            webdavHasSavedPass = false
        }
    }

    private val errorToastRegex = Regex("失败|不正确|错误|无效|无法|鉴权|超时|网络|异常|损坏|不匹配|Failed|Error|Invalid|Incorrect|Unable|Denied|Corrupt", RegexOption.IGNORE_CASE)

    fun showToast(msg: String, warn: Boolean = false, error: Boolean = false) {
        val isErr = error || (warn && errorToastRegex.containsMatchIn(msg))
        toastMsg = msg
        toastWarn = warn && !isErr
        toastError = isErr
    }

    fun clearToast() {
        toastMsg = null
    }

    fun saveMeta() {
        val needsPlainKey = !requireUnlock || gestureOn
        val needsBioKey = requireUnlock && (bioFaceOn || bioFingerOn) &&
            BiometricAndKeystoreManager.hasStrongBiometric(appCtx)
        if (!needsPlainKey && !needsBioKey) {
            wrappedKeyB64 = ""
            bioWrappedKeyB64 = ""
        } else if (masterKeyB64.isNotEmpty()) {
            if (needsBioKey) {
                val bioWrapped = BiometricAndKeystoreManager.wrapKeyForBiometric(appCtx, masterKeyB64)
                bioWrappedKeyB64 = bioWrapped
            } else {
                bioWrappedKeyB64 = ""
            }
            if (needsPlainKey || (needsBioKey && bioWrappedKeyB64.isEmpty()) || (!needsBioKey && (bioFaceOn || bioFingerOn))) {
                val wrapped = BiometricAndKeystoreManager.wrapKey(appCtx, masterKeyB64)
                if (wrapped.isNotEmpty()) wrappedKeyB64 = wrapped
            } else {
                wrappedKeyB64 = ""
            }
        }
        val obj = JSONObject().apply {
            put("hasVault", saltB64.isNotEmpty())
            put("saltB64", saltB64)
            put("kdfType", kdfType)
            put("requireUnlock", requireUnlock)
            put("bioFaceOn", bioFaceOn)
            put("bioFingerOn", bioFingerOn)
            put("gestureOn", gestureOn)
            put("gesturePattern", gesturePattern)
            put("gestureFailCount", gestureFailCount)
            put("autoLock", autoLock)
            put("privacyMask", privacyMask)
            put("isDark", isDark)
            put("themePref", themePref)
            put("navStyle", navStyle)
            put("lastUpdateCheckAt", lastUpdateCheckAt)
            put("latestReleaseVersion", latestReleaseVersion)
            put("latestReleaseUrl", latestReleaseUrl)
            put("webdavConfigured", webdavConfigured)
            put("webdavAutoSync", webdavAutoSync)
            put("webdavLastSync", webdavLastSync)
            put("localDirty", localDirty)
            webdavSnapshot?.let { snap ->
                put("webdavSnapshot", JSONObject().apply {
                    put("etag", snap.etag ?: "")
                    put("lastModified", snap.lastModified ?: "")
                    put("size", snap.size)
                })
            }
            put("wrappedKeyB64", wrappedKeyB64)
            put("bioWrappedKeyB64", bioWrappedKeyB64)
            put("cachedKeyB64", "")
        }
        val tmpFile = File(metaFile.parentFile, "${metaFile.name}.tmp")
        java.io.FileOutputStream(tmpFile).use { fos ->
            fos.write(obj.toString().toByteArray(Charsets.UTF_8))
            fos.flush()
            fos.fd.sync()
        }
        if (!tmpFile.renameTo(metaFile)) {
            tmpFile.copyTo(metaFile, overwrite = true)
            tmpFile.delete()
        }
    }

    private var lastActivityAtMs: Long = System.currentTimeMillis()
    var suppressNextAutoBio: Boolean = false

    fun recordUserActivity() {
        lastActivityAtMs = System.currentTimeMillis()
    }

    private fun autoLockThresholdMs(): Long = when (autoLock) {
        "切后台立即锁定" -> 0L
        "1 分钟" -> 60_000L
        "5 分钟" -> 300_000L
        "15 分钟" -> 900_000L
        else -> 300_000L
    }

    fun checkForegroundIdleLock() {
        if (screen != AppScreen.HOME || !requireUnlock) return
        val threshold = autoLockThresholdMs()
        if (threshold <= 0L) return
        if (System.currentTimeMillis() - lastActivityAtMs >= threshold) {
            lockVaultNow(t("已自动锁定"), suppressAutoBio = true)
        }
    }

    fun onAppBackgrounded() {
        if (screen == AppScreen.HOME) {
            if (requireUnlock && autoLockThresholdMs() == 0L && !skipNextBackgroundLock) {
                backgroundedAtMs = 0L
                lockVaultNow(null, suppressAutoBio = false)
            } else {
                backgroundedAtMs = System.currentTimeMillis()
            }
        }
    }

    fun onAppResumed() {
        if (screen != AppScreen.HOME) return
        if (skipNextBackgroundLock) {
            val withinGrace = (System.currentTimeMillis() - skipNextBackgroundLockAtMs) <= 60_000L
            skipNextBackgroundLock = false
            if (withinGrace) {
                backgroundedAtMs = 0L
                recordUserActivity()
                return
            }
        }
        if (requireUnlock && backgroundedAtMs > 0L) {
            val elapsed = System.currentTimeMillis() - backgroundedAtMs
            val threshold = autoLockThresholdMs()
            if (elapsed >= threshold) {
                backgroundedAtMs = 0L
                lockVaultNow(null, suppressAutoBio = false)
                return
            }
        }
        backgroundedAtMs = 0L
        recordUserActivity()
        if (webdavConfigured && webdavAutoSync) {
            triggerWebDavSync(manual = false)
        }
    }

    fun lockVaultNow(toastMsg: String? = t("锁匣已锁定"), suppressAutoBio: Boolean = true) {
        if (screen != AppScreen.HOME) return
        debounceSyncJob?.cancel()
        debounceSyncJob = null
        suppressNextAutoBio = suppressAutoBio
        masterKeyB64 = ""
        items = emptyList()
        folders = emptyList()
        folderRecords.clear()
        standaloneTotps = emptyList()
        rawRootJson = JSONObject()
        tombstones.clear()
        showWebdavConflictSheet = false
        pendingMergeConflicts = emptyList()
        pendingMergedJson = ""
        dismissRemoteSaltDialog()
        pendingConflictMode = false
        genRandomHistory = emptyList()
        genBip39History = emptyList()
        BiometricAndKeystoreManager.clearSensitiveClipboardIfPending(appCtx)
        sweepStagedTempFiles()
        screen = AppScreen.UNLOCK
        if (toastMsg != null) {
            showToast(toastMsg)
        }
    }

    private fun onUnlockedTriggerSync() {
        recordUserActivity()
        if (webdavConfigured && webdavAutoSync) {
            triggerWebDavSync(manual = false)
        }
    }

    // ============================================================
    // Vault Create / Unlock / Change Master Password
    // ============================================================

    fun createFreshVault(password: String, onResult: (Boolean) -> Unit = {}) {
        if (isBusy) return
        if (password.length < 8) {
            showToast(t("主密码至少 8 位"), true)
            onResult(false)
            return
        }
        isBusy = true
        viewModelScope.launch {
            val res = withContext(Dispatchers.Default) {
                runCatching {
                    val newSalt = RustCore.generateSalt()
                    val newKey = RustCore.deriveMasterKey(password, newSalt, "argon2id")
                    val emptyPayload = JSONObject().apply {
                        put("items", JSONArray())
                        put("folders", JSONArray())
                        put("standaloneTotps", JSONArray())
                    }.toString()
                    val cipher = RustCore.encryptVault(emptyPayload, newKey)
                    RustCore.saveVaultFile(dataDir, "$newSalt:$cipher")
                    newSalt to newKey
                }
            }
            isBusy = false
            res.onSuccess { (newSalt, newKey) ->
                saltB64 = newSalt
                kdfType = "argon2id"
                masterKeyB64 = newKey
                rawRootJson = JSONObject()
                folderRecords = mutableListOf()
                items = emptyList()
                folders = emptyList()
                standaloneTotps = emptyList()
                activeFolder = ALL_FOLDERS
                localDirty = false
                saveMeta()
                screen = AppScreen.HOME
                activeTab = HomeTab.VAULT
                showToast(t("保险箱已创建"))
                onResult(true)
            }.onFailure { err ->
                showToast(err.message ?: t("创建失败"), true)
                onResult(false)
            }
        }
    }

    private fun parseVaultFileContent(raw: String): Pair<String, String> {
        val trimmed = raw.trim()
        val colonIdx = trimmed.indexOf(':')
        return if (colonIdx > 0) {
            trimmed.substring(0, colonIdx) to trimmed.substring(colonIdx + 1)
        } else {
            saltB64 to trimmed
        }
    }

    private fun deriveAndDecryptWithFallback(password: String, salt: String, cipher: String): Pair<String, String> {
        val primary = if (kdfType == "pbkdf2") "pbkdf2" else "argon2id"
        val fallback = if (primary == "pbkdf2") "argon2id" else "pbkdf2"
        val keyPrimary = RustCore.deriveMasterKey(password, salt, primary)
        return try {
            val plain = RustCore.decryptVault(cipher, keyPrimary)
            kdfType = primary
            keyPrimary to plain
        } catch (_: Exception) {
            val keyFallback = RustCore.deriveMasterKey(password, salt, fallback)
            val plain = RustCore.decryptVault(cipher, keyFallback)
            kdfType = fallback
            keyFallback to plain
        }
    }

    fun unlockWithPassword(password: String, onResult: (Boolean) -> Unit = {}) {
        if (isBusy) return
        if (password.isEmpty()) {
            showToast(t("主密码不正确"), true)
            onResult(false)
            return
        }
        isBusy = true
        viewModelScope.launch {
            val res = withContext(Dispatchers.Default) {
                runCatching {
                    val raw = RustCore.loadVaultFile(dataDir)
                    if (raw.isBlank()) throw IllegalStateException("ERR_VAULT_EMPTY")
                    val (fileSalt, cipher) = parseVaultFileContent(raw)
                    val isLegacy = !raw.contains(':')
                    val (derivedKey, plain) = deriveAndDecryptWithFallback(password, fileSalt, cipher)
                    Triple(fileSalt, derivedKey, plain to isLegacy)
                }
            }
            isBusy = false
            res.onSuccess { (fileSalt, derivedKey, pair) ->
                val (plain, isLegacy) = pair
                saltB64 = fileSalt
                masterKeyB64 = derivedKey
                applyDecryptedPayload(plain)
                if (isLegacy) {
                    persistVault(triggerSync = false)
                }
                gestureFailCount = 0
                saveMeta()
                screen = AppScreen.HOME
                onUnlockedTriggerSync()
                onResult(true)
            }.onFailure {
                onResult(false)
            }
        }
    }

    private fun tryRecoverMasterKeyForColdStart(): Boolean {
        if (masterKeyB64.isNotEmpty()) return true
        var wrapped = wrappedKeyB64
        var cached = ""
        if (metaFile.exists()) {
            runCatching {
                val meta = JSONObject(metaFile.readText())
                if (wrapped.isEmpty()) wrapped = meta.optString("wrappedKeyB64", "")
                cached = meta.optString("cachedKeyB64", "")
            }
        }
        val unwrapped = if (wrapped.isNotEmpty()) {
            BiometricAndKeystoreManager.unwrapKey(appCtx, wrapped)
        } else null
        val recovered = unwrapped?.takeIf { it.isNotEmpty() } ?: cached
        if (recovered.isEmpty()) return false
        masterKeyB64 = recovered
        return true
    }

    fun hasBioBoundKey(): Boolean = bioWrappedKeyB64.isNotEmpty()

    fun prepareBiometricUnlockCrypto(): BiometricPrompt.CryptoObject? {
        if (bioWrappedKeyB64.isEmpty()) return null
        val cipher = BiometricAndKeystoreManager.createBiometricDecryptCipher(appCtx)
        if (cipher == null) {
            bioWrappedKeyB64 = ""
            saveMeta()
            return null
        }
        return BiometricPrompt.CryptoObject(cipher)
    }

    fun unlockWithBiometricSuccess(cryptoObject: BiometricPrompt.CryptoObject? = null): Boolean {
        val startedAt = System.currentTimeMillis()
        if (bioWrappedKeyB64.isNotEmpty()) {
            val unwrapped = BiometricAndKeystoreManager.unwrapKeyWithCipher(cryptoObject?.cipher, bioWrappedKeyB64)
            if (unwrapped.isNullOrEmpty()) {
                showToast(t("生物识别密钥已失效，请使用主密码解锁"), true)
                return false
            }
            masterKeyB64 = unwrapped
        } else if (!tryRecoverMasterKeyForColdStart() || masterKeyB64.isEmpty()) {
            showToast(t("无法恢复密钥，请使用主密码解锁"), true)
            return false
        }
        val decrypted = runCatching { decryptLocalVault() }.isSuccess
        if (!decrypted) {
            masterKeyB64 = ""
            showToast(t("密钥解密失败，请使用主密码解锁"), true)
            return false
        }
        if (screen == AppScreen.UNLOCK) {
            resetGestureFailCount()
            screen = AppScreen.HOME
            onUnlockedTriggerSync()
        }
        return true
    }

    private fun hashGestureStrong(rawPattern: String, explicitSaltB64: String = ""): String {
        val gSalt = explicitSaltB64.ifEmpty {
            runCatching { RustCore.generateSalt() }.getOrDefault("")
        }
        if (gSalt.isNotEmpty()) {
            val derived = runCatching {
                RustCore.deriveMasterKey("sv_gesture:$rawPattern", gSalt, "pbkdf2")
            }.getOrNull()
            if (!derived.isNullOrEmpty()) return "gh3:$gSalt:$derived"
        }
        return BiometricAndKeystoreManager.hashGesturePattern(rawPattern)
    }

    fun recordGestureFailure(): Boolean {
        gestureFailCount += 1
        saveMeta()
        return gestureFailCount >= 5
    }

    fun resetGestureFailCount() {
        if (gestureFailCount != 0) {
            gestureFailCount = 0
            saveMeta()
        }
    }

    private fun verifyGesturePatternOffMain(input: String, stored: String, vaultSalt: String): Pair<Boolean, String?> {
        if (stored.isEmpty()) return false to null
        if (stored.startsWith("gh3:")) {
            val rest = stored.substring(4)
            val sep = rest.indexOf(':')
            if (sep <= 0) return false to null
            val gSalt = rest.substring(0, sep)
            val candidate = hashGestureStrong(input, gSalt)
            return MessageDigest.isEqual(
                candidate.toByteArray(Charsets.UTF_8),
                stored.toByteArray(Charsets.UTF_8)
            ) to null
        }
        if (stored.startsWith("gh2:")) {
            if (vaultSalt.isEmpty()) return false to null
            val derived = runCatching {
                RustCore.deriveMasterKey("sv_gesture:$input", vaultSalt, "pbkdf2")
            }.getOrNull() ?: return false to null
            val matched = MessageDigest.isEqual(
                "gh2:$derived".toByteArray(Charsets.UTF_8),
                stored.toByteArray(Charsets.UTF_8)
            )
            return matched to (if (matched) hashGestureStrong(input) else null)
        }
        val matched = BiometricAndKeystoreManager.verifyGesturePattern(input, stored)
        return matched to (if (matched) hashGestureStrong(input) else null)
    }

    fun verifyGesturePatternAsync(input: String, onResult: (Boolean) -> Unit) {
        val stored = gesturePattern
        val vaultSalt = saltB64
        viewModelScope.launch {
            val (matched, migrated) = withContext(Dispatchers.Default) {
                verifyGesturePatternOffMain(input, stored, vaultSalt)
            }
            if (matched && migrated != null) {
                gesturePattern = migrated
                saveMeta()
            }
            onResult(matched)
        }
    }

    @JvmName("updateGesturePattern")
    fun setGesturePattern(rawPattern: String) {
        gesturePattern = hashGestureStrong(rawPattern)
        gestureOn = true
        gestureFailCount = 0
        saveMeta()
    }

    fun unlockWithGestureAsync(pattern: String, onResult: (GestureUnlockResult) -> Unit) {
        if (isGestureLockedOut) {
            showToast(t("手势连续错误过多，请使用主密码解锁"), true)
            onResult(GestureUnlockResult.LOCKED_OUT)
            return
        }
        val stored = gesturePattern
        val vaultSalt = saltB64
        viewModelScope.launch {
            val (matched, migrated) = withContext(Dispatchers.Default) {
                verifyGesturePatternOffMain(pattern, stored, vaultSalt)
            }
            if (!matched) {
                showToast(t("手势图案错误，请重试"), true)
                onResult(GestureUnlockResult.WRONG_PATTERN)
                return@launch
            }
            if (migrated != null) {
                gesturePattern = migrated
            }
            if (!tryRecoverMasterKeyForColdStart() || masterKeyB64.isEmpty()) {
                showToast(t("无法恢复密钥，请使用主密码解锁"), true)
                onResult(GestureUnlockResult.KEY_UNAVAILABLE)
                return@launch
            }
            val decrypted = runCatching { decryptLocalVault() }.isSuccess
            if (!decrypted) {
                masterKeyB64 = ""
                showToast(t("密钥解密失败，请使用主密码解锁"), true)
                onResult(GestureUnlockResult.KEY_UNAVAILABLE)
                return@launch
            }
            resetGestureFailCount()
            screen = AppScreen.HOME
            onUnlockedTriggerSync()
            onResult(GestureUnlockResult.UNLOCKED)
        }
    }

    private fun verifyMasterPasswordSync(password: String): Boolean {
        if (password.isEmpty()) return false
        return try {
            val raw = RustCore.loadVaultFile(dataDir)
            if (raw.isBlank()) return false
            val (fileSalt, cipher) = parseVaultFileContent(raw)
            deriveAndDecryptWithFallback(password, fileSalt, cipher)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun verifyMasterPassword(password: String, onResult: (Boolean) -> Unit) {
        if (isBusy) return
        if (password.isEmpty()) {
            onResult(false)
            return
        }
        isBusy = true
        viewModelScope.launch {
            val ok = withContext(Dispatchers.Default) {
                verifyMasterPasswordSync(password)
            }
            isBusy = false
            onResult(ok)
        }
    }

    fun changeMasterPassword(oldPwd: String, newPwd: String, confirmPwd: String, onSuccess: () -> Unit) {
        if (isBusy) return
        if (oldPwd.isEmpty()) {
            showToast(t("输入当前主密码"), true)
            return
        }
        if (newPwd.length < 8) {
            showToast(t("主密码至少 8 位"), true)
            return
        }
        if (newPwd == oldPwd) {
            showToast(t("新主密码不能与当前主密码相同"), true)
            return
        }
        if (newPwd != confirmPwd) {
            showToast(t("两次密码输入不一致"), true)
            return
        }
        isBusy = true
        val oldKeySnapshot = masterKeyB64
        val payloadSnapshot = buildPayloadJsonString()
        viewModelScope.launch {
            var ok = false
            try {
                val res = withContext(Dispatchers.IO) {
                    runCatching {
                        if (!verifyMasterPasswordSync(oldPwd)) return@runCatching null
                        val oldWdCfg = runCatching { RustCore.getWebdavConfig(dataDir) }.getOrNull()
                        val oldWdPass = if (oldWdCfg != null && oldWdCfg.passwordEnc.isNotEmpty() && oldKeySnapshot.isNotEmpty()) {
                            runCatching { RustCore.decryptVault(oldWdCfg.passwordEnc, oldKeySnapshot) }.getOrNull()
                        } else null

                        val newSalt = RustCore.generateSalt()
                        val newKey = RustCore.deriveMasterKey(newPwd, newSalt, "argon2id")
                        val newCipher = RustCore.encryptVault(payloadSnapshot, newKey)
                        RustCore.saveVaultFile(dataDir, "$newSalt:$newCipher")
                        // Master key rotated: invalidate old 3-way merge baseline encrypted under old key
                        runCatching { RustCore.clearVaultBaseFile(dataDir) }

                        if (oldWdCfg != null && oldWdPass != null) {
                            val newEnc = RustCore.encryptVault(oldWdPass, newKey)
                            RustCore.saveWebdavConfig(dataDir, oldWdCfg.url, oldWdCfg.username, newEnc)
                        }
                        newSalt to newKey
                    }
                }
                val derived = res.getOrNull()
                if (derived != null) {
                    saltB64 = derived.first
                    kdfType = "argon2id"
                    masterKeyB64 = derived.second
                    if (gesturePattern.startsWith("gh2:")) {
                        gesturePattern = ""
                        gestureOn = false
                    }
                    localDirty = true
                    saveMeta()
                    ok = true
                }
            } finally {
                isBusy = false
            }
            if (ok) {
                showToast(t("主密码已更新，下次解锁请使用新密码"))
                scheduleDebouncedUpload()
                onSuccess()
            } else {
                showToast(t("主密码不正确"), true)
            }
        }
    }

    private fun decryptLocalVault() {
        val raw = RustCore.loadVaultFile(dataDir)
        if (raw.isBlank()) throw IllegalStateException("ERR_VAULT_EMPTY")
        val (fileSalt, cipher) = parseVaultFileContent(raw)
        if (fileSalt.isNotEmpty()) saltB64 = fileSalt
        val plain = RustCore.decryptVault(cipher, masterKeyB64)
        applyDecryptedPayload(plain)
        if (!raw.contains(':') && saltB64.isNotEmpty()) {
            persistVaultInternal(markDirty = false)
        }
    }

    private fun applyDecryptedPayload(plain: String) {
        val root = JSONObject(plain)
        rawRootJson = root

        tombstones.clear()
        root.optJSONObject("tombstones")?.let { tombObj ->
            val keys = tombObj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val v = tombObj.optString(k, "")
                if (k.isNotEmpty() && v.isNotEmpty()) {
                    tombstones[k] = v
                }
            }
        }

        // Parse folders (both string and {id, name, icon})
        val fArr = root.optJSONArray("folders") ?: JSONArray()
        val parsedRecords = mutableListOf<FolderRecord>()
        val seenNames = mutableSetOf<String>()
        for (i in 0 until fArr.length()) {
            val elem = fArr.opt(i)
            val rec = when (elem) {
                is JSONObject -> {
                    val name = normalizeFolderName(elem.optString("name", ""))
                    FolderRecord(
                        id = elem.optString("id", "f_$i").ifEmpty { "f_$i" },
                        name = name,
                        icon = elem.optString("icon", "folder").ifEmpty { "folder" }
                    )
                }
                is String -> {
                    val name = normalizeFolderName(elem)
                    FolderRecord(id = "f_$i", name = name, icon = "folder")
                }
                else -> null
            }
            if (rec != null && rec.name != DEFAULT_FOLDER && seenNames.add(rec.name)) {
                parsedRecords.add(rec)
            }
        }
        folderRecords = parsedRecords
        folders = parsedRecords.map { it.name }

        // Parse standaloneTotps
        val tArr = root.optJSONArray("standaloneTotps") ?: JSONArray()
        standaloneTotps = (0 until tArr.length()).mapNotNull { idx ->
            val o = tArr.optJSONObject(idx) ?: return@mapNotNull null
            val sec = o.optString("secret", "").trim()
            if (sec.isEmpty()) return@mapNotNull null
            StandaloneTotp(
                id = o.optString("id", "t_$idx"),
                issuer = o.optString("issuer", ""),
                account = o.optString("account", ""),
                secret = sec
            )
        }

        // Parse items with round-trip rawJson preservation
        val iArr = root.optJSONArray("items") ?: JSONArray()
        val parsedItems = (0 until iArr.length()).mapNotNull { idx ->
            val o = iArr.optJSONObject(idx) ?: return@mapNotNull null
            parseVaultItemJson(o)
        }
        // Auto-register any custom folders referenced by active items
        for (it in parsedItems) {
            if (it.deletedAt == null) {
                val norm = normalizeFolderName(it.folder)
                if (norm != DEFAULT_FOLDER && seenNames.add(norm)) {
                    parsedRecords.add(FolderRecord(id = "f_${parsedRecords.size}", name = norm, icon = "folder"))
                }
            }
        }
        folderRecords = parsedRecords
        folders = parsedRecords.map { it.name }
        items = parsedItems
        purgeExpiredTrashItems()
    }

    private fun purgeExpiredTrashItems() {
        val thirtyDaysMs = 30L * 24L * 60L * 60L * 1000L
        val nowMs = System.currentTimeMillis()
        val sdfDate = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
        val sdfIso = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", java.util.Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        var purged = 0
        val kept = items.filter { it ->
            val del = it.deletedAt
            if (del.isNullOrBlank()) {
                true
            } else {
                val parsedMs = runCatching {
                    if (del.contains("T")) sdfIso.parse(del.take(19))?.time else sdfDate.parse(del.take(10))?.time
                }.getOrNull()
                if (parsedMs != null && nowMs - parsedMs >= thirtyDaysMs) {
                    purged++
                    tombstones[it.id] = nowUpdatedAt()
                    false
                } else {
                    true
                }
            }
        }
        if (purged > 0) {
            items = kept
            if (masterKeyB64.isNotEmpty()) {
                persistVault()
            }
        }
    }

    private fun parseVaultItemJson(o: JSONObject): VaultItem {
        val histArr = o.optJSONArray("passwordHistory") ?: JSONArray()
        val history = (0 until histArr.length()).mapNotNull { hIdx ->
            val ho = histArr.optJSONObject(hIdx) ?: return@mapNotNull null
            val pw = ho.optString("password", "")
            if (pw.isEmpty()) null else PasswordHistoryEntry(pw, ho.optString("changedAt", ""))
        }
        val pwd = o.optString("password", "")
        val cfMap = linkedMapOf<String, String>()
        o.optJSONObject("customFields")?.let { cfObj ->
            val keys = cfObj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val trimmedK = k.trim()
                if (trimmedK.isNotEmpty() && !cfObj.isNull(k)) {
                    cfMap[trimmedK] = cfObj.optString(k, "")
                }
            }
        }
        val exp = if (o.has("expiresAt") && !o.isNull("expiresAt")) o.optString("expiresAt", "").trim() else ""
        return VaultItem(
            id = o.optString("id", "item_${System.currentTimeMillis()}"),
            type = ItemType.fromKey(o.optString("type", "login")),
            title = o.optString("title", ""),
            folder = normalizeFolderName(o.optString("folder", "")),
            username = o.optString("username", ""),
            password = pwd,
            url = o.optString("url", ""),
            cardName = o.optString("cardName", ""),
            cardNumber = o.optString("cardNumber", ""),
            cardExpiry = o.optString("cardExpiry", ""),
            cardCvv = o.optString("cardCvv", ""),
            identityName = o.optString("identityName", ""),
            identityEmail = o.optString("identityEmail", ""),
            identityPhone = o.optString("identityPhone", ""),
            identityAddress = o.optString("identityAddress", ""),
            notes = o.optString("notes", ""),
            otpSecret = o.optString("otpSecret", ""),
            passwordHistory = history,
            deletedAt = if (o.has("deletedAt") && !o.isNull("deletedAt")) o.optString("deletedAt", "").ifEmpty { null } else null,
            updatedAt = o.optString("updatedAt", ""),
            strength = o.optString("strength", "").ifEmpty { computePasswordStrength(pwd) },
            isFavorite = o.optBoolean("isFavorite", false),
            expiresAt = exp,
            customFields = cfMap,
            rawJson = o.toString()
        )
    }

    private fun serializeVaultItem(item: VaultItem): JSONObject {
        val base = if (!item.rawJson.isNullOrBlank()) {
            runCatching { JSONObject(item.rawJson) }.getOrElse { JSONObject() }
        } else {
            JSONObject()
        }
        base.put("id", item.id)
        base.put("type", item.type.key)
        base.put("title", item.title)
        base.put("folder", normalizeFolderName(item.folder))
        base.put("username", item.username)
        base.put("password", item.password)
        base.put("url", item.url)
        base.put("cardName", item.cardName)
        base.put("cardNumber", item.cardNumber)
        base.put("cardExpiry", item.cardExpiry)
        base.put("cardCvv", item.cardCvv)
        base.put("identityName", item.identityName)
        base.put("identityEmail", item.identityEmail)
        base.put("identityPhone", item.identityPhone)
        base.put("identityAddress", item.identityAddress)
        base.put("notes", item.notes)
        base.put("otpSecret", item.otpSecret)
        if (item.deletedAt != null) {
            base.put("deletedAt", item.deletedAt)
        } else {
            base.remove("deletedAt")
        }
        base.put("updatedAt", item.updatedAt.ifEmpty { nowUpdatedAt() })
        base.put("strength", computePasswordStrength(item.password))
        base.put("isFavorite", item.isFavorite)
        if (item.expiresAt.isNotBlank()) {
            base.put("expiresAt", item.expiresAt.trim())
        } else {
            base.remove("expiresAt")
        }
        if (item.customFields.isNotEmpty()) {
            val cfObj = JSONObject()
            item.customFields.forEach { (k, v) ->
                if (k.isNotBlank()) cfObj.put(k.trim(), v)
            }
            base.put("customFields", cfObj)
        } else {
            base.remove("customFields")
        }
        val histArr = JSONArray()
        item.passwordHistory.forEach { h ->
            histArr.put(JSONObject().apply {
                put("password", h.password)
                put("changedAt", h.changedAt)
            })
        }
        base.put("passwordHistory", histArr)
        return base
    }

    private fun buildFoldersJsonArray(): JSONArray {
        val arr = JSONArray()
        folderRecords.forEach { rec ->
            arr.put(JSONObject().apply {
                put("id", rec.id)
                put("name", rec.name)
                put("icon", rec.icon)
            })
        }
        return arr
    }

    private fun buildPayloadJsonString(): String {
        val root = runCatching { JSONObject(rawRootJson.toString()) }.getOrElse { JSONObject() }
        val iArr = JSONArray()
        items.forEach { iArr.put(serializeVaultItem(it)) }
        val tArr = JSONArray()
        standaloneTotps.forEach { t ->
            tArr.put(JSONObject().apply {
                put("id", t.id)
                put("issuer", t.issuer)
                put("account", t.account)
                put("secret", t.secret)
            })
        }
        val tombObj = JSONObject()
        tombstones.forEach { (k, v) -> tombObj.put(k, v) }
        root.put("items", iArr)
        root.put("folders", buildFoldersJsonArray())
        root.put("standaloneTotps", tArr)
        root.put("tombstones", tombObj)
        rawRootJson = root
        return root.toString()
    }

    private fun persistVaultInternal(markDirty: Boolean) {
        if (masterKeyB64.isEmpty() || saltB64.isEmpty()) return
        val payloadStr = buildPayloadJsonString()
        val cipher = RustCore.encryptVault(payloadStr, masterKeyB64)
        RustCore.saveVaultFile(dataDir, "$saltB64:$cipher")
        if (markDirty) {
            localDirty = true
            saveMeta()
        }
    }

    fun persistVault(triggerSync: Boolean = true) {
        persistVaultInternal(markDirty = true)
        if (triggerSync) {
            scheduleDebouncedUpload()
        }
    }

    // ============================================================
    // CRUD Operations
    // ============================================================

    fun saveItem(draft: VaultItem, isNew: Boolean) {
        val now = nowUpdatedAt()
        val normFolder = normalizeFolderName(draft.folder)
        val updatedItem = if (isNew) {
            draft.copy(
                folder = normFolder,
                updatedAt = now,
                strength = computePasswordStrength(draft.password)
            )
        } else {
            val existing = items.firstOrNull { it.id == draft.id }
            val newHistory = if (existing != null && existing.password.isNotEmpty() && existing.password != draft.password) {
                (listOf(PasswordHistoryEntry(existing.password, todayDateString())) + existing.passwordHistory).take(10)
            } else {
                existing?.passwordHistory ?: draft.passwordHistory
            }
            draft.copy(
                folder = normFolder,
                updatedAt = now,
                strength = computePasswordStrength(draft.password),
                passwordHistory = newHistory,
                rawJson = existing?.rawJson ?: draft.rawJson
            )
        }
        items = if (isNew) {
            listOf(updatedItem) + items
        } else {
            items.map { if (it.id == updatedItem.id) updatedItem else it }
        }
        persistVault()
        showToast(t("已加密保存"))
    }

    fun toggleFavorite(id: String) {
        var nowFav = false
        val now = nowUpdatedAt()
        items = items.map {
            if (it.id == id) {
                nowFav = !it.isFavorite
                it.copy(isFavorite = nowFav, updatedAt = now)
            } else it
        }
        persistVault()
        showToast(if (nowFav) t("已加星标") else t("已取消星标"))
    }

    fun moveToTrash(id: String) {
        val today = todayDateString()
        val now = nowUpdatedAt()
        items = items.map { if (it.id == id) it.copy(deletedAt = today, updatedAt = now) else it }
        persistVault()
        showToast(t("已移入回收站"))
    }

    fun restoreFromTrash(id: String) {
        val now = nowUpdatedAt()
        items = items.map { if (it.id == id) it.copy(deletedAt = null, updatedAt = now) else it }
        persistVault()
        showToast(t("已恢复"))
    }

    fun purgeItem(id: String) {
        items = items.filterNot { it.id == id }
        tombstones[id] = nowUpdatedAt()
        persistVault()
        showToast(t("已彻底删除"))
    }

    fun emptyTrash() {
        val nowIso = nowUpdatedAt()
        items.filter { it.deletedAt != null }.forEach { tombstones[it.id] = nowIso }
        items = items.filter { it.deletedAt == null }
        persistVault()
        showToast(t("已清空回收站"))
    }

    fun restorePasswordFromHistory(itemId: String, historyPwd: String) {
        val today = todayDateString()
        val now = nowUpdatedAt()
        items = items.map { it ->
            if (it.id == itemId) {
                val nextHist = if (it.password.isNotEmpty() && it.password != historyPwd) {
                    (listOf(PasswordHistoryEntry(it.password, today)) + it.passwordHistory).take(10)
                } else it.passwordHistory
                it.copy(
                    password = historyPwd,
                    passwordHistory = nextHist,
                    updatedAt = now,
                    strength = computePasswordStrength(historyPwd)
                )
            } else it
        }
        persistVault()
        showToast(t("已恢复该历史密码"))
    }

    fun addFolder(rawName: String): Boolean {
        val trimmed = rawName.trim()
        if (trimmed.isEmpty()) {
            showToast(t("请输入文件夹名称"), true)
            return false
        }
        val name = normalizeFolderName(trimmed)
        if (name == ALL_FOLDERS || name == DEFAULT_FOLDER || folders.contains(name)) {
            showToast(t("文件夹已存在"), true)
            return false
        }
        folderRecords.add(FolderRecord(id = "f_${System.currentTimeMillis()}", name = name, icon = "folder"))
        folders = folderRecords.map { it.name }
        persistVault()
        showToast(tf("已新建文件夹：%s", name))
        return true
    }

    fun deleteFolder(name: String) {
        if (normalizeFolderName(name) == DEFAULT_FOLDER) return
        val now = nowUpdatedAt()
        val movedCount = items.count { it.deletedAt == null && normalizeFolderName(it.folder) == name }
        items = items.map { if (normalizeFolderName(it.folder) == name) it.copy(folder = DEFAULT_FOLDER, updatedAt = now) else it }
        folderRecords.removeAll { it.name == name }
        folders = folderRecords.map { it.name }
        if (activeFolder == name) activeFolder = ALL_FOLDERS
        persistVault()
        showToast(if (movedCount > 0) t("已删除文件夹，原凭证已移入默认文件夹") else t("已删除文件夹"))
    }

    fun totpDedupKey(secret: String): String {
        val s = secret.trim()
        val lower = s.lowercase(Locale.ROOT)
        if (lower.startsWith("steam://")) {
            return "steam:" + s.substring(8).uppercase(Locale.ROOT).replace(" ", "").replace("-", "")
        }
        if (lower.startsWith("otpauth://")) {
            val qIdx = s.indexOf('?')
            if (qIdx >= 0) {
                for (pair in s.substring(qIdx + 1).split('&')) {
                    val kv = pair.split('=', limit = 2)
                    if (kv.size == 2 && kv[0].equals("secret", ignoreCase = true)) {
                        return android.net.Uri.decode(kv[1]).uppercase(Locale.ROOT)
                            .replace(" ", "").replace("-", "").trimEnd('=')
                    }
                }
            }
        }
        return s.uppercase(Locale.ROOT).replace(" ", "").replace("-", "").trimEnd('=')
    }

    fun existingTotpDedupKeys(): Set<String> =
        standaloneTotps.mapNotNull { tk -> totpDedupKey(tk.secret).takeIf { it.isNotEmpty() } }.toSet()

    fun addStandaloneTotpsBatch(tokens: List<RustCore.ParsedOtpUri>): Pair<Int, Int> {
        val existing = existingTotpDedupKeys().toMutableSet()
        val toAdd = mutableListOf<StandaloneTotp>()
        var skipped = 0
        val now = System.currentTimeMillis()
        tokens.forEachIndexed { idx, tk ->
            val key = totpDedupKey(tk.secret)
            if (key.isEmpty() || !existing.add(key)) {
                skipped++
            } else {
                toAdd.add(
                    StandaloneTotp(
                        id = "totp_batch_${now}_$idx",
                        issuer = tk.issuer.trim().ifEmpty { t("两步验证") },
                        account = tk.account.trim(),
                        secret = tk.secret
                    )
                )
            }
        }
        if (toAdd.isNotEmpty()) {
            standaloneTotps = standaloneTotps + toAdd
            persistVault()
            val msg = if (skipped > 0) {
                tf("已导入 %d 个令牌（跳过 %d 个重复）", toAdd.size, skipped)
            } else {
                tf("已批量导入 %d 个 2FA 令牌", toAdd.size)
            }
            showToast(msg)
        } else {
            showToast(t("所有令牌均已存在，无需重复导入"), true)
        }
        return toAdd.size to skipped
    }

    fun stageKeyfileUri(
        uri: Uri,
        resolver: ContentResolver,
        onReady: (path: String, name: String) -> Unit
    ) {
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val fileName = resolveDisplayName(uri, resolver).ifBlank { "keyfile.keyx" }
                    val cacheFile = File(getApplication<Application>().cacheDir, "keyfile_${System.currentTimeMillis()}.tmp")
                    resolver.openInputStream(uri)?.use { input ->
                        copyInputBounded(input, cacheFile, 1L * 1024 * 1024, t("KeePass 密钥文件超过 1 MB 限制"))
                    } ?: throw IllegalStateException("ERR_OPEN_KEYFILE")
                    cacheFile.absolutePath to fileName
                }
            }
            res.onSuccess { (path, name) -> onReady(path, name) }
                .onFailure { showToast(t("无法读取所选密钥文件"), true) }
        }
    }

    fun parseTotpImportUri(
        uri: Uri,
        resolver: ContentResolver,
        onReady: (RustCore.BatchTotpImportResult) -> Unit
    ) {
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val bytes = resolver.openInputStream(uri)?.use {
                        readInputBounded(it, 16L * 1024 * 1024, t("导入文件超过 16 MB 限制"))
                    } ?: throw IllegalStateException(t("无法读取所选文件"))
                    val content = String(bytes, Charsets.UTF_8)
                    RustCore.parseBatchTotpImport(content)
                }
            }
            res.onSuccess { onReady(it) }
                .onFailure { err -> showToast(err.message ?: t("文件解析失败"), true) }
        }
    }

    fun addStandaloneTotp(issuer: String, account: String, secret: String): Boolean {
        var iss = issuer.trim()
        var acc = account.trim()
        var sec = secret.trim()
        if (sec.isEmpty()) {
            showToast(t("请填写服务名称和密钥"), true)
            return false
        }
        val lowerSec = sec.lowercase()
        if (lowerSec.startsWith("otpauth://") || lowerSec.startsWith("steam://")) {
            val parsed = runCatching { RustCore.parseOtpauthUri(sec) }.getOrNull()
            if (parsed == null || parsed.secret.isEmpty()) {
                showToast(t("验证密钥格式无效"), true)
                return false
            }
            sec = parsed.secret
            if (iss.isEmpty()) iss = parsed.issuer
            if (acc.isEmpty()) acc = parsed.account
        }
        if (iss.isEmpty()) {
            showToast(t("请填写服务名称和密钥"), true)
            return false
        }
        val valid = runCatching { RustCore.generateTotp(sec) }.isSuccess
        if (!valid) {
            showToast(t("验证密钥格式无效"), true)
            return false
        }
        val normNew = sec.uppercase().replace(Regex("[\\s\\-=]"), "")
        if (standaloneTotps.any { it.secret.trim().uppercase().replace(Regex("[\\s\\-=]"), "") == normNew }) {
            showToast(t("该验证令牌已存在"), true)
            return false
        }
        standaloneTotps = listOf(
            StandaloneTotp("t_${java.util.UUID.randomUUID()}", iss, acc, sec)
        ) + standaloneTotps
        persistVault()
        showToast(t("已添加动态令牌"))
        return true
    }

    fun updateStandaloneTotp(id: String, issuer: String, account: String, secret: String): Boolean {
        var iss = issuer.trim()
        var acc = account.trim()
        var sec = secret.trim()
        if (sec.isEmpty()) {
            showToast(t("请填写服务名称和密钥"), true)
            return false
        }
        val lowerSec = sec.lowercase()
        if (lowerSec.startsWith("otpauth://") || lowerSec.startsWith("steam://")) {
            val parsed = runCatching { RustCore.parseOtpauthUri(sec) }.getOrNull()
            if (parsed == null || parsed.secret.isEmpty()) {
                showToast(t("验证密钥格式无效"), true)
                return false
            }
            sec = parsed.secret
            if (iss.isEmpty()) iss = parsed.issuer
            if (acc.isEmpty()) acc = parsed.account
        }
        if (iss.isEmpty()) {
            showToast(t("请填写服务名称和密钥"), true)
            return false
        }
        if (runCatching { RustCore.generateTotp(sec) }.isFailure) {
            showToast(t("验证密钥格式无效"), true)
            return false
        }
        standaloneTotps = standaloneTotps.map {
            if (it.id == id) it.copy(issuer = iss, account = acc, secret = sec) else it
        }
        persistVault()
        showToast(t("已更新动态令牌"))
        return true
    }

    fun deleteStandaloneTotp(id: String) {
        standaloneTotps = standaloneTotps.filterNot { it.id == id }
        persistVault()
        showToast(t("已移除令牌"))
    }

    fun genHistoryFor(mode: String): List<String> =
        if (mode == "bip39") genBip39History else genRandomHistory

    fun addGenHistory(mode: String, pwd: String) {
        if (pwd.isBlank()) return
        if (mode == "bip39") {
            genBip39History = (listOf(pwd) + genBip39History.filterNot { it == pwd }).take(6)
        } else {
            genRandomHistory = (listOf(pwd) + genRandomHistory.filterNot { it == pwd }).take(6)
        }
    }

    fun clearGenHistory(mode: String) {
        if (mode == "bip39") {
            genBip39History = emptyList()
        } else {
            genRandomHistory = emptyList()
        }
        showToast(t("已清空生成记录"))
    }

    // ============================================================
    // Real Bidirectional Event-Driven WebDAV Sync
    // ============================================================

    private fun resolveWebDavCredentials(inputUrl: String? = null, inputUser: String? = null, inputPass: String? = null): Triple<String, String, String>? {
        val cfg = runCatching { RustCore.getWebdavConfig(dataDir) }.getOrNull()
        val url = (inputUrl?.trim()?.ifEmpty { null }) ?: cfg?.url ?: return null
        val user = (inputUser?.trim()?.ifEmpty { null }) ?: cfg?.username ?: return null
        val pass = if (!inputPass.isNullOrEmpty()) {
            inputPass
        } else if (cfg != null && cfg.passwordEnc.isNotEmpty() && masterKeyB64.isNotEmpty()) {
            runCatching { RustCore.decryptVault(cfg.passwordEnc, masterKeyB64) }.getOrNull()
        } else null
        if (pass.isNullOrEmpty()) return null
        return Triple(url, user, pass)
    }

    var webdavTesting by mutableStateOf(false)

    private fun isWebDavAuthError(err: Throwable?): Boolean {
        val raw = (err?.message ?: "").lowercase()
        return raw.contains("err_webdav_auth") || raw.contains("http 401") || raw.contains("http 403")
    }

    private fun formatWebDavError(err: Throwable?, isDownload: Boolean = false): String {
        val raw = (err?.message ?: "").trim()
        val lower = raw.lowercase()
        return when {
            lower.contains("err_webdav_auth") || lower.contains("http 401") || lower.contains("http 403") ->
                t("账号或应用专用密码错误，请检查授权信息")
            lower.contains("dns") || lower.contains("failed to lookup") || lower.contains("name or service not known") || lower.contains("no such host") ->
                t("无法解析服务器域名，请检查地址是否正确")
            lower.contains("timed out") || lower.contains("timeout") ->
                t("连接超时，请检查网络或服务器状态")
            lower.contains("certificate") || lower.contains("tls") || lower.contains("ssl") || lower.contains("handshake") ->
                t("服务器 HTTPS 证书异常，无法建立安全连接")
            lower.contains("connection refused") || lower.contains("connection reset") || lower.contains("connect error") || lower.contains("error trying to connect") || lower.contains("client error (connect)") ->
                t("无法连接到服务器，请确认地址与端口已开启")
            lower.contains("http 404") || lower.contains("err_webdav_not_found") ->
                if (isDownload) t("云端未找到备份文件，请确认路径或先在其他设备上传")
                else t("目标路径不存在，请先在网盘创建对应文件夹")
            lower.contains("http 405") || lower.contains("http 409") ->
                t("目标文件夹不存在或无写入权限，请先在网盘创建目录")
            lower.contains("http 500") || lower.contains("http 502") || lower.contains("http 503") || lower.contains("http 504") ->
                t("网盘服务器暂时不可用，请稍后重试")
            lower.contains("err_webdav_url") ->
                t("服务器地址格式不正确，请使用 https:// 开头")
            lower.contains("err_webdav_empty") ->
                t("本地保险箱尚未创建，无法上传")
            lower.contains("err_webdav_net") || lower.contains("error sending request") ->
                t("网络连接失败，请检查网络与服务器地址")
            else -> t("连接失败，请检查网络与配置")
        }
    }

    private fun formatSyncClock(): String {
        return java.text.SimpleDateFormat("MM-dd HH:mm", java.util.Locale.getDefault()).format(java.util.Date())
    }

    fun setWebDavAutoSync(enabled: Boolean) {
        webdavAutoSync = enabled
        saveMeta()
        showToast(if (enabled) t("已开启自动同步") else t("已关闭自动同步"))
        if (enabled && webdavConfigured && localDirty) {
            triggerWebDavSync(manual = false)
        }
    }

    fun testWebDavConnection(url: String, user: String, pass: String) {
        val u = url.trim()
        val usr = user.trim()
        if (u.isEmpty() || usr.isEmpty() || (pass.isEmpty() && !webdavHasSavedPass)) {
            showToast(t("请先填写完整地址、账号与授权密码"), true)
            return
        }
        if (!isValidWebDavUrl(u)) {
            showToast(t("仅支持 https:// 服务器地址"), true)
            return
        }
        val creds = resolveWebDavCredentials(u, usr, pass.ifEmpty { null })
        if (creds == null) {
            showToast(t("请先填写完整地址、账号与授权密码"), true)
            return
        }
        webdavTesting = true
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching { RustCore.webdavTest(creds.first, creds.second, creds.third) }
            }
            webdavTesting = false
            result.onSuccess {
                showToast(t("连接测试成功"))
            }.onFailure { err ->
                showToast(formatWebDavError(err, false), true)
            }
        }
    }

    fun saveWebDavConfig(url: String, user: String, pass: String, onSaved: () -> Unit = {}) {
        val u = url.trim()
        val usr = user.trim()
        if (u.isEmpty() || usr.isEmpty() || (pass.isEmpty() && !webdavHasSavedPass)) {
            showToast(t("请先填写完整地址、账号与授权密码"), true)
            return
        }
        if (!isValidWebDavUrl(u)) {
            showToast(t("仅支持 https:// 服务器地址"), true)
            return
        }
        if (masterKeyB64.isEmpty()) {
            showToast(t("请先解锁保险箱"), true)
            return
        }
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val existingCfg = RustCore.getWebdavConfig(dataDir)
                    val passwordEnc = if (pass.isNotEmpty()) {
                        RustCore.encryptVault(pass, masterKeyB64)
                    } else {
                        existingCfg?.passwordEnc ?: throw IllegalStateException(t("请输入授权密码"))
                    }
                    val normalized = normalizeWebDavUrlPreview(u)
                    RustCore.saveWebdavConfig(dataDir, normalized, usr, passwordEnc)
                    normalized
                }
            }
            res.onSuccess { normUrl ->
                val urlChanged = webdavUrl.isNotEmpty() && normUrl != webdavUrl
                webdavUrl = normUrl
                webdavUser = usr
                webdavHasSavedPass = true
                webdavConfigured = true
                if (urlChanged) {
                    webdavSnapshot = null
                    webdavLastSync = ""
                }
                saveMeta()
                showToast(t("WebDAV 配置已加密保存"))
                onSaved()
            }.onFailure { err ->
                showToast(formatWebDavError(err, false), true)
            }
        }
    }

    private fun saveCurrentVaultAsBase() {
        runCatching {
            val raw = RustCore.loadVaultFile(dataDir)
            if (raw.isNotBlank()) {
                RustCore.saveVaultBaseFile(dataDir, raw)
            }
        }
    }

    fun disconnectWebDav() {
        debounceSyncJob?.cancel()
        runCatching { RustCore.clearWebdavConfig(dataDir) }
        runCatching { RustCore.clearVaultBaseFile(dataDir) }
        webdavConfigured = false
        webdavUrl = ""
        webdavUser = ""
        webdavHasSavedPass = false
        webdavLastSync = ""
        webdavSnapshot = null
        localDirty = false
        showWebdavConflictSheet = false
        pendingMergeConflicts = emptyList()
        pendingMergedJson = ""
        pendingConflictMode = false
        dismissRemoteSaltDialog()
        saveMeta()
        showToast(t("已断开 WebDAV 同步"))
    }

    private fun isRemoteChanged(stat: WebDavStat): Boolean {
        if (!stat.exists) return false
        val snap = webdavSnapshot ?: return true
        if (stat.etag != null && snap.etag != null && stat.etag != snap.etag) return true
        if (stat.lastModified != null && snap.lastModified != null && stat.lastModified != snap.lastModified) return true
        if (stat.size != snap.size) return true
        return false
    }

    private fun updateSnapshotAndSyncTime(stat: WebDavStat) {
        webdavSnapshot = WebDavSnapshot(stat.etag, stat.lastModified, stat.size)
        webdavLastSync = formatSyncClock()
        localDirty = false
        saveMeta()
    }

    private fun scheduleDebouncedUpload() {
        if (!webdavConfigured || !webdavAutoSync || screen != AppScreen.HOME) return
        debounceSyncJob?.cancel()
        debounceSyncJob = viewModelScope.launch {
            delay(2000L)
            if (!webdavConfigured || !webdavAutoSync || screen != AppScreen.HOME || webdavSyncing || !localDirty) return@launch
            val creds = resolveWebDavCredentials() ?: return@launch
            webdavSyncing = true
            val outcome = withContext(Dispatchers.IO) {
                runCatching {
                    val stat = RustCore.webdavStat(creds.first, creds.second, creds.third)
                    if (!stat.exists || !isRemoteChanged(stat)) {
                        val uploaded = RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third)
                        "UPLOADED" to uploaded
                    } else {
                        "CONFLICT" to stat
                    }
                }
            }
            webdavSyncing = false
            outcome.onSuccess { (tag, stat) ->
                if (tag == "UPLOADED") {
                    saveCurrentVaultAsBase()
                    updateSnapshotAndSyncTime(stat)
                } else {
                    performSmartMergeWithRemote(creds, manual = false)
                }
            }.onFailure { err ->
                if (isWebDavAuthError(err)) {
                    showToast(formatWebDavError(err, false), true)
                }
            }
        }
    }

    fun triggerWebDavSync(manual: Boolean) {
        if (!webdavConfigured || screen != AppScreen.HOME) {
            if (manual) showToast(t("请先保存服务器配置"), true)
            return
        }
        val creds = resolveWebDavCredentials() ?: run {
            if (manual) showToast(t("请先保存服务器配置"), true)
            return
        }
        if (webdavSyncing) return
        webdavSyncing = true
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val stat = RustCore.webdavStat(creds.first, creds.second, creds.third)
                    val remoteChanged = isRemoteChanged(stat)
                    when {
                        !stat.exists -> {
                            val up = RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third)
                            Triple("UPLOADED", up, null as String?)
                        }
                        remoteChanged && localDirty -> {
                            Triple("CONFLICT", stat, null as String?)
                        }
                        remoteChanged && !localDirty -> {
                            val dl = RustCore.webdavDownload(creds.first, creds.second, creds.third)
                            Triple("DOWNLOADED", dl.stat, dl.content)
                        }
                        !remoteChanged && localDirty -> {
                            val up = RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third)
                            Triple("UPLOADED", up, null as String?)
                        }
                        else -> Triple("UP_TO_DATE", stat, null as String?)
                    }
                }
            }
            webdavSyncing = false
            res.onSuccess { (action, stat, content) ->
                when (action) {
                    "UPLOADED" -> {
                        saveCurrentVaultAsBase()
                        updateSnapshotAndSyncTime(stat)
                        if (manual) showToast(t("已同步至云端"))
                    }
                    "CONFLICT" -> {
                        performSmartMergeWithRemote(creds, manual = manual)
                    }
                    "DOWNLOADED" -> {
                        if (content != null) {
                            applyDownloadedVault(content, stat, manual = manual)
                        }
                    }
                    "UP_TO_DATE" -> {
                        if (manual) {
                            webdavLastSync = formatSyncClock()
                            saveMeta()
                            showToast(t("云端与本机已是最新"))
                        }
                    }
                }
            }.onFailure { err ->
                if (manual || isWebDavAuthError(err)) {
                    showToast(formatWebDavError(err, false), true)
                }
            }
        }
    }

    private fun formatAutoMergeToast(stats: MergeStats): String {
        val isEn = t("保留本机") != "保留本机"
        val parts = mutableListOf<String>()
        if (stats.autoAddedFromRemote > 0) {
            parts.add(if (isEn) "+${stats.autoAddedFromRemote} added" else "新增 ${stats.autoAddedFromRemote}")
        }
        if (stats.autoUpdatedFromRemote > 0) {
            parts.add(if (isEn) "${stats.autoUpdatedFromRemote} updated" else "更新 ${stats.autoUpdatedFromRemote}")
        }
        if (stats.autoDeletedFromRemote > 0) {
            parts.add(if (isEn) "${stats.autoDeletedFromRemote} deleted" else "删除 ${stats.autoDeletedFromRemote}")
        }
        if (parts.isEmpty()) return t("已自动无损合并云端变更")
        return if (isEn) "Auto-merged: ${parts.joinToString(", ")}" else "已自动合并：${parts.joinToString("、")}"
    }

    private fun performSmartMergeWithRemote(creds: Triple<String, String, String>, manual: Boolean) {
        if (webdavSyncing) return
        webdavSyncing = true
        val localJson = buildPayloadJsonString()
        val key = masterKeyB64
        val salt = saltB64
        viewModelScope.launch {
            val dlRes = withContext(Dispatchers.IO) {
                runCatching { RustCore.webdavDownload(creds.first, creds.second, creds.third) }
            }
            dlRes.onFailure { err ->
                webdavSyncing = false
                if (manual || isWebDavAuthError(err)) {
                    showToast(formatWebDavError(err, true), true)
                }
                return@launch
            }
            val dl = dlRes.getOrNull() ?: run {
                webdavSyncing = false
                return@launch
            }
            val (remoteSalt, remoteCipher) = parseVaultFileContent(dl.content)
            val sameSalt = remoteSalt.isEmpty() || remoteSalt == salt
            val remoteJson = if (sameSalt && key.isNotEmpty()) {
                runCatching { RustCore.decryptVault(remoteCipher, key) }.getOrNull()
            } else null

            if (remoteJson == null) {
                webdavSyncing = false
                pendingRemoteContent = dl.content
                pendingRemoteStat = dl.stat
                pendingRemoteNeedsMerge = true
                showRemoteSaltPwdDialog = true
                return@launch
            }

            val mergeRes = withContext(Dispatchers.IO) {
                runCatching {
                    val baseRaw = runCatching { RustCore.loadVaultBaseFile(dataDir) }.getOrDefault("")
                    val baseJson = if (baseRaw.isNotBlank()) {
                        val (bSalt, bCipher) = parseVaultFileContent(baseRaw)
                        if (bSalt.isEmpty() || bSalt == salt) {
                            runCatching { RustCore.decryptVault(bCipher, key) }.getOrNull()
                        } else null
                    } else null
                    RustCore.mergeVaults(localJson, remoteJson, baseJson)
                }
            }

            mergeRes.onFailure { err ->
                webdavSyncing = false
                if (manual) showToast(err.message ?: t("同步失败"), true)
            }.onSuccess { merged ->
                if (merged.conflicts.isEmpty()) {
                    applyDecryptedPayload(merged.mergedJson)
                    persistVaultInternal(markDirty = false)
                    val upRes = withContext(Dispatchers.IO) {
                        runCatching { RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third) }
                    }
                    webdavSyncing = false
                    upRes.onSuccess { newStat ->
                        saveCurrentVaultAsBase()
                        updateSnapshotAndSyncTime(newStat)
                        showToast(formatAutoMergeToast(merged.stats))
                    }.onFailure { err ->
                        localDirty = true
                        saveMeta()
                        if (manual || isWebDavAuthError(err)) {
                            showToast(formatWebDavError(err, false), true)
                        }
                    }
                } else {
                    webdavSyncing = false
                    pendingMergedJson = merged.mergedJson
                    pendingMergeConflicts = merged.conflicts
                    showWebdavConflictSheet = true
                }
            }
        }
    }

    fun applyPendingMergeResolutions(choices: Map<String, String>) {
        val conflicts = pendingMergeConflicts
        val mergedJson = pendingMergedJson
        if (conflicts.isEmpty() || mergedJson.isEmpty()) {
            showWebdavConflictSheet = false
            return
        }
        val creds = resolveWebDavCredentials() ?: run {
            showToast(t("请先保存服务器配置"), true)
            return
        }
        showWebdavConflictSheet = false
        webdavSyncing = true
        viewModelScope.launch {
            val applyRes = withContext(Dispatchers.IO) {
                runCatching { RustCore.applyMergeResolutions(mergedJson, conflicts, choices) }
            }
            applyRes.onFailure { err ->
                webdavSyncing = false
                showToast(err.message ?: t("同步失败"), true)
            }.onSuccess { finalJson ->
                applyDecryptedPayload(finalJson)
                persistVaultInternal(markDirty = false)
                val upRes = withContext(Dispatchers.IO) {
                    runCatching { RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third) }
                }
                webdavSyncing = false
                pendingMergeConflicts = emptyList()
                pendingMergedJson = ""
                upRes.onSuccess { newStat ->
                    saveCurrentVaultAsBase()
                    updateSnapshotAndSyncTime(newStat)
                    showToast(t("已合并并同步至云端"))
                }.onFailure { err ->
                    localDirty = true
                    saveMeta()
                    showToast(formatWebDavError(err, false), true)
                }
            }
        }
    }

    fun cancelPendingMerge() {
        showWebdavConflictSheet = false
        pendingMergeConflicts = emptyList()
        pendingMergedJson = ""
    }

    private fun applyDownloadedVault(
        content: String,
        stat: WebDavStat,
        manual: Boolean = false,
        isConflictOverride: Boolean = false
    ) {
        val (remoteSalt, cipher) = parseVaultFileContent(content)
        if (remoteSalt.isNotEmpty() && remoteSalt == saltB64 && masterKeyB64.isNotEmpty()) {
            try {
                val plain = RustCore.decryptVault(cipher, masterKeyB64)
                applyDecryptedPayload(plain)
                RustCore.saveVaultFile(dataDir, "$remoteSalt:$cipher")
                runCatching { RustCore.saveVaultBaseFile(dataDir, "$remoteSalt:$cipher") }
                updateSnapshotAndSyncTime(stat)
                if (isConflictOverride) showToast(t("已下载云端版本并更新本机"))
                else if (manual) showToast(t("已从云端更新"))
                return
            } catch (_: Exception) {
                // Fall through to master password prompt
            }
        }
        pendingRemoteContent = content
        pendingRemoteStat = stat
        pendingRemoteNeedsMerge = false
        showRemoteSaltPwdDialog = true
    }

    fun submitRemoteSaltPassword(password: String) {
        if (isBusy) return
        val content = pendingRemoteContent ?: return
        val stat = pendingRemoteStat ?: return
        if (password.isEmpty()) {
            showToast(t("输入主密码"), true)
            return
        }
        isBusy = true
        val needsMerge = pendingRemoteNeedsMerge
        val localJson = if (needsMerge) buildPayloadJsonString() else ""
        val oldKey = masterKeyB64
        val oldSalt = saltB64
        viewModelScope.launch {
            try {
                val res = withContext(Dispatchers.Default) {
                    runCatching {
                        val (remoteSalt, cipher) = parseVaultFileContent(content)
                        val (newKey, plain) = deriveAndDecryptWithFallback(password, remoteSalt, cipher)
                        Triple(remoteSalt, newKey, plain)
                    }
                }
                res.onSuccess { (remoteSalt, newKey, plain) ->
                    val oldWdCfg = runCatching { RustCore.getWebdavConfig(dataDir) }.getOrNull()
                    val oldWdPass = if (oldWdCfg != null && oldWdCfg.passwordEnc.isNotEmpty() && oldKey.isNotEmpty()) {
                        runCatching { RustCore.decryptVault(oldWdCfg.passwordEnc, oldKey) }.getOrNull()
                    } else null

                    if (gesturePattern.startsWith("gh2:") && remoteSalt != oldSalt) {
                        gesturePattern = ""
                        gestureOn = false
                    }

                    saltB64 = remoteSalt
                    masterKeyB64 = newKey
                    if (oldWdCfg != null && oldWdPass != null) {
                        val newEnc = RustCore.encryptVault(oldWdPass, newKey)
                        runCatching { RustCore.saveWebdavConfig(dataDir, oldWdCfg.url, oldWdCfg.username, newEnc) }
                    }
                    pendingRemoteContent = null
                    pendingRemoteStat = null
                    pendingRemoteNeedsMerge = false
                    showRemoteSaltPwdDialog = false

                    if (needsMerge && localJson.isNotEmpty()) {
                        val mergeRes = withContext(Dispatchers.IO) {
                            runCatching {
                                val baseRaw = runCatching { RustCore.loadVaultBaseFile(dataDir) }.getOrDefault("")
                                val baseJson = if (baseRaw.isNotBlank()) {
                                    val (bSalt, bCipher) = parseVaultFileContent(baseRaw)
                                    if (bSalt.isEmpty() || bSalt == oldSalt) {
                                        runCatching { RustCore.decryptVault(bCipher, oldKey) }.getOrNull()
                                    } else null
                                } else null
                                RustCore.mergeVaults(localJson, plain, baseJson)
                            }
                        }
                        mergeRes.onSuccess { merged ->
                            if (merged.conflicts.isEmpty()) {
                                applyDecryptedPayload(merged.mergedJson)
                                persistVaultInternal(markDirty = false)
                                val creds = resolveWebDavCredentials()
                                if (creds != null) {
                                    val upRes = withContext(Dispatchers.IO) {
                                        runCatching { RustCore.webdavUpload(dataDir, creds.first, creds.second, creds.third) }
                                    }
                                    upRes.onSuccess { newStat ->
                                        saveCurrentVaultAsBase()
                                        updateSnapshotAndSyncTime(newStat)
                                        showToast(formatAutoMergeToast(merged.stats))
                                    }.onFailure { err ->
                                        localDirty = true
                                        saveMeta()
                                        showToast(formatWebDavError(err, false), true)
                                    }
                                } else {
                                    saveCurrentVaultAsBase()
                                    updateSnapshotAndSyncTime(stat)
                                    showToast(formatAutoMergeToast(merged.stats))
                                }
                            } else {
                                pendingMergedJson = merged.mergedJson
                                pendingMergeConflicts = merged.conflicts
                                showWebdavConflictSheet = true
                                saveMeta()
                            }
                        }.onFailure { err ->
                            showToast(err.message ?: t("同步失败"), true)
                        }
                    } else {
                        applyDecryptedPayload(plain)
                        RustCore.saveVaultFile(dataDir, content.trim())
                        runCatching { RustCore.saveVaultBaseFile(dataDir, content.trim()) }
                        updateSnapshotAndSyncTime(stat)
                        showToast(t("已从云端更新"))
                    }
                }.onFailure {
                    showToast(t("主密码不正确"), true)
                }
            } finally {
                isBusy = false
            }
        }
    }

    fun dismissRemoteSaltDialog() {
        showRemoteSaltPwdDialog = false
        pendingRemoteContent = null
        pendingRemoteStat = null
        pendingRemoteNeedsMerge = false
    }

    fun restoreFromWebDavOnboarding(
        url: String,
        user: String,
        pass: String,
        masterPassword: String,
        onSuccess: () -> Unit
    ) {
        val u = url.trim()
        val usr = user.trim()
        if (u.isEmpty() || usr.isEmpty() || pass.isEmpty() || masterPassword.isEmpty()) {
            showToast(t("请先填写完整地址、账号与授权密码"), true)
            return
        }
        if (!isValidWebDavUrl(u)) {
            showToast(t("仅支持 https:// 服务器地址"), true)
            return
        }
        webdavSyncing = true
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val dl = RustCore.webdavDownload(u, usr, pass)
                    val (remoteSalt, cipher) = parseVaultFileContent(dl.content)
                    if (remoteSalt.isEmpty()) throw IllegalStateException("ERR_SALT_MISSING")
                    val (derivedKey, plain) = try {
                        deriveAndDecryptWithFallback(masterPassword, remoteSalt, cipher)
                    } catch (_: Exception) {
                        throw IllegalStateException("ERR_MASTER_PWD_WRONG")
                    }
                    val passEnc = RustCore.encryptVault(pass, derivedKey)
                    val normalized = normalizeWebDavUrlPreview(u)
                    RustCore.saveWebdavConfig(dataDir, normalized, usr, passEnc)
                    RustCore.saveVaultFile(dataDir, "$remoteSalt:$cipher")
                    runCatching { RustCore.saveVaultBaseFile(dataDir, "$remoteSalt:$cipher") }
                    Triple(remoteSalt, derivedKey, plain to dl.stat)
                }
            }
            webdavSyncing = false
            res.onSuccess { (rSalt, key, pair) ->
                val (plain, stat) = pair
                saltB64 = rSalt
                masterKeyB64 = key
                applyDecryptedPayload(plain)
                webdavConfigured = true
                webdavUrl = normalizeWebDavUrlPreview(u)
                webdavUser = usr
                webdavHasSavedPass = true
                updateSnapshotAndSyncTime(stat)
                recordUserActivity()
                screen = AppScreen.HOME
                activeTab = HomeTab.VAULT
                showToast(t("已从云端更新"))
                onSuccess()
            }.onFailure { err ->
                if (err.message == "ERR_MASTER_PWD_WRONG") {
                    showToast(t("主密码不正确"), error = true)
                } else {
                    showToast(formatWebDavError(err, isDownload = true), error = true)
                }
            }
        }
    }

    // ============================================================
    // Export (.json / .kdbx via Android SAF)
    // ============================================================

    fun exportJsonToUri(uri: Uri, resolver: ContentResolver, fileName: String) {
        val activeItems = items.filter { it.deletedAt == null }
        val totpsSnapshot = standaloneTotps.toList()
        if (activeItems.isEmpty() && totpsSnapshot.isEmpty()) {
            showToast(t("当前保险箱暂无可导出的凭证"), true)
            return
        }
        val foldersJsonSnapshot = buildFoldersJsonArray()
        val keySnapshot = masterKeyB64
        val kdfSnapshot = kdfType
        val saltSnapshot = saltB64
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val isoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
                        timeZone = TimeZone.getTimeZone("UTC")
                    }
                    val plainObj = JSONObject().apply {
                        put("version", "1.0.0")
                        put("exportedAt", isoFmt.format(Date()))
                        put("folders", foldersJsonSnapshot)
                        val iArr = JSONArray()
                        activeItems.forEach { iArr.put(serializeVaultItem(it)) }
                        put("vaultItems", iArr)
                        val tArr = JSONArray()
                        totpsSnapshot.forEach { tp ->
                            tArr.put(JSONObject().apply {
                                put("id", tp.id)
                                put("issuer", tp.issuer)
                                put("account", tp.account)
                                put("secret", tp.secret)
                            })
                        }
                        put("standaloneTotps", tArr)
                    }
                    val plainStr = plainObj.toString()
                    val checksum = RustCore.computeSha256(plainStr)
                    val encPayload = RustCore.encryptVault(plainStr, keySnapshot)
                    val backupObj = JSONObject().apply {
                        put("isEncrypted", true)
                        put("version", "1.0.0")
                        put("kdf", kdfSnapshot)
                        put("salt", saltSnapshot)
                        put("checksum", checksum)
                        put("encryptedPayload", encPayload)
                        put("hint", "SecureVault Encrypted Backup")
                    }
                    val out = resolver.openOutputStream(uri) ?: throw IllegalStateException("ERR_OPEN_OUTPUT")
                    out.use { it.write(backupObj.toString(2).toByteArray(Charsets.UTF_8)) }
                }
            }
            res.onSuccess {
                showToast("${t("已保存")}：$fileName")
            }.onFailure {
                showToast(t("导出失败，请重试"), true)
            }
        }
    }

    fun exportKdbxToUri(uri: Uri, resolver: ContentResolver, kdbxPassword: String, fileName: String) {
        val activeItems = items.filter { it.deletedAt == null }
        if (activeItems.isEmpty() && standaloneTotps.isEmpty()) {
            showToast(t("当前保险箱暂无可导出的凭证"), true)
            return
        }
        viewModelScope.launch {
            val res = withContext(Dispatchers.IO) {
                runCatching {
                    val tmpFile = File(cacheDir, "export_${System.currentTimeMillis()}.kdbx")
                    try {
                        val iArr = JSONArray()
                        activeItems.forEach { iArr.put(serializeVaultItem(it)) }
                        val itemsJson = JSONObject().put("items", iArr).toString()
                        RustCore.exportKdbx(tmpFile.absolutePath, itemsJson, kdbxPassword)
                        val out = resolver.openOutputStream(uri) ?: throw IllegalStateException("ERR_OPEN_OUTPUT")
                        out.use { os -> tmpFile.inputStream().use { it.copyTo(os) } }
                    } finally {
                        tmpFile.delete()
                    }
                }
            }
            res.onSuccess {
                showToast("${t("已保存")}：$fileName")
            }.onFailure {
                showToast(t("导出失败，请重试"), true)
            }
        }
    }

    // ============================================================
    // 3-Step Import (JSON encrypted/plain, KDBX, CSV)
    // ============================================================

    fun resolveDisplayName(uri: Uri, resolver: ContentResolver): String {
        var name = "backup"
        runCatching {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) name = c.getString(idx) ?: name
                }
            }
        }
        return name
    }

    fun stageImportUri(
        uri: Uri,
        resolver: ContentResolver,
        sourceType: ImportSourceType,
        onNeedsPassword: (cachedPath: String, fileName: String, badge: String) -> Unit,
        onPreviewReady: (ImportPreviewData) -> Unit
    ) {
        viewModelScope.launch {
            val displayName = withContext(Dispatchers.IO) { resolveDisplayName(uri, resolver) }
            val staged = withContext(Dispatchers.IO) {
                runCatching {
                    val rawExt = displayName.substringAfterLast('.', "tmp")
                    val ext = rawExt.filter { it.isLetterOrDigit() }.take(8).ifEmpty { "tmp" }
                    val tmp = File(cacheDir, "import_${System.currentTimeMillis()}.$ext")
                    val ins = resolver.openInputStream(uri) ?: throw IllegalStateException("ERR_OPEN_INPUT")
                    ins.use { i -> copyInputBounded(i, tmp, 64L * 1024 * 1024, t("导入文件超过 64 MB 限制")) }
                    tmp
                }
            }
            staged.onFailure { err ->
                showToast(err.message ?: t("读取文件失败"), true)
                return@launch
            }
            val tmpFile = staged.getOrThrow()

            if (sourceType == ImportSourceType.KDBX || displayName.lowercase(Locale.ROOT).endsWith(".kdbx")) {
                onNeedsPassword(tmpFile.absolutePath, displayName, "KeePass (.kdbx)")
                return@launch
            }

            val textRes = withContext(Dispatchers.IO) {
                runCatching { RustCore.readExportFile(tmpFile.absolutePath) }
            }
            textRes.onFailure { err ->
                tmpFile.delete()
                showToast(err.message ?: t("读取文件失败"), true)
                return@launch
            }
            val text = textRes.getOrThrow().removePrefix("\uFEFF")
            val trimmed = text.trim()
            if (trimmed.startsWith("{")) {
                val obj = runCatching { JSONObject(trimmed) }.getOrNull()
                if (obj != null && obj.optBoolean("isEncrypted", false)) {
                    onNeedsPassword(tmpFile.absolutePath, displayName, t("锁匣加密备份"))
                    return@launch
                }
            }

            // Plaintext JSON or CSV
            val parsed = withContext(Dispatchers.Default) {
                runCatching { parsePlaintextImport(text, displayName, sourceType) }
            }
            tmpFile.delete()
            parsed.onSuccess { preview ->
                if (preview.items.isEmpty() && preview.standaloneTotps.isEmpty()) {
                    showToast(t("未在文件中识别到有效凭证"), true)
                } else {
                    onPreviewReady(preview)
                }
            }.onFailure { err ->
                showToast(err.message ?: t("文件解析失败"), true)
            }
        }
    }

    fun decryptImportFile(
        cachedPath: String,
        fileName: String,
        sourceType: ImportSourceType,
        password: String,
        keyfilePath: String? = null,
        onPreviewReady: (ImportPreviewData) -> Unit
    ) {
        if (isBusy) return
        val isKdbx = sourceType == ImportSourceType.KDBX || fileName.lowercase(Locale.ROOT).endsWith(".kdbx")
        if (password.isEmpty() && !(isKdbx && !keyfilePath.isNullOrBlank())) {
            showToast(t("请输入备份文件解密密码"), true)
            return
        }
        isBusy = true
        viewModelScope.launch {
            val res = try {
                withContext(Dispatchers.Default) {
                runCatching {
                    if (isKdbx) {
                        val jsonStr = RustCore.importKdbx(cachedPath, password, keyfilePath)
                        val obj = JSONObject(jsonStr)
                        val iArr = obj.optJSONArray("items") ?: JSONArray()
                        val parsedItems = mutableListOf<VaultItem>()
                        val folderSet = linkedSetOf<String>()
                        for (i in 0 until iArr.length()) {
                            val o = iArr.getJSONObject(i)
                            val folder = normalizeFolderName(o.optString("folder", ""))
                            if (folder != DEFAULT_FOLDER) folderSet.add(folder)
                            val customObj = o.optJSONObject("custom")
                            val otpRaw = customObj?.optString("otp", "") ?: ""
                            val otpSecret = if (otpRaw.startsWith("otpauth://")) {
                                runCatching { RustCore.parseOtpauthUri(otpRaw).secret }.getOrDefault("")
                            } else otpRaw
                            val pwd = o.optString("password", "")
                            val username = o.optString("username", "")
                            val urlVal = o.optString("url", "")
                            val notesVal = o.optString("notes", "")
                            val explicitType = customObj?.optString("SecureVaultType", "")?.trim().orEmpty()
                            val cardName = customObj?.optString("持卡人", "").orEmpty()
                            val cardNumber = customObj?.optString("卡号", "").orEmpty()
                            val cardExpiry = customObj?.optString("有效期", "").orEmpty()
                            val cardCvv = customObj?.optString("CVV", "").orEmpty()
                            val idName = customObj?.optString("姓名", "").orEmpty()
                            val idEmail = customObj?.optString("邮箱", "").orEmpty()
                            val idPhone = customObj?.optString("电话", "").orEmpty()
                            val idAddr = customObj?.optString("地址", "").orEmpty()
                            val hasLoginCore = username.isNotEmpty() || pwd.isNotEmpty() || urlVal.isNotEmpty() || otpSecret.isNotEmpty()
                            val resolvedType = when (explicitType) {
                                "card" -> ItemType.CARD
                                "note" -> ItemType.NOTE
                                "identity" -> ItemType.IDENTITY
                                "login" -> ItemType.LOGIN
                                else -> when {
                                    (cardNumber.isNotEmpty() && (cardExpiry.isNotEmpty() || cardCvv.isNotEmpty())) ||
                                        (!hasLoginCore && (cardNumber.isNotEmpty() || cardExpiry.isNotEmpty() || cardCvv.isNotEmpty() || cardName.isNotEmpty())) -> ItemType.CARD
                                    !hasLoginCore && (idName.isNotEmpty() || idEmail.isNotEmpty() || idPhone.isNotEmpty() || idAddr.isNotEmpty()) -> ItemType.IDENTITY
                                    !hasLoginCore && notesVal.isNotEmpty() -> ItemType.NOTE
                                    else -> ItemType.LOGIN
                                }
                            }
                            val reservedCustomKeys = buildSet {
                                add("otp")
                                add("SecureVaultType")
                                if (resolvedType == ItemType.CARD) {
                                    addAll(listOf("持卡人", "卡号", "有效期", "CVV"))
                                }
                                if (resolvedType == ItemType.IDENTITY) {
                                    addAll(listOf("姓名", "邮箱", "电话", "地址"))
                                }
                            }
                            val extraCustomFields = LinkedHashMap<String, String>()
                            if (customObj != null) {
                                val keys = customObj.keys()
                                while (keys.hasNext()) {
                                    val ck = keys.next()
                                    if (ck !in reservedCustomKeys) {
                                        val cv = customObj.optString(ck, "")
                                        if (cv.isNotBlank()) extraCustomFields[ck] = cv
                                    }
                                }
                            }
                            parsedItems.add(
                                VaultItem(
                                    id = "imp_${System.currentTimeMillis()}_$i",
                                    type = resolvedType,
                                    title = o.optString("title", "").ifEmpty { urlVal.ifEmpty { "KeePass Item" } },
                                    folder = folder,
                                    username = username,
                                    password = pwd,
                                    url = urlVal,
                                    notes = notesVal,
                                    otpSecret = otpSecret,
                                    cardName = if (resolvedType == ItemType.CARD) cardName else "",
                                    cardNumber = if (resolvedType == ItemType.CARD) cardNumber else "",
                                    cardExpiry = if (resolvedType == ItemType.CARD) cardExpiry else "",
                                    cardCvv = if (resolvedType == ItemType.CARD) cardCvv else "",
                                    identityName = if (resolvedType == ItemType.IDENTITY) idName else "",
                                    identityEmail = if (resolvedType == ItemType.IDENTITY) idEmail else "",
                                    identityPhone = if (resolvedType == ItemType.IDENTITY) idPhone else "",
                                    identityAddress = if (resolvedType == ItemType.IDENTITY) idAddr else "",
                                    expiresAt = o.optString("expiresAt", ""),
                                    customFields = extraCustomFields,
                                    isFavorite = o.optBoolean("favorite", false),
                                    updatedAt = nowUpdatedAt(),
                                    strength = computePasswordStrength(pwd)
                                )
                            )
                        }
                        ImportPreviewData(
                            fileName = fileName,
                            badge = "KeePass (.kdbx)",
                            items = parsedItems,
                            folders = folderSet.toList(),
                            sourcePassword = password
                        )
                    } else {
                        val text = RustCore.readExportFile(cachedPath)
                        val obj = JSONObject(text)
                        val salt = obj.getString("salt")
                        val encPayload = obj.getString("encryptedPayload")
                        val kdf = obj.optString("kdf", "argon2id")
                        val expectedChecksum = obj.optString("checksum", "")
                        val plain = try {
                            val k1 = RustCore.deriveMasterKey(password, salt, kdf)
                            RustCore.decryptVault(encPayload, k1)
                        } catch (_: Exception) {
                            val otherKdf = if (kdf == "pbkdf2") "argon2id" else "pbkdf2"
                            val k2 = RustCore.deriveMasterKey(password, salt, otherKdf)
                            RustCore.decryptVault(encPayload, k2)
                        }
                        if (expectedChecksum.isNotEmpty()) {
                            val actual = RustCore.computeSha256(plain)
                            if (!actual.equals(expectedChecksum, ignoreCase = true)) {
                                throw IllegalStateException("ERR_CHECKSUM_MISMATCH")
                            }
                        }
                        parsePlaintextImport(plain, fileName, ImportSourceType.SUOXIA_JSON).copy(
                            badge = t("锁匣加密备份"),
                            sourcePassword = password
                        )
                    }
                }
            } finally {
                isBusy = false
            }
            res.onSuccess { preview ->
                File(cachedPath).delete()
                if (!keyfilePath.isNullOrBlank()) {
                    File(keyfilePath).delete()
                }
                if (preview.items.isEmpty() && preview.standaloneTotps.isEmpty()) {
                    showToast(t("未在文件中识别到有效凭证"), true)
                } else {
                    showToast(t("备份文件解密成功"))
                    onPreviewReady(preview)
                }
            }.onFailure {
                showToast(t("解密失败，请检查文件密码"), true)
            }
        }
    }

    private fun parsePlaintextImport(
        text: String,
        fileName: String,
        sourceType: ImportSourceType
    ): ImportPreviewData {
        val trimmed = text.removePrefix("\uFEFF").trim()
        val parsedItems = mutableListOf<VaultItem>()
        val folderSet = linkedSetOf<String>()
        val parsedTotps = mutableListOf<StandaloneTotp>()

        if (trimmed.startsWith("{") || trimmed.startsWith("[")) {
            val arr: JSONArray = if (trimmed.startsWith("[")) {
                JSONArray(trimmed)
            } else {
                val root = JSONObject(trimmed)
                // Collect folders if present
                val fArr = root.optJSONArray("folders")
                if (fArr != null) {
                    for (i in 0 until fArr.length()) {
                        val el = fArr.opt(i)
                        val fn = when (el) {
                            is JSONObject -> normalizeFolderName(el.optString("name", ""))
                            is String -> normalizeFolderName(el)
                            else -> DEFAULT_FOLDER
                        }
                        if (fn != DEFAULT_FOLDER) folderSet.add(fn)
                    }
                }
                val tArr = root.optJSONArray("standaloneTotps")
                if (tArr != null) {
                    for (i in 0 until tArr.length()) {
                        val to = tArr.optJSONObject(i) ?: continue
                        val sec = to.optString("secret", "").trim()
                        if (sec.isNotEmpty()) {
                            parsedTotps.add(
                                StandaloneTotp(
                                    id = to.optString("id", "").ifEmpty { "totp_imp_${System.currentTimeMillis()}_$i" },
                                    issuer = to.optString("issuer", ""),
                                    account = to.optString("account", ""),
                                    secret = sec
                                )
                            )
                        }
                    }
                }
                root.optJSONArray("vaultItems")
                    ?: root.optJSONArray("items")
                    ?: JSONArray()
            }
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                // Bitwarden compatibility (login object nested)
                val loginObj = o.optJSONObject("login")
                val item = if (loginObj != null) {
                    val uris = loginObj.optJSONArray("uris")
                    val firstUri = uris?.optJSONObject(0)?.optString("uri", "") ?: ""
                    val pwd = loginObj.optString("password", "")
                    VaultItem(
                        id = "imp_${System.currentTimeMillis()}_$i",
                        type = ItemType.LOGIN,
                        title = o.optString("name", "").ifEmpty { firstUri },
                        folder = DEFAULT_FOLDER,
                        username = loginObj.optString("username", ""),
                        password = pwd,
                        url = firstUri,
                        notes = o.optString("notes", ""),
                        otpSecret = loginObj.optString("totp", ""),
                        updatedAt = nowUpdatedAt(),
                        strength = computePasswordStrength(pwd)
                    )
                } else {
                    parseVaultItemJson(o).copy(id = "imp_${System.currentTimeMillis()}_$i")
                }
                if (item.folder != DEFAULT_FOLDER) folderSet.add(item.folder)
                parsedItems.add(item)
            }
            return ImportPreviewData(
                fileName = fileName,
                badge = if (sourceType == ImportSourceType.SUOXIA_JSON) "JSON" else "JSON",
                items = parsedItems,
                folders = folderSet.toList(),
                standaloneTotps = parsedTotps
            )
        }

        // CSV parsing (Chrome / Edge / Safari / Firefox / 1Password / LastPass / Bitwarden)
        val rows = parseCsvRows(trimmed)
        if (rows.size >= 2) {
            val headers = rows.first().map { it.trim().lowercase(Locale.ROOT) }
            val titleIdx = headers.indexOfFirst { it in listOf("name", "title", "service", "名称", "标题") }
            val urlIdx = headers.indexOfFirst { it in listOf("url", "website", "origin", "login_uri", "uri", "网址") }
            val userIdx = headers.indexOfFirst { it in listOf("username", "login_username", "user", "email", "账号", "用户名") }
            val passIdx = headers.indexOfFirst { it in listOf("password", "login_password", "pass", "密码") }
            val noteIdx = headers.indexOfFirst { it in listOf("note", "notes", "extra", "备注") }
            val folderIdx = headers.indexOfFirst { it in listOf("folder", "grouping", "group", "vault", "分组", "文件夹") }
            val otpIdx = headers.indexOfFirst { it in listOf("otpauth", "totp", "login_totp", "otp", "one-time password", "two_factor") }
            val favIdx = headers.indexOfFirst { it in listOf("fav", "favorite", "isfavorite", "收藏") }
            val typeIdx = headers.indexOfFirst { it in listOf("type", "类型") }

            for (rIdx in 1 until rows.size) {
                val row = rows[rIdx]
                val title = row.getOrNull(titleIdx)?.trim().orEmpty()
                val url = row.getOrNull(urlIdx)?.trim().orEmpty()
                val user = row.getOrNull(userIdx)?.trim().orEmpty()
                val pass = row.getOrNull(passIdx)?.trim().orEmpty()
                val note = row.getOrNull(noteIdx)?.trim().orEmpty()
                val folder = normalizeFolderName(row.getOrNull(folderIdx)?.trim().orEmpty())
                if (folder != DEFAULT_FOLDER) folderSet.add(folder)
                if (title.isEmpty() && url.isEmpty() && user.isEmpty() && pass.isEmpty() && note.isEmpty()) continue
                val rawOtp = row.getOrNull(otpIdx)?.trim().orEmpty()
                val otpSecret = if (rawOtp.isNotEmpty() && (rawOtp.lowercase(Locale.ROOT).startsWith("otpauth://") || rawOtp.lowercase(Locale.ROOT).startsWith("steam://"))) {
                    runCatching { RustCore.parseOtpauthUri(rawOtp).secret }.getOrDefault(rawOtp)
                } else rawOtp
                val favRaw = row.getOrNull(favIdx)?.trim()?.lowercase(Locale.ROOT).orEmpty()
                val isFav = favRaw == "1" || favRaw == "true" || favRaw == "yes"
                val typeRaw = row.getOrNull(typeIdx)?.trim()?.lowercase(Locale.ROOT).orEmpty()
                val resolvedType = if (typeRaw.contains("note") || (url.isEmpty() && user.isEmpty() && pass.isEmpty() && note.isNotEmpty())) {
                    ItemType.NOTE
                } else ItemType.LOGIN
                parsedItems.add(
                    VaultItem(
                        id = "imp_${System.currentTimeMillis()}_$rIdx",
                        type = resolvedType,
                        title = title.ifEmpty { url.ifEmpty { user } },
                        folder = folder,
                        username = user,
                        password = pass,
                        url = url,
                        notes = note,
                        otpSecret = otpSecret,
                        isFavorite = isFav,
                        updatedAt = nowUpdatedAt(),
                        strength = computePasswordStrength(pass)
                    )
                )
            }
        }
        return ImportPreviewData(
            fileName = fileName,
            badge = "CSV",
            items = parsedItems,
            folders = folderSet.toList()
        )
    }

    private fun parseCsvRows(input: String): List<List<String>> {
        val rows = mutableListOf<List<String>>()
        val currentRow = mutableListOf<String>()
        val field = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < input.length) {
            val c = input[i]
            when {
                inQuotes -> {
                    if (c == '"') {
                        if (i + 1 < input.length && input[i + 1] == '"') {
                            field.append('"')
                            i++
                        } else {
                            inQuotes = false
                        }
                    } else {
                        field.append(c)
                    }
                }
                c == '"' -> inQuotes = true
                c == ',' -> {
                    currentRow.add(field.toString())
                    field.clear()
                }
                c == '\r' -> {
                    // skip
                }
                c == '\n' -> {
                    currentRow.add(field.toString())
                    field.clear()
                    if (currentRow.any { it.isNotEmpty() }) rows.add(currentRow.toList())
                    currentRow.clear()
                }
                else -> field.append(c)
            }
            i++
        }
        if (field.isNotEmpty() || currentRow.isNotEmpty()) {
            currentRow.add(field.toString())
            if (currentRow.any { it.isNotEmpty() }) rows.add(currentRow.toList())
        }
        return rows
    }

    fun cleanupStagedImportFile(path: String) {
        if (path.isNotBlank()) {
            runCatching { File(path).delete() }
        }
    }

    fun executeImport(
        preview: ImportPreviewData,
        strategy: ImportStrategy,
        onboardingMasterPwd: String? = null,
        onResult: (Boolean) -> Unit = {}
    ) {
        if (isBusy) return
        val isFromOnboarding = screen == AppScreen.ONBOARDING
        val resolvedOnboardingPwd = if (isFromOnboarding) {
            onboardingMasterPwd?.takeIf { it.length >= 8 }
                ?: preview.sourcePassword?.takeIf { it.length >= 8 }
        } else null

        if (isFromOnboarding && resolvedOnboardingPwd == null) {
            showToast(t("主密码至少 8 位"), true)
            onResult(false)
            return
        }

        isBusy = true
        viewModelScope.launch {
            val kdfRes = withContext(Dispatchers.Default) {
                runCatching {
                    if (isFromOnboarding && resolvedOnboardingPwd != null) {
                        val newSalt = RustCore.generateSalt()
                        val newKey = RustCore.deriveMasterKey(resolvedOnboardingPwd, newSalt, "argon2id")
                        newSalt to newKey
                    } else null
                }
            }
            kdfRes.onFailure { err ->
                isBusy = false
                showToast(err.message ?: t("导入失败"), true)
                onResult(false)
                return@launch
            }

            val derivedPair = kdfRes.getOrNull()
            if (isFromOnboarding && derivedPair != null) {
                saltB64 = derivedPair.first
                masterKeyB64 = derivedPair.second
                rawRootJson = JSONObject()
                folderRecords = mutableListOf()
                items = emptyList()
                folders = emptyList()
                standaloneTotps = emptyList()
            }

            val active = items.filter { it.deletedAt == null }
            val existingKeys = active.map { "${it.title}|${it.username.ifEmpty { it.cardNumber }}" }.toSet()

            val incoming = preview.items.mapIndexed { idx, it ->
                it.copy(
                    id = "imp_${System.currentTimeMillis()}_$idx",
                    folder = normalizeFolderName(it.folder),
                    updatedAt = it.updatedAt.ifEmpty { nowUpdatedAt() },
                    strength = computePasswordStrength(it.password)
                )
            }

            val addedCount: Int
            val incomingTotps = preview.standaloneTotps.mapIndexed { idx, tp ->
                tp.copy(id = "totp_imp_${System.currentTimeMillis()}_$idx")
            }
            when (strategy) {
                ImportStrategy.OVERWRITE -> {
                    items = incoming
                    standaloneTotps = incomingTotps
                    val allOverwriteFolders = (preview.folders.map { normalizeFolderName(it) } + incoming.map { it.folder })
                        .filter { it != DEFAULT_FOLDER }
                        .distinct()
                    folderRecords = allOverwriteFolders
                        .mapIndexed { idx, name -> FolderRecord("f_${System.currentTimeMillis()}_$idx", name) }
                        .toMutableList()
                    folders = folderRecords.map { it.name }
                    addedCount = incoming.size
                }
                ImportStrategy.SKIP_DUPLICATES -> {
                    val unique = incoming.filter { "${it.title}|${it.username.ifEmpty { it.cardNumber }}" !in existingKeys }
                    val normSecret: (String) -> String = { s -> s.trim().uppercase(Locale.ROOT).replace(Regex("[\\s\\-=]"), "") }
                    val seenSecrets = standaloneTotps.map { normSecret(it.secret) }.toMutableSet()
                    val uniqueTotps = incomingTotps.filter { seenSecrets.add(normSecret(it.secret)) }
                    if (unique.isEmpty() && uniqueTotps.isEmpty()) {
                        isBusy = false
                        showToast(t("所有条目均已存在，无需重复导入"), true)
                        onResult(false)
                        return@launch
                    }
                    items = unique + items
                    if (uniqueTotps.isNotEmpty()) {
                        standaloneTotps = uniqueTotps + standaloneTotps
                    }
                    (preview.folders.map { normalizeFolderName(it) } + unique.map { it.folder })
                        .filter { it != DEFAULT_FOLDER }
                        .distinct()
                        .forEach { f ->
                            if (folderRecords.none { it.name == f }) {
                                folderRecords.add(FolderRecord("f_${System.currentTimeMillis()}_${folderRecords.size}", f))
                            }
                        }
                    folders = folderRecords.map { it.name }
                    addedCount = unique.size
                }
                ImportStrategy.MERGE -> {
                    items = incoming + items
                    if (incomingTotps.isNotEmpty()) {
                        standaloneTotps = incomingTotps + standaloneTotps
                    }
                    (preview.folders.map { normalizeFolderName(it) } + incoming.map { it.folder })
                        .filter { it != DEFAULT_FOLDER }
                        .distinct()
                        .forEach { f ->
                            if (folderRecords.none { it.name == f }) {
                                folderRecords.add(FolderRecord("f_${System.currentTimeMillis()}_${folderRecords.size}", f))
                            }
                        }
                    folders = folderRecords.map { it.name }
                    addedCount = incoming.size
                }
            }

            withContext(Dispatchers.Default) {
                persistVaultInternal(markDirty = true)
            }
            saveMeta()
            if (!isFromOnboarding) {
                scheduleDebouncedUpload()
            } else {
                recordUserActivity()
                screen = AppScreen.HOME
                activeTab = HomeTab.VAULT
            }
            isBusy = false
            val msg = if (strategy == ImportStrategy.OVERWRITE) {
                tf("已覆盖导入 %d 条凭证", addedCount)
            } else {
                tf("已成功导入 %d 条凭证", addedCount)
            }
            showToast(msg)
            onResult(true)
        }
    }
}
