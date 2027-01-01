package app.suoxia.vault.security

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import app.suoxia.vault.i18n.t
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.spec.MGF1ParameterSpec
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

object BiometricAndKeystoreManager {
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val WRAP_KEY_ALIAS = "suoxia_master_wrap_key_v1"
    private const val BIO_WRAP_KEY_ALIAS = "suoxia_master_bio_wrap_key_v1"
    private const val AES_GCM_TRANSFORMATION = "AES/GCM/NoPadding"
    private const val RSA_OAEP_TRANSFORMATION = "RSA/ECB/OAEPWithSHA-256AndMGF1Padding"
    private val OAEP_SPEC = OAEPParameterSpec(
        "SHA-256",
        "MGF1",
        MGF1ParameterSpec.SHA1,
        PSource.PSpecified.DEFAULT
    )

    fun hasStrongBiometric(context: Context): Boolean {
        val bm = BiometricManager.from(context)
        return bm.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun getOrCreateBioKeyPair(): KeyStore {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (ks.containsAlias(BIO_WRAP_KEY_ALIAS)) {
            return ks
        }
        val kpg = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, ANDROID_KEYSTORE)
        val builder = KeyGenParameterSpec.Builder(
            BIO_WRAP_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setKeySize(2048)
            .setDigests(KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA1)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }
        kpg.initialize(builder.build())
        kpg.generateKeyPair()
        ks.load(null)
        return ks
    }

    fun deleteBiometricWrapKey() {
        runCatching {
            val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            if (ks.containsAlias(BIO_WRAP_KEY_ALIAS)) {
                ks.deleteEntry(BIO_WRAP_KEY_ALIAS)
            }
        }
    }

    /** Public-key OAEP wrap does not require biometric auth; private-key unwrap does. */
    fun wrapKeyForBiometric(context: Context, masterKeyB64: String): String {
        if (masterKeyB64.isEmpty() || !hasStrongBiometric(context)) return ""
        return runCatching {
            val ks = getOrCreateBioKeyPair()
            val pubKey = ks.getCertificate(BIO_WRAP_KEY_ALIAS)?.publicKey ?: return@runCatching ""
            val cipher = Cipher.getInstance(RSA_OAEP_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, pubKey, OAEP_SPEC)
            val encrypted = cipher.doFinal(masterKeyB64.toByteArray(Charsets.UTF_8))
            Base64.encodeToString(encrypted, Base64.NO_WRAP)
        }.getOrDefault("")
    }

    /** Returns a hardware-locked Cipher for BiometricPrompt.CryptoObject, or null if invalidated/unavailable. */
    fun createBiometricDecryptCipher(context: Context): Cipher? {
        if (!hasStrongBiometric(context)) return null
        return try {
            val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
            if (!ks.containsAlias(BIO_WRAP_KEY_ALIAS)) return null
            val privKey = ks.getKey(BIO_WRAP_KEY_ALIAS, null) as? PrivateKey ?: return null
            val cipher = Cipher.getInstance(RSA_OAEP_TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, privKey, OAEP_SPEC)
            cipher
        } catch (_: KeyPermanentlyInvalidatedException) {
            deleteBiometricWrapKey()
            null
        } catch (_: Exception) {
            null
        }
    }

    fun unwrapKeyWithCipher(cipher: Cipher?, bioWrappedB64: String): String? {
        if (cipher == null || bioWrappedB64.isBlank()) return null
        return runCatching {
            val encrypted = Base64.decode(bioWrappedB64, Base64.NO_WRAP)
            val plainBytes = cipher.doFinal(encrypted)
            try {
                String(plainBytes, Charsets.UTF_8)
            } finally {
                plainBytes.fill(0)
            }
        }.getOrNull()
    }

    private fun getOrCreateWrapKey(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        if (ks.containsAlias(WRAP_KEY_ALIAS)) {
            val existing = ks.getKey(WRAP_KEY_ALIAS, null)
            if (existing is SecretKey) return existing
        }
        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            WRAP_KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGen.init(spec)
        return keyGen.generateKey()
    }

