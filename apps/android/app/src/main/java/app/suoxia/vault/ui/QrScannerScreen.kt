package app.suoxia.vault.ui

import android.util.Size
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FlashOff
import androidx.compose.material.icons.filled.FlashOn
import androidx.compose.material.icons.outlined.PhotoLibrary
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.suoxia.vault.i18n.t
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.common.InputImage
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

@androidx.annotation.OptIn(androidx.camera.core.ExperimentalGetImage::class)
@Composable
fun QrScannerScreen(
    onScanned: (String) -> Unit,
    onClose: () -> Unit,
    onToast: (String) -> Unit = {},
    onPickImageStart: () -> Unit = {},
    onError: (String) -> Unit = { onClose() }
) {
    BackHandler { onClose() }

    val ctx = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val executor = remember { Executors.newSingleThreadExecutor() }
    val scanner = remember { BarcodeScanning.getClient() }
    val handled = remember { AtomicBoolean(false) }
    val disposed = remember { AtomicBoolean(false) }
    val cameraProviderRef = remember { mutableStateOf<ProcessCameraProvider?>(null) }
    val cameraRef = remember { mutableStateOf<Camera?>(null) }
    var torchOn by remember { mutableStateOf(false) }
    var hasFlash by remember { mutableStateOf(false) }

    val pickImageLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetContent()
    ) { uri ->
        if (uri != null && !disposed.get()) {
            executor.execute {
                if (disposed.get()) return@execute
                runCatching { InputImage.fromFilePath(ctx, uri) }
                    .onSuccess { img ->
                        if (disposed.get()) return@onSuccess
                        scanner.process(img)
                            .addOnSuccessListener { codes ->
                                val hit = codes.firstOrNull()?.rawValue
                                if (disposed.get() || handled.get()) return@addOnSuccessListener
                                if (!hit.isNullOrBlank() && handled.compareAndSet(false, true)) {
                                    onScanned(hit)
                                } else if (hit.isNullOrBlank()) {
                                    onToast(t("未在图片中识别到有效二维码"))
                                }
                            }
                            .addOnFailureListener {
                                onToast(t("未在图片中识别到有效二维码"))
                            }
                    }
                    .onFailure {
                        onToast(t("无法读取所选图片"))
                    }
            }
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            disposed.set(true)
            runCatching { cameraRef.value?.cameraControl?.enableTorch(false) }
            runCatching { cameraProviderRef.value?.unbindAll() }
            cameraRef.value = null
            cameraProviderRef.value = null
            runCatching {
                executor.execute { runCatching { scanner.close() } }
            }.onFailure {
                runCatching { scanner.close() }
            }
            executor.shutdown()
        }
    }

    Box(modifier = Modifier.fillMaxSize().background(Color.Black)) {
        AndroidView(
            factory = { factoryCtx ->
                val previewView = PreviewView(factoryCtx)
                val future = ProcessCameraProvider.getInstance(factoryCtx)
                future.addListener({
                    if (disposed.get()) return@addListener
                    try {
                        val provider = future.get()
                        cameraProviderRef.value = provider
                        val preview = Preview.Builder().build().apply {
                            setSurfaceProvider(previewView.surfaceProvider)
                        }
                        @Suppress("DEPRECATION")
                        val analysis = ImageAnalysis.Builder()
                            .setTargetResolution(Size(1280, 720))
                            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                            .build()
                        analysis.setAnalyzer(executor) { proxy ->
                            val mediaImage = proxy.image
                            if (mediaImage != null && !handled.get() && !disposed.get()) {
                                try {
                                    val img = InputImage.fromMediaImage(mediaImage, proxy.imageInfo.rotationDegrees)
                                    scanner.process(img)
                                        .addOnSuccessListener { codes ->
                                            val hit = codes.firstOrNull()?.rawValue
                                            if (!hit.isNullOrBlank() && !disposed.get() && handled.compareAndSet(false, true)) {
                                                onScanned(hit)
                                            }
                                        }
                                        .addOnCompleteListener { proxy.close() }
                                } catch (_: Exception) {
                                    proxy.close()
                                }
                            } else {
                                proxy.close()
                            }
                        }
                        provider.unbindAll()
                        val bound = try {
                            provider.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                        } catch (_: Exception) {
                            provider.unbindAll()
                            provider.bindToLifecycle(lifecycleOwner, CameraSelector.DEFAULT_FRONT_CAMERA, preview, analysis)
                        }
                        cameraRef.value = bound
                        hasFlash = bound.cameraInfo.hasFlashUnit()
                    } catch (_: Exception) {
                        if (!disposed.get()) {
                            onError(t("无法启动相机，请检查相机权限或设备状态"))
                        }
                    }
                }, ContextCompat.getMainExecutor(factoryCtx))
                previewView
            },
            modifier = Modifier.fillMaxSize()
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .statusBarsPadding()
                .padding(horizontal = 16.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            TextButton(onClick = onClose) { Text(t("取消"), color = Color.White, fontSize = 14.sp) }
            Text(t("扫描两步验证二维码"), color = Color.White, fontSize = 15.sp)
            Spacer(Modifier.width(48.dp))
        }

        Box(
            modifier = Modifier
                .size(220.dp)
                .align(Alignment.Center)
                .border(2.dp, Color(0xFF34D399), RoundedCornerShape(24.dp))
        )

        Row(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = 40.dp),
            horizontalArrangement = Arrangement.spacedBy(48.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (hasFlash) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.clickable {
                        val next = !torchOn
                        torchOn = next
                        runCatching { cameraRef.value?.cameraControl?.enableTorch(next) }
                    }
                ) {
                    Box(
                        modifier = Modifier
                            .size(50.dp)
                            .clip(CircleShape)
                            .background(if (torchOn) Color.White else Color(0x55FFFFFF)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = if (torchOn) Icons.Filled.FlashOn else Icons.Filled.FlashOff,
                            contentDescription = t("手电筒"),
                            tint = if (torchOn) Color.Black else Color.White,
                            modifier = Modifier.size(24.dp)
                        )
                    }
                    Text(t("手电筒"), color = Color.White, fontSize = 12.sp)
                }
            }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.clickable {
                    onPickImageStart()
                    pickImageLauncher.launch("image/*")
                }
            ) {
                Box(
                    modifier = Modifier
                        .size(50.dp)
                        .clip(CircleShape)
                        .background(Color(0x55FFFFFF)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Outlined.PhotoLibrary,
                        contentDescription = t("相册"),
                        tint = Color.White,
                        modifier = Modifier.size(24.dp)
                    )
                }
                Text(t("相册"), color = Color.White, fontSize = 12.sp)
            }
        }
    }
}
