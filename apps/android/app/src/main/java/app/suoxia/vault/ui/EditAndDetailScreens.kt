package app.suoxia.vault.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.StarBorder
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.suoxia.vault.bridge.RustCore
import app.suoxia.vault.i18n.t
import app.suoxia.vault.i18n.tf
import app.suoxia.vault.model.*
import app.suoxia.vault.security.BiometricAndKeystoreManager
import app.suoxia.vault.state.VaultViewModel
import kotlinx.coroutines.delay

@Composable
fun DetailPage(
    p: SvPalette,
    vm: VaultViewModel,
    itemId: String,
    onBack: () -> Unit,
    onEdit: (VaultItem) -> Unit
) {
    val ctx = LocalContext.current
    val item = vm.items.firstOrNull { it.id == itemId }
    if (item == null) {
        LaunchedEffect(Unit) { onBack() }
        return
    }

    var showSecret by remember(itemId) { mutableStateOf(false) }
    var showMoreSheet by remember { mutableStateOf(false) }
    var showTrashConfirm by remember { mutableStateOf(false) }
    var largeTypePwd by remember { mutableStateOf<String?>(null) }
    var revealedHistory by remember(itemId) { mutableStateOf(setOf<Int>()) }

    BackHandler {
        if (largeTypePwd != null) {
            largeTypePwd = null
        } else {
            onBack()
        }
    }

    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(item.otpSecret) {
        if (item.otpSecret.isNotBlank()) {
            while (true) {
                delay(1000)
                tick++
            }
        }
    }

    Box(modifier = Modifier.fillMaxSize().background(p.bg)) {
        Column(modifier = Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            // Top Bar
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .padding(horizontal = 16.dp)
            ) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(p.sub)
                        .border(0.8.dp, p.border, CircleShape)
                        .clickable { onBack() },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.ChevronLeft,
                        contentDescription = t("返回"),
                        tint = p.fg.copy(alpha = 0.8f),
                        modifier = Modifier.size(18.dp)
                    )
                }
                Text(
                    item.title,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    color = p.fg,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.align(Alignment.Center).widthIn(max = 170.dp)
                )
                Row(
                    modifier = Modifier.align(Alignment.CenterEnd),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        t("编辑"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = p.brand,
                        modifier = Modifier.clickable { onEdit(item) }.padding(horizontal = 4.dp, vertical = 6.dp)
                    )
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .clickable { showMoreSheet = true },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(Icons.Filled.MoreHoriz, contentDescription = null, tint = p.brand, modifier = Modifier.size(18.dp))
                    }
                }
            }
            HorizontalDivider(thickness = 1.dp, color = p.hairline)

            // Scrollable Body
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(rememberScrollState())
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                // Header card (HarmonyOS parity: unified brandSoft avatar + type badge + inline expiry)
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier.padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(42.dp)
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(p.brandSoft),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = item.title.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "?",
                                    fontSize = 17.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = p.brand
                                )
                            }
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(item.title, fontSize = 16.sp, fontWeight = FontWeight.Bold, color = p.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(4.dp))
                                            .background(p.brandSoft)
                                            .padding(horizontal = 6.dp, vertical = 1.dp)
                                    ) {
                                        Text(t(item.type.label), fontSize = 10.sp, fontWeight = FontWeight.Medium, color = p.brand)
                                    }
                                    val folderLbl = if (isDefaultFolder(item.folder)) t("默认") else item.folder
                                    Text(
                                        "$folderLbl · ${formatDisplayUpdatedAt(item.updatedAt)}",
                                        fontSize = 12.sp,
                                        color = p.fg.copy(alpha = 0.55f),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                            IconButton(onClick = { vm.toggleFavorite(item.id) }) {
                                Icon(
                                    imageVector = if (item.isFavorite) Icons.Filled.Star else Icons.Outlined.StarBorder,
                                    contentDescription = null,
                                    tint = if (item.isFavorite) Color(0xFFF59E0B) else p.fg.copy(alpha = 0.4f),
                                    modifier = Modifier.size(22.dp)
                                )
                            }
                        }

                        if (item.expiresAt.isNotBlank()) {
                            val expBadge = computeExpiryBadge(
                                item.expiresAt,
                                t("已过期"),
                                t("今日到期")
                            ) { d -> tf("剩 %d 天", d) }
                            val badgeCol = when {
                                expBadge.expired -> SvRose
                                expBadge.show -> SvAmber
                                else -> p.fg.copy(alpha = 0.65f)
                            }
                            val badgeBg = when {
                                expBadge.expired -> SvRose.copy(alpha = 0.12f)
                                expBadge.show -> SvAmber.copy(alpha = 0.12f)
                                else -> p.sub
                            }
                            val expText = if (expBadge.show) {
                                "${expBadge.label} · ${item.expiresAt}"
                            } else {
                                tf("到期：%s", item.expiresAt)
                            }
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(badgeBg)
                                    .padding(horizontal = 8.dp, vertical = 4.dp)
                            ) {
                                Text(expText, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = badgeCol, fontFamily = FontFamily.Monospace)
                            }
                        }
                    }
                }

                // Type-specific Fields
                when (item.type) {
                    ItemType.CARD -> {
                        SvGroupedCard(p = p) {
                            if (item.cardName.isNotBlank()) {
                                DetailCopyRow(p, t("持卡人"), item.cardName) {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("持卡人"), item.cardName)
                                    vm.showToast(tf("已复制%s", t("持卡人")))
                                }
                                SvHairlineDivider(p)
                            }
                            if (item.cardNumber.isNotEmpty()) {
                                DetailCopyRow(p, t("卡号"), item.cardNumber, monospace = true) {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("卡号"), item.cardNumber)
                                    vm.showToast(tf("已复制%s", t("卡号")))
                                }
                            } else {
                                Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                                    Text(t("卡号"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    Text("-", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                                }
                            }
                            SvHairlineDivider(p)
                            if (item.cardExpiry.isNotEmpty()) {
                                DetailCopyRow(p, t("有效期"), item.cardExpiry, monospace = true) {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("有效期"), item.cardExpiry)
                                    vm.showToast(tf("已复制%s", t("有效期")))
                                }
                            } else {
                                Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                                    Text(t("有效期"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    Text("-", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                                }
                            }
                            SvHairlineDivider(p)
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(t("安全码 CVV"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    Text(
                                        when {
                                            item.cardCvv.isEmpty() -> "-"
                                            showSecret -> item.cardCvv
                                            else -> "•••"
                                        },
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace,
                                        color = p.fg
                                    )
                                }
                                if (item.cardCvv.isNotEmpty()) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Text(
                                            if (showSecret) t("隐藏") else t("显示"),
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = p.brand,
                                            modifier = Modifier.clickable { showSecret = !showSecret }
                                        )
                                        Text(
                                            t("复制"),
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = p.brand,
                                            modifier = Modifier.clickable {
                                                BiometricAndKeystoreManager.copySensitive(ctx, t("安全码 CVV"), item.cardCvv)
                                                vm.showToast(tf("已复制%s", t("安全码 CVV")))
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }

                    ItemType.NOTE -> {
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = p.card,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                    Text(t("加密备忘正文"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                        Text(
                                            if (showSecret) t("隐藏") else t("查看"),
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = p.brand,
                                            modifier = Modifier.clickable { showSecret = !showSecret }
                                        )
                                        if (item.notes.isNotEmpty()) {
                                            Text(
                                                t("复制"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = p.brand,
                                                modifier = Modifier.clickable {
                                                    BiometricAndKeystoreManager.copySensitive(ctx, t("备忘"), item.notes)
                                                    vm.showToast(t("已复制备忘"))
                                                }
                                            )
                                        }
                                    }
                                }
                                Text(
                                    text = if (showSecret) item.notes.ifEmpty { t("无内容") } else "••••••••••••••••••••",
                                    fontSize = 14.sp,
                                    color = p.fg,
                                    lineHeight = 22.sp
                                )
                            }
                        }
                    }

                    ItemType.IDENTITY -> {
                        val rows = listOf(
                            t("姓名") to item.identityName,
                            t("邮箱") to item.identityEmail,
                            t("手机号") to item.identityPhone,
                            t("地址 / 证件信息") to item.identityAddress
                        ).filter { it.second.isNotBlank() }
                        SvGroupedCard(p = p) {
                            if (rows.isEmpty()) {
                                Box(modifier = Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
                                    Text(t("暂无身份详情"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                }
                            } else {
                                rows.forEachIndexed { idx, (lbl, value) ->
                                    if (idx > 0) SvHairlineDivider(p)
                                    DetailCopyRow(p, lbl, value) {
                                        BiometricAndKeystoreManager.copySensitive(ctx, lbl, value)
                                        vm.showToast(tf("已复制%s", lbl))
                                    }
                                }
                            }
                        }
                    }

                    ItemType.LOGIN -> {
                        SvGroupedCard(p = p) {
                            if (item.username.isNotEmpty()) {
                                DetailCopyRow(p, t("账号"), item.username) {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("账号"), item.username)
                                    vm.showToast(tf("已复制%s", t("账号")))
                                }
                            } else {
                                Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                                    Text(t("账号"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    Text("-", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                                }
                            }
                            SvHairlineDivider(p)
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                    Text(t("密码"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                    if (item.password.isNotEmpty()) {
                                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            Text(
                                                t("大字查看"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = p.brand,
                                                modifier = Modifier.clickable { largeTypePwd = item.password }
                                            )
                                            Text(
                                                if (showSecret) t("隐藏") else t("显示"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = p.brand,
                                                modifier = Modifier.clickable { showSecret = !showSecret }
                                            )
                                            Text(
                                                t("复制"),
                                                fontSize = 12.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                color = p.brand,
                                                modifier = Modifier.clickable {
                                                    BiometricAndKeystoreManager.copySensitive(ctx, t("密码"), item.password)
                                                    vm.showToast(t("已复制密码"))
                                                }
                                            )
                                        }
                                    }
                                }
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(Color(0xFF0F172A))
                                        .padding(12.dp)
                                ) {
                                    if (showSecret) {
                                        Text(
                                            text = colorizePasswordAnnotated(item.password),
                                            fontFamily = FontFamily.Monospace,
                                            fontSize = 14.sp
                                        )
                                    } else {
                                        Text("••••••••••••", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 14.sp)
                                    }
                                }
                            }
                            if (item.url.isNotBlank()) {
                                SvHairlineDivider(p)
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                                        Text(t("网址"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                        Text(item.url, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = p.brand, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    }
                                    Surface(
                                        shape = RoundedCornerShape(8.dp),
                                        color = p.sub,
                                        border = BorderStroke(1.dp, p.border),
                                        modifier = Modifier.clickable {
                                            val trimmedUrl = item.url.trim()
                                            if (trimmedUrl.isEmpty()) return@clickable
                                            val targetUrl = if (trimmedUrl.startsWith("http://", ignoreCase = true) || trimmedUrl.startsWith("https://", ignoreCase = true)) {
                                                trimmedUrl
                                            } else if (trimmedUrl.contains("://")) {
                                                vm.showToast(t("无效的网址格式"), true)
                                                return@clickable
                                            } else {
                                                "https://$trimmedUrl"
                                            }
                                            runCatching {
                                                ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(targetUrl)))
                                            }.onFailure {
                                                vm.showToast(t("无效的网址格式"), true)
                                            }
                                        }
                                    ) {
                                        Text(t("打开"), fontSize = 12.sp, fontWeight = FontWeight.Medium, color = p.fg, modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
                                    }
                                }
                            }
                        }
                    }
                }

                // Live TOTP Card (HarmonyOS parity: 6/8-digit split, progress ring, <=5s red warning, invalid guard)
                if (item.otpSecret.isNotBlank()) {
                    val (code, rem, period) = remember(tick, item.otpSecret) {
                        runCatching { RustCore.generateTotp(item.otpSecret) }.getOrDefault(RustCore.TotpResult("------", 30, 30))
                    }
                    val formatted = when (code.length) {
                        6 -> "${code.substring(0, 3)} ${code.substring(3)}"
                        8 -> "${code.substring(0, 4)} ${code.substring(4)}"
                        else -> code
                    }
                    val ringCol = if (rem <= 5) SvRose else p.brand
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier.padding(16.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f).padding(end = 10.dp)) {
                                Text(t("两步动态验证码"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = p.brand)
                                Text(formatted, fontSize = 24.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, color = ringCol, letterSpacing = 1.2.sp, maxLines = 1, softWrap = false)
                            }
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Box(
                                    modifier = Modifier.size(36.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    CircularProgressIndicator(
                                        progress = { (rem.coerceIn(0, period) / period.toFloat()) },
                                        modifier = Modifier.fillMaxSize(),
                                        color = ringCol,
                                        trackColor = p.sub,
                                        strokeWidth = 2.5.dp
                                    )
                                    Text(
                                        "$rem",
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace,
                                        color = ringCol,
                                        style = TextStyle(fontFeatureSettings = "tnum")
                                    )
                                }
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(p.brand)
                                        .clickable {
                                            if (code.isBlank() || code.startsWith("-")) {
                                                vm.showToast(t("密钥无效"), true)
                                                return@clickable
                                            }
                                            BiometricAndKeystoreManager.copySensitive(ctx, t("两步动态验证码"), code)
                                            vm.showToast(t("已复制验证码"))
                                        }
                                        .padding(horizontal = 14.dp, vertical = 8.dp)
                                ) {
                                    Text(t("复制"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
                    }
                }

                // Notes (for non-note types, positioned above Custom Fields with Copy button)
                if (item.notes.isNotBlank() && item.type != ItemType.NOTE) {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(t("备注"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                                Text(
                                    t("复制"),
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.brand,
                                    modifier = Modifier.clickable {
                                        BiometricAndKeystoreManager.copySensitive(ctx, t("备注"), item.notes)
                                        vm.showToast(t("已复制备注"))
                                    }
                                )
                            }
                            Text(item.notes, fontSize = 14.sp, color = p.fg, lineHeight = 20.sp)
                        }
                    }
                }

                // Custom Fields Card
                val visibleCustomFields = item.customFields.entries.filter { it.value.isNotBlank() }
                if (visibleCustomFields.isNotEmpty()) {
                    SvGroupedCard(p = p) {
                        Text(
                            t("自定义字段"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.fg.copy(alpha = 0.55f),
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                        )
                        visibleCustomFields.forEach { (cfKey, cfVal) ->
                            SvHairlineDivider(p)
                            DetailCopyRow(p, cfKey, cfVal) {
                                BiometricAndKeystoreManager.copySensitive(ctx, cfKey, cfVal)
                                vm.showToast(tf("已复制%s", cfKey))
                            }
                        }
                    }
                }

                // Password History (with per-row reveal toggle)
                if (item.passwordHistory.isNotEmpty()) {
                    SvGroupedCard(p = p) {
                        Text(
                            t("历史密码"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = p.fg.copy(alpha = 0.6f),
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                        )
                        item.passwordHistory.forEachIndexed { idx, h ->
                            val isRevealed = idx in revealedHistory
                            SvHairlineDivider(p)
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f).padding(end = 10.dp)) {
                                    if (isRevealed) {
                                        Text(
                                            text = colorizePasswordAnnotated(h.password),
                                            fontFamily = FontFamily.Monospace,
                                            fontSize = 13.sp,
                                            color = p.fg,
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(6.dp))
                                                .background(Color(0xFF0F172A))
                                                .padding(horizontal = 8.dp, vertical = 4.dp)
                                        )
                                    } else {
                                        Text("••••••••••••", fontFamily = FontFamily.Monospace, fontSize = 14.sp, color = p.fg)
                                    }
                                    Text(tf("%s 修改", h.changedAt), fontSize = 11.sp, color = p.fg.copy(alpha = 0.5f))
                                }
                                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Icon(
                                        imageVector = if (isRevealed) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                                        contentDescription = if (isRevealed) t("隐藏") else t("显示"),
                                        tint = p.fg.copy(alpha = 0.55f),
                                        modifier = Modifier
                                            .size(18.dp)
                                            .clickable {
                                                revealedHistory = if (isRevealed) revealedHistory - idx else revealedHistory + idx
                                            }
                                    )
                                    Text(
                                        t("复制"),
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = p.brand,
                                        modifier = Modifier.clickable {
                                            BiometricAndKeystoreManager.copySensitive(ctx, t("密码"), h.password)
                                            vm.showToast(t("已复制密码"))
                                        }
                                    )
                                    Text(
                                        t("恢复"),
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        color = p.brand,
                                        modifier = Modifier.clickable {
                                            vm.restorePasswordFromHistory(item.id, h.password)
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // Large Type Full-Screen Overlay
        largeTypePwd?.let { pwd ->
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xF2020617))
                    .statusBarsPadding()
                    .navigationBarsPadding()
                    .clickable { largeTypePwd = null }
                    .padding(24.dp),
                contentAlignment = Alignment.Center
            ) {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(20.dp)
                ) {
                    Text(t("大字防混淆视图"), fontSize = 12.sp, color = Color(0xFF94A3B8), letterSpacing = 2.sp)
                    Text(
                        text = colorizePasswordAnnotated(pwd),
                        fontSize = 26.sp,
                        fontFamily = FontFamily.Monospace,
                        fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center,
                        lineHeight = 36.sp
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text(t("白色: 字母"), fontSize = 12.sp, color = Color(0xFF94A3B8))
                        Text(t("蓝色: 数字"), fontSize = 12.sp, color = Color(0xFF38BDF8))
                        Text(t("橙色: 符号"), fontSize = 12.sp, color = Color(0xFFFBBF24))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(12.dp))
                                .background(p.brand)
                                .clickable {
                                    BiometricAndKeystoreManager.copySensitive(ctx, t("密码"), pwd)
                                    vm.showToast(t("已复制密码"))
                                }
                                .padding(horizontal = 20.dp, vertical = 10.dp)
                        ) {
                            Text(t("复制密码"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(12.dp))
                                .background(Color(0x26FFFFFF))
                                .clickable { largeTypePwd = null }
                                .padding(horizontal = 20.dp, vertical = 10.dp)
                        ) {
                            Text(t("关闭"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                        }
                    }
                    Text(t("轻触屏幕任意处关闭"), fontSize = 12.sp, color = Color(0xFF64748B))
                }
            }
        }
    }

    if (showMoreSheet) {
        SvActionSheet(p = p, onDismiss = { showMoreSheet = false }) {
            Text(
                item.title,
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = p.fg,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth()
            )
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column {
                    Text(
                        if (item.isFavorite) t("取消收藏") else t("加入收藏"),
                        fontSize = 14.sp,
                        color = p.fg,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                vm.toggleFavorite(item.id)
                                showMoreSheet = false
                            }
                            .padding(16.dp)
                    )
                    SvHairlineDivider(p)
                    Text(
                        t("移入回收站"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = SvRose,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                showMoreSheet = false
                                showTrashConfirm = true
                            }
                            .padding(16.dp)
                    )
                }
            }
        }
    }

    if (showTrashConfirm) {
        SvConfirmDialog(
            p = p,
            title = tf("将「%s」移入回收站？", item.title),
            message = t("移入后该凭证将从列表隐藏，30 天内可在回收站随时恢复。"),
            confirmText = t("确认移入"),
            isDestructive = true,
            onDismiss = { showTrashConfirm = false },
            onConfirm = {
                showTrashConfirm = false
                vm.moveToTrash(item.id)
                onBack()
            }
        )
    }
}

@Composable
private fun DetailCopyRow(
    p: SvPalette,
    label: String,
    value: String,
    monospace: Boolean = false,
    onCopy: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
            Text(label, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
            Text(
                value,
                fontSize = 14.sp,
                fontWeight = if (monospace) FontWeight.SemiBold else FontWeight.Medium,
                fontFamily = if (monospace) FontFamily.Monospace else FontFamily.Default,
                color = p.fg
            )
        }
        Surface(
            shape = RoundedCornerShape(8.dp),
            color = p.sub,
            border = BorderStroke(1.dp, p.border),
            modifier = Modifier.clickable { onCopy() }
        ) {
            Text(t("复制"), fontSize = 12.sp, fontWeight = FontWeight.Medium, color = p.fg, modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EditCredentialSheet(
    p: SvPalette,
    vm: VaultViewModel,
    existing: VaultItem?,
    scannedOtpSecret: String?,
    onConsumeScannedOtp: () -> Unit,
    onRequestQrScan: () -> Unit,
    onDismiss: () -> Unit
) {
    val isNew = existing == null
    var itemType by remember { mutableStateOf(existing?.type ?: ItemType.LOGIN) }
    var title by remember { mutableStateOf(existing?.title ?: "") }
    var folder by remember {
        mutableStateOf(
            existing?.folder?.let { normalizeFolderName(it) }
                ?: if (vm.activeFolder != ALL_FOLDERS) vm.activeFolder else DEFAULT_FOLDER
        )
    }
    var username by remember { mutableStateOf(existing?.username ?: "") }
    var password by remember { mutableStateOf(existing?.password ?: "") }
    var url by remember { mutableStateOf(existing?.url ?: "") }
    var otpSecret by remember { mutableStateOf(existing?.otpSecret ?: "") }
    var cardName by remember { mutableStateOf(existing?.cardName ?: "") }
    var cardNumber by remember { mutableStateOf(existing?.cardNumber ?: "") }
    var cardExpiry by remember { mutableStateOf(existing?.cardExpiry ?: "") }
    var cardCvv by remember { mutableStateOf(existing?.cardCvv ?: "") }
    var idName by remember { mutableStateOf(existing?.identityName ?: "") }
    var idEmail by remember { mutableStateOf(existing?.identityEmail ?: "") }
    var idPhone by remember { mutableStateOf(existing?.identityPhone ?: "") }
    var idAddr by remember { mutableStateOf(existing?.identityAddress ?: "") }
    var notes by remember { mutableStateOf(existing?.notes ?: "") }
    var expiresAt by remember { mutableStateOf(existing?.expiresAt ?: "") }
    var customRows by remember {
        mutableStateOf<List<Triple<String, String, String>>>(
            existing?.customFields?.entries?.mapIndexed { idx, e ->
                Triple("cf_${idx}_${System.nanoTime()}", e.key, e.value)
            } ?: emptyList()
        )
    }
    val ctx = LocalContext.current

    var showQuickGen by remember { mutableStateOf(false) }

    LaunchedEffect(scannedOtpSecret) {
        if (!scannedOtpSecret.isNullOrBlank()) {
            otpSecret = scannedOtpSecret
            onConsumeScannedOtp()
        }
    }

    val titlePlaceholder = when (itemType) {
        ItemType.LOGIN -> t("例如：GitHub、微信")
        ItemType.CARD -> t("例如：招商银行信用卡")
        ItemType.NOTE -> t("例如：服务器恢复秘钥")
        ItemType.IDENTITY -> t("例如：个人常用身份")
    }

    SvPageSheet(
        p = p,
        title = if (isNew) t("新建凭证") else t("编辑凭证"),
        onDismiss = onDismiss,
        leftLabel = t("取消"),
        rightAction = {
            Text(
                t("保存"),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.brand,
                modifier = Modifier.clickable {
                    if (title.trim().isEmpty()) {
                        vm.showToast(t("请填写标题"), true)
                        return@clickable
                    }
                    if (itemType == ItemType.LOGIN && username.trim().isEmpty() && password.isEmpty() && url.trim().isEmpty() && otpSecret.trim().isEmpty()) {
                        vm.showToast(t("请至少填写账号、密码、网址或两步验证密钥中的一项"), true)
                        return@clickable
                    }
                    if (itemType == ItemType.CARD && cardNumber.trim().isEmpty()) {
                        vm.showToast(t("请填写卡号"), true)
                        return@clickable
                    }
                    if (itemType == ItemType.NOTE && notes.trim().isEmpty()) {
                        vm.showToast(t("请填写备忘内容"), true)
                        return@clickable
                    }
                    if (itemType == ItemType.IDENTITY && idName.trim().isEmpty() && idEmail.trim().isEmpty() && idPhone.trim().isEmpty() && idAddr.trim().isEmpty()) {
                        vm.showToast(t("请至少填写一项身份信息"), true)
                        return@clickable
                    }
                    var cleanOtp = if (itemType == ItemType.LOGIN) otpSecret.trim() else ""
                    if (cleanOtp.isNotEmpty()) {
                        val lowerOtp = cleanOtp.lowercase()
                        if (lowerOtp.startsWith("otpauth://") || lowerOtp.startsWith("steam://")) {
                            val parsed = runCatching { RustCore.parseOtpauthUri(cleanOtp) }.getOrNull()
                            if (parsed == null || parsed.secret.isEmpty()) {
                                vm.showToast(t("验证密钥格式无效"), true)
                                return@clickable
                            }
                            cleanOtp = parsed.secret
                        }
                        val validOtp = runCatching { RustCore.generateTotp(cleanOtp) }.isSuccess
                        if (!validOtp) {
                            vm.showToast(t("验证密钥格式无效"), true)
                            return@clickable
                        }
                    }
                    val parsedCustomFields = LinkedHashMap<String, String>()
                    for ((_, rawK, rawV) in customRows) {
                        val tk = rawK.trim()
                        val tv = rawV.trim()
                        if (tk.isEmpty() && tv.isEmpty()) continue
                        if (tk.isEmpty() || tv.isEmpty()) {
                            vm.showToast(t("请完整填写自定义字段的名称和值"), true)
                            return@clickable
                        }
                        if (parsedCustomFields.containsKey(tk)) {
                            vm.showToast(t("自定义字段名称不能重复"), true)
                            return@clickable
                        }
                        parsedCustomFields[tk] = tv
                    }
                    val draft = VaultItem(
                        id = existing?.id ?: System.currentTimeMillis().toString(),
                        type = itemType,
                        title = title.trim(),
                        folder = folder,
                        username = username,
                        password = password,
                        url = url,
                        cardName = cardName,
                        cardNumber = cardNumber,
                        cardExpiry = cardExpiry,
                        cardCvv = cardCvv,
                        identityName = idName,
                        identityEmail = idEmail,
                        identityPhone = idPhone,
                        identityAddress = idAddr,
                        notes = notes,
                        otpSecret = cleanOtp,
                        isFavorite = existing?.isFavorite ?: false,
                        expiresAt = expiresAt.trim(),
                        customFields = parsedCustomFields,
                        passwordHistory = existing?.passwordHistory ?: emptyList(),
                        rawJson = existing?.rawJson
                    )
                    vm.saveItem(draft, isNew)
                    onDismiss()
                }
            )
        }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Sliding-thumb Segmented Control
            val typeOrder = ItemType.entries
            val selectedIdx = typeOrder.indexOf(itemType).coerceAtLeast(0)
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(p.segTrack)
                    .padding(4.dp)
            ) {
                val segWidth = maxWidth / typeOrder.size
                val thumbOffset by animateDpAsState(
                    targetValue = segWidth * selectedIdx,
                    animationSpec = tween(180),
                    label = "segThumb"
                )
                Surface(
                    shape = RoundedCornerShape(9.dp),
                    color = p.segThumb,
                    shadowElevation = 1.dp,
                    modifier = Modifier
                        .offset(x = thumbOffset)
                        .width(segWidth)
                        .height(30.dp)
                ) {}
                Row(modifier = Modifier.fillMaxWidth().height(30.dp)) {
                    typeOrder.forEach { typ ->
                        val on = typ == itemType
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null
                                ) { itemType = typ },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = t(typ.label),
                                fontSize = 12.sp,
                                fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (on) p.segThumbText else p.fg.copy(alpha = 0.6f)
                            )
                        }
                    }
                }
            }

            // Title
            SvInputField(
                p = p,
                value = title,
                onValueChange = { title = it },
                placeholder = titlePlaceholder,
                label = t("标题 *")
            )

            // Folder Chips
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                    modifier = Modifier.padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(Icons.Outlined.Folder, null, tint = p.fg.copy(alpha = 0.6f), modifier = Modifier.size(13.dp))
                    Text(t("存放文件夹"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.6f))
                }
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    val allFolderChoices = listOf(DEFAULT_FOLDER) + vm.folders
                    allFolderChoices.forEach { f ->
                        val on = folder == f
                        Surface(
                            shape = RoundedCornerShape(8.dp),
                            color = if (on) p.brandSoft else p.card,
                            border = BorderStroke(1.dp, if (on) p.brand.copy(alpha = 0.4f) else p.border),
                            modifier = Modifier.clickable { folder = f }
                        ) {
                            Text(
                                text = if (f == DEFAULT_FOLDER) t("默认") else f,
                                fontSize = 12.sp,
                                fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (on) p.brand else p.fg.copy(alpha = 0.8f),
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
            }

            // Type-specific fields (in-place switch, no divider lines)
            when (itemType) {
                ItemType.LOGIN -> {
                    SvInputField(p, username, { username = it }, t("输入登录账号或邮箱"), label = t("账号 / 邮箱"))
                    SvInputField(
                        p = p,
                        value = password,
                        onValueChange = { password = it },
                        placeholder = t("输入登录密码"),
                        label = t("密码"),
                        labelEnd = {
                            Text(
                                t("生成强密码"),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.brand,
                                modifier = Modifier.clickable { showQuickGen = true }
                            )
                        },
                        isPassword = true,
                        initiallyVisible = isNew,
                        monospace = true
                    )
                    SvInputField(
                        p, url, { url = it }, "https://...",
                        label = t("网址 / 域名（可选）"),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri)
                    )
                    SvInputField(
                        p = p,
                        value = otpSecret,
                        onValueChange = { otpSecret = it },
                        placeholder = t("输入或扫码填入动态密钥"),
                        label = t("两步验证密钥（可选）"),
                        labelEnd = {
                            Text(
                                t("相机扫码"),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = p.brand,
                                modifier = Modifier.clickable { onRequestQrScan() }
                            )
                        },
                        monospace = true
                    )
                }

                ItemType.CARD -> {
                    SvInputField(p, cardName, { cardName = it }, t("卡片上的姓名拼音或中文"), label = t("持卡人姓名"))
                    SvInputField(
                        p, cardNumber, { cardNumber = it }, t("输入银行卡号"),
                        label = t("卡号 *"), monospace = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
                    )
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        SvInputField(p, cardExpiry, { cardExpiry = it }, "MM/YY", label = t("有效期"), monospace = true, modifier = Modifier.weight(1f))
                        SvInputField(
                            p, cardCvv, { cardCvv = it }, t("3-4 位数字"),
                            label = t("安全码 CVV"),
                            isPassword = true,
                            initiallyVisible = isNew,
                            monospace = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                            modifier = Modifier.weight(1f)
                        )
                    }
                }

                ItemType.NOTE -> {
                    SvTextAreaField(
                        p = p,
                        value = notes,
                        onValueChange = { notes = it },
                        placeholder = t("输入需要加密保存的文本、助记信息或密钥片段..."),
                        label = t("加密备忘正文 *"),
                        minHeight = 160.dp
                    )
                }

                ItemType.IDENTITY -> {
                    SvInputField(p, idName, { idName = it }, t("真实姓名或常用昵称"), label = t("姓名"))
                    SvInputField(
                        p, idEmail, { idEmail = it }, "name@example.com",
                        label = t("邮箱"),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email)
                    )
                    SvInputField(
                        p, idPhone, { idPhone = it }, t("手机号码"),
                        label = t("手机号"), monospace = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
                    )
                    SvInputField(p, idAddr, { idAddr = it }, t("居住地址、身份证号或密保问题"), label = t("地址 / 证件信息"))
                }
            }

            // Expiry Date Picker (Optional)
            Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                Text(t("到期提醒（可选）"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.6f), modifier = Modifier.padding(horizontal = 4.dp))
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(46.dp)
                        .clickable {
                            val cal = java.util.Calendar.getInstance()
                            val parts = expiresAt.split("-")
                            if (parts.size == 3) {
                                val y = parts[0].toIntOrNull()
                                val m = parts[1].toIntOrNull()
                                val d = parts[2].toIntOrNull()
                                if (y != null && m != null && d != null) {
                                    cal.set(y, m - 1, d)
                                }
                            }
                            val pickerTheme = if (p.isDark) {
                                android.R.style.Theme_DeviceDefault_Dialog_Alert
                            } else {
                                android.R.style.Theme_DeviceDefault_Light_Dialog_Alert
                            }
                            android.app.DatePickerDialog(
                                ctx,
                                pickerTheme,
                                { _, year, month, dayOfMonth ->
                                    expiresAt = String.format(java.util.Locale.US, "%04d-%02d-%02d", year, month + 1, dayOfMonth)
                                },
                                cal.get(java.util.Calendar.YEAR),
                                cal.get(java.util.Calendar.MONTH),
                                cal.get(java.util.Calendar.DAY_OF_MONTH)
                            ).show()
                        }
                ) {
                    Row(
                        modifier = Modifier.fillMaxSize().padding(horizontal = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            text = expiresAt.ifEmpty { t("选择到期日期") },
                            fontSize = 14.sp,
                            fontFamily = if (expiresAt.isNotEmpty()) FontFamily.Monospace else FontFamily.Default,
                            color = if (expiresAt.isNotEmpty()) p.fg else p.fg.copy(alpha = 0.4f)
                        )
                        if (expiresAt.isNotEmpty()) {
                            Text(
                                "✕",
                                fontSize = 14.sp,
                                color = p.fg.copy(alpha = 0.5f),
                                modifier = Modifier.clickable { expiresAt = "" }.padding(4.dp)
                            )
                        } else {
                            Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.35f))
                        }
                    }
                }
            }

            // Custom Fields (Optional)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(t("自定义字段（可选）"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.6f))
                    if (customRows.isNotEmpty()) {
                        Text(
                            t("+ 添加字段"),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = p.brand,
                            modifier = Modifier.clickable {
                                customRows = customRows + Triple("cf_${System.nanoTime()}", "", "")
                            }
                        )
                    }
                }
                if (customRows.isEmpty()) {
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .clickable {
                                customRows = customRows + Triple("cf_${System.nanoTime()}", "", "")
                            }
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Text(t("+ 添加自定义字段"), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = p.brand)
                        }
                    }
                } else {
                    customRows.forEach { (rowId, rowKey, rowVal) ->
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            SvInputField(
                                p = p,
                                value = rowKey,
                                onValueChange = { nv ->
                                    customRows = customRows.map { if (it.first == rowId) it.copy(second = nv) else it }
                                },
                                placeholder = t("字段名"),
                                modifier = Modifier.weight(0.38f)
                            )
                            SvInputField(
                                p = p,
                                value = rowVal,
                                onValueChange = { nv ->
                                    customRows = customRows.map { if (it.first == rowId) it.copy(third = nv) else it }
                                },
                                placeholder = t("字段值"),
                                modifier = Modifier.weight(0.62f)
                            )
                            Text(
                                "✕",
                                fontSize = 14.sp,
                                color = p.fg.copy(alpha = 0.5f),
                                modifier = Modifier
                                    .clickable { customRows = customRows.filterNot { it.first == rowId } }
                                    .padding(4.dp)
                            )
                        }
                    }
                }
            }

            if (itemType != ItemType.NOTE) {
                SvTextAreaField(p, notes, { notes = it }, t("补充安全提示或恢复说明..."), label = t("备注（可选）"))
            }
        }
    }

    if (showQuickGen) {
        QuickGenSheet(
            p = p,
            onDismiss = { showQuickGen = false },
            onUse = { generated ->
                password = generated
                showQuickGen = false
                vm.showToast(t("已填入生成的随机密码"))
            }
        )
    }
}

@Composable
fun QuickGenSheet(
    p: SvPalette,
    onDismiss: () -> Unit,
    onUse: (String) -> Unit
) {
    var pwd by remember { mutableStateOf(runCatching { RustCore.generatePassword(18, true, true, true, true, true) }.getOrDefault("")) }

    SvActionSheet(p = p, onDismiss = onDismiss) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(t("快速生成密码"), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = p.fg)
            Text(
                t("换一个"),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.brand,
                modifier = Modifier.clickable {
                    pwd = runCatching { RustCore.generatePassword(18, true, true, true, true, true) }.getOrDefault("")
                }
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(Color(0xFF0F172A))
                .border(1.dp, p.border, RoundedCornerShape(16.dp))
                .padding(16.dp)
        ) {
            Text(
                text = colorizePasswordAnnotated(pwd),
                fontFamily = FontFamily.Monospace,
                fontSize = 16.sp,
                lineHeight = 24.sp
            )
        }
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = p.brand,
            modifier = Modifier
                .fillMaxWidth()
                .height(46.dp)
                .clickable { onUse(pwd) }
        ) {
            Box(contentAlignment = Alignment.Center) {
                Text(t("使用此密码"), color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
