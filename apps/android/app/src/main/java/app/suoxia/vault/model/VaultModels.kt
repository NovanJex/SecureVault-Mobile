package app.suoxia.vault.model

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

const val DEFAULT_FOLDER = "默认"
const val ALL_FOLDERS = "全部"

enum class ItemType(val key: String, val label: String) {
    LOGIN("login", "登录"),
    CARD("card", "卡券"),
    NOTE("note", "备忘"),
    IDENTITY("identity", "密保");

    companion object {
        fun fromKey(k: String): ItemType = entries.firstOrNull { it.key == k } ?: LOGIN
    }
}

data class PasswordHistoryEntry(
    val password: String,
    val changedAt: String
)

data class FolderRecord(
    val id: String,
    val name: String,
    val icon: String = "folder"
)

data class VaultItem(
    val id: String,
    val type: ItemType,
    val title: String,
    val folder: String = DEFAULT_FOLDER,
    val username: String = "",
    val password: String = "",
    val url: String = "",
    val cardName: String = "",
    val cardNumber: String = "",
    val cardExpiry: String = "",
    val cardCvv: String = "",
    val identityName: String = "",
    val identityEmail: String = "",
    val identityPhone: String = "",
    val identityAddress: String = "",
    val notes: String = "",
    val otpSecret: String = "",
    val passwordHistory: List<PasswordHistoryEntry> = emptyList(),
    val deletedAt: String? = null,
    val updatedAt: String = "",
    val strength: String = "weak",
    val isFavorite: Boolean = false,
    val expiresAt: String = "",
    val customFields: Map<String, String> = emptyMap(),
    val rawJson: String? = null
)

data class ExpiryBadgeInfo(
    val show: Boolean,
    val expired: Boolean,
    val label: String
)

fun computeExpiryBadge(expiresAt: String, expiredLabel: String, todayLabel: String, daysLeftFmt: (Int) -> String): ExpiryBadgeInfo {
    val clean = expiresAt.trim()
    if (clean.length < 10) return ExpiryBadgeInfo(false, false, "")
    val parts = clean.substring(0, 10).split("-")
    if (parts.size != 3) return ExpiryBadgeInfo(false, false, "")
    val y = parts[0].toIntOrNull() ?: return ExpiryBadgeInfo(false, false, "")
    val m = parts[1].toIntOrNull() ?: return ExpiryBadgeInfo(false, false, "")
    val d = parts[2].toIntOrNull() ?: return ExpiryBadgeInfo(false, false, "")
    val today = java.util.Calendar.getInstance().apply {
        set(java.util.Calendar.HOUR_OF_DAY, 0)
        set(java.util.Calendar.MINUTE, 0)
        set(java.util.Calendar.SECOND, 0)
        set(java.util.Calendar.MILLISECOND, 0)
    }
    val target = java.util.Calendar.getInstance().apply {
        isLenient = false
        set(y, m - 1, d, 0, 0, 0)
        set(java.util.Calendar.MILLISECOND, 0)
    }
    val targetMillis = try {
        target.timeInMillis
    } catch (_: IllegalArgumentException) {
        return ExpiryBadgeInfo(false, false, "")
    }
    val diffDays = kotlin.math.round((targetMillis - today.timeInMillis) / 86_400_000.0).toInt()
    return when {
        diffDays < 0 -> ExpiryBadgeInfo(true, true, expiredLabel)
        diffDays == 0 -> ExpiryBadgeInfo(true, true, todayLabel)
        diffDays <= 30 -> ExpiryBadgeInfo(true, false, daysLeftFmt(diffDays))
        else -> ExpiryBadgeInfo(false, false, "")
    }
}

data class StandaloneTotp(
    val id: String,
    val issuer: String,
    val account: String,
    val secret: String
)

data class WebDavSnapshot(
    val etag: String? = null,
    val lastModified: String? = null,
    val size: Long = 0L
)

enum class ImportSourceType { SUOXIA_JSON, KDBX, BROWSER_CSV_JSON }
enum class ImportStrategy { SKIP_DUPLICATES, MERGE, OVERWRITE }

data class ImportPreviewData(
    val fileName: String,
    val badge: String,
    val items: List<VaultItem>,
    val folders: List<String>,
    val sourcePassword: String? = null,
    val standaloneTotps: List<StandaloneTotp> = emptyList()
)

enum class AppScreen { ONBOARDING, UNLOCK, HOME }
enum class HomeTab(val label: String) { VAULT("保险箱"), TOTP("验证器"), GENERATOR("生成器"), SETTINGS("首选项") }

fun normalizeFolderName(raw: String?): String {
    val trimmed = raw?.trim() ?: ""
    return when (trimmed) {
        "", "未分组", "未分类", "Default", "default", DEFAULT_FOLDER -> DEFAULT_FOLDER
        else -> trimmed
    }
}

fun isDefaultFolder(raw: String?): Boolean = normalizeFolderName(raw) == DEFAULT_FOLDER

fun computePasswordStrength(password: String): String {
    if (password.isEmpty()) return "weak"
    var classes = 0
    if (password.any { it.isLowerCase() }) classes++
    if (password.any { it.isUpperCase() }) classes++
    if (password.any { it.isDigit() }) classes++
    if (password.any { !it.isLetterOrDigit() }) classes++
    return when {
        password.length >= 14 && classes >= 3 -> "strong"
        password.length >= 10 -> "medium"
        else -> "weak"
    }
}

fun nowUpdatedAt(): String {
    return SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
        timeZone = java.util.TimeZone.getTimeZone("UTC")
    }.format(Date())
}

fun formatDisplayUpdatedAt(raw: String): String {
    val s = raw.trim()
    if (s.isEmpty()) return "-"
    if (s.contains("T")) {
        val patterns = listOf("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'", "yyyy-MM-dd'T'HH:mm:ss")
        for (pat in patterns) {
            val parsed = runCatching {
                SimpleDateFormat(pat, Locale.US).apply {
                    timeZone = java.util.TimeZone.getTimeZone("UTC")
                }.parse(s)
            }.getOrNull()
            if (parsed != null) {
                return SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).format(parsed)
            }
        }
    }
    return s
}

fun todayDateString(): String {
    return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
}

fun nowTimeShort(): String {
    return SimpleDateFormat("HH:mm", Locale.US).format(Date())
}

fun normalizeWebDavUrlPreview(raw: String): String {
    val u = raw.trim()
    if (u.isEmpty()) return ""
    if (u.endsWith("/")) return "${u}vault.enc"
    val after = if (u.contains("://")) u.substringAfter("://") else u
    val idx = after.lastIndexOf('/')
    if (idx == -1) return "$u/vault.enc"
    val last = after.substring(idx + 1)
    if (last.isEmpty()) return "${u}vault.enc"
    return if (last.contains('.')) u else "$u/vault.enc"
}

fun isValidWebDavUrl(raw: String): Boolean {
    val u = raw.trim()
    if (u.isEmpty()) return false
    val uri = runCatching { java.net.URI(u) }.getOrNull() ?: return false
    if (!uri.userInfo.isNullOrEmpty()) return false
    val scheme = uri.scheme?.lowercase(Locale.ROOT) ?: return false
    val host = uri.host?.lowercase(Locale.ROOT)?.trim() ?: return false
    if (host.isEmpty()) return false
    return when (scheme) {
        "https" -> true
        "http" -> host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
        else -> false
    }
}
