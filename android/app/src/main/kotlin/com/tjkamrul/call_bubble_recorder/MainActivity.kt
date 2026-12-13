package com.tjkamrul.call_bubble_recorder

import android.Manifest
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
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
    private val playerHelper = AudioPlayerHelper()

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
                        FloatingRecorderService.showBubble(this, "TestCall", isTest = true)
                        result.success(true)
                    }
                }
                "hideBubble" -> {
                    FloatingRecorderService.hideBubble(this)
                    result.success(true)
                }
                "getBubbleState" -> {
                    result.success(mapOf(
                        "isShowing" to FloatingRecorderService.isBubbleShowing,
                        "isRecording" to FloatingRecorderService.isCurrentlyRecording
                    ))
                }
                "getSettings" -> {
                    result.success(AppPrefs.getAllSettings(this))
                }
                "saveSettings" -> {
                    @Suppress("UNCHECKED_CAST")
                    val map = call.arguments as? Map<String, Any?> ?: emptyMap()
                    AppPrefs.saveSettings(this, map)
                    result.success(true)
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
                "exportRecording" -> {
                    val path = call.argument<String>("path")
                    result.success(exportRecordingToMusic(path))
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

        return mapOf(
            "mic" to mic,
            "phone" to phone,
            "notifications" to notif,
            "overlay" to overlay,
            "accessibility" to accessibility,
            "battery" to battery,
            "installPackages" to installPackages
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
        val dir = AppPrefs.getRecordingsDir(this)
        val files = dir.listFiles { f ->
            f.isFile && f.length() > 0L &&
                (f.name.endsWith(".m4a", ignoreCase = true) ||
                    f.name.endsWith(".mp3", ignoreCase = true) ||
                    f.name.endsWith(".aac", ignoreCase = true))
        } ?: return emptyList()

        val sorted = files.sortedByDescending { it.lastModified() }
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
                    "sizeBytes" to file.length()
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
            lower.contains("testcall") -> "Test"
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

    /**
     * Robust share implementation compatible with WhatsApp, IMO, Telegram, Messenger, Bluetooth, etc.
     * Uses ClipData + explicit URI read permissions for all resolved target apps.
     */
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

            // Explicitly grant URI read permission to every compatible receiver (fixes IMO & OEM share sheets)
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

    /**
     * Copies a local recording to the phone's public Music/DeviceCare folder via MediaStore
     * so it can also be browsed from any File Manager or attached directly inside IMO/WhatsApp.
     */
    private fun exportRecordingToMusic(path: String?): String {
        if (path.isNullOrBlank()) return "ERROR"
        val file = File(path)
        if (!file.exists()) return "NOT_FOUND"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, file.name)
                    put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
                    put(MediaStore.Audio.Media.RELATIVE_PATH, Environment.DIRECTORY_MUSIC + "/DeviceCare")
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return "ERROR"
                contentResolver.openOutputStream(uri)?.use { out ->
                    file.inputStream().use { input -> input.copyTo(out) }
                }
                values.clear()
                values.put(MediaStore.Audio.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                "Music/DeviceCare/${file.name}"
            } else {
                val musicDir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
                    "DeviceCare"
                )
                if (!musicDir.exists()) musicDir.mkdirs()
                val dest = File(musicDir, file.name)
                file.copyTo(dest, overwrite = true)
                "Music/DeviceCare/${file.name}"
            }
        } catch (_: Exception) {
            "ERROR"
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
                "versionName" to (pInfo.versionName ?: "1.0.5"),
                "versionCode" to code
            )
        } catch (_: Exception) {
            mapOf("versionName" to "1.0.5", "versionCode" to 5L)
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
