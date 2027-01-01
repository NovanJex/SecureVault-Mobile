package app.suoxia.vault.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Code
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.fragment.app.FragmentActivity
import app.suoxia.vault.R
import app.suoxia.vault.i18n.AppI18n
import app.suoxia.vault.i18n.t
import app.suoxia.vault.i18n.tf
import app.suoxia.vault.security.BiometricAndKeystoreManager
import app.suoxia.vault.state.VaultViewModel
import kotlinx.coroutines.launch

private const val MOBILE_WEBSITE_URL = "https://novanjex.github.io/SecureVault-Mobile/"
private const val MOBILE_REPO_URL = "https://github.com/NovanJex/SecureVault-Mobile"
private const val MOBILE_ISSUES_URL = "https://github.com/NovanJex/SecureVault-Mobile/issues"
private const val FEEDBACK_EMAIL = "NovanJex@gmail.com"

private fun resolveAppVersion(ctx: android.content.Context): String = runCatching {
    val pkgInfo = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
    pkgInfo.versionName?.trim()?.takeIf { it.isNotEmpty() }
}.getOrNull() ?: "1.0.0"

@Composable
fun SettingsTabScreen(
    p: SvPalette,
    activity: FragmentActivity,
    vm: VaultViewModel,
    onOpenWebDav: () -> Unit,
    onOpenImport: () -> Unit,
    onOpenExport: () -> Unit
) {
    var showChangePwd by remember { mutableStateOf(false) }
    var showGestureSetup by remember { mutableStateOf(false) }
    var showAutoLockSheet by remember { mutableStateOf(false) }
    var showAppLockGuideSheet by remember { mutableStateOf(false) }
    var showAbout by remember { mutableStateOf(false) }
    var pendingBioVerify by remember { mutableStateOf<(() -> Unit)?>(null) }
    var allowGestureVerify by remember { mutableStateOf(false) }
    var pendingDisableLock by remember { mutableStateOf(false) }
    var appLockAuthBusy by remember { mutableStateOf(false) }

    val bioEnabled = vm.bioFaceOn || vm.bioFingerOn

    fun requestDirectBiometricEnable(promptTitle: String, onAuthorized: () -> Unit) {
        if (appLockAuthBusy) return
        appLockAuthBusy = true
        BiometricAndKeystoreManager.authenticate(
            activity = activity,
            title = promptTitle,
            negativeButtonText = t("取消"),
            onSuccess = {
                appLockAuthBusy = false
                onAuthorized()
            },
            onCancelled = {
                appLockAuthBusy = false
            },
            onError = {
                appLockAuthBusy = false
                vm.showToast(t("生物识别未通过或设备暂不可用"), true)
            }
        )
    }

    fun requestAppLockAuth(promptTitle: String, isDisable: Boolean = false, onAuthorized: () -> Unit) {
        if (appLockAuthBusy) return
        val hasBio = vm.bioFaceOn || vm.bioFingerOn
        val hasGesture = vm.gestureOn && vm.gesturePattern.length >= 4
        if (hasBio) {
            appLockAuthBusy = true
            BiometricAndKeystoreManager.authenticate(
                activity = activity,
                title = promptTitle,
                negativeButtonText = if (hasGesture) t("使用手势密码") else t("使用主密码"),
                onSuccess = {
                    appLockAuthBusy = false
                    onAuthorized()
                },
                onCancelled = {
                    appLockAuthBusy = false
                },
                onNegativeFallback = {
                    appLockAuthBusy = false
                    allowGestureVerify = hasGesture
                    pendingDisableLock = isDisable
                    pendingBioVerify = onAuthorized
                },
                onError = {
                    appLockAuthBusy = false
                    allowGestureVerify = hasGesture
                    pendingDisableLock = isDisable
                    pendingBioVerify = onAuthorized
                }
            )
        } else {
            allowGestureVerify = hasGesture
            pendingDisableLock = isDisable
            pendingBioVerify = onAuthorized
        }
    }

    val webdavHost = remember(vm.webdavUrl) {
        runCatching { java.net.URI(vm.webdavUrl).host ?: "" }.getOrDefault("")
    }
    val webdavSub = remember(vm.webdavConfigured, webdavHost, vm.webdavLastSync, vm.webdavAutoSync) {
        if (!vm.webdavConfigured) "" else {
            val syncPart = when {
                vm.webdavLastSync.isNotEmpty() -> "${t("上次同步")} ${vm.webdavLastSync}"
                vm.webdavAutoSync -> t("自动同步已开启")
                else -> t("手动同步")
            }
            if (webdavHost.isNotEmpty()) "$webdavHost · $syncPart" else syncPart
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Text(t("首选项"), fontSize = 21.sp, fontWeight = FontWeight.Bold, color = p.fg)

        // Group 1: Security & Privacy
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                t("安全与隐私"),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.fg.copy(alpha = 0.55f),
                modifier = Modifier.padding(horizontal = 8.dp)
            )
            SvGroupedCard(p = p) {
                SettingsNavRow(p, t("修改主密码"), onClick = { showChangePwd = true })
                SvHairlineDivider(p)
                SettingsSwitchRow(
                    p = p,
                    title = t("应用锁"),
                    subtitle = if (vm.requireUnlock) t("开启后启动或切后台超时需验证身份") else t("当前未开启，仅依赖手机锁屏保护"),
                    checked = vm.requireUnlock,
                    onCheckedChange = { enabled ->
                        if (enabled && !vm.requireUnlock) {
                            vm.requireUnlock = true
                            vm.recordUserActivity()
                            vm.saveMeta()
                            if (!vm.bioFaceOn && !vm.bioFingerOn && !vm.gestureOn) {
                                showAppLockGuideSheet = true
                            }
                        } else if (!enabled && vm.requireUnlock) {
                            requestAppLockAuth(t("验证身份以关闭应用锁"), isDisable = true) {
                                vm.requireUnlock = false
                                vm.bioFaceOn = false
                                vm.bioFingerOn = false
                                vm.gestureOn = false
                                vm.gesturePattern = ""
                                vm.saveMeta()
                                vm.showToast(t("已关闭应用锁"))
                            }
                        }
                    }
                )
                if (vm.requireUnlock) {
                    SvHairlineDivider(p)
                    SettingsSwitchRow(
                        p = p,
                        title = t("生物识别解锁"),
                        subtitle = t("使用设备已录入的指纹或面容快速解锁"),
                        checked = bioEnabled,
                        onCheckedChange = { target ->
                            if (target) {
                                requestDirectBiometricEnable(t("验证生物识别以开启快捷解锁")) {
                                    vm.bioFaceOn = true
                                    vm.bioFingerOn = true
                                    vm.saveMeta()
                                    vm.showToast(t("生物识别解锁已开启"))
                                }
                            } else {
                                vm.bioFaceOn = false
                                vm.bioFingerOn = false
                                vm.saveMeta()
                                vm.showToast(t("已关闭生物识别解锁"))
                            }
                        }
                    )
                    SvHairlineDivider(p)
                    SettingsSwitchRow(
                        p = p,
                        title = t("手势密码"),
                        subtitle = t("绘制九宫格图案，作为快捷或备用解锁方式"),
                        checked = vm.gestureOn,
                        onCheckedChange = { target ->
                            if (target) {
                                requestAppLockAuth(t("验证身份以管理手势密码")) { showGestureSetup = true }
                            } else {
                                vm.gestureOn = false
                                vm.gesturePattern = ""
                                vm.saveMeta()
                                vm.showToast(t("已关闭手势密码"))
                            }
                        }
                    )
                    if (vm.gestureOn) {
                        SvHairlineDivider(p)
                        SettingsNavRow(
                            p = p,
                            title = t("修改手势密码"),
                            onClick = { showGestureSetup = true }
                        )
                    }
                    SvHairlineDivider(p)
                    SettingsNavRow(
                        p = p,
                        title = t("自动锁定"),
                        trailingValue = t(vm.autoLock),
                        onClick = { showAutoLockSheet = true }
                    )
                }
                SvHairlineDivider(p)
                SettingsSwitchRow(
                    p = p,
                    title = t("防截屏与后台隐私保护"),
                    subtitle = t("禁止截屏录屏，切出应用时自动保护"),
                    checked = vm.privacyMask,
                    onCheckedChange = { enabled ->
                        vm.privacyMask = enabled
                        BiometricAndKeystoreManager.setPrivacyScreen(activity, enabled)
                        vm.saveMeta()
                    }
                )
            }
        }

        // Group 2: Sync & Backup
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                t("同步与备份"),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.fg.copy(alpha = 0.55f),
                modifier = Modifier.padding(horizontal = 8.dp)
            )
            SvGroupedCard(p = p) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onOpenWebDav() }
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                        Text(t("WebDAV 同步"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                        if (webdavSub.isNotEmpty()) {
                            Text(
                                webdavSub,
                                fontSize = 11.sp,
                                color = p.fg.copy(alpha = 0.55f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(top = 2.dp)
                            )
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (vm.webdavConfigured) {
                            Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(SvEmerald))
                            Text(t("已连接"), fontSize = 12.sp, fontWeight = FontWeight.Medium, color = SvEmerald)
                        } else {
                            Text(t("未配置"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.6f))
                        }
                        Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
                    }
                }
                SvHairlineDivider(p)
                SettingsNavRow(p, t("导入凭证"), trailingValue = "JSON / KDBX / CSV", onClick = onOpenImport)
                SvHairlineDivider(p)
                SettingsNavRow(p, t("导出加密备份"), onClick = onOpenExport)
            }
        }

        // Group 3: General (NO language switcher — follows system locale)
        val navBarBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        Column(
            verticalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier.padding(bottom = if (vm.navStyle == "floating") 96.dp + navBarBottom else 16.dp)
        ) {
            Text(
                t("通用"),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.fg.copy(alpha = 0.55f),
                modifier = Modifier.padding(horizontal = 8.dp)
            )
            SvGroupedCard(p = p) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        t("外观模式"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = p.fg,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f).padding(end = 8.dp)
                    )
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(p.segTrack)
                            .padding(3.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        listOf("system" to t("自动"), "light" to t("浅色"), "dark" to t("深色")).forEach { (prefKey, lbl) ->
                            val on = vm.themePref == prefKey
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(if (on) p.segThumb else Color.Transparent)
                                    .clickable {
                                        if (vm.themePref != prefKey) {
                                            vm.setThemePreference(prefKey)
                                        }
                                    }
                                    .padding(horizontal = 10.dp, vertical = 5.dp)
                            ) {
                                Text(
                                    lbl,
                                    fontSize = 12.sp,
                                    fontWeight = if (on) FontWeight.Medium else FontWeight.Normal,
                                    color = if (on) p.segThumbText else p.fg.copy(alpha = 0.65f),
                                    maxLines = 1,
                                    softWrap = false
                                )
                            }
                        }
                    }
                }
                SvHairlineDivider(p)
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        t("导航栏样式"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = p.fg,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f).padding(end = 8.dp)
                    )
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(p.segTrack)
                            .padding(3.dp),
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        listOf("classic" to t("经典"), "floating" to t("悬浮")).forEach { (styleKey, lbl) ->
                            val on = vm.navStyle == styleKey
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(if (on) p.segThumb else Color.Transparent)
                                    .clickable {
                                        if (vm.navStyle != styleKey) {
                                            vm.setNavStylePreference(styleKey)
                                        }
                                    }
                                    .padding(horizontal = 12.dp, vertical = 5.dp)
                            ) {
                                Text(
                                    lbl,
                                    fontSize = 12.sp,
                                    fontWeight = if (on) FontWeight.Medium else FontWeight.Normal,
                                    color = if (on) p.segThumbText else p.fg.copy(alpha = 0.65f),
                                    maxLines = 1,
                                    softWrap = false
                                )
                            }
                        }
                    }
                }
                SvHairlineDivider(p)
                val appVersion = remember(activity) { resolveAppVersion(activity) }
                SettingsNavRow(
                    p,
                    t("关于锁匣"),
                    trailingValue = "v$appVersion",
                    showNewBadge = vm.latestReleaseVersion.isNotEmpty(),
                    isDark = vm.isDark,
                    onClick = { showAbout = true }
                )
            }
        }
    }

    if (showChangePwd) {
        ChangeMasterPwdSheet(p = p, vm = vm, onDismiss = { showChangePwd = false })
    }

    if (showGestureSetup) {
        GestureSetupSheet(p = p, vm = vm, onDismiss = { showGestureSetup = false })
    }

    if (showAutoLockSheet) {
        val options = listOf("切后台立即锁定", "1 分钟", "5 分钟", "15 分钟")
        SvActionSheet(p = p, onDismiss = { showAutoLockSheet = false }) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(t("自动锁定"), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg)
                Text(
                    t("切后台超时或前台无操作超时均会自动锁定"),
                    fontSize = 11.sp,
                    color = p.fg.copy(alpha = 0.55f),
                    textAlign = TextAlign.Center
                )
            }
            Surface(shape = RoundedCornerShape(16.dp), color = p.sub, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                Column {
                    options.forEachIndexed { idx, opt ->
                        if (idx > 0) SvHairlineDivider(p)
                        val selected = vm.autoLock == opt
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    vm.autoLock = opt
                                    vm.recordUserActivity()
                                    vm.saveMeta()
                                    showAutoLockSheet = false
                                    vm.showToast(tf("自动锁定已设为：%s", t(opt)))
                                }
                                .padding(horizontal = 16.dp, vertical = 14.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(t(opt), fontSize = 14.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, color = if (selected) p.brand else p.fg)
                            if (selected) Text("✓", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.brand)
                        }
                    }
                }
            }
        }
    }

    if (showAppLockGuideSheet) {
        SvActionSheet(p = p, onDismiss = { showAppLockGuideSheet = false }) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(t("建议开启快捷解锁"), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.fg)
                Text(
                    t("开启面容、指纹或手势密码后，解锁时将优先使用生物识别，无需每次手输主密码。"),
                    fontSize = 12.sp,
                    color = p.fg.copy(alpha = 0.6f),
                    textAlign = TextAlign.Center,
                    lineHeight = 18.sp,
                    modifier = Modifier.padding(horizontal = 8.dp)
                )
            }
            Surface(shape = RoundedCornerShape(16.dp), color = p.sub, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                Column {
                    SettingsNavRow(
                        p = p,
                        title = t("开启生物识别解锁"),
                        subtitle = t("使用设备已录入的指纹或面容快速解锁"),
                        onClick = {
                            showAppLockGuideSheet = false
                            requestDirectBiometricEnable(t("验证生物识别以开启快捷解锁")) {
                                vm.bioFaceOn = true
                                vm.bioFingerOn = true
                                vm.saveMeta()
                                vm.showToast(t("生物识别解锁已开启"))
                            }
                        }
                    )
                    SvHairlineDivider(p)
                    SettingsNavRow(
                        p = p,
                        title = t("设置手势密码"),
                        subtitle = t("绘制九宫格图案，作为快捷或备用解锁方式"),
                        onClick = {
                            showAppLockGuideSheet = false
                            requestAppLockAuth(t("验证身份以管理手势密码")) { showGestureSetup = true }
                        }
                    )
                }
            }
            Surface(
                shape = RoundedCornerShape(14.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(44.dp)
                    .clickable { showAppLockGuideSheet = false }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(t("暂不设置（使用主密码）"), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = p.fg.copy(alpha = 0.75f))
                }
            }
        }
    }

    pendingBioVerify?.let { onVerified ->
        VerifyPasswordSheet(
            p = p,
            vm = vm,
            allowGestureVerify = allowGestureVerify,
            isDisableLock = pendingDisableLock,
            onDismiss = {
                pendingBioVerify = null
                allowGestureVerify = false
                pendingDisableLock = false
            },
            onVerified = {
                pendingBioVerify = null
                allowGestureVerify = false
                pendingDisableLock = false
                onVerified()
            }
        )
    }

    if (showAbout) {
        AboutSheet(p = p, vm = vm, onDismiss = { showAbout = false })
    }
}

