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
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.outlined.Computer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.suoxia.vault.i18n.t
import app.suoxia.vault.i18n.tf
import app.suoxia.vault.model.*
import app.suoxia.vault.state.VaultViewModel

private data class WebDavPreset(
    val key: String,
    val label: String,
    val placeholder: String,
    val tip: String
)

private val WEBDAV_PRESETS = listOf(
    WebDavPreset("generic", "通用 WebDAV", "https://your-server.com/dav/SecureVault/", "适用 Alist / InfiniCLOUD 等任意标准 HTTPS WebDAV 服务"),
    WebDavPreset("nextcloud", "Nextcloud", "https://cloud.example.com/remote.php/dav/files/用户名/SecureVault/", "路径位于「文件 → 设置」，需在「安全」中创建应用密码"),
    WebDavPreset("nas", "NAS", "https://nas.example.com:5006/SecureVault/", "适用群晖 / 飞牛 / 威联通等，需开启 HTTPS WebDAV 端口"),
    WebDavPreset("jianguoyun", "坚果云", "https://dav.jianguoyun.com/dav/SecureVault/", "需在网页版「安全选项 → 第三方应用」生成专用密码")
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WebDavSheet(
    p: SvPalette,
    vm: VaultViewModel,
    isOnboardingRestore: Boolean = false,
    onDismiss: () -> Unit
) {
    var presetKey by remember { mutableStateOf("generic") }
    var guideOpen by remember { mutableStateOf(false) }
    var url by remember(vm.webdavUrl) { mutableStateOf(vm.webdavUrl) }
    var username by remember(vm.webdavUser) { mutableStateOf(vm.webdavUser) }
    var password by remember { mutableStateOf("") }
    var masterPassword by remember { mutableStateOf("") }
    var showDisconnectConfirm by remember { mutableStateOf(false) }

    val preset = WEBDAV_PRESETS.firstOrNull { it.key == presetKey } ?: WEBDAV_PRESETS.first()
    val normPreview = remember(url) { normalizeWebDavUrlPreview(url) }
    val busy = vm.webdavSyncing || vm.webdavTesting
    val hasUnsavedChanges = vm.webdavConfigured && (
        password.isNotEmpty() || normPreview != vm.webdavUrl || username.trim() != vm.webdavUser
    )

    SvPageSheet(
        p = p,
        title = if (isOnboardingRestore) t("从 WebDAV 云端恢复") else t("WebDAV 同步"),
        onDismiss = onDismiss,
        leftLabel = t("关闭"),
        rightAction = if (!isOnboardingRestore && vm.webdavConfigured) {
            {
                Box(modifier = Modifier.size(8.dp).clip(CircleShape).background(SvEmerald))
            }
        } else null
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Collapsible Universal Setup Guide
            SvGroupedCard(p = p) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { guideOpen = !guideOpen }
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(
                        modifier = Modifier.weight(1f).padding(end = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Box(
                            modifier = Modifier.size(20.dp).clip(CircleShape).background(p.brandSoft),
                            contentAlignment = Alignment.Center
                        ) {
                            Text("?", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = p.brand)
                        }
                        Text(t("不知道怎么填？查看通用图文指引"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Icon(
                        imageVector = if (guideOpen) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                        contentDescription = null,
                        tint = p.fg.copy(alpha = 0.5f),
                        modifier = Modifier.size(18.dp)
                    )
                }
                if (guideOpen) {
                    HorizontalDivider(thickness = 1.dp, color = p.hairline)
                    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        // Native schematic diagram
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = p.sub,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = SvIndigo.copy(alpha = 0.12f),
                                        border = BorderStroke(1.dp, SvIndigo.copy(alpha = 0.35f)),
                                        modifier = Modifier.weight(1f)
                                    ) {
                                        Column(modifier = Modifier.padding(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                            Text(t("锁匣本机加密"), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = p.fg)
                                            Text(t("仅你掌握主密码"), fontSize = 9.sp, color = p.brand)
                                        }
                                    }
                                    Box(
                                        modifier = Modifier
                                            .padding(horizontal = 6.dp)
                                            .clip(CircleShape)
                                            .background(p.brand)
                                            .padding(horizontal = 8.dp, vertical = 3.dp)
                                    ) {
                                        Text("vault.enc", fontSize = 9.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                                    }
                                    Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = SvEmerald.copy(alpha = 0.12f),
                                        border = BorderStroke(1.dp, SvEmerald.copy(alpha = 0.35f)),
                                        modifier = Modifier.weight(1f)
                                    ) {
                                        Column(modifier = Modifier.padding(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                            Text(t("你的网盘 / NAS"), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = p.fg)
                                            Text(t("仅存加密文件"), fontSize = 9.sp, color = SvEmerald)
                                        }
                                    }
                                }
                                Text(
                                    t("1. 服务器地址：https://.../dav/文件夹/\n2. 账号 + 3. 应用专用密码（非网盘登录密码）"),
                                    fontSize = 10.sp,
                                    color = p.fg.copy(alpha = 0.7f),
                                    lineHeight = 15.sp
                                )
                            }
                        }

                        // 3 Steps text
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(t("第 1 步 · 开启 WebDAV 并复制地址：在你的网盘或 NAS 后台开启 WebDAV（需 https://），直接填目录即可，程序会自动补全 /vault.enc。"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.78f), lineHeight = 17.sp)
                            Text(t("第 2 步 · 生成应用专用密码：大多数网盘禁止直接用登录密码连接 WebDAV，请在网盘「安全设置 / 第三方应用」中新建一个授权密码。"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.78f), lineHeight = 17.sp)
                            Text(t("第 3 步 · 多端保持一致：手机端与电脑端填写相同服务器地址并使用相同主密码，即可随时双向同步。"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.78f), lineHeight = 17.sp)
                        }
                    }
                }
            }

            // Preset Chips
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(t("常用服务参考格式（可选）"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(horizontal = 4.dp))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    WEBDAV_PRESETS.forEach { item ->
                        val on = presetKey == item.key
                        Surface(
                            shape = RoundedCornerShape(8.dp),
                            color = if (on) p.brandSoft else p.card,
                            border = BorderStroke(1.dp, if (on) p.brand.copy(alpha = 0.4f) else p.border),
                            modifier = Modifier.clickable {
                                presetKey = item.key
                                val trimmed = url.trim()
                                val untouched = trimmed.isEmpty() || WEBDAV_PRESETS.any { it.placeholder == trimmed }
                                if (untouched) {
                                    url = if (item.key == "jianguoyun") item.placeholder else ""
                                }
                            }
                        ) {
                            Text(
                                t(item.label),
                                fontSize = 11.sp,
                                fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (on) p.brand else p.fg.copy(alpha = 0.75f),
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
                Text(t(preset.tip), fontSize = 11.sp, color = p.fg.copy(alpha = 0.6f), lineHeight = 16.sp, modifier = Modifier.padding(horizontal = 4.dp))
            }

            LaunchedEffect(vm.showWebdavConflictSheet, vm.showRemoteSaltPwdDialog) {
                if (!isOnboardingRestore && (vm.showWebdavConflictSheet || vm.showRemoteSaltPwdDialog)) {
                    onDismiss()
                }
            }

            // Form Fields
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    SvInputField(p, url, { url = it }, preset.placeholder, label = t("服务器地址 *"))
                    if (normPreview.isNotEmpty()) {
                        Text(
                            "${t("实际同步文件：")}$normPreview",
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            color = p.brand,
                            modifier = Modifier.padding(horizontal = 4.dp)
                        )
                    }
                }
                SvInputField(p, username, { username = it }, t("输入网盘 / NAS 用户名或邮箱"), label = t("账号 *"))
                SvInputField(
                    p = p,
                    value = password,
                    onValueChange = { password = it },
                    placeholder = if (!isOnboardingRestore && vm.webdavHasSavedPass) t("留空则沿用已保存的授权密码") else t("输入 WebDAV 专用密码"),
                    label = t("应用专用密码 / 授权码 *"),
                    isPassword = true
                )
                if (isOnboardingRestore) {
                    SvInputField(
                        p = p,
                        value = masterPassword,
                        onValueChange = { masterPassword = it },
                        placeholder = t("输入主密码"),
                        label = t("主密码（用于解密云端备份）*"),
                        isPassword = true
                    )
                }
            }

            if (isOnboardingRestore) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier
                            .weight(1f)
                            .height(48.dp)
                            .clickable(enabled = !busy) {
                                vm.testWebDavConnection(url, username, password)
                            }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(
                                if (vm.webdavTesting) t("测试中...") else t("测试连接"),
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (busy) p.fg.copy(alpha = 0.5f) else p.fg
                            )
                        }
                    }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = if (busy) p.brand.copy(alpha = 0.55f) else p.brand,
                        modifier = Modifier
                            .weight(1.4f)
                            .height(48.dp)
                            .clickable(enabled = !busy) {
                                vm.restoreFromWebDavOnboarding(url, username, password, masterPassword) {
                                    onDismiss()
                                }
                            }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(
                                if (vm.webdavSyncing) t("处理中...") else t("从 WebDAV 云端恢复"),
                                color = Color.White,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                }
            } else {
                // Auto-Sync Toggle
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
                            Text(t("自动同步"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                            Text(t("启动或修改凭证后自动与云端保持一致"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                        }
                        SvSwitch(
                            checked = vm.webdavAutoSync,
                            onCheckedChange = { vm.setWebDavAutoSync(it) }
                        )
                    }
                }

                // Connected status strip
                if (vm.webdavConfigured) {
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = p.sub,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(modifier = Modifier.padding(end = 8.dp)) {
                                Text(t("同步状态："), fontSize = 11.sp, color = p.fg.copy(alpha = 0.7f))
                                Text(t("已连接"), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = SvEmerald)
                            }
                            Text(
                                if (vm.webdavLastSync.isNotEmpty()) "${t("上次同步")}：${vm.webdavLastSync}" else t("尚未同步"),
                                fontSize = 11.sp,
                                color = p.fg.copy(alpha = 0.55f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }

                // Action Buttons
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier
                            .weight(1f)
                            .height(44.dp)
                            .clickable(enabled = !busy) {
                                vm.testWebDavConnection(url, username, password)
                            }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(
                                if (vm.webdavTesting) t("测试中...") else t("测试连接"),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (busy) p.fg.copy(alpha = 0.5f) else p.fg
                            )
                        }
                    }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = if (busy) p.brand.copy(alpha = 0.55f) else p.brand,
                        modifier = Modifier
                            .weight(1f)
                            .height(44.dp)
                            .clickable(enabled = !busy) {
                                vm.saveWebDavConfig(url, username, password) {
                                    password = ""
                                }
                            }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(t("保存配置"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                        }
                    }
                }

                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = if (vm.webdavConfigured) p.brandSoft else p.card,
                    border = BorderStroke(1.dp, if (vm.webdavConfigured) p.brand.copy(alpha = 0.3f) else p.border),
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(44.dp)
                        .clickable(enabled = !busy) {
                            if (hasUnsavedChanges) {
                                vm.showToast(t("配置有修改，请先保存配置"), true)
                            } else {
                                vm.triggerWebDavSync(manual = true)
                            }
                        }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(
                            if (vm.webdavSyncing) t("同步中...") else t("立即同步"),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (vm.webdavConfigured && !busy) p.brand else p.fg.copy(alpha = 0.5f)
                        )
                    }
                }

                val ctx = LocalContext.current
                var externalLinkTarget by remember { mutableStateOf<Pair<String, String>?>(null) }

                if (vm.webdavConfigured) {
                    Box(modifier = Modifier.fillMaxWidth().padding(top = 4.dp), contentAlignment = Alignment.CenterEnd) {
                        Text(
                            t("断开同步"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = if (busy) SvRose.copy(alpha = 0.45f) else SvRose,
                            modifier = Modifier.clickable(enabled = !busy) { showDisconnectConfirm = true }.padding(4.dp)
                        )
                    }
                }

                // 底部单行配套桌面端轻提示条
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 6.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(p.subtle)
                        .border(1.dp, p.border, RoundedCornerShape(12.dp))
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(
                        Icons.Outlined.Computer,
                        contentDescription = null,
                        tint = p.brand,
                        modifier = Modifier.size(15.dp)
                    )
                    Text(
                        t("电脑端同步 · Win / macOS / Linux / 鸿蒙"),
                        fontSize = 12.sp,
                        color = p.fg.copy(alpha = 0.68f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Surface(
                        shape = RoundedCornerShape(8.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable {
                                externalLinkTarget = t("桌面端官网") to t("https://novanjex.github.io/SecureVault/")
                            }
                    ) {
                        Text(
                            t("获取桌面端"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.brand,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp)
                        )
                    }
                }

                externalLinkTarget?.let { (label, targetUrl) ->
                    SvConfirmDialog(
                        p = p,
                        title = tf("将在浏览器中打开%s", label),
                        message = targetUrl,
                        confirmText = t("前往打开"),
                        isDestructive = false,
                        onDismiss = { externalLinkTarget = null },
                        onConfirm = {
                            externalLinkTarget = null
                            runCatching {
                                ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(targetUrl)))
                            }
                        }
                    )
                }
            }
        }
    }

    if (showDisconnectConfirm) {
        SvConfirmDialog(
            p = p,
            title = t("断开 WebDAV 同步？"),
            message = t("将清除本机保存的服务器地址与密码，不会删除你本机或云端已有的备份数据。"),
            confirmText = t("确认断开"),
            isDestructive = true,
            onDismiss = { showDisconnectConfirm = false },
            onConfirm = {
                showDisconnectConfirm = false
                vm.disconnectWebDav()
                url = ""
                username = ""
                password = ""
            }
        )
    }
}

