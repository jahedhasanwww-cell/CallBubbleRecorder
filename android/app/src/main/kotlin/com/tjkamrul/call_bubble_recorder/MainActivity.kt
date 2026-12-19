package com.tjkamrul.call_bubble_recorder

import android.Manifest
import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Activity
import android.app.KeyguardManager
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.PowerManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.tjkamrul.call_bubble_recorder/native"
    private val REQ_PERMISSIONS = 2026
    private val REQ_CONFIRM_CREDENTIAL = 2028
    private val playerHelper = AudioPlayerHelper()
    private var pendingAuthResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applySecureScreenFlag(AppPrefs.isSecureScreenEnabled(this))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getPermissionsStatus" -> {
                    result.success(getPermissionsStatus())
                }
                "requestBasicPermissions" -> {
                    requestBasicPermissions()
                    result.success(true)
                }
                "openAllFilesAccessSettings" -> {
                    openAllFilesAccessSettings()
                    result.success(true)
                }
                "openOverlaySettings" -> {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:$packageName")
                    )
                    startActivity(intent)
                    result.success(true)
                }
                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(true)
                }
                "openBatterySettings" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                    } catch (_: Exception) {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    }
                    result.success(true)
                }
                "openInstallUnknownAppsSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "showTestBubble" -> {
                    if (!Settings.canDrawOverlays(this)) {
                        result.success(false)
                    } else {
                        FloatingRecorderService.showBubble(this, "Manual", isTest = true)
                        result.success(true)
                    }
                }
                "hideBubble" -> {
                    FloatingRecorderService.hideBubble(this)
                    result.success(true)
                }
                "getSettings" -> {
                    result.success(AppPrefs.getAllSettings(this))
                }
                "saveSettings" -> {
                    @Suppress("UNCHECKED_CAST")
                    val map = call.arguments as? Map<String, Any?> ?: emptyMap()
                    AppPrefs.saveSettings(this, map)
                    if (map.containsKey(AppPrefs.KEY_SECURE_SCREEN)) {
                        applySecureScreenFlag(map[AppPrefs.KEY_SECURE_SCREEN] == true)
                    }
                    if (map.containsKey(AppPrefs.KEY_ENABLE_SERVICE) && map[AppPrefs.KEY_ENABLE_SERVICE] == false) {
                        // Immediately hide any active floating bubble when master switch is turned OFF
                        FloatingRecorderService.hideBubble(this)
                    }
                    result.success(true)
                }
                // --- Private Telegram Auto-Backup ---
                "testTelegramBackup" -> {
                    val token = call.argument<String>("token") ?: ""
                    val channelId = call.argument<String>("channelId") ?: ""
                    TelegramBackupManager.testConnection(token, channelId) { ok, msg ->
                        runOnUiThread {
                            result.success(mapOf("ok" to ok, "message" to msg))
                        }
                    }
                }
                "syncTelegramBackup" -> {
                    val manual = call.argument<Boolean>("manual") ?: true
                    TelegramBackupManager.syncPendingFiles(this, manual) { uploaded, failed, msg ->
                        runOnUiThread {
                            result.success(mapOf(
                                "uploaded" to uploaded,
                                "failed" to failed,
                                "message" to msg
                            ))
                        }
                    }
                }
                "uploadSingleToTelegram" -> {
                    val path = call.argument<String>("path") ?: ""
                    TelegramBackupManager.uploadSingleFileManual(this, File(path)) { ok, msg ->
                        runOnUiThread {
                            result.success(mapOf("ok" to ok, "message" to msg))
                        }
                    }
                }
                // --- App Lock ---
                "canAuthenticateBiometric" -> {
                    result.success(canAuthenticateDeviceLock())
                }
                "authenticateBiometric" -> {
                    authenticateWithDeviceLock(result)
                }
                "setCustomPin" -> {
                    val pin = call.argument<String>("pin")
                    AppPrefs.setCustomPin(this, pin)
                    result.success(true)
                }
                "verifyCustomPin" -> {
                    val pin = call.argument<String>("pin") ?: ""
                    result.success(AppPrefs.verifyCustomPin(this, pin))
                }
                // --- Permanent Device Care Folder ---
                "getFolderInfo" -> {
                    result.success(getFolderInfo())
                }
                "openDeviceCareFolderInFiles" -> {
                    result.success(openPermanentFolderInFiles())
                }
                "getRecordings" -> {
                    result.success(listRecordings())
                }
                "deleteRecording" -> {
                    val path = call.argument<String>("path")
                    if (path != null) {
                        if (playerHelper.getState()["currentPath"] == path) {
                            playerHelper.stop()
                        }
                        val ok = File(path).delete()
                        result.success(ok)
                    } else {
                        result.success(false)
                    }
                }
                "renameRecording" -> {
                    val path = call.argument<String>("path")
                    val newName = call.argument<String>("newName")
                    result.success(renameRecording(path, newName))
                }
                "shareRecording" -> {
                    val path = call.argument<String>("path")
                    result.success(shareRecording(path))
                }
                "playAudio" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(playerHelper.play(path))
                }
                "pauseAudio" -> {
                    playerHelper.pause()
                    result.success(true)
                }
                "resumeAudio" -> {
                    playerHelper.resume()
                    result.success(true)
                }
                "seekAudio" -> {
                    val ms = call.argument<Int>("ms") ?: 0
                    playerHelper.seekTo(ms)
                    result.success(true)
                }
                "stopAudio" -> {
                    playerHelper.stop()
                    result.success(true)
                }
                "getPlaybackState" -> {
                    result.success(playerHelper.getState())
                }
                "getAppVersion" -> {
                    result.success(getAppVersionInfo())
                }
                "getUpdateDownloadDir" -> {
                    result.success(cacheDir.absolutePath)
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    result.success(installApk(path))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun applySecureScreenFlag(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private fun canAuthenticateDeviceLock(): Boolean {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val bm = getSystemService(BiometricManager::class.java)
                val status = bm.canAuthenticate(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
                if (status == BiometricManager.BIOMETRIC_SUCCESS) return true
            } catch (_: Exception) {}
        }
        return km.isDeviceSecure
    }

    private fun authenticateWithDeviceLock(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val prompt = BiometricPrompt.Builder(this)
                    .setTitle("Device Care আনলক করুন")
                    .setSubtitle("ফোনের ফিঙ্গারপ্রিন্ট বা স্ক্রিন লক দিন")
                    .setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.BIOMETRIC_WEAK or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL
                    )
                    .build()

                val signal = CancellationSignal()
                var replied = false
                prompt.authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                        if (!replied) {
                            replied = true
                            result.success("SUCCESS")
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        if (!replied) {
                            replied = true
                            if (errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS ||
                                errorCode == BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT ||
                                errorCode == BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL
                            ) {
                                result.success("NOT_AVAILABLE")
                            } else {
                                result.success("CANCELLED")
                            }
                        }
                    }

                    override fun onAuthenticationFailed() {}
                })
                return
            } catch (_: Exception) {}
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                @Suppress("DEPRECATION")
                val prompt = BiometricPrompt.Builder(this)
                    .setTitle("Device Care আনলক করুন")
                    .setSubtitle("ফোনের ফিঙ্গারপ্রিন্ট বা স্ক্রিন লক দিন")
                    .setDeviceCredentialAllowed(true)
                    .build()

                val signal = CancellationSignal()
                var replied = false
                prompt.authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                        if (!replied) {
                            replied = true
                            result.success("SUCCESS")
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        if (!replied) {
                            replied = true
                            result.success("CANCELLED")
                        }
                    }
                })
                return
            } catch (_: Exception) {}
        }

        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (km.isDeviceSecure) {
            @Suppress("DEPRECATION")
            val intent = km.createConfirmDeviceCredentialIntent(
                "Device Care আনলক করুন",
                "ফোনের পিন বা প্যাটার্ন দিয়ে আনলক করুন"
            )
            if (intent != null) {
                pendingAuthResult = result
                startActivityForResult(intent, REQ_CONFIRM_CREDENTIAL)
                return
            }
        }
        result.success("NOT_AVAILABLE")
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_CONFIRM_CREDENTIAL) {
            val pending = pendingAuthResult
            pendingAuthResult = null
            pending?.success(if (resultCode == Activity.RESULT_OK) "SUCCESS" else "CANCELLED")
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun openAllFilesAccessSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } catch (_: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        } else {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(
                    Manifest.permission.READ_EXTERNAL_STORAGE,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE
                ),
                REQ_PERMISSIONS
            )
        }
    }

    private fun getFolderInfo(): Map<String, Any> {
        val dir = AppPrefs.getRecordingsDir(this)
        val permanent = AppPrefs.hasPermanentStorageAccess(this)
        val noMediaExists = File(dir, ".nomedia").exists()
        val displayPath = if (permanent) {
            "Internal Storage / Device Care"
        } else {
            "App Private / Device Care (স্থায়ী করতে পারমিশন দিন)"
        }
        return mapOf(
            "folderName" to AppPrefs.FOLDER_NAME,
            "localPath" to dir.absolutePath,
            "displayPath" to displayPath,
            "isPermanent" to permanent,
            "noMediaProtected" to noMediaExists
        )
    }

    private fun openPermanentFolderInFiles(): String {
        if (!AppPrefs.hasPermanentStorageAccess(this)) {
            return "NEEDS_STORAGE_PERMISSION"
        }
        val dir = AppPrefs.getRecordingsDir(this)
        AppPrefs.ensureNoMediaFile(dir)

        try {
            val docUri = DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents",
                "primary:${AppPrefs.FOLDER_NAME}"
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(docUri, DocumentsContract.Document.MIME_TYPE_DIR)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            return "OPENED"
        } catch (_: Exception) {}

        try {
            val uri = Uri.parse("content://com.android.externalstorage.documents/root/primary")
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            return "OPENED"
        } catch (_: Exception) {
            return "NO_FILE_MANAGER"
        }
    }

    private fun getPermissionsStatus(): Map<String, Boolean> {
        val mic = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        val phone = ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED
        val notif = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else true
        val overlay = Settings.canDrawOverlays(this)
        val accessibility = isAccessibilityServiceEnabled()
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        val battery = pm.isIgnoringBatteryOptimizations(packageName)
        val installPackages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else true
        val permanentStorage = AppPrefs.hasPermanentStorageAccess(this)

        return mapOf(
            "mic" to mic,
            "phone" to phone,
            "notifications" to notif,
            "overlay" to overlay,
            "accessibility" to accessibility,
            "battery" to battery,
            "installPackages" to installPackages,
            "permanentStorage" to permanentStorage
        )
    }

    private fun requestBasicPermissions() {
        val perms = mutableListOf(
            Manifest.permission.RECORD_AUDIO,
            Manifest.permission.READ_PHONE_STATE
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            perms.add(Manifest.permission.READ_EXTERNAL_STORAGE)
            perms.add(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        }
        ActivityCompat.requestPermissions(this, perms.toTypedArray(), REQ_PERMISSIONS)
    }

    private fun isAccessibilityServiceEnabled(): Boolean {
        val am = getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
        val enabledServices = am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
        for (info in enabledServices) {
            val id = info.id ?: continue
            if (id.contains(packageName) && id.contains("CallAccessibilityService")) {
                return true
            }
        }
        val enabledSetting = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        return enabledSetting.contains(packageName) && enabledSetting.contains("CallAccessibilityService")
    }

    private fun listRecordings(): List<Map<String, Any>> {
        val dirs = AppPrefs.getAllSearchableRecordingDirs(this)
        val backedUpSet = AppPrefs.getBackedUpFileNames(this)
        val allFiles = mutableListOf<File>()
        val seenPaths = mutableSetOf<String>()

        for (dir in dirs) {
            val files = dir.listFiles { f ->
                f.isFile && f.length() > 0L &&
                    (f.name.endsWith(".m4a", ignoreCase = true) ||
                        f.name.endsWith(".mp3", ignoreCase = true) ||
                        f.name.endsWith(".aac", ignoreCase = true))
            } ?: continue
            for (f in files) {
                if (seenPaths.add(f.absolutePath)) {
                    allFiles.add(f)
                }
            }
        }

        val sorted = allFiles.sortedByDescending { it.lastModified() }
        val list = mutableListOf<Map<String, Any>>()

        for (file in sorted) {
            var durationMs = 0L
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(file.absolutePath)
                durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            } catch (_: Exception) {
            } finally {
                try { retriever.release() } catch (_: Exception) {}
            }

            val appSource = detectSourceFromFilename(file.name)
            list.add(
                mapOf(
                    "path" to file.absolutePath,
                    "name" to file.nameWithoutExtension,
                    "fileName" to file.name,
                    "appSource" to appSource,
                    "timestamp" to file.lastModified(),
                    "durationMs" to durationMs,
                    "sizeBytes" to file.length(),
                    "isBackedUp" to backedUpSet.contains(file.name)
                )
            )
        }
        return list
    }

    private fun detectSourceFromFilename(name: String): String {
        val lower = name.lowercase()
        return when {
            lower.contains("wa_business") -> "WA Business"
            lower.contains("whatsapp") -> "WhatsApp"
            lower.contains("imo") -> "IMO"
            lower.contains("telegram") -> "Telegram"
            lower.contains("messenger") -> "Messenger"
            lower.contains("phonecall") -> "Phone Call"
            lower.contains("manual") || lower.contains("testcall") -> "Manual"
            else -> "Call"
        }
    }

    private fun renameRecording(path: String?, newName: String?): Boolean {
        if (path.isNullOrBlank() || newName.isNullOrBlank()) return false
        val oldFile = File(path)
        if (!oldFile.exists()) return false
        val sanitized = newName.trim().replace(Regex("""[\\/:*?"<>|]"""), "_")
        if (sanitized.isEmpty()) return false
        val ext = oldFile.extension.ifEmpty { "m4a" }
        val newFile = File(oldFile.parentFile, "$sanitized.$ext")
        if (newFile.exists()) return false
        if (playerHelper.getState()["currentPath"] == path) {
            playerHelper.stop()
        }
        return oldFile.renameTo(newFile)
    }

    private fun shareRecording(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "audio/*"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, file.nameWithoutExtension)
                putExtra(Intent.EXTRA_TITLE, file.name)
                clipData = ClipData.newUri(contentResolver, file.name, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }

            val resInfoList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.queryIntentActivities(
                    sendIntent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.queryIntentActivities(sendIntent, PackageManager.MATCH_DEFAULT_ONLY)
            }
            for (resolveInfo in resInfoList) {
                val targetPkg = resolveInfo.activityInfo?.packageName ?: continue
                try {
                    grantUriPermission(targetPkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                } catch (_: Exception) {}
            }

            val chooser = Intent.createChooser(sendIntent, "শেয়ার করুন (WhatsApp / IMO / অন্যান্য)").apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun getAppVersionInfo(): Map<String, Any> {
        return try {
            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pInfo.versionCode.toLong()
            }
            mapOf(
                "versionName" to (pInfo.versionName ?: "1.0.8"),
                "versionCode" to code
            )
        } catch (_: Exception) {
            mapOf("versionName" to "1.0.8", "versionCode" to 8L)
        }
    }

    private fun installApk(path: String?): String {
        if (path.isNullOrBlank()) return "INVALID_PATH"
        val file = File(path)
        if (!file.exists()) return "FILE_NOT_FOUND"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            val permIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            startActivity(permIntent)
            return "NEEDS_INSTALL_PERMISSION"
        }

        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            "STARTED"
        } catch (e: Exception) {
            "ERROR:${e.message}"
        }
    }

    override fun onDestroy() {
        playerHelper.stop()
        super.onDestroy()
    }
}