@Composable
private fun NewBadgePill(isDark: Boolean) {
    Surface(
        shape = RoundedCornerShape(6.dp),
        color = if (isDark) Color(0x2EEF4444) else Color(0xFFFEE2E2)
    ) {
        Text(
            "NEW",
            fontSize = 8.sp,
            lineHeight = 10.sp,
            letterSpacing = 0.3.sp,
            fontWeight = FontWeight.Bold,
            color = if (isDark) Color(0xFFFCA5A5) else Color(0xFFDC2626),
            modifier = Modifier.padding(horizontal = 5.dp, vertical = 1.dp)
        )
    }
}

@Composable
private fun SettingsNavRow(
    p: SvPalette,
    title: String,
    subtitle: String? = null,
    trailingValue: String? = null,
    showNewBadge: Boolean = false,
    isDark: Boolean = false,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onClick() }
            .padding(horizontal = 16.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
            if (!subtitle.isNullOrEmpty()) {
                Text(subtitle, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(top = 2.dp))
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (showNewBadge) {
                NewBadgePill(isDark = isDark)
            }
            if (!trailingValue.isNullOrEmpty()) {
                Text(trailingValue, fontSize = 12.sp, color = p.fg.copy(alpha = 0.6f))
            }
            Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
        }
    }
}

@Composable
private fun SettingsSwitchRow(
    p: SvPalette,
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
            Text(subtitle, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(top = 2.dp))
        }
        SvSwitch(checked = checked, onCheckedChange = onCheckedChange)
    }
}

