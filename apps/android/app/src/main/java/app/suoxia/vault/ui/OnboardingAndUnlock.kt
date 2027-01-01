package app.suoxia.vault.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Face
import androidx.compose.material.icons.filled.Fingerprint
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.outlined.CloudDownload
import androidx.compose.material.icons.outlined.UploadFile
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.fragment.app.FragmentActivity
import app.suoxia.vault.R
import app.suoxia.vault.i18n.t
import app.suoxia.vault.security.BiometricAndKeystoreManager
import app.suoxia.vault.state.VaultViewModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

@Composable
fun OnboardingScreen(
    p: SvPalette,
    vm: VaultViewModel,
    onOpenWebDavRestore: () -> Unit,
    onOpenImport: () -> Unit
) {
    var showCreate by remember { mutableStateOf(false) }
    var showRestore by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 24.dp),
        verticalArrangement = Arrangement.SpaceBetween,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        // Brand Hero
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.padding(top = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Box(modifier = Modifier.size(96.dp), contentAlignment = Alignment.Center) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape)
                        .background(SvIndigo.copy(alpha = 0.12f))
                )
                Box(
                    modifier = Modifier
                        .size(76.dp)
                        .clip(CircleShape)
                        .background(SvIndigo.copy(alpha = 0.16f))
                )
                Box(
                    modifier = Modifier
                        .size(56.dp)
                        .clip(CircleShape)
                        .background(Brush.linearGradient(listOf(SvIndigo, SvViolet))),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(painterResource(R.drawable.ic_brand_shield_lock), contentDescription = null, tint = Color.White, modifier = Modifier.size(28.dp))
                }
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(t("锁匣 · SecureVault"), fontSize = 20.sp, fontWeight = FontWeight.Bold, color = p.fg)
                Text(
                    t("本地加密密码管理器 · 手机与电脑安全同步"),
                    fontSize = 12.sp,
                    color = p.fg.copy(alpha = 0.6f),
                    textAlign = TextAlign.Center
                )
            }
        }

        // 3 Feature Cards
        Column(
            modifier = Modifier.fillMaxWidth().padding(vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            listOf(
                Triple(Icons.Filled.Lock, SvIndigo, t("本地离线加密") to t("不设官方服务器，主密码仅由你本人掌握")),
                Triple(Icons.Filled.Cloud, SvSky, t("自主多端同步") to t("连接个人网盘或 NAS，手机与电脑加密互通")),
                Triple(Icons.Filled.Fingerprint, SvEmerald, t("灵活应用锁") to t("支持面容、指纹与手势密码，按需自由开启"))
            ).forEach { (icon, tint, pair) ->
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = p.card,
                    border = BorderStroke(1.dp, p.border),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier.padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(CircleShape)
                                .background(tint.copy(alpha = 0.12f)),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
                        }
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(pair.first, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                            Text(pair.second, fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f), lineHeight = 16.sp)
                        }
                    }
                }
            }
        }

        // Bottom CTAs
        Column(
            modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            SvGradientButton(
                text = t("创建新保险箱"),
                onClick = { showCreate = true },
                radius = 999.dp
            )
            Surface(
                shape = CircleShape,
                color = p.card,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .clickable { showRestore = true }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(t("从备份恢复或导入"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                }
            }
        }
    }

    if (showCreate) {
        CreateVaultSheet(
            p = p,
            vm = vm,
            onDismiss = { showCreate = false }
        )
    }

    if (showRestore) {
        SvActionSheet(p = p, onDismiss = { showRestore = false }) {
            Text(
                t("选择恢复方式"),
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = p.fg,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth()
            )
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                showRestore = false
                                onOpenWebDavRestore()
                            }
                            .padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.weight(1f)
                        ) {
                            Box(
                                modifier = Modifier.size(36.dp).clip(CircleShape).background(SvIndigo.copy(alpha = 0.12f)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(Icons.Outlined.CloudDownload, null, tint = SvIndigo, modifier = Modifier.size(18.dp))
                            }
                            Column {
                                Text(t("从 WebDAV 云端恢复"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                                Text(t("从网盘或 NAS 恢复已同步的数据"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                            }
                        }
                        Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
                    }
                    SvHairlineDivider(p)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                showRestore = false
                                onOpenImport()
                            }
                            .padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.weight(1f)
                        ) {
                            Box(
                                modifier = Modifier.size(36.dp).clip(CircleShape).background(SvEmerald.copy(alpha = 0.12f)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(Icons.Outlined.UploadFile, null, tint = SvEmerald, modifier = Modifier.size(18.dp))
                            }
                            Column {
                                Text(t("导入本地备份文件"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                                Text(t("支持 JSON 备份 / KeePass (.kdbx) / CSV"), fontSize = 12.sp, color = p.fg.copy(alpha = 0.55f))
                            }
                        }
                        Text("›", fontSize = 18.sp, color = p.fg.copy(alpha = 0.4f))
                    }
                }
            }
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.fillMaxWidth().height(46.dp).clickable { showRestore = false }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(t("取消"), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = p.fg)
                }
            }
        }
    }
}