    fun wrapKey(context: Context, masterKeyB64: String): String {
        if (masterKeyB64.isEmpty()) return ""
        return runCatching {
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateWrapKey())
            val iv = cipher.iv
            val ciphertext = cipher.doFinal(masterKeyB64.toByteArray(Charsets.UTF_8))
            val combined = ByteArray(1 + iv.size + ciphertext.size)
            combined[0] = iv.size.toByte()
            System.arraycopy(iv, 0, combined, 1, iv.size)
            System.arraycopy(ciphertext, 0, combined, 1 + iv.size, ciphertext.size)
            Base64.encodeToString(combined, Base64.NO_WRAP)
        }.getOrDefault("")
    }

    fun unwrapKey(context: Context, wrappedB64: String): String? {
        if (wrappedB64.isBlank()) return null
        return runCatching {
            val combined = Base64.decode(wrappedB64, Base64.NO_WRAP)
            if (combined.size < 2) return null
            val ivLen = combined[0].toInt() and 0xFF
            if (ivLen <= 0 || combined.size <= 1 + ivLen) return null
            val iv = combined.copyOfRange(1, 1 + ivLen)
            val ciphertext = combined.copyOfRange(1 + ivLen, combined.size)
            val cipher = Cipher.getInstance(AES_GCM_TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateWrapKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(ciphertext), Charsets.UTF_8)
        }.getOrNull()
    }

    fun isHashedGesturePattern(stored: String): Boolean =
        stored.startsWith("gh1:") || stored.startsWith("gh2:")

    fun hashGesturePattern(rawPattern: String): String {
        if (rawPattern.isEmpty()) return ""
        val salt = ByteArray(16)
        SecureRandom().nextBytes(salt)
        val saltHex = salt.joinToString("") { "%02x".format(it) }
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("suoxia_gesture_v1:$saltHex:$rawPattern".toByteArray(Charsets.UTF_8))
        val hashHex = digest.joinToString("") { "%02x".format(it) }
        return "gh1:$saltHex:$hashHex"
    }

    fun verifyGesturePattern(input: String, stored: String): Boolean {
        if (input.isEmpty() || stored.isEmpty()) return false
        if (stored.startsWith("gh1:")) {
            val parts = stored.split(":")
            if (parts.size != 3 || parts[1].isEmpty() || parts[2].isEmpty()) return false
            val expected = MessageDigest.getInstance("SHA-256")
                .digest("suoxia_gesture_v1:${parts[1]}:$input".toByteArray(Charsets.UTF_8))
            val actualHex = expected.joinToString("") { "%02x".format(it) }
            return MessageDigest.isEqual(
                actualHex.toByteArray(Charsets.UTF_8),
                parts[2].toByteArray(Charsets.UTF_8)
            )
        }
        return MessageDigest.isEqual(
            input.toByteArray(Charsets.UTF_8),
            stored.toByteArray(Charsets.UTF_8)
        )
    }

    fun setPrivacyScreen(activity: Activity, enabled: Boolean) {
        if (enabled) {
            activity.window.setFlags(
                WindowManager.LayoutParams.FLAG_SECURE,
                WindowManager.LayoutParams.FLAG_SECURE
            )
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private val clipboardHandler = Handler(Looper.getMainLooper())
    private var pendingClipboardClear: Runnable? = null
    private var pendingClipListener: ClipboardManager.OnPrimaryClipChangedListener? = null
    private var pendingClipManager: ClipboardManager? = null

    fun copySensitive(context: Context, label: String, text: String) {
        val appCtx = context.applicationContext
        val cm = appCtx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clearPendingClipboardHooks()

        val clip = ClipData.newPlainText(label, text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            clip.description.extras = PersistableBundle().apply {
                putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
            }
        }
        cm.setPrimaryClip(clip)
        val copiedTs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            cm.primaryClipDescription?.timestamp ?: 0L
        } else 0L

        var overwrittenByOther = false
        var ignoreInitialCallback = true
        val listener = ClipboardManager.OnPrimaryClipChangedListener {
            if (ignoreInitialCallback) {
                ignoreInitialCallback = false
                return@OnPrimaryClipChangedListener
            }
            overwrittenByOther = true
        }
        runCatching { cm.addPrimaryClipChangedListener(listener) }
        clipboardHandler.post { ignoreInitialCallback = false }
        pendingClipListener = listener
        pendingClipManager = cm

        val clearTask = Runnable {
            runCatching {
                val shouldClear = if (overwrittenByOther) {
                    false
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && copiedTs > 0L) {
                    val currentDesc = cm.primaryClipDescription
                    // Android 10+ returns null for primaryClipDescription in background;
                    // rely on OnPrimaryClipChangedListener when backgrounded.
                    currentDesc == null || currentDesc.timestamp == copiedTs
                } else {
                    val current = cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
                    current == null || current == text
                }
                if (shouldClear) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        cm.clearPrimaryClip()
                    } else {
                        cm.setPrimaryClip(ClipData.newPlainText("", ""))
                    }
                }
            }
            clearPendingClipboardHooks()
        }
        pendingClipboardClear = clearTask
        clipboardHandler.postDelayed(clearTask, 60_000L)
    }

    private fun clearPendingClipboardHooks() {
        pendingClipboardClear?.let { clipboardHandler.removeCallbacks(it) }
        pendingClipboardClear = null
        val listener = pendingClipListener
        val cm = pendingClipManager
        if (listener != null && cm != null) {
            runCatching { cm.removePrimaryClipChangedListener(listener) }
        }
        pendingClipListener = null
        pendingClipManager = null
    }

    fun clearSensitiveClipboardIfPending(context: Context) {
        pendingClipboardClear?.let { task ->
            clipboardHandler.removeCallbacks(task)
            task.run()
        }
    }

    fun authenticate(
        activity: FragmentActivity,
        title: String = t("验证身份以解锁锁匣"),
        subtitle: String = t("优先使用面容或指纹识别"),
        negativeButtonText: String = t("取消"),
        onSuccess: () -> Unit,
        onCancelled: () -> Unit = {},
        onNegativeFallback: (() -> Unit)? = null,
        onError: (String) -> Unit
    ) {
        authenticateWithCrypto(
            activity = activity,
            cryptoObject = null,
            title = title,
            subtitle = subtitle,
            negativeButtonText = negativeButtonText,
            onSuccess = { onSuccess() },
            onCancelled = onCancelled,
            onNegativeFallback = onNegativeFallback,
            onError = onError
        )
    }

    fun authenticateWithCrypto(
        activity: FragmentActivity,
        cryptoObject: BiometricPrompt.CryptoObject?,
        title: String = t("验证身份以解锁锁匣"),
        subtitle: String = t("优先使用面容或指纹识别"),
        negativeButtonText: String = t("取消"),
        onSuccess: (BiometricPrompt.AuthenticationResult) -> Unit,
        onCancelled: () -> Unit = {},
        onNegativeFallback: (() -> Unit)? = null,
        onError: (String) -> Unit
    ) {
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    onSuccess(result)
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    when (errorCode) {
                        BiometricPrompt.ERROR_NEGATIVE_BUTTON -> {
                            if (onNegativeFallback != null) onNegativeFallback() else onCancelled()
                        }
                        BiometricPrompt.ERROR_USER_CANCELED,
                        BiometricPrompt.ERROR_CANCELED -> {
                            onCancelled()
                        }
                        else -> onError(errString.toString())
                    }
                }
            }
        )
        val hasStrong = hasStrongBiometric(activity)
        val allowedAuthenticators = if (cryptoObject != null || hasStrong) {
            BiometricManager.Authenticators.BIOMETRIC_STRONG
        } else {
            BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.BIOMETRIC_WEAK
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(allowedAuthenticators)
            .setNegativeButtonText(negativeButtonText)
            .build()
        if (cryptoObject != null) {
            prompt.authenticate(info, cryptoObject)
        } else {
            prompt.authenticate(info)
        }
    }
}