@Composable
fun VerifyPasswordSheet(
    p: SvPalette,
    vm: VaultViewModel,
    allowGestureVerify: Boolean = false,
    isDisableLock: Boolean = false,
    onDismiss: () -> Unit,
    onVerified: () -> Unit
) {
    var pwd by remember { mutableStateOf("") }
    var useGesture by remember(allowGestureVerify) {
        mutableStateOf(allowGestureVerify && vm.gestureOn && vm.gesturePattern.length >= 4 && !vm.isGestureLockedOut)
    }
    SvActionSheet(p = p, onDismiss = onDismiss, disableDragDismiss = useGesture) {
        Text(
            if (useGesture) t("验证手势密码") else t("验证主密码"),
            fontSize = 14.sp,
            fontWeight = FontWeight.Bold,
            color = p.fg,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
        Text(
            if (useGesture) t("绘制当前手势图案以确认身份")
            else if (isDisableLock) t("关闭应用锁前需先验证身份")
            else t("请先验证当前身份以继续"),
            fontSize = 12.sp,
            color = p.fg.copy(alpha = 0.6f),
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
        if (useGesture) {
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                GesturePad(
                    accentColor = p.brand,
                    onPatternComplete = { pat ->
                        vm.verifyGesturePatternAsync(pat) { matched ->
                            if (matched) {
                                vm.resetGestureFailCount()
                                onVerified()
                            } else {
                                val lockedOut = vm.recordGestureFailure()
                                if (lockedOut) {
                                    useGesture = false
                                    vm.showToast(t("手势错误次数过多，请改用主密码验证"), true)
                                } else {
                                    vm.showToast(t("手势图案错误，请重试"), true)
                                }
                            }
                        }
                    }
                )
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    t("取消"),
                    fontSize = 13.sp,
                    color = p.fg.copy(alpha = 0.6f),
                    modifier = Modifier.clickable { onDismiss() }.padding(horizontal = 10.dp, vertical = 6.dp)
                )
                Text(
                    t("改用主密码验证"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = p.brand,
                    modifier = Modifier.clickable { useGesture = false }.padding(horizontal = 10.dp, vertical = 6.dp)
                )
            }
        } else {
            val submitVerify: () -> Unit = {
                if (!vm.isBusy) {
                    if (pwd.isEmpty()) {
                        vm.showToast(t("请输入当前主密码"), true)
                    } else {
                        vm.verifyMasterPassword(pwd) { ok ->
                            if (ok) {
                                onVerified()
                            } else {
                                vm.showToast(t("主密码不正确"), true)
                            }
                        }
                    }
                }
            }
            SvInputField(
                p = p,
                value = pwd,
                onValueChange = { pwd = it },
                placeholder = t("输入当前主密码"),
                isPassword = true,
                height = 44.dp,
                containerColor = p.sub,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submitVerify() })
            )
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = p.sub,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.weight(1f).height(44.dp).clickable { onDismiss() }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(t("取消"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                    }
                }
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = p.brand,
                    modifier = Modifier.weight(1f).height(44.dp).clickable(enabled = !vm.isBusy) {
                        submitVerify()
                    }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(
                            if (vm.isBusy) t("处理中...") else if (isDisableLock) t("确认关闭") else t("确认验证"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun ChangeMasterPwdSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    var oldPwd by remember { mutableStateOf("") }
    var newPwd by remember { mutableStateOf("") }
    var confirmPwd by remember { mutableStateOf("") }

    val sameAsCurrent = oldPwd.isNotEmpty() && newPwd.isNotEmpty() && newPwd == oldPwd
    val newPwdTooShort = newPwd.isNotEmpty() && newPwd.length < 8
    val newPwdInvalid = sameAsCurrent || newPwdTooShort

    val (newPwdHint, newPwdHintColor) = remember(oldPwd, newPwd) {
        when {
            newPwd.isEmpty() -> "" to Color.Transparent
            sameAsCurrent -> t("不能与当前主密码相同") to SvRose
            newPwdTooShort -> t("至少 8 位") to SvRose
            else -> {
                var score = 0
                if (newPwd.length >= 8) score++
                if (newPwd.length >= 12) score++
                val kinds = listOf(
                    newPwd.any { it.isLowerCase() },
                    newPwd.any { it.isUpperCase() },
                    newPwd.any { it.isDigit() },
                    newPwd.any { !it.isLetterOrDigit() }
                ).count { it }
                if (kinds >= 2) score++
                if (kinds >= 3) score++
                when {
                    score <= 1 -> t("强度：偏弱") to SvRose
                    score <= 2 -> t("强度：中等") to SvAmber
                    else -> t("强度：高") to SvEmerald
                }
            }
        }
    }

    val confirmMismatch = confirmPwd.isNotEmpty() && newPwd != confirmPwd
    val confirmMatched = confirmPwd.isNotEmpty() && newPwd == confirmPwd && !newPwdInvalid
    val canSubmit = !vm.isBusy && oldPwd.isNotEmpty() && newPwd.length >= 8 && !sameAsCurrent && confirmPwd == newPwd

    SvPageSheet(
        p = p,
        title = t("修改主密码"),
        onDismiss = onDismiss,
        leftLabel = t("取消")
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            SvInputField(p, oldPwd, { oldPwd = it }, t("输入当前主密码"), label = t("当前主密码"), isPassword = true)
            SvInputField(
                p = p,
                value = newPwd,
                onValueChange = { newPwd = it },
                placeholder = t("至少 8 位"),
                label = t("新主密码"),
                labelEnd = if (newPwdHint.isNotEmpty()) {
                    { Text(newPwdHint, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = newPwdHintColor) }
                } else null,
                isPassword = true,
                borderColorOverride = if (newPwdInvalid) SvRose else null
            )
            SvInputField(
                p = p,
                value = confirmPwd,
                onValueChange = { confirmPwd = it },
                placeholder = t("再次输入新主密码"),
                label = t("确认新主密码"),
                labelEnd = when {
                    confirmMismatch -> {
                        { Text(t("两次输入不一致"), fontSize = 11.sp, fontWeight = FontWeight.Medium, color = SvRose) }
                    }
                    confirmMatched -> {
                        { Text(t("✓ 一致"), fontSize = 11.sp, fontWeight = FontWeight.Medium, color = SvEmerald) }
                    }
                    else -> null
                },
                isPassword = true,
                borderColorOverride = if (confirmMismatch) SvRose else null,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = {
                    if (canSubmit) {
                        vm.changeMasterPassword(oldPwd, newPwd, confirmPwd) {
                            onDismiss()
                        }
                    }
                })
            )
            Text(
                t("修改后将使用新密码重新加密本地数据；同步到云端后，其他设备需使用新主密码解锁。"),
                fontSize = 11.sp,
                color = p.fg.copy(alpha = 0.5f),
                lineHeight = 16.sp,
                modifier = Modifier.padding(horizontal = 4.dp)
            )
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.brand.copy(alpha = if (canSubmit) 1f else 0.45f),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .clickable(enabled = canSubmit) {
                        vm.changeMasterPassword(oldPwd, newPwd, confirmPwd) {
                            onDismiss()
                        }
                    }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(
                        if (vm.isBusy) t("处理中...") else t("确认修改"),
                        color = Color.White,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}

@Composable
fun AboutSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    val ctx = LocalContext.current
    val appVersion = remember(ctx) { resolveAppVersion(ctx) }
    val scope = rememberCoroutineScope()
    var subPage by remember { mutableStateOf<String?>(null) }
    var externalLinkTarget by remember { mutableStateOf<Pair<String, String>?>(null) }
    var updateAvailableTarget by remember { mutableStateOf<Pair<String, String>?>(null) }
    var checkingUpdate by remember { mutableStateOf(false) }
    var updateTrailing by remember { mutableStateOf("") }

    val sheetTitle = when (subPage) {
        "privacy" -> t("隐私政策")
        "security" -> t("安全说明")
        "license" -> t("开源许可")
        "contact" -> t("联系我们")
        else -> t("关于锁匣")
    }

    SvPageSheet(
        p = p,
        title = sheetTitle,
        onDismiss = onDismiss,
        leftLabel = if (subPage != null) t("‹ 返回") else t("关闭"),
        onLeftClick = {
            if (subPage != null) subPage = null else onDismiss()
        }
    ) {
        BackHandler(enabled = subPage != null) {
            subPage = null
        }

        val scrollState = rememberScrollState()
        LaunchedEffect(subPage) {
            scrollState.scrollTo(0)
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(scrollState)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            val zh = AppI18n.isChinese()
            when (subPage) {
                "privacy" -> {
                    ReadingCard(
                        p,
                        null,
                        if (zh) "「锁匣 · SecureVault」是一款离线优先的本地密码管理工具。以下内容说明本应用如何保护你的数据与使用系统权限。"
                        else "SecureVault is an offline-first local password manager. Here is how we protect your data and use device permissions.",
                        footnote = if (zh) "更新日期：2026 年 12 月" else "Updated: December 2026"
                    )
                    ReadingCard(
                        p,
                        if (zh) "一、我们不收集你的个人数据" else "1. Zero Data Collection",
                        if (zh) "本应用不设账号注册与登录体系，不运营任何官方云端服务器，也不会收集、上传或共享你的任何密码、账号、卡券、备忘录、两步验证密钥或设备使用行为。应用内不包含任何广告及第三方数据追踪工具。"
                        else "No account registration, no official cloud servers, no analytics, and no ads. We never collect, upload, or share your credentials or usage data."
                    )
                    ReadingCard(
                        p,
                        if (zh) "二、数据如何存储与保护" else "2. Local Storage & Encryption",
                        if (zh) "你的全部敏感凭证仅在当前设备本地使用你的主密码完成加密，并保存在系统为应用分配的私有安全目录中。你的主密码仅由你本人掌握，应用及开发者均无法获取或重置你的主密码。"
                        else "All credentials are encrypted locally on your device with your master password and stored in the app's private sandbox. Only you know your master password; it cannot be recovered or reset."
                    )
                    ReadingCard(
                        p,
                        if (zh) "三、自主云同步与文件导入导出" else "3. Self-Hosted Sync & Backups",
                        if (zh) "本应用默认完全离线运行。仅当你主动配置并开启 WebDAV 同步时，应用才会连接你本人指定的网盘或 NAS 服务器，且仅传输已加密的备份文件，云盘服务商无法读取其中的任何内容。本地备份的导入与导出均在设备本地完成。此外，应用启动时会低频访问公开版本接口以检查更新，仅读取最新版本号，不上传任何个人或设备信息。"
                        else "The app runs completely offline by default. When you configure WebDAV, it connects only to your chosen server and transfers encrypted vault files only. In addition, the app periodically checks a public release endpoint on launch to detect updates, reading only the latest version number without sending any personal or device data."
                    )
                    ReadingCard(
                        p,
                        if (zh) "四、系统权限使用说明" else "4. System Permissions",
                        if (zh) "1. 相机权限：仅在你主动点击扫描二维码添加两步验证密钥时申请，不会在后台调用或保存任何画面。\n2. 面容 / 指纹识别：仅在你开启「应用锁」时由系统完成本地身份验证，应用无法获取你的生物特征信息。\n3. 网络权限：仅用于你主动配置的 WebDAV 同步与版本更新检查。"
                        else "1. Camera: Used only when scanning 2FA QR codes.\n2. Face / Fingerprint: Local system authentication when App Lock is enabled.\n3. Network: Used only for your configured WebDAV sync and version update checks.",
                        footnote = if (zh) "本应用不会申请定位、通讯录、短信、通话记录或后台常驻等无关权限。" else "No location, contacts, or unrelated permissions are requested."
                    )
                    ReadingCard(
                        p,
                        if (zh) "五、你的控制权与数据清除" else "5. Your Control",
                        if (zh) "你对自己的数据拥有完全控制权，可随时在应用内编辑、导出、彻底删除任意凭证或断开 WebDAV 同步。卸载本应用时，系统将自动清除应用私有目录内的全部本地数据，请在卸载或换机前提前做好备份。"
                        else "You can edit, export, permanently delete items, or disconnect WebDAV anytime. Uninstalling removes local sandbox data—please back up before switching devices."
                    )
                    ReadingCard(
                        p,
                        if (zh) "六、政策更新与联系我们" else "6. Updates & Contact",
                        if (zh) "如因功能演进需要修订本隐私政策，我们会在应用内同步更新说明。如你对隐私与数据安全有任何疑问，欢迎通过「关于锁匣 → 联系我们」中的反馈邮箱或在线问题反馈与我们联系。"
                        else "Policy updates will be reflected in-app. Reach us anytime via About → Contact Us."
                    )
                }

                "security" -> {
                    ReadingCard(
                        p,
                        null,
                        if (zh) "「锁匣 · SecureVault」以本地加密、离线可用、数据归你所有为核心原则。以下说明你的密码如何被保护及日常注意事项。"
                        else "SecureVault is built around local encryption, offline availability, and full user ownership."
                    )
                    ReadingCard(
                        p,
                        if (zh) "一、本地高强度加密" else "1. Strong Local Encryption",
                        if (zh) "你存入的每一条账号、密码、银行卡、备忘和两步验证密钥，都会在当前设备本地使用你的主密码完成高强度加密后再保存。即使备份文件被他人获取，没有主密码也无法还原出任何内容。"
                        else "Every credential, card, note, and 2FA secret is encrypted locally using your master password before saving."
                    )
                    ReadingCard(
                        p,
                        if (zh) "二、主密码无法找回" else "2. Master Password Cannot Be Recovered",
                        if (zh) "本应用不会保存或上传你的主密码，也不存在「忘记密码」或人工重置通道。一旦遗忘主密码，本地和云端的加密数据都无法解开。请务必牢记主密码，或将其手写保存在家中安全位置。"
                        else "Your master password is never stored or uploaded. There is no password reset—keep a written backup in a safe place."
                    )
                    ReadingCard(
                        p,
                        if (zh) "三、应用锁与防窥保护" else "3. App Lock & Privacy Shield",
                        if (zh) "你可以在「首选项」中按需开启应用锁，支持系统面容、指纹与手势密码快速验证，并可设置切出后台或前台无操作后自动锁定。若设备录入或变更面容、指纹，原快捷解锁将自动失效并需重新验证主密码。同时建议保持隐私保护开启，防止切后台或截屏时泄露敏感信息。"
                        else "Enable App Lock in Preferences with Face, Fingerprint, or Pattern Lock. Biometric unlock is bound to system security—if enrolled biometrics change, re-verification with your master password is required. Keep Screenshot & Privacy Protection on."
                    )
                    ReadingCard(
                        p,
                        if (zh) "四、多端加密同步" else "4. Multi-Device Encrypted Sync",
                        if (zh) "开启 WebDAV 同步后，应用仅向你指定的个人网盘或 NAS 传输已加密的备份文件，且全程采用加密连接。网盘服务商无法读取其中的密码内容。手机端与电脑端连接同一地址并使用相同主密码，即可进行条目级智能合并与双向同步。"
                        else "WebDAV syncs only your encrypted vault file over HTTPS to your own cloud drive or NAS, supporting entry-level smart merge and two-way sync across phone and desktop."
                    )
                    ReadingCard(
                        p,
                        if (zh) "五、换机与卸载前请先备份" else "5. Back Up Before Uninstalling",
                        if (zh) "卸载应用会导致系统清除应用私有目录内的全部本地数据。更换手机、刷机或卸载前，请先确认 WebDAV 已完成最新同步，或在「首选项 → 导出加密备份」中导出加密文件妥善留存。"
                        else "Uninstalling removes local data. Sync via WebDAV or export an encrypted backup before changing devices."
                    )
                    ReadingCard(
                        p,
                        if (zh) "六、日常使用建议" else "6. Best Practices",
                        if (zh) "1. 及时清理明文文件：从浏览器导出的 CSV 密码表或未加密的 2FA 导出文件属于明文，导入完成后请及时从手机或电脑中彻底删除。\n2. 保护好设备环境：尽量避免在已 Root 或越狱的设备上存放高敏感金融与核心账号。\n3. 定期更新重要密码：可借助「生成器」为重要账号生成高强度随机密码，避免多平台共用同一密码。"
                        else "1. Delete plaintext CSV or unencrypted 2FA export files right after importing.\n2. Avoid storing sensitive vaults on rooted devices.\n3. Use the Generator to create unique strong passwords."
                    )
                }

                "license" -> {
                    ReadingCard(
                        p,
                        null,
                        if (zh) "「锁匣 · SecureVault」遵循开源精神发布，核心加密与数据同步代码公开透明，欢迎任何人审阅与监督。"
                        else "SecureVault is open source. Core encryption and sync code are transparent and auditable."
                    )
                    Surface(shape = RoundedCornerShape(16.dp), color = p.card, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                                Text(if (zh) "本应用许可协议" else "Application License", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg)
                                Box(modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(p.brandSoft).padding(horizontal = 8.dp, vertical = 2.dp)) {
                                    Text("MIT License", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = p.brand)
                                }
                            }
                            Text(
                                if (zh) "• 允许免费使用、复制、修改、合并、发布和分发本软件。\n• 再分发时需在副本中保留原作者的版权声明与本许可说明。\n• 本软件按「现状」提供，不附带任何明示或暗示的担保。"
                                else "• Permission is granted free of charge to use, copy, modify, merge, publish, and distribute.\n• Include the copyright and permission notice in copies.\n• Provided \"AS IS\" without warranty of any kind.",
                                fontSize = 13.sp,
                                lineHeight = 20.sp,
                                color = p.fg.copy(alpha = 0.8f)
                            )
                            Text("Copyright © 2026 SecureVault Contributors", fontSize = 11.sp, color = p.fg.copy(alpha = 0.5f))
                        }
                    }
                    SvGroupedCard(p = p) {
                        Text(
                            if (zh) "致谢 · 使用的开源组件" else "Acknowledgements",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.fg.copy(alpha = 0.55f),
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                        )
                        val deps = listOf(
                            Triple("RustCrypto", if (zh) "本地高强度加密与密钥派生支持" else "Local encryption & key derivation", "MIT / Apache-2.0"),
                            Triple("keepass-rs", if (zh) "KeePass (.kdbx) 数据库读写支持" else "KeePass (.kdbx) read/write support", "MIT"),
                            Triple("reqwest & rustls", if (zh) "WebDAV 安全加密网络通信支持" else "Secure HTTPS WebDAV networking", "MIT / Apache-2.0"),
                            Triple("serde", if (zh) "本地备份文件结构解析支持" else "Serialization & backup parsing", "MIT / Apache-2.0"),
                            Triple("Jetpack Compose & Material 3", if (zh) "Android 界面组件支持" else "Android UI toolkit & Material 3 components", "Apache-2.0")
                        )
                        deps.forEach { (name, desc, lic) ->
                            SvHairlineDivider(p)
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                                    Text(name, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                                    Text(desc, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                }
                                Text(lic, fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                            }
                        }
                    }
                }

                "contact" -> {
                    ReadingCard(
                        p,
                        null,
                        if (zh) "如果你在使用「锁匣 · SecureVault」过程中遇到问题、有改进建议，或对隐私与数据安全存在疑问，欢迎通过以下方式联系我们。"
                        else "Have questions, bug reports, or security feedback? Reach out to us below."
                    )
                    SvGroupedCard(p = p) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(t("反馈邮箱"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                Text(FEEDBACK_EMAIL, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                            }
                            Surface(
                                shape = RoundedCornerShape(8.dp),
                                color = p.sub,
                                border = BorderStroke(1.dp, p.border),
                                modifier = Modifier.clickable {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("反馈邮箱"), FEEDBACK_EMAIL)
                                    vm.showToast(tf("已复制%s", t("反馈邮箱")))
                                }
                            ) {
                                Text(t("复制"), fontSize = 12.sp, fontWeight = FontWeight.Medium, color = p.fg, modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
                            }
                        }
                        SvHairlineDivider(p)
                        SettingsNavRow(
                            p = p,
                            title = t("在线问题反馈"),
                            subtitle = if (zh) "提交使用问题、改进建议或隐私安全咨询" else "Report bugs, suggest features, or ask security questions",
                            onClick = { externalLinkTarget = t("在线问题反馈") to MOBILE_ISSUES_URL }
                        )
                    }
                    ReadingCard(
                        p,
                        t("反馈安全提醒"),
                        if (zh) "为保护你的数据安全，在发送邮件或提交反馈时，请勿附带你的主密码、账号密码、银行卡号或包含敏感信息的截图。"
                        else "Never include your master password, credentials, card numbers, or sensitive screenshots when sending feedback."
                    )
                }

                else -> {
                    // Brand Header Card
                    Surface(shape = RoundedCornerShape(16.dp), color = p.card, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                        Column(
                            modifier = Modifier.fillMaxWidth().padding(20.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(56.dp)
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(Brush.linearGradient(listOf(SvIndigo, SvViolet))),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(painterResource(R.drawable.ic_brand_shield_lock), null, tint = Color.White, modifier = Modifier.size(28.dp))
                            }
                            Text(t("锁匣 · SecureVault"), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = p.fg)
                            Text(t("本地加密密码管理器 · 手机与电脑加密同步"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f), textAlign = TextAlign.Center)
                        }
                    }

                    // 5 Info Rows
                    SvGroupedCard(p = p) {
                        SettingsNavRow(p, t("隐私政策"), onClick = { subPage = "privacy" })
                        SvHairlineDivider(p)
                        SettingsNavRow(p, t("安全说明"), onClick = { subPage = "security" })
                        SvHairlineDivider(p)
                        SettingsNavRow(p, t("开源许可"), onClick = { subPage = "license" })
                        SvHairlineDivider(p)
                        SettingsNavRow(p, t("联系我们"), onClick = { subPage = "contact" })
                        SvHairlineDivider(p)
                        SettingsNavRow(
                            p,
                            t("检查更新"),
                            trailingValue = if (checkingUpdate) t("检查中...")
                            else if (vm.latestReleaseVersion.isNotEmpty()) vm.latestReleaseVersion
                            else updateTrailing.ifEmpty { "v$appVersion" },
                            showNewBadge = !checkingUpdate && vm.latestReleaseVersion.isNotEmpty(),
                            isDark = vm.isDark,
                            onClick = {
                                if (!checkingUpdate && vm.latestReleaseVersion.isNotEmpty()) {
                                    updateAvailableTarget = vm.latestReleaseVersion to vm.latestReleaseUrl.ifEmpty { "$MOBILE_REPO_URL/releases" }
                                    return@SettingsNavRow
                                }
                                if (checkingUpdate) return@SettingsNavRow
                                checkingUpdate = true
                                scope.launch {
                                    val outcome = vm.checkForUpdates(force = true)
                                    checkingUpdate = false
                                    when (outcome?.first) {
                                        "UPDATE" -> {
                                            val latestDisplay = vm.latestReleaseVersion.ifEmpty {
                                                if (outcome.second.startsWith("v", ignoreCase = true)) outcome.second else "v${outcome.second}"
                                            }
                                            updateAvailableTarget = latestDisplay to outcome.third
                                        }
                                        "UP_TO_DATE" -> {
                                            updateTrailing = t("已是最新")
                                            vm.showToast(tf("当前已是最新版本 v%s", appVersion))
                                        }
                                        null -> Unit
                                        else -> vm.showToast(t("检查更新失败，请检查网络连接"), true)
                                    }
                                }
                            }
                        )
                    }

                    // Footer
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(tf("版本 v%s", appVersion), fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                        Text("·", fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            modifier = Modifier.clickable {
                                externalLinkTarget = t("官方网站") to t(MOBILE_WEBSITE_URL)
                            }
                        ) {
                            Icon(Icons.Outlined.Language, null, tint = p.fg.copy(alpha = 0.65f), modifier = Modifier.size(12.dp))
                            Text(t("官方网站"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.65f))
                        }
                        Text("·", fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                            modifier = Modifier.clickable {
                                externalLinkTarget = t("开源仓库") to MOBILE_REPO_URL
                            }
                        ) {
                            Icon(Icons.Outlined.Code, null, tint = p.fg.copy(alpha = 0.65f), modifier = Modifier.size(12.dp))
                            Text(t("开源地址"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.65f))
                        }
                    }
                }
            }
        }
    }

    updateAvailableTarget?.let { (latestVersion, url) ->
        Dialog(
            onDismissRequest = { updateAvailableTarget = null },
            properties = DialogProperties(usePlatformDefaultWidth = false)
        ) {
            Surface(
                modifier = Modifier.widthIn(max = 300.dp).fillMaxWidth(0.82f),
                shape = RoundedCornerShape(22.dp),
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                shadowElevation = 18.dp
            ) {
                Column(
                    modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 24.dp, bottom = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .size(50.dp)
                            .clip(RoundedCornerShape(14.dp))
                            .background(Brush.linearGradient(listOf(SvIndigo, SvViolet))),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            painterResource(R.drawable.ic_brand_shield_lock),
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(26.dp)
                        )
                    }
                    Spacer(modifier = Modifier.height(14.dp))
                    Text(
                        text = t("发现新版本"),
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = p.fg,
                        textAlign = TextAlign.Center
                    )
                    Spacer(modifier = Modifier.height(12.dp))
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = p.sub,
                        border = BorderStroke(0.8.dp, p.border)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = "v$appVersion",
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = p.fg.copy(alpha = 0.55f)
                            )
                            Text(
                                text = "→",
                                fontSize = 12.sp,
                                color = p.fg.copy(alpha = 0.35f)
                            )
                            Text(
                                text = latestVersion,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold,
                                color = p.brand
                            )
                            NewBadgePill(isDark = vm.isDark)
                        }
                    }
                    Spacer(modifier = Modifier.height(20.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = if (vm.isDark) Color(0xFF252F3F) else Color(0xFFF1F5F9),
                            modifier = Modifier
                                .weight(1f)
                                .height(42.dp)
                                .clickable { updateAvailableTarget = null }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(
                                    text = t("暂不更新"),
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = if (vm.isDark) Color(0xFFCBD5E1) else Color(0xFF475569)
                                )
                            }
                        }
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = p.brand,
                            modifier = Modifier
                                .weight(1f)
                                .height(42.dp)
                                .clickable {
                                    updateAvailableTarget = null
                                    val safeUrl = if (url.startsWith("https://github.com/NovanJex/SecureVault-Mobile/")) {
                                        url
                                    } else {
                                        "https://github.com/NovanJex/SecureVault-Mobile/releases"
                                    }
                                    runCatching {
                                        ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(safeUrl)))
                                    }
                                }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(
                                    text = t("前往下载"),
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = Color.White
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    externalLinkTarget?.let { (label, url) ->
        SvConfirmDialog(
            p = p,
            title = tf("将在浏览器中打开%s", label),
            message = url,
            confirmText = t("前往打开"),
            isDestructive = false,
            onDismiss = { externalLinkTarget = null },
            onConfirm = {
                externalLinkTarget = null
                runCatching {
                    ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                }
            }
        )
    }
}

@Composable
private fun ReadingCard(
    p: SvPalette,
    heading: String?,
    body: String,
    footnote: String? = null
) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = p.card,
        border = BorderStroke(1.dp, p.border),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (!heading.isNullOrEmpty()) {
                Text(heading, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg)
            }
            Text(body, fontSize = 13.sp, lineHeight = 22.sp, color = p.fg.copy(alpha = 0.8f))
            if (!footnote.isNullOrEmpty()) {
                Text(footnote, fontSize = 11.sp, color = p.fg.copy(alpha = 0.5f), modifier = Modifier.padding(top = 2.dp))
            }
        }
    }
}
