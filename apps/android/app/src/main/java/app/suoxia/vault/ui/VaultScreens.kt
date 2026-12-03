package app.suoxia.vault.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.suoxia.vault.i18n.t
import app.suoxia.vault.i18n.tf
import app.suoxia.vault.model.*
import app.suoxia.vault.security.BiometricAndKeystoreManager
import app.suoxia.vault.state.VaultViewModel

@Composable
fun VaultTabScreen(
    p: SvPalette,
    vm: VaultViewModel,
    onNewCredential: () -> Unit,
    onSelectItem: (VaultItem) -> Unit,
    onOpenFolders: () -> Unit,
    onOpenTrash: () -> Unit
) {
    val ctx = LocalContext.current

    val activeItems = remember(vm.items) { vm.items.filter { it.deletedAt == null } }
    val trashedCount = remember(vm.items) { vm.items.count { it.deletedAt != null } }

    val filtered = remember(activeItems, vm.activeFolder, vm.activeCat, vm.searchQuery) {
        val q = vm.searchQuery.trim().lowercase()
        activeItems.filter { item ->
            val folderOk = when (vm.activeFolder) {
                ALL_FOLDERS -> true
                DEFAULT_FOLDER -> isDefaultFolder(item.folder)
                else -> normalizeFolderName(item.folder) == vm.activeFolder
            }
            val catOk = when (vm.activeCat) {
                "all" -> true
                "fav" -> item.isFavorite
                else -> item.type.key == vm.activeCat
            }
            val qOk = q.isEmpty() ||
                item.title.lowercase().contains(q) ||
                item.username.lowercase().contains(q) ||
                item.url.lowercase().contains(q) ||
                item.notes.lowercase().contains(q) ||
                item.cardName.lowercase().contains(q) ||
                item.cardNumber.lowercase().contains(q) ||
                item.identityName.lowercase().contains(q) ||
                item.identityEmail.lowercase().contains(q) ||
                item.identityPhone.lowercase().contains(q) ||
                item.identityAddress.lowercase().contains(q) ||
                item.customFields.entries.any { (k, v) -> k.lowercase().contains(q) || v.lowercase().contains(q) }
            folderOk && catOk && qOk
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        Column(modifier = Modifier.fillMaxSize()) {
            // Top App Bar
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(t("保险箱"), fontSize = 21.sp, fontWeight = FontWeight.Bold, color = p.fg)
                        if (vm.activeFolder == ALL_FOLDERS) {
                            Text(
                                tf("共 %d 条凭证", activeItems.size),
                                fontSize = 12.sp,
                                color = p.fg.copy(alpha = 0.55f)
                            )
                        } else {
                            Row(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(p.brandSoft)
                                    .clickable { vm.activeFolder = ALL_FOLDERS }
                                    .padding(horizontal = 8.dp, vertical = 3.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text(
                                    text = if (vm.activeFolder == DEFAULT_FOLDER) t("默认") else vm.activeFolder,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = p.brand,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.widthIn(max = 160.dp)
                                )
                                Text("✕", fontSize = 10.sp, color = p.brand)
                            }
                        }
                    }

                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Surface(
                            shape = CircleShape,
                            color = p.card,
                            border = BorderStroke(0.8.dp, p.border),
                            modifier = Modifier.size(32.dp).clickable { onOpenFolders() }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(Icons.Outlined.Folder, contentDescription = t("文件夹管理"), tint = p.fg.copy(alpha = 0.85f), modifier = Modifier.size(16.dp))
                            }
                        }
                        Box {
                            Surface(
                                shape = CircleShape,
                                color = p.card,
                                border = BorderStroke(0.8.dp, p.border),
                                modifier = Modifier.size(32.dp).clickable { onOpenTrash() }
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(Icons.Outlined.Delete, contentDescription = t("回收站"), tint = p.fg.copy(alpha = 0.85f), modifier = Modifier.size(16.dp))
                                }
                            }
                            if (trashedCount > 0) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .offset(x = 3.dp, y = (-3).dp)
                                        .defaultMinSize(minWidth = 15.dp)
                                        .height(15.dp)
                                        .clip(CircleShape)
                                        .background(SvRose)
                                        .padding(horizontal = 4.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(trashedCount.toString(), color = Color.White, fontSize = 9.5.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                        Box(
                            modifier = Modifier
                                .size(32.dp)
                                .clip(CircleShape)
                                .background(p.brandSoft)
                                .clickable { onNewCredential() },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Filled.Add, contentDescription = t("新建凭证"), tint = p.brand, modifier = Modifier.size(17.dp))
                        }
                    }
                }

                // Search Bar
                SvSearchBar(
                    p = p,
                    value = vm.searchQuery,
                    onValueChange = { vm.searchQuery = it },
                    placeholder = t("搜索标题、账号或网址")
                )

                // Category Pills
                val cats = listOf(
                    "all" to t("全部"),
                    "fav" to t("收藏"),
                    "login" to t("登录"),
                    "card" to t("卡券"),
                    "note" to t("备忘"),
                    "identity" to t("密保")
                )
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    cats.forEach { (id, label) ->
                        val on = vm.activeCat == id
                        Surface(
                            shape = RoundedCornerShape(14.dp),
                            color = if (on) p.brand else p.card,
                            border = BorderStroke(1.dp, if (on) p.brand else p.border),
                            modifier = Modifier.clickable { vm.activeCat = id }
                        ) {
                            Text(
                                text = label,
                                fontSize = 12.sp,
                                fontWeight = if (on) FontWeight.Medium else FontWeight.Normal,
                                color = if (on) Color.White else p.fg,
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp)
                            )
                        }
                    }
                }
            }

            // List or Empty State
            val navBarBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
            if (filtered.isEmpty()) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .padding(horizontal = 24.dp)
                        .padding(bottom = if (vm.navStyle == "floating") 88.dp + navBarBottom else 0.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically)
                ) {
                    Text(
                        if (activeItems.isEmpty()) t("暂无凭证") else t("未找到匹配的凭证"),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        color = p.fg.copy(alpha = 0.55f)
                    )
                    if (activeItems.isEmpty()) {
                        Text(
                            t("点击右上角 + 添加第一条凭证"),
                            fontSize = 12.sp,
                            color = p.fg.copy(alpha = 0.45f),
                            textAlign = TextAlign.Center
                        )
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxWidth().weight(1f),
                    contentPadding = PaddingValues(
                        start = 16.dp,
                        end = 16.dp,
                        top = 4.dp,
                        bottom = if (vm.navStyle == "floating") 88.dp + navBarBottom else 16.dp
                    ),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    items(filtered, key = { it.id }) { item ->
                        val subText = item.username
                            .ifEmpty { item.cardNumber }
                            .ifEmpty { item.identityName }
                            .ifEmpty { if (isDefaultFolder(item.folder)) t("默认") else item.folder }

                        val (quickCopyBtn, quickCopyVal, quickCopyToast) = when (item.type) {
                            ItemType.CARD -> when {
                                item.cardNumber.isNotEmpty() -> Triple(t("复制卡号"), item.cardNumber, t("已复制卡号"))
                                item.notes.isNotEmpty() -> Triple(t("复制备忘"), item.notes, t("已复制备忘"))
                                else -> Triple("", "", "")
                            }
                            ItemType.NOTE -> when {
                                item.notes.isNotEmpty() -> Triple(t("复制备忘"), item.notes, t("已复制备忘"))
                                else -> Triple("", "", "")
                            }
                            ItemType.IDENTITY -> when {
                                item.identityPhone.isNotEmpty() -> Triple(t("复制电话"), item.identityPhone, t("已复制电话"))
                                item.identityEmail.isNotEmpty() -> Triple(t("复制邮箱"), item.identityEmail, t("已复制邮箱"))
                                item.identityName.isNotEmpty() -> Triple(t("复制姓名"), item.identityName, t("已复制姓名"))
                                item.identityAddress.isNotEmpty() -> Triple(t("复制地址"), item.identityAddress, t("已复制地址"))
                                item.notes.isNotEmpty() -> Triple(t("复制备忘"), item.notes, t("已复制备忘"))
                                else -> Triple("", "", "")
                            }
                            ItemType.LOGIN -> when {
                                item.password.isNotEmpty() -> Triple(t("复制密码"), item.password, t("已复制密码"))
                                item.username.isNotEmpty() -> Triple(t("复制账号"), item.username, t("已复制账号"))
                                item.url.isNotEmpty() -> Triple(t("复制网址"), item.url, t("已复制网址"))
                                item.notes.isNotEmpty() -> Triple(t("复制备忘"), item.notes, t("已复制备忘"))
                                else -> Triple("", "", "")
                            }
                        }

                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = p.card,
                            border = BorderStroke(1.dp, p.border),
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { onSelectItem(item) }
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(38.dp)
                                        .clip(RoundedCornerShape(11.dp))
                                        .background(p.brandSoft),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = item.title.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "?",
                                        fontSize = 15.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = p.brand
                                    )
                                }

                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Text(
                                            item.title,
                                            fontSize = 14.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = p.fg,
                                            maxLines = 1,
                                            softWrap = false,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f, fill = false)
                                        )
                                        if (item.isFavorite) {
                                            Icon(Icons.Filled.Star, null, tint = Color(0xFFF59E0B), modifier = Modifier.size(13.5.dp))
                                        }
                                        if (item.otpSecret.isNotBlank()) {
                                            Box(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(4.dp))
                                                    .background(SvEmerald.copy(alpha = 0.12f))
                                                    .padding(horizontal = 5.dp, vertical = 1.dp)
                                            ) {
                                                Text("2FA", fontSize = 10.sp, fontWeight = FontWeight.Medium, color = SvEmerald, maxLines = 1)
                                            }
                                        }
                                        val expBadge = computeExpiryBadge(
                                            item.expiresAt,
                                            t("已过期"),
                                            t("今日到期")
                                        ) { d -> tf("剩 %d 天", d) }
                                        if (expBadge.show) {
                                            val badgeCol = if (expBadge.expired) SvRose else SvAmber
                                            Box(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(4.dp))
                                                    .background(badgeCol.copy(alpha = 0.13f))
                                                    .padding(horizontal = 5.dp, vertical = 1.dp)
                                            ) {
                                                Text(expBadge.label, fontSize = 10.sp, fontWeight = FontWeight.Medium, color = badgeCol, maxLines = 1)
                                            }
                                        }
                                    }
                                    Text(
                                        subText,
                                        fontSize = 12.sp,
                                        color = p.fg.copy(alpha = 0.55f),
                                        maxLines = 1,
                                        softWrap = false,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }

                                if (quickCopyVal.isNotEmpty()) {
                                    Box(
                                        modifier = Modifier
                                            .height(28.dp)
                                            .clip(RoundedCornerShape(14.dp))
                                            .background(p.brandSoft)
                                            .clickable {
                                                BiometricAndKeystoreManager.copySensitive(ctx, quickCopyBtn, quickCopyVal)
                                                vm.showToast(quickCopyToast)
                                            }
                                            .padding(horizontal = 10.dp),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(quickCopyBtn, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = p.brand, maxLines = 1, softWrap = false)
                                    }
                                } else {
                                    Text(
                                        "›",
                                        fontSize = 18.sp,
                                        color = p.fg.copy(alpha = 0.35f),
                                        modifier = Modifier.padding(end = 4.dp)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun FolderManagerSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    var newName by remember { mutableStateOf("") }
    var confirmDeleteFolder by remember { mutableStateOf<String?>(null) }

    val activeItems = remember(vm.items) { vm.items.filter { it.deletedAt == null } }
    val defaultCount = remember(activeItems) { activeItems.count { isDefaultFolder(it.folder) } }

    SvPageSheet(
        p = p,
        title = t("文件夹管理"),
        onDismiss = onDismiss,
        leftLabel = t("关闭"),
        rightAction = {
            Text(
                t("完成"),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = p.brand,
                modifier = Modifier.clickable { onDismiss() }
            )
        }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // New folder input + button
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(40.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(p.card)
                    .border(1.dp, p.border, RoundedCornerShape(12.dp))
                    .padding(start = 12.dp, end = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                    if (newName.isEmpty()) {
                        Text(t("输入新文件夹名称..."), fontSize = 12.sp, color = p.fg.copy(alpha = 0.45f))
                    }
                    BasicTextField(
                        value = newName,
                        onValueChange = { newName = it },
                        singleLine = true,
                        textStyle = TextStyle(fontSize = 12.sp, color = p.fg),
                        cursorBrush = SolidColor(p.brand),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                Box(
                    modifier = Modifier
                        .height(28.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(p.brand)
                        .clickable {
                            if (vm.addFolder(newName)) newName = ""
                        }
                        .padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(t("新建"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }

            // Folder list card
            SvGroupedCard(p = p) {
                // 全部凭证
                FolderRow(
                    p = p,
                    label = t("全部凭证"),
                    count = activeItems.size,
                    selected = vm.activeFolder == ALL_FOLDERS,
                    onClick = {
                        vm.activeFolder = ALL_FOLDERS
                        onDismiss()
                    }
                )
                SvHairlineDivider(p)
                // 默认
                FolderRow(
                    p = p,
                    label = t("默认"),
                    count = defaultCount,
                    selected = vm.activeFolder == DEFAULT_FOLDER,
                    onClick = {
                        vm.activeFolder = DEFAULT_FOLDER
                        onDismiss()
                    }
                )
                // Custom folders
                vm.folders.forEach { folder ->
                    SvHairlineDivider(p)
                    val cnt = activeItems.count { normalizeFolderName(it.folder) == folder }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .clickable {
                                    vm.activeFolder = folder
                                    onDismiss()
                                },
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                folder,
                                fontSize = 14.sp,
                                fontWeight = if (vm.activeFolder == folder) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (vm.activeFolder == folder) p.brand else p.fg,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f).padding(end = 8.dp)
                            )
                            Text(
                                "${tf("%d 条", cnt)}${if (vm.activeFolder == folder) " ✓" else ""}",
                                fontSize = 12.sp,
                                color = p.fg.copy(alpha = 0.6f)
                            )
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .background(SvRose.copy(alpha = 0.1f))
                                .clickable { confirmDeleteFolder = folder }
                                .padding(horizontal = 8.dp, vertical = 4.dp)
                        ) {
                            Text(t("删除"), fontSize = 12.sp, color = SvRose, fontWeight = FontWeight.Medium)
                        }
                    }
                }
            }
        }
    }

    confirmDeleteFolder?.let { folder ->
        val cnt = activeItems.count { normalizeFolderName(it.folder) == folder }
        SvConfirmDialog(
            p = p,
            title = tf("删除文件夹「%s」？", folder),
            message = if (cnt > 0) tf("该文件夹内的 %d 条凭证将自动移入「默认」文件夹，不会丢失数据。", cnt) else t("删除后该文件夹将被移除。"),
            confirmText = t("确认删除"),
            isDestructive = true,
            onDismiss = { confirmDeleteFolder = null },
            onConfirm = {
                vm.deleteFolder(folder)
                confirmDeleteFolder = null
            }
        )
    }
}

@Composable
private fun FolderRow(
    p: SvPalette,
    label: String,
    count: Int,
    selected: Boolean,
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
        Text(
            label,
            fontSize = 14.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) p.brand else p.fg
        )
        Text(
            "${tf("%d 条", count)}${if (selected) " ✓" else ""}",
            fontSize = 12.sp,
            color = p.fg.copy(alpha = 0.6f)
        )
    }
}