@Composable
fun CreateVaultSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    var pwd1 by remember { mutableStateOf("") }
    var pwd2 by remember { mutableStateOf("") }

    val (strLabel, strColor) = remember(pwd1) {
        if (pwd1.isEmpty()) {
            "" to Color.Transparent
        } else {
            var score = 0
            if (pwd1.length >= 8) score++
            if (pwd1.length >= 12) score++
            val kinds = listOf(
                pwd1.any { it.isLowerCase() },
                pwd1.any { it.isUpperCase() },
                pwd1.any { it.isDigit() },
                pwd1.any { !it.isLetterOrDigit() }
            ).count { it }
            if (kinds >= 2) score++
            if (kinds >= 3) score++
            when {
                pwd1.length < 8 || score <= 1 -> t("强度：偏弱") to SvRose
                score <= 2 -> t("强度：中等") to SvAmber
                else -> t("强度：高") to SvEmerald
            }
        }
    }

    val mismatch = pwd2.isNotEmpty() && pwd1 != pwd2
    val matched = pwd2.isNotEmpty() && pwd1 == pwd2

    SvPageSheet(
        p = p,
        title = t("创建新保险箱"),
        onDismiss = onDismiss,
        leftLabel = t("取消")
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Column(modifier = Modifier.padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(t("设置主密码"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = p.fg)
                Text(
                    t("用于本地加密你的全部凭证，建议包含字母、数字与符号。"),
                    fontSize = 12.sp,
                    color = p.fg.copy(alpha = 0.6f),
                    lineHeight = 18.sp
                )
            }

            val submitCreate: () -> Unit = {
                if (!vm.isBusy) {
                    if (pwd1.length < 8) {
                        vm.showToast(t("主密码至少 8 位"), true)
                    } else if (pwd1 != pwd2) {
                        vm.showToast(t("两次密码输入不一致"), true)
                    } else {
                        vm.createFreshVault(pwd1) { ok ->
                            if (ok) onDismiss()
                        }
                    }
                }
            }

            SvInputField(
                p = p,
                value = pwd1,
                onValueChange = { pwd1 = it },
                placeholder = t("输入高强度主密码"),
                label = t("主密码（至少 8 位）"),
                labelEnd = {
                    Text(
                        text = strLabel,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        color = strColor
                    )
                },
                isPassword = true,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next)
            )

            SvInputField(
                p = p,
                value = pwd2,
                onValueChange = { pwd2 = it },
                placeholder = t("再次输入以确认"),
                label = t("确认主密码"),
                labelEnd = {
                    val txt = when {
                        mismatch -> t("两次输入不一致")
                        matched -> t("✓ 一致")
                        else -> ""
                    }
                    val col = if (mismatch) SvRose else SvEmerald
                    Text(text = txt, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = col)
                },
                isPassword = true,
                borderColorOverride = if (mismatch) SvRose.copy(alpha = 0.7f) else null,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submitCreate() })
            )

            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.sub,
                border = BorderStroke(1.dp, p.border),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        "• ${t("主密码仅由你本人掌握，无法找回或重置，请妥善牢记或手写备份。")}",
                        fontSize = 11.sp,
                        color = p.fg.copy(alpha = 0.72f),
                        lineHeight = 17.sp
                    )
                    Text(
                        "• ${t("日常打开默认直接进入，如需每次验证身份，可在「首选项」中开启应用锁。")}",
                        fontSize = 11.sp,
                        color = p.fg.copy(alpha = 0.72f),
                        lineHeight = 17.sp
                    )
                }
            }

            Surface(
                shape = RoundedCornerShape(16.dp),
                color = p.brand,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .clickable(enabled = !vm.isBusy) { submitCreate() }
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Text(
                        if (vm.isBusy) t("处理中...") else t("创建并进入"),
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
fun UnlockScreen(
    p: SvPalette,
    activity: FragmentActivity,
    vm: VaultViewModel
) {
    var pwd by remember { mutableStateOf("") }
    var pwdError by remember { mutableStateOf("") }
    var bioError by remember { mutableStateOf("") }
    var bioAuthenticating by remember { mutableStateOf(false) }
    var gestureFails by remember { mutableIntStateOf(0) }
    val shakeOffset = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    val hasBiometric = vm.bioFaceOn || vm.bioFingerOn
    val isBothBiometric = vm.bioFaceOn && vm.bioFingerOn
    val hasGesture = vm.gestureOn && vm.gesturePattern.length >= 4 && !vm.isGestureLockedOut
    var unlockMode by remember(hasBiometric, hasGesture) {
        mutableStateOf(
            when {
                hasBiometric -> "biometric"
                hasGesture -> "gesture"
                else -> "password"
            }
        )
    }

    val bioPrimaryLabel = t("轻触使用生物识别解锁")
    val bioSubLabel = t("使用设备已录入的生物特征快速验证")
    val bioShortLabel = t("生物识别解锁")

    val pillBg = if (p.isDark) Color.White.copy(alpha = 0.08f) else Color(0xFF0F172A).copy(alpha = 0.045f)
    val softBtnBg = if (p.isDark) Color.White.copy(alpha = 0.07f) else Color(0xFF0F172A).copy(alpha = 0.065f)
    val softBtnFg = if (p.isDark) Color(0xFFF8FAFC).copy(alpha = 0.34f) else Color(0xFF0F172A).copy(alpha = 0.36f)
    val dangerColor = if (p.isDark) Color(0xFFFB7185) else Color(0xFFE11D48)
    val dangerSoft = dangerColor.copy(alpha = if (p.isDark) 0.16f else 0.10f)
    val cardBorder = if (p.isDark) Color.White.copy(alpha = 0.10f) else Color(0xFF0F172A).copy(alpha = 0.06f)

    val pulseTransition = rememberInfiniteTransition(label = "unlockPulse")
    val pulseScale by pulseTransition.animateFloat(
        initialValue = 0.95f,
        targetValue = 1.08f,
        animationSpec = infiniteRepeatable(tween(1800), RepeatMode.Reverse),
        label = "pulseScale"
    )
    val pulseAlpha by pulseTransition.animateFloat(
        initialValue = 0.92f,
        targetValue = 0.36f,
        animationSpec = infiniteRepeatable(tween(1800), RepeatMode.Reverse),
        label = "pulseAlpha"
    )
    val scanY by pulseTransition.animateFloat(
        initialValue = -3f,
        targetValue = 3f,
        animationSpec = infiniteRepeatable(tween(1500), RepeatMode.Reverse),
        label = "scanY"
    )
    val scanAlpha by pulseTransition.animateFloat(
        initialValue = 0.72f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(1500), RepeatMode.Reverse),
        label = "scanAlpha"
    )

    val triggerShake: () -> Unit = {
        scope.launch {
            listOf(-18f, 18f, -12f, 12f, -5f, 0f).forEach { target ->
                shakeOffset.animateTo(target, animationSpec = tween(48))
            }
        }
    }

    val triggerBiometric: (Boolean) -> Unit = { _ ->
        if (!bioAuthenticating) {
            val useBioCrypto = vm.hasBioBoundKey()
            val crypto = if (useBioCrypto) vm.prepareBiometricUnlockCrypto() else null
            if (useBioCrypto && crypto == null) {
                unlockMode = "password"
                vm.showToast(t("生物识别密钥已变更，请使用主密码重新解锁"), true)
            } else {
                bioAuthenticating = true
                bioError = ""
                BiometricAndKeystoreManager.authenticateWithCrypto(
                    activity = activity,
                    cryptoObject = crypto,
                    negativeButtonText = if (hasGesture) t("使用手势密码") else t("使用主密码"),
                    onSuccess = { authResult ->
                        bioAuthenticating = false
                        if (!vm.unlockWithBiometricSuccess(authResult.cryptoObject)) {
                            unlockMode = "password"
                        }
                    },
                    onCancelled = {
                        bioAuthenticating = false
                    },
                    onNegativeFallback = {
                        bioAuthenticating = false
                        bioError = ""
                        unlockMode = if (hasGesture) "gesture" else "password"
                    },
                    onError = { _ ->
                        bioAuthenticating = false
                        if (hasGesture) {
                            unlockMode = "gesture"
                            vm.showToast(t("生物识别未通过，已切换手势密码"), true)
                        } else {
                            unlockMode = "password"
                            vm.showToast(t("生物识别暂不可用，请使用主密码解锁"), true)
                        }
                    }
                )
            }
        }
    }

    LaunchedEffect(Unit) {
        val shouldAutoBio = !vm.suppressNextAutoBio
        vm.suppressNextAutoBio = false
        if (hasBiometric && shouldAutoBio) {
            delay(220)
            triggerBiometric(true)
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        // Seamless top atmospheric radial glow behind status bar & hero
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(380.dp)
                .background(
                    Brush.radialGradient(
                        colors = if (p.isDark) {
                            listOf(
                                SvIndigo.copy(alpha = 0.18f),
                                SvViolet.copy(alpha = 0.07f),
                                Color.Transparent
                            )
                        } else {
                            listOf(
                                SvIndigo.copy(alpha = 0.10f),
                                Color(0xFF7C3AED).copy(alpha = 0.04f),
                                Color.Transparent
                            )
                        },
                        radius = 780f
                    )
                )
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 22.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.weight(0.42f))

            // Brand Hero (breathing concentric rings matching onboarding)
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.padding(top = 24.dp, bottom = 26.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(modifier = Modifier.size(96.dp), contentAlignment = Alignment.Center) {
                    Box(
                        modifier = Modifier
                            .size(92.dp)
                            .scale(pulseScale)
                            .alpha(pulseAlpha)
                            .clip(CircleShape)
                            .background(SvIndigo.copy(alpha = 0.12f))
                    )
                    Box(
                        modifier = Modifier
                            .size(70.dp)
                            .clip(CircleShape)
                            .background(SvIndigo.copy(alpha = 0.16f))
                    )
                    Box(
                        modifier = Modifier
                            .size(54.dp)
                            .shadow(14.dp, CircleShape, ambientColor = SvIndigo, spotColor = SvIndigo)
                            .clip(CircleShape)
                            .background(Brush.linearGradient(listOf(SvIndigo, SvViolet))),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(painterResource(R.drawable.ic_brand_shield_lock), contentDescription = null, tint = Color.White, modifier = Modifier.size(27.dp))
                    }
                }
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(t("锁匣 · SecureVault"), fontSize = 21.sp, fontWeight = FontWeight.Bold, color = p.fg)
                    Text(
                        t("保险库已锁定，验证身份以继续"),
                        fontSize = 13.sp,
                        color = p.fg.copy(alpha = 0.56f),
                        textAlign = TextAlign.Center
                    )
                }
            }

            // Minimalist Floating Vault Card
            Surface(
                shape = RoundedCornerShape(24.dp),
                color = p.card,
                border = BorderStroke(1.dp, cardBorder),
                shadowElevation = if (p.isDark) 10.dp else 8.dp,
                modifier = Modifier.fillMaxWidth()
            ) {
                AnimatedContent(
                    targetState = unlockMode,
                    transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(150)) },
                    label = "unlockCardMode"
                ) { activeMode ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(20.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        when {
                            activeMode == "biometric" && hasBiometric -> {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(16.dp))
                                        .clickable { triggerBiometric(false) }
                                        .padding(vertical = 14.dp, horizontal = 8.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(14.dp)
                                ) {
                                    Box(modifier = Modifier.size(90.dp), contentAlignment = Alignment.Center) {
                                        Box(
                                            modifier = Modifier
                                                .size(90.dp)
                                                .clip(CircleShape)
                                                .background(SvIndigo.copy(alpha = if (p.isDark) 0.10f else 0.06f))
                                        )
                                        Box(
                                            modifier = Modifier
                                                .size(74.dp)
                                                .clip(CircleShape)
                                                .background(p.brand.copy(alpha = 0.14f)),
                                            contentAlignment = Alignment.Center
                                        ) {
                                            Icon(
                                                imageVector = if (vm.bioFaceOn && !vm.bioFingerOn) Icons.Filled.Face else Icons.Filled.Fingerprint,
                                                contentDescription = null,
                                                tint = p.brand,
                                                modifier = Modifier
                                                    .size(34.dp)
                                                    .then(
                                                        if (vm.bioFaceOn && !vm.bioFingerOn) {
                                                            Modifier
                                                                .offset { IntOffset(0, scanY.roundToInt()) }
                                                                .alpha(scanAlpha)
                                                        } else {
                                                            Modifier
                                                        }
                                                    )
                                            )
                                        }
                                    }
                                    Column(
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Text(
                                            if (bioAuthenticating) t("正在验证...") else bioPrimaryLabel,
                                            fontSize = 15.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            color = p.brand
                                        )
                                        Text(bioSubLabel, fontSize = 12.sp, color = p.fg.copy(alpha = 0.5f), textAlign = TextAlign.Center)
                                    }
                                    if (bioError.isNotEmpty()) {
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(999.dp))
                                                .background(dangerSoft)
                                                .padding(horizontal = 12.dp, vertical = 5.dp)
                                        ) {
                                            Text(
                                                text = bioError,
                                                fontSize = 11.5.sp,
                                                fontWeight = FontWeight.Medium,
                                                color = dangerColor,
                                                textAlign = TextAlign.Center
                                            )
                                        }
                                    }
                                }

                                Row(
                                    modifier = Modifier.padding(top = 16.dp),
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    if (hasGesture) {
                                        UnlockSwitchPill(t("手势密码"), pillBg, p.fg.copy(alpha = 0.72f)) {
                                            bioError = ""
                                            unlockMode = "gesture"
                                        }
                                    }
                                    UnlockSwitchPill(t("主密码"), pillBg, p.fg.copy(alpha = 0.72f)) {
                                        bioError = ""
                                        unlockMode = "password"
                                    }
                                }
                            }

                            activeMode == "gesture" && hasGesture -> {
                                GesturePad(
                                    accentColor = p.brand,
                                    onPatternComplete = { pat ->
                                        vm.unlockWithGestureAsync(pat) { res ->
                                            when (res) {
                                                VaultViewModel.GestureUnlockResult.UNLOCKED -> Unit
                                                VaultViewModel.GestureUnlockResult.KEY_UNAVAILABLE,
                                                VaultViewModel.GestureUnlockResult.LOCKED_OUT -> {
                                                    unlockMode = "password"
                                                }
                                                VaultViewModel.GestureUnlockResult.WRONG_PATTERN -> {
                                                    if (vm.recordGestureFailure()) {
                                                        unlockMode = "password"
                                                        vm.showToast(t("手势连续错误过多，请使用主密码解锁"), true)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                )
                                Row(
                                    modifier = Modifier.padding(top = 16.dp),
                                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    if (hasBiometric) {
                                        UnlockSwitchPill(bioShortLabel, pillBg, p.fg.copy(alpha = 0.72f)) {
                                            unlockMode = "biometric"
                                            triggerBiometric(false)
                                        }
                                    }
                                    UnlockSwitchPill(t("主密码"), pillBg, p.fg.copy(alpha = 0.72f)) {
                                        unlockMode = "password"
                                    }
                                }
                            }

                            else -> {
                                val submitMasterPassword: () -> Unit = {
                                    if (!vm.isBusy && pwd.isNotEmpty()) {
                                        pwdError = ""
                                        vm.unlockWithPassword(pwd) { ok ->
                                            if (ok) {
                                                pwd = ""
                                            } else {
                                                pwdError = t("主密码不正确，请重试")
                                                triggerShake()
                                            }
                                        }
                                    }
                                }
                                Column(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalArrangement = Arrangement.spacedBy(12.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .offset { IntOffset(shakeOffset.value.roundToInt(), 0) }
                                    ) {
                                        SvInputField(
                                            p = p,
                                            value = pwd,
                                            onValueChange = {
                                                pwd = it
                                                if (pwdError.isNotEmpty()) pwdError = ""
                                            },
                                            placeholder = t("输入主密码"),
                                            isPassword = true,
                                            height = 50.dp,
                                            containerColor = p.sub,
                                            borderColorOverride = when {
                                                pwdError.isNotEmpty() -> dangerColor
                                                pwd.isNotEmpty() -> p.brand
                                                else -> null
                                            },
                                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
                                            keyboardActions = KeyboardActions(onGo = { submitMasterPassword() })
                                        )
                                    }

                                    if (pwdError.isNotEmpty()) {
                                        Text(
                                            text = pwdError,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Medium,
                                            color = dangerColor,
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .padding(start = 4.dp)
                                        )
                                    }

                                    val canUnlock = !vm.isBusy && pwd.isNotEmpty()
                                    val showActiveBg = pwd.isNotEmpty()
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(50.dp)
                                            .clip(RoundedCornerShape(14.dp))
                                            .then(
                                                if (showActiveBg) {
                                                    Modifier.background(Brush.linearGradient(listOf(SvIndigo, Color(0xFF7C3AED))))
                                                } else {
                                                    Modifier.background(softBtnBg)
                                                }
                                            )
                                            .clickable(enabled = canUnlock) {
                                                submitMasterPassword()
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            if (vm.isBusy) {
                                                CircularProgressIndicator(
                                                    modifier = Modifier.size(16.dp),
                                                    strokeWidth = 2.dp,
                                                    color = Color.White
                                                )
                                            }
                                            Text(
                                                if (vm.isBusy) t("解锁中...") else t("解锁"),
                                                color = if (showActiveBg) Color.White else softBtnFg,
                                                fontSize = 15.sp,
                                                fontWeight = FontWeight.SemiBold
                                            )
                                        }
                                    }

                                    if (hasBiometric || hasGesture) {
                                        Row(
                                            modifier = Modifier.padding(top = 6.dp),
                                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            if (hasBiometric) {
                                                UnlockSwitchPill(bioShortLabel, pillBg, p.fg.copy(alpha = 0.72f)) {
                                                    unlockMode = "biometric"
                                                    triggerBiometric(false)
                                                }
                                            }
                                            if (hasGesture) {
                                                UnlockSwitchPill(t("手势密码"), pillBg, p.fg.copy(alpha = 0.72f)) {
                                                    unlockMode = "gesture"
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Spacer(Modifier.weight(0.58f))

            Row(
                modifier = Modifier
                    .padding(top = 24.dp, bottom = 20.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(pillBg)
                    .padding(horizontal = 12.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Outlined.VerifiedUser, contentDescription = null, tint = p.fg.copy(alpha = 0.45f), modifier = Modifier.size(13.dp))
                Text(t("本地数据已加密保护"), fontSize = 11.sp, color = p.fg.copy(alpha = 0.5f))
            }
        }
    }
}

@Composable
private fun UnlockSwitchPill(
    label: String,
    bg: Color,
    fg: Color,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(bg)
            .clickable(onClick = onClick)
            .padding(horizontal = 13.dp, vertical = 7.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = fg)
    }
}

@Composable
fun GestureSetupSheet(
    p: SvPalette,
    vm: VaultViewModel,
    onDismiss: () -> Unit
) {
    val isEdit = remember { vm.gestureOn && vm.gesturePattern.length >= 4 }
    var verifiedOld by remember { mutableStateOf(!isEdit) }
    var useMasterPwd by remember { mutableStateOf(false) }
    var pwdInput by remember { mutableStateOf("") }
    var firstPattern by remember { mutableStateOf<String?>(null) }
    var mismatchHint by remember { mutableStateOf(false) }

    val tipText = when {
        !verifiedOld -> t("请绘制原手势密码")
        firstPattern != null -> t("请再绘制一次以确认")
        mismatchHint -> t("两次图案不一致，请重新绘制")
        isEdit -> t("绘制新解锁图案（至少 4 个点）")
        else -> t("绘制解锁图案")
    }

    SvPageSheet(
        p = p,
        title = if (isEdit) t("修改手势密码") else t("设置手势密码"),
        onDismiss = onDismiss,
        leftLabel = t("取消"),
        disableDragDismiss = true
    ) {
        BackHandler(enabled = !verifiedOld && useMasterPwd) {
            useMasterPwd = false
            pwdInput = ""
        }
        if (!verifiedOld && useMasterPwd) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Text(t("验证主密码以修改手势密码"), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = p.fg)
                val submitMasterPwd: () -> Unit = {
                    if (!vm.isBusy) {
                        if (pwdInput.isEmpty()) {
                            vm.showToast(t("请输入当前主密码"), true)
                        } else {
                            vm.verifyMasterPassword(pwdInput) { ok ->
                                if (ok) {
                                    pwdInput = ""
                                    useMasterPwd = false
                                    verifiedOld = true
                                } else {
                                    vm.showToast(t("主密码不正确"), true)
                                }
                            }
                        }
                    }
                }
                SvInputField(
                    p = p,
                    value = pwdInput,
                    onValueChange = { pwdInput = it },
                    placeholder = t("输入当前主密码"),
                    isPassword = true,
                    height = 44.dp,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = { submitMasterPwd() })
                )
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = p.brand,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(44.dp)
                        .clickable(enabled = !vm.isBusy) { submitMasterPwd() }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(
                            if (vm.isBusy) t("处理中...") else t("验证"),
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White
                        )
                    }
                }
                Text(
                    t("返回绘制原手势"),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = p.brand,
                    modifier = Modifier
                        .clickable {
                            useMasterPwd = false
                            pwdInput = ""
                        }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                )
            }
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(20.dp)
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(tipText, fontSize = 16.sp, fontWeight = FontWeight.Bold, color = p.fg)
                    if (verifiedOld) {
                        Text(
                            t("至少连接 4 个圆点，连续画错 5 次将切回主密码"),
                            fontSize = 12.sp,
                            color = p.fg.copy(alpha = 0.55f),
                            textAlign = TextAlign.Center
                        )
                    }
                }
                GesturePad(
                    accentColor = p.brand,
                    onPatternComplete = { pat ->
                        if (!verifiedOld) {
                            if (vm.isGestureLockedOut) {
                                vm.showToast(t("手势错误次数过多，请先用主密码解锁"), true)
                                onDismiss()
                                return@GesturePad
                            }
                            vm.verifyGesturePatternAsync(pat) { matched ->
                                if (matched) {
                                    vm.resetGestureFailCount()
                                    verifiedOld = true
                                } else {
                                    val lockedOut = vm.recordGestureFailure()
                                    if (lockedOut) {
                                        vm.showToast(t("手势错误次数过多，请使用主密码验证"), true)
                                        onDismiss()
                                    } else {
                                        vm.showToast(t("原手势密码不正确，请重试"), true)
                                    }
                                }
                            }
                            return@GesturePad
                        }
                        if (pat.length < 4) {
                            vm.showToast(t("至少连接 4 个点"), true)
                            return@GesturePad
                        }
                        val first = firstPattern
                        if (first == null) {
                            if (isEdit) {
                                vm.verifyGesturePatternAsync(pat) { sameAsOld ->
                                    if (sameAsOld) {
                                        vm.showToast(t("新图案不能与原手势密码相同"), true)
                                    } else {
                                        mismatchHint = false
                                        firstPattern = pat
                                    }
                                }
                                return@GesturePad
                            }
                            mismatchHint = false
                            firstPattern = pat
                        } else if (pat != first) {
                        firstPattern = null
                        mismatchHint = true
                        vm.showToast(t("两次绘制不一致"), true)
                    } else {
                        vm.setGesturePattern(pat)
                        vm.gestureOn = true
                        vm.saveMeta()
                        vm.showToast(if (isEdit) t("手势密码已更新") else t("手势密码已设置"))
                        onDismiss()
                    }
                })
                if (!verifiedOld) {
                    Text(
                        t("忘记手势密码？使用主密码验证"),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = p.brand,
                        modifier = Modifier
                            .clickable { useMasterPwd = true }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                }
            }
        }
    }
}