@Composable
fun WebDavConflictSheet(
    p: SvPalette,
    vm: VaultViewModel
) {
    val conflicts = vm.pendingMergeConflicts
    val choices = remember(conflicts) {
        mutableStateMapOf<String, String>().apply {
            conflicts.forEach { put(it.id, "local") }
        }
    }

    fun fieldPreview(obj: org.json.JSONObject?, field: String): String {
        if (obj == null || !obj.has(field) || obj.isNull(field)) return t("（空）")
        val raw = obj.opt(field)
        if (raw is String) {
            if (raw.isEmpty()) return t("（空）")
            if (field == "password" || field == "cardCvv" || field == "otpSecret") return "••••••••"
            return if (raw.length > 40) raw.take(40) + "…" else raw
        }
        return raw?.toString() ?: t("（空）")
    }

    SvActionSheet(p = p, onDismiss = { vm.cancelPendingMerge() }) {
        Text(
            t("发现同步冲突"),
            fontSize = 15.sp,
            fontWeight = FontWeight.Bold,
            color = p.fg,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
        Text(
            t("被覆盖的密码会自动保存到历史密码中"),
            fontSize = 11.sp,
            color = p.fg.copy(alpha = 0.6f),
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = SvIndigo.copy(alpha = 0.12f),
                modifier = Modifier.weight(1f).height(34.dp).clickable {
                    conflicts.forEach { choices[it.id] = "local" }
                }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(t("全部保留本机"), color = SvIndigo, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            Surface(
                shape = RoundedCornerShape(10.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.weight(1f).height(34.dp).clickable {
                    conflicts.forEach { choices[it.id] = "remote" }
                }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(t("全部使用云端"), color = p.fg, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 340.dp)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            conflicts.forEach { c ->
                val title = (c.local?.optString("title", "")?.ifEmpty { null }
                    ?: c.remote?.optString("title", "")?.ifEmpty { null }
                    ?: t("未命名条目"))
                val selected = choices[c.id] ?: "local"
                val isBoth = c.kind == "both_modified"
                val badgeColor = if (isBoth) Color(0xFFF59E0B) else Color(0xFFEF4444)

                Surface(
                    shape = RoundedCornerShape(14.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                title,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.fg,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(badgeColor.copy(alpha = 0.14f))
                                    .padding(horizontal = 8.dp, vertical = 2.dp)
                            ) {
                                Text(
                                    if (isBoth) t("双端修改") else t("删除冲突"),
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = badgeColor
                                )
                            }
                        }

                        if (c.kind == "local_deleted_remote_modified") {
                            Text(
                                "${t("本机")}: ${t("本机已删除")}  ·  ${t("云端")}: $title",
                                fontSize = 11.sp,
                                color = p.fg.copy(alpha = 0.65f)
                            )
                        } else if (c.kind == "remote_deleted_local_modified") {
                            Text(
                                "${t("本机")}: $title  ·  ${t("云端")}: ${t("云端已删除")}",
                                fontSize = 11.sp,
                                color = p.fg.copy(alpha = 0.65f)
                            )
                        }

                        if (c.changedFields.isNotEmpty()) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(p.sub)
                                    .padding(8.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                c.changedFields.take(4).forEach { field ->
                                    Text(
                                        "$field · ${t("本机")}: ${fieldPreview(c.local, field)} / ${t("云端")}: ${fieldPreview(c.remote, field)}",
                                        fontSize = 11.sp,
                                        color = p.fg.copy(alpha = 0.78f),
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = if (selected == "local") SvIndigo else p.sub,
                                modifier = Modifier.weight(1f).height(36.dp).clickable { choices[c.id] = "local" }
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Text(
                                        t("保留本机"),
                                        color = if (selected == "local") Color.White else p.fg,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = if (selected == "remote") SvIndigo else p.sub,
                                modifier = Modifier.weight(1f).height(36.dp).clickable { choices[c.id] = "remote" }
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Text(
                                        t("使用云端"),
                                        color = if (selected == "remote") Color.White else p.fg,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        Surface(
            shape = RoundedCornerShape(12.dp),
            color = SvIndigo,
            modifier = Modifier
                .fillMaxWidth()
                .height(44.dp)
                .clickable(enabled = !vm.webdavSyncing) {
                    val map = conflicts.associate { it.id to (choices[it.id] ?: "local") }
                    vm.applyPendingMergeResolutions(map)
                }
        ) {
            Box(contentAlignment = Alignment.Center) {
                Text(t("确认合并并同步"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        Text(
            t("取消"),
            fontSize = 12.sp,
            color = p.fg.copy(alpha = 0.6f),
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().clickable { vm.cancelPendingMerge() }.padding(vertical = 8.dp)
        )
    }
}

@Composable
fun RemoteSaltPasswordDialog(
    p: SvPalette,
    vm: VaultViewModel
) {
    var pwd by remember { mutableStateOf("") }
    Dialog(onDismissRequest = { vm.dismissRemoteSaltDialog() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Surface(
                modifier = Modifier.widthIn(max = 310.dp).fillMaxWidth(0.86f),
                shape = RoundedCornerShape(24.dp),
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                shadowElevation = 16.dp
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text(t("输入云端保险箱主密码"), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg, textAlign = TextAlign.Center)
                    Text(
                        t("云端备份的加密信息与本机不同，请输入对应的主密码以解密并同步。"),
                        fontSize = 12.sp,
                        color = p.fg.copy(alpha = 0.65f),
                        textAlign = TextAlign.Center
                    )
                    SvInputField(
                        p = p,
                        value = pwd,
                        onValueChange = { pwd = it },
                        placeholder = t("输入主密码"),
                        isPassword = true,
                        containerColor = p.sub,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { if (!vm.isBusy) vm.submitRemoteSaltPassword(pwd) })
                    )
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = p.sub,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.weight(1f).height(40.dp).clickable(enabled = !vm.isBusy) { vm.dismissRemoteSaltDialog() }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(t("取消"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (vm.isBusy) p.fg.copy(alpha = 0.45f) else p.fg)
                            }
                        }
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = if (vm.isBusy) p.brand.copy(alpha = 0.55f) else p.brand,
                            modifier = Modifier.weight(1f).height(40.dp).clickable(enabled = !vm.isBusy) { vm.submitRemoteSaltPassword(pwd) }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(if (vm.isBusy) t("处理中...") else t("解密并同步"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                            }
                        }
                    }
                }
            }
            SvToastOverlay(bottomPadding = 24.dp)
        }
    }
}

@Composable
fun ImportFlowSheet(
    p: SvPalette,
    vm: VaultViewModel,
    step: String,
    sourceType: ImportSourceType,
    stagedFileName: String,
    stagedBadge: String,
    stagedPath: String,
    stagedKeyfileName: String,
    previewData: ImportPreviewData?,
    onSelectSourceAndLaunchPicker: (ImportSourceType) -> Unit,
    onPickKeyfile: () -> Unit,
    onClearKeyfile: () -> Unit,
    onDecryptSubmit: (password: String) -> Unit,
    onResetToPick: () -> Unit,
    onDismiss: () -> Unit
) {
    var decryptPwd by remember { mutableStateOf("") }
    var strategy by remember { mutableStateOf(ImportStrategy.SKIP_DUPLICATES) }
    var showOverwriteConfirm by remember { mutableStateOf(false) }

    val resetAndBackToPick: () -> Unit = {
        decryptPwd = ""
        strategy = ImportStrategy.SKIP_DUPLICATES
        showOverwriteConfirm = false
        onResetToPick()
    }

    val sheetTitle = when (step) {
        "decrypt" -> t("解密备份文件")
        "preview" -> t("导入预览")
        else -> t("导入凭证")
    }
    val leftLabel = when (step) {
        "decrypt" -> t("‹ 上一步")
        "preview" -> t("‹ 重新选择")
        else -> t("关闭")
    }

    SvPageSheet(
        p = p,
        title = sheetTitle,
        onDismiss = onDismiss,
        leftLabel = leftLabel,
        onLeftClick = {
            if (step == "pick") onDismiss() else resetAndBackToPick()
        }
    ) {
        BackHandler(enabled = step != "pick") {
            resetAndBackToPick()
        }

        when (step) {
            "pick" -> {
                Column(
                    modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(t("请选择要导入的文件格式"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.6f), modifier = Modifier.padding(horizontal = 4.dp))
                    SvGroupedCard(p = p) {
                        ImportFormatRow(p, t("锁匣加密备份 (.json)"), t("从电脑端或另一台手机导出的加密备份")) {
                            onSelectSourceAndLaunchPicker(ImportSourceType.SUOXIA_JSON)
                        }
                        SvHairlineDivider(p)
                        ImportFormatRow(p, t("KeePass 数据库 (.kdbx)"), t("支持密码 / 密钥文件、文件夹与 2FA 动态密钥")) {
                            onSelectSourceAndLaunchPicker(ImportSourceType.KDBX)
                        }
                        SvHairlineDivider(p)
                        ImportFormatRow(p, t("浏览器 / 第三方密码 (.csv / .json)"), t("自动识别 Chrome、Edge、Safari、Firefox、1Password、LastPass、Bitwarden 等")) {
                            onSelectSourceAndLaunchPicker(ImportSourceType.BROWSER_CSV_JSON)
                        }
                    }
                    Text(
                        t("所有文件解析与解密均在设备本地离线完成，不会上传至任何服务器。"),
                        fontSize = 11.sp,
                        color = p.fg.copy(alpha = 0.55f),
                        lineHeight = 16.sp,
                        modifier = Modifier.padding(horizontal = 6.dp)
                    )
                }
            }

            "decrypt" -> {
                Column(
                    modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Surface(shape = RoundedCornerShape(16.dp), color = p.card, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Box(modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(SvIndigo.copy(alpha = 0.1f)).padding(horizontal = 8.dp, vertical = 2.dp)) {
                                Text(stagedBadge, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = SvIndigo)
                            }
                            Text(stagedFileName, fontSize = 11.sp, color = p.fg.copy(alpha = 0.75f))
                            Text(t("该文件受密码保护，请输入备份对应的解密密码。"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                        }
                    }
                    SvInputField(
                        p = p,
                        value = decryptPwd,
                        onValueChange = { decryptPwd = it },
                        placeholder = t("输入备份文件密码"),
                        label = if (sourceType == ImportSourceType.KDBX) t("数据库密码（若仅用密钥文件可留空）") else t("文件解密密码 *"),
                        isPassword = true,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { if (!vm.isBusy) onDecryptSubmit(decryptPwd) })
                    )
                    if (sourceType == ImportSourceType.KDBX) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(t("密钥文件（可选）"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.fg.copy(alpha = 0.75f), modifier = Modifier.padding(horizontal = 4.dp))
                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = p.card,
                                border = BorderStroke(1.dp, p.border),
                                modifier = Modifier.fillMaxWidth().clickable { onPickKeyfile() }
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(
                                            text = stagedKeyfileName.ifEmpty { t("选择密钥文件 (.keyx / .key)") },
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = if (stagedKeyfileName.isEmpty()) p.brand else p.fg,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            text = if (stagedKeyfileName.isEmpty()) t("未配置密钥文件可直接留空") else t("已附加密钥文件"),
                                            fontSize = 11.sp,
                                            color = if (stagedKeyfileName.isEmpty()) p.fg.copy(alpha = 0.5f) else SvEmerald
                                        )
                                    }
                                    if (stagedKeyfileName.isNotEmpty()) {
                                        Text(
                                            text = t("清除"),
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = p.fg.copy(alpha = 0.6f),
                                            modifier = Modifier.clickable { onClearKeyfile() }.padding(horizontal = 6.dp, vertical = 4.dp)
                                        )
                                    } else {
                                        Text("›", fontSize = 16.sp, color = p.fg.copy(alpha = 0.35f))
                                    }
                                }
                            }
                        }
                    }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = if (vm.isBusy) p.brand.copy(alpha = 0.55f) else p.brand,
                        modifier = Modifier.fillMaxWidth().height(48.dp).clickable(enabled = !vm.isBusy) { onDecryptSubmit(decryptPwd) }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(if (vm.isBusy) t("处理中...") else t("解密并解析文件"), color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }

            "preview" -> {
                val data = previewData ?: return@SvPageSheet
                val active = remember(vm.items) { vm.items.filter { it.deletedAt == null } }
                val existingKeys = remember(active) {
                    active.map { "${it.title}|${it.username.ifEmpty { it.cardNumber }}" }.toSet()
                }
                val dupFlags = remember(data, existingKeys) {
                    data.items.map { "${it.title}|${it.username.ifEmpty { it.cardNumber }}" in existingKeys }
                }
                val dupCount = dupFlags.count { it }
                val newCount = data.items.size - dupCount
                val existingTotpSecrets = remember(vm.standaloneTotps) {
                    vm.standaloneTotps.map { it.secret.trim().uppercase(java.util.Locale.ROOT) }.toSet()
                }
                val newTotpCount = remember(data, existingTotpSecrets) {
                    data.standaloneTotps.count { it.secret.trim().uppercase(java.util.Locale.ROOT) !in existingTotpSecrets }
                }
                val finalCount = if (strategy == ImportStrategy.SKIP_DUPLICATES) newCount else data.items.size
                val isNoOpSkip = strategy == ImportStrategy.SKIP_DUPLICATES && newCount == 0 && newTotpCount == 0

                val needsOnboardingMasterPwd = !vm.hasVault && (data.sourcePassword == null || data.sourcePassword.length < 8)
                var onboardingPwd1 by remember(data) { mutableStateOf("") }
                var onboardingPwd2 by remember(data) { mutableStateOf("") }
                val onboardingMismatch = onboardingPwd2.isNotEmpty() && onboardingPwd1 != onboardingPwd2
                val onboardingMatched = onboardingPwd2.isNotEmpty() && onboardingPwd1 == onboardingPwd2
                val onboardingPwdValid = !needsOnboardingMasterPwd || (onboardingPwd1.length >= 8 && onboardingPwd1 == onboardingPwd2)
                val canSubmit = !vm.isBusy && onboardingPwdValid && !isNoOpSkip

                Column(modifier = Modifier.fillMaxWidth().weight(1f, fill = false)) {
                    Column(
                        modifier = Modifier.fillMaxWidth().weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        // Summary Card
                        Surface(shape = RoundedCornerShape(16.dp), color = p.card, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Box(modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(SvIndigo.copy(alpha = 0.1f)).padding(horizontal = 8.dp, vertical = 2.dp)) {
                                    Text(data.badge, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = SvIndigo)
                                }
                                Text(data.fileName, fontSize = 11.sp, color = p.fg.copy(alpha = 0.75f))
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    StatBox(p, data.items.size.toString(), t("识别条数"), p.fg, Modifier.weight(1f))
                                    StatBox(p, newCount.toString(), t("新增条目"), SvEmerald, Modifier.weight(1f))
                                    StatBox(p, dupCount.toString(), t("重复条目"), if (dupCount > 0) SvAmber else p.fg.copy(alpha = 0.6f), Modifier.weight(1f))
                                }
                            }
                        }

                        // Onboarding Master Password Section (required when importing plaintext / short-password backup without an existing vault)
                        if (needsOnboardingMasterPwd) {
                            Surface(
                                shape = RoundedCornerShape(16.dp),
                                color = p.card,
                                border = BorderStroke(1.dp, p.border),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(
                                    modifier = Modifier.padding(16.dp),
                                    verticalArrangement = Arrangement.spacedBy(12.dp)
                                ) {
                                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                        Text(t("设置本机主密码"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                                        Text(
                                            t("该备份未包含主密码，请为本机保险箱设置主密码（至少 8 位）。"),
                                            fontSize = 11.sp,
                                            color = p.fg.copy(alpha = 0.6f),
                                            lineHeight = 16.sp
                                        )
                                    }
                                    val pwdStrLabel = when {
                                        onboardingPwd1.length >= 12 && onboardingPwd1.any { it.isDigit() } && onboardingPwd1.any { !it.isLetterOrDigit() } -> t("强度：高")
                                        onboardingPwd1.length >= 8 -> t("强度：中等")
                                        onboardingPwd1.isNotEmpty() -> t("强度：偏弱")
                                        else -> ""
                                    }
                                    val pwdStrColor = when {
                                        onboardingPwd1.length >= 12 && onboardingPwd1.any { it.isDigit() } && onboardingPwd1.any { !it.isLetterOrDigit() } -> SvEmerald
                                        onboardingPwd1.length >= 8 -> SvAmber
                                        else -> SvRose
                                    }
                                    SvInputField(
                                        p = p,
                                        value = onboardingPwd1,
                                        onValueChange = { onboardingPwd1 = it },
                                        placeholder = t("输入高强度主密码"),
                                        label = t("主密码（至少 8 位）"),
                                        labelEnd = {
                                            Text(text = pwdStrLabel, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = pwdStrColor)
                                        },
                                        isPassword = true,
                                        containerColor = p.sub
                                    )
                                    SvInputField(
                                        p = p,
                                        value = onboardingPwd2,
                                        onValueChange = { onboardingPwd2 = it },
                                        placeholder = t("再次输入以确认"),
                                        label = t("确认主密码"),
                                        labelEnd = {
                                            val txt = when {
                                                onboardingMismatch -> t("两次输入不一致")
                                                onboardingMatched -> t("✓ 一致")
                                                else -> ""
                                            }
                                            val col = if (onboardingMismatch) SvRose else SvEmerald
                                            Text(text = txt, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = col)
                                        },
                                        isPassword = true,
                                        containerColor = p.sub,
                                        borderColorOverride = if (onboardingMismatch) SvRose.copy(alpha = 0.7f) else null,
                                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                                        keyboardActions = KeyboardActions(onDone = {
                                            if (canSubmit) {
                                                if (strategy == ImportStrategy.OVERWRITE && vm.hasVault && active.isNotEmpty()) {
                                                    showOverwriteConfirm = true
                                                } else {
                                                    vm.executeImport(
                                                        preview = data,
                                                        strategy = strategy,
                                                        onboardingMasterPwd = if (needsOnboardingMasterPwd) onboardingPwd1 else null
                                                    ) { ok ->
                                                        if (ok) onDismiss()
                                                    }
                                                }
                                            }
                                        })
                                    )
                                }
                            }
                        }

                        // Preview List (HarmonyOS parity: header with folder count, cap at 15 + truncation notice)
                        val folderCount = remember(data) {
                            data.items.map { normalizeFolderName(it.folder) }.distinct().size
                        }
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                tf("内容预览（共 %d 条 · %d 个文件夹）", data.items.size, folderCount),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.fg.copy(alpha = 0.55f),
                                modifier = Modifier.padding(horizontal = 4.dp)
                            )
                            SvGroupedCard(p = p) {
                                data.items.take(15).forEachIndexed { idx, rec ->
                                    if (idx > 0) SvHairlineDivider(p)
                                    val isDup = dupFlags[idx]
                                    Row(
                                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                                            Text(rec.title, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = p.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                            Text(
                                                rec.username.ifEmpty { rec.cardNumber.ifEmpty { rec.identityEmail.ifEmpty { t("加密备忘") } } },
                                                fontSize = 11.sp,
                                                color = p.fg.copy(alpha = 0.55f),
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(6.dp))
                                                .background(if (isDup) SvAmber.copy(alpha = 0.14f) else SvEmerald.copy(alpha = 0.12f))
                                                .padding(horizontal = 8.dp, vertical = 2.dp)
                                        ) {
                                            Text(
                                                if (isDup) t("重复") else t("新增"),
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = if (isDup) SvAmber else SvEmerald
                                            )
                                        }
                                    }
                                }
                                if (data.items.size > 15) {
                                    SvHairlineDivider(p)
                                    Text(
                                        tf("仅预览前 15 条，其余 %d 条将一并导入", data.items.size - 15),
                                        fontSize = 11.sp,
                                        color = p.fg.copy(alpha = 0.5f),
                                        textAlign = TextAlign.Center,
                                        modifier = Modifier.fillMaxWidth().padding(vertical = 10.dp)
                                    )
                                }
                            }
                        }

                        // 3 Strategies (hidden when onboarding or vault is empty, matching HarmonyOS)
                        if (vm.hasVault && active.isNotEmpty()) {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(t("选择导入方式"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(horizontal = 4.dp))
                                SvGroupedCard(p = p) {
                                    StrategyRow(
                                        p = p,
                                        title = t("合并并跳过重复项"),
                                        tag = t("推荐"),
                                        desc = tf("仅新增 %d 条不重复凭证，自动跳过 %d 条重复项", newCount, dupCount),
                                        selected = strategy == ImportStrategy.SKIP_DUPLICATES,
                                        danger = false,
                                        onClick = { strategy = ImportStrategy.SKIP_DUPLICATES }
                                    )
                                    SvHairlineDivider(p)
                                    StrategyRow(
                                        p = p,
                                        title = t("全部合并（保留重复项）"),
                                        tag = "",
                                        desc = tf("将全部 %d 条凭证追加至当前保险箱", data.items.size),
                                        selected = strategy == ImportStrategy.MERGE,
                                        danger = false,
                                        onClick = { strategy = ImportStrategy.MERGE }
                                    )
                                    SvHairlineDivider(p)
                                    StrategyRow(
                                        p = p,
                                        title = t("完全覆盖当前保险箱"),
                                        tag = t("谨慎"),
                                        desc = tf("清空现有 %d 条凭证，并以导入文件完整替换", active.size),
                                        selected = strategy == ImportStrategy.OVERWRITE,
                                        danger = true,
                                        onClick = { strategy = ImportStrategy.OVERWRITE }
                                    )
                                }
                            }
                        }
                    }

                    // Sticky footer CTA
                    HorizontalDivider(thickness = 1.dp, color = p.hairline)
                    Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                        val baseBtnColor = if (strategy == ImportStrategy.OVERWRITE) SvRose else p.brand
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = if (canSubmit) baseBtnColor else baseBtnColor.copy(alpha = 0.45f),
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(48.dp)
                                .clickable(enabled = canSubmit) {
                                    if (strategy == ImportStrategy.OVERWRITE && vm.hasVault && active.isNotEmpty()) {
                                        showOverwriteConfirm = true
                                    } else {
                                        vm.executeImport(
                                            preview = data,
                                            strategy = strategy,
                                            onboardingMasterPwd = if (needsOnboardingMasterPwd) onboardingPwd1 else null
                                        ) { ok ->
                                            if (ok) onDismiss()
                                        }
                                    }
                                }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(
                                    text = if (vm.isBusy) t("处理中...")
                                    else if (isNoOpSkip) t("所有条目均已存在，无需重复导入")
                                    else if (strategy == ImportStrategy.OVERWRITE && vm.hasVault && active.isNotEmpty()) tf("覆盖并导入（%d 条）", finalCount)
                                    else tf("确认导入（%d 条）", finalCount),
                                    color = Color.White,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }
                    }
                }

                if (showOverwriteConfirm) {
                    SvConfirmDialog(
                        p = p,
                        title = t("确认覆盖当前保险箱？"),
                        message = tf("当前保险箱中所有现有凭证将被清空，并替换为导入文件中的 %d 条凭证，此操作无法撤销。", data.items.size),
                        confirmText = t("确认覆盖"),
                        isDestructive = true,
                        onDismiss = { showOverwriteConfirm = false },
                        onConfirm = {
                            showOverwriteConfirm = false
                            vm.executeImport(
                                preview = data,
                                strategy = ImportStrategy.OVERWRITE,
                                onboardingMasterPwd = if (needsOnboardingMasterPwd) onboardingPwd1 else null
                            ) { ok ->
                                if (ok) onDismiss()
                            }
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun ImportFormatRow(p: SvPalette, title: String, subtitle: String, onClick: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().clickable { onClick() }.padding(horizontal = 16.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
            Text(subtitle, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(top = 2.dp))
        }
        Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
    }
}

@Composable
private fun StatBox(p: SvPalette, value: String, label: String, color: Color, modifier: Modifier = Modifier) {
    Surface(shape = RoundedCornerShape(12.dp), color = p.sub, border = BorderStroke(1.dp, p.border), modifier = modifier) {
        Column(modifier = Modifier.padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(value, fontSize = 16.sp, fontWeight = FontWeight.Bold, color = color)
            Text(label, fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
        }
    }
}

@Composable
private fun StrategyRow(
    p: SvPalette,
    title: String,
    tag: String,
    desc: String,
    selected: Boolean,
    danger: Boolean,
    onClick: () -> Unit
) {
    val accent = if (danger) SvRose else SvIndigo
    Row(
        modifier = Modifier.fillMaxWidth().clickable { onClick() }.padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (danger) SvRose else p.fg)
                if (tag.isNotEmpty()) {
                    Box(modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(accent.copy(alpha = 0.1f)).padding(horizontal = 6.dp, vertical = 2.dp)) {
                        Text(tag, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = accent)
                    }
                }
            }
            Text(desc, fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f), modifier = Modifier.padding(top = 2.dp))
        }
        Box(
            modifier = Modifier
                .size(18.dp)
                .clip(CircleShape)
                .border(2.dp, if (selected) accent else Color(0x8094A3B8), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            if (selected) {
                Box(modifier = Modifier.size(8.dp).clip(CircleShape).background(accent))
            }
        }
    }
}

@Composable
fun ExportFormatSheet(
    p: SvPalette,
    onDismiss: () -> Unit,
    onPickJson: () -> Unit,
    onPickKdbx: () -> Unit
) {
    SvActionSheet(p = p, onDismiss = onDismiss) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth()) {
            Text(t("导出加密备份"), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.fg, textAlign = TextAlign.Center)
            Text(
                t("选择导出格式，全程在设备本地加密生成"),
                fontSize = 12.sp,
                color = p.fg.copy(alpha = 0.6f),
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(top = 4.dp)
            )
        }
        Surface(shape = RoundedCornerShape(16.dp), color = p.sub, border = BorderStroke(1.dp, p.border), modifier = Modifier.fillMaxWidth()) {
            Column {
                Row(
                    modifier = Modifier.fillMaxWidth().clickable { onDismiss(); onPickJson() }.padding(horizontal = 16.dp, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(t("锁匣加密备份 (.json)"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                            Surface(shape = RoundedCornerShape(6.dp), color = p.brandSoft) {
                                Text(
                                    t("推荐"),
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = p.brand,
                                    modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp)
                                )
                            }
                        }
                        Text(t("使用当前主密码加密，含凭证、文件夹与独立验证器"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                    }
                    Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
                }
                SvHairlineDivider(p)
                Row(
                    modifier = Modifier.fillMaxWidth().clickable { onDismiss(); onPickKdbx() }.padding(horizontal = 16.dp, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(t("KeePass 数据库 (.kdbx)"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                        Text(t("通用标准格式，可自定义密码导入其他密码管理器"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.55f))
                    }
                    Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
                }
            }
        }
        Surface(
            shape = RoundedCornerShape(14.dp),
            color = p.sub,
            border = BorderStroke(1.dp, p.border),
            modifier = Modifier.fillMaxWidth().height(44.dp).clickable { onDismiss() }
        ) {
            Box(contentAlignment = Alignment.Center) {
                Text(t("取消"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg.copy(alpha = 0.75f))
            }
        }
    }
}

@Composable
fun KdbxExportPasswordDialog(
    p: SvPalette,
    onDismiss: () -> Unit,
    onEmptyPassword: () -> Unit = {},
    onConfirm: (String) -> Unit
) {
    var pwd by remember { mutableStateOf("") }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Surface(
                modifier = Modifier.widthIn(max = 310.dp).fillMaxWidth(0.86f),
                shape = RoundedCornerShape(24.dp),
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                shadowElevation = 16.dp
            ) {
                Column(
                    modifier = Modifier.padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text(t("设置 KeePass 导出密码"), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg, textAlign = TextAlign.Center)
                    Text(t("请为导出的 .kdbx 文件设置保护密码（至少 4 位）。"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.65f), textAlign = TextAlign.Center)
                    SvInputField(
                        p = p,
                        value = pwd,
                        onValueChange = { pwd = it },
                        placeholder = t("输入导出密码"),
                        isPassword = true,
                        containerColor = p.sub,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = {
                            if (pwd.length >= 4) onConfirm(pwd) else onEmptyPassword()
                        })
                    )
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = p.sub,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.weight(1f).height(40.dp).clickable { onDismiss() }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(t("取消"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                            }
                        }
                        Surface(
                            shape = RoundedCornerShape(12.dp),
                            color = p.brand,
                            modifier = Modifier.weight(1f).height(40.dp).clickable {
                                if (pwd.length >= 4) onConfirm(pwd) else onEmptyPassword()
                            }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Text(t("导出"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                            }
                        }
                    }
                }
            }
            SvToastOverlay(bottomPadding = 24.dp)
        }
    }
}