@Composable
fun TrashSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    val trashed = remember(vm.items) { vm.items.filter { it.deletedAt != null } }
    var showEmptyConfirm by remember { mutableStateOf(false) }
    var purgeTarget by remember { mutableStateOf<VaultItem?>(null) }

    SvPageSheet(
        p = p,
        title = tf("回收站 (%d)", trashed.size),
        onDismiss = onDismiss,
        leftLabel = t("关闭"),
        rightAction = if (trashed.isNotEmpty()) {
            {
                Text(
                    t("清空"),
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    color = SvRose,
                    modifier = Modifier.clickable { showEmptyConfirm = true }
                )
            }
        } else null
    ) {
        if (trashed.isEmpty()) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 56.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(p.sub),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(Icons.Outlined.Delete, contentDescription = null, tint = p.fg.copy(alpha = 0.4f), modifier = Modifier.size(22.dp))
                }
                Text(t("回收站为空"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg.copy(alpha = 0.65f))
                Text(
                    t("移入回收站的凭证将在 30 天后自动彻底清理"),
                    fontSize = 12.sp,
                    color = p.fg.copy(alpha = 0.45f),
                    textAlign = TextAlign.Center
                )
            }
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text(
                    t("移入回收站的凭证将在 30 天后自动彻底清理"),
                    fontSize = 12.sp,
                    color = p.fg.copy(alpha = 0.55f),
                    modifier = Modifier.padding(horizontal = 4.dp)
                )
                trashed.forEach { item ->
                    val trashSub = item.username
                        .ifEmpty { item.cardNumber }
                        .ifEmpty { item.identityName }
                        .ifEmpty { if (isDefaultFolder(item.folder)) t("默认") else item.folder }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = p.card,
                        border = BorderStroke(1.dp, p.border),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier.padding(14.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(
                                    item.title,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = p.fg,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    trashSub,
                                    fontSize = 12.sp,
                                    color = p.fg.copy(alpha = 0.55f),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(SvEmerald.copy(alpha = 0.14f))
                                        .clickable { vm.restoreFromTrash(item.id) }
                                        .padding(horizontal = 12.dp, vertical = 6.dp)
                                ) {
                                    Text(t("恢复"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = SvEmerald)
                                }
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(SvRose.copy(alpha = 0.14f))
                                        .clickable { purgeTarget = item }
                                        .padding(horizontal = 12.dp, vertical = 6.dp)
                                ) {
                                    Text(t("删除"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = SvRose)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (showEmptyConfirm) {
        SvConfirmDialog(
            p = p,
            title = t("清空回收站？"),
            message = t("回收站内所有凭证将被永久销毁且无法恢复。"),
            confirmText = t("确认清空"),
            isDestructive = true,
            onDismiss = { showEmptyConfirm = false },
            onConfirm = {
                vm.emptyTrash()
                showEmptyConfirm = false
            }
        )
    }

    purgeTarget?.let { item ->
        SvConfirmDialog(
            p = p,
            title = tf("彻底删除「%s」？", item.title),
            message = t("删除后将无法恢复，请确认不再需要此凭证。"),
            confirmText = t("彻底删除"),
            isDestructive = true,
            onDismiss = { purgeTarget = null },
            onConfirm = {
                vm.purgeItem(item.id)
                purgeTarget = null
            }
        )
    }
}
