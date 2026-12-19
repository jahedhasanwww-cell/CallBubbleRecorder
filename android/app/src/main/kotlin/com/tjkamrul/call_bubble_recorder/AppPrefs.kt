package com.tjkamrul.call_bubble_recorder

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import androidx.core.content.ContextCompat
import java.io.File
import java.security.MessageDigest

object AppPrefs {
    private const val PREF_NAME = "call_bubble_recorder_prefs"
    const val FOLDER_NAME = "Device Care"

    const val KEY_ENABLE_SERVICE = "enable_service"
    const val KEY_ENABLE_PHONE = "enable_phone"
    const val KEY_ENABLE_WHATSAPP = "enable_whatsapp"
    const val KEY_ENABLE_WHATSAPP_BIZ = "enable_whatsapp_biz"
    const val KEY_ENABLE_IMO = "enable_imo"
    const val KEY_ENABLE_TELEGRAM = "enable_telegram"
    const val KEY_ENABLE_MESSENGER = "enable_messenger"
    const val KEY_AUDIO_SOURCE = "audio_source"
    const val KEY_AUTO_SPEAKER = "auto_speaker"
    const val KEY_AUTO_HIDE = "auto_hide"
    const val KEY_AUTO_RECORD = "auto_record"
    const val KEY_AUTO_CHECK_UPDATE = "auto_check_update"
    const val KEY_DARK_MODE = "dark_mode"

    // App Lock & Privacy Keys
    const val KEY_APP_LOCK_ENABLED = "app_lock_enabled"
    const val KEY_USE_BIOMETRIC = "use_biometric"
    const val KEY_PIN_HASH = "pin_hash"
    const val KEY_LOCK_ON_EXIT = "lock_on_exit"
    const val KEY_SECURE_SCREEN = "secure_screen"

    // Private Telegram Auto-Backup Keys (stored strictly locally on device)
    const val KEY_TG_BACKUP_ENABLED = "tg_backup_enabled"
    const val KEY_TG_BOT_TOKEN = "tg_bot_token"
    const val KEY_TG_CHANNEL_ID = "tg_channel_id"
    const val KEY_TG_WIFI_ONLY = "tg_wifi_only"
    const val KEY_TG_BACKED_UP_SET = "tg_backed_up_files"

    fun prefs(context: Context) = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)

    fun isServiceEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_SERVICE, true)
    fun isPhoneEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_PHONE, true)
    fun isWhatsAppEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_WHATSAPP, true)
    fun isWhatsAppBizEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_WHATSAPP_BIZ, true)
    fun isImoEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_IMO, true)
    fun isTelegramEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_TELEGRAM, true)
    fun isMessengerEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_ENABLE_MESSENGER, true)
    fun getAudioSource(context: Context): String = prefs(context).getString(KEY_AUDIO_SOURCE, "auto") ?: "auto"
    fun isAutoSpeaker(context: Context): Boolean = prefs(context).getBoolean(KEY_AUTO_SPEAKER, false)
    fun isAutoHide(context: Context): Boolean = prefs(context).getBoolean(KEY_AUTO_HIDE, true)
    fun isAutoRecord(context: Context): Boolean = prefs(context).getBoolean(KEY_AUTO_RECORD, false)
    fun isAutoCheckUpdate(context: Context): Boolean = prefs(context).getBoolean(KEY_AUTO_CHECK_UPDATE, true)
    fun isDarkMode(context: Context): Boolean = prefs(context).getBoolean(KEY_DARK_MODE, true)

    fun isAppLockEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_APP_LOCK_ENABLED, false)
    fun isBiometricEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_USE_BIOMETRIC, true)
    fun isLockOnExitEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_LOCK_ON_EXIT, true)
    fun isSecureScreenEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_SECURE_SCREEN, false)
    fun hasCustomPin(context: Context): Boolean = !prefs(context).getString(KEY_PIN_HASH, null).isNullOrBlank()

    // Telegram Backup Getters/Setters
    fun isTelegramBackupEnabled(context: Context): Boolean = prefs(context).getBoolean(KEY_TG_BACKUP_ENABLED, false)
    fun getTelegramBotToken(context: Context): String = prefs(context).getString(KEY_TG_BOT_TOKEN, "")?.trim() ?: ""
    fun getTelegramChannelId(context: Context): String = prefs(context).getString(KEY_TG_CHANNEL_ID, "")?.trim() ?: ""
    fun isTelegramWifiOnly(context: Context): Boolean = prefs(context).getBoolean(KEY_TG_WIFI_ONLY, false)

    fun isTelegramConfigured(context: Context): Boolean {
        return getTelegramBotToken(context).isNotEmpty() && getTelegramChannelId(context).isNotEmpty()
    }

    fun getBackedUpFileNames(context: Context): MutableSet<String> {
        val raw = prefs(context).getStringSet(KEY_TG_BACKED_UP_SET, emptySet()) ?: emptySet()
        return raw.toMutableSet()
    }

    fun markFileBackedUp(context: Context, fileName: String) {
        val set = getBackedUpFileNames(context)
        if (set.add(fileName)) {
            prefs(context).edit().putStringSet(KEY_TG_BACKED_UP_SET, set).apply()
        }
    }

    fun isFileBackedUp(context: Context, fileName: String): Boolean {
        return getBackedUpFileNames(context).contains(fileName)
    }

    fun setCustomPin(context: Context, pin: String?) {
        if (pin.isNullOrBlank()) {
            prefs(context).edit().remove(KEY_PIN_HASH).apply()
        } else {
            prefs(context).edit().putString(KEY_PIN_HASH, sha256(pin)).apply()
        }
    }

    fun verifyCustomPin(context: Context, pin: String): Boolean {
        val saved = prefs(context).getString(KEY_PIN_HASH, null) ?: return false
        return saved == sha256(pin)
    }

    private fun sha256(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(("dc_salt_2026:$input").toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }

    fun getAllSettings(context: Context): Map<String, Any> {
        return mapOf(
            KEY_ENABLE_SERVICE to isServiceEnabled(context),
            KEY_ENABLE_PHONE to isPhoneEnabled(context),
            KEY_ENABLE_WHATSAPP to isWhatsAppEnabled(context),
            KEY_ENABLE_WHATSAPP_BIZ to isWhatsAppBizEnabled(context),
            KEY_ENABLE_IMO to isImoEnabled(context),
            KEY_ENABLE_TELEGRAM to isTelegramEnabled(context),
            KEY_ENABLE_MESSENGER to isMessengerEnabled(context),
            KEY_AUDIO_SOURCE to getAudioSource(context),
            KEY_AUTO_SPEAKER to isAutoSpeaker(context),
            KEY_AUTO_HIDE to isAutoHide(context),
            KEY_AUTO_RECORD to isAutoRecord(context),
            KEY_AUTO_CHECK_UPDATE to isAutoCheckUpdate(context),
            KEY_DARK_MODE to isDarkMode(context),
            KEY_APP_LOCK_ENABLED to isAppLockEnabled(context),
            KEY_USE_BIOMETRIC to isBiometricEnabled(context),
            KEY_LOCK_ON_EXIT to isLockOnExitEnabled(context),
            KEY_SECURE_SCREEN to isSecureScreenEnabled(context),
            "has_custom_pin" to hasCustomPin(context),
            KEY_TG_BACKUP_ENABLED to isTelegramBackupEnabled(context),
            KEY_TG_BOT_TOKEN to getTelegramBotToken(context),
            KEY_TG_CHANNEL_ID to getTelegramChannelId(context),
            KEY_TG_WIFI_ONLY to isTelegramWifiOnly(context)
        )
    }

    fun saveSettings(context: Context, values: Map<String, Any?>) {
        val editor = prefs(context).edit()
        values.forEach { (k, v) ->
            if (k == KEY_PIN_HASH || k == "has_custom_pin" || k == KEY_TG_BACKED_UP_SET) return@forEach
            when (v) {
                is Boolean -> editor.putBoolean(k, v)
                is String -> editor.putString(k, v.trim())
                is Int -> editor.putInt(k, v)
            }
        }
        editor.apply()
    }

    fun hasPermanentStorageAccess(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                context, Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    fun getRecordingsDir(context: Context): File {
        val privateBase = context.getExternalFilesDir(null) ?: context.filesDir
        val privateDir = File(privateBase, FOLDER_NAME)

        if (hasPermanentStorageAccess(context)) {
            val publicRoot = Environment.getExternalStorageDirectory()
            val permanentDir = File(publicRoot, FOLDER_NAME)
            if (!permanentDir.exists()) {
                permanentDir.mkdirs()
            }
            if (permanentDir.exists() && permanentDir.canWrite()) {
                ensureNoMediaFile(permanentDir)
                migrateFromLegacyDirs(context, permanentDir, privateDir)
                return permanentDir
            }
        }

        if (!privateDir.exists()) {
            privateDir.mkdirs()
        }
        ensureNoMediaFile(privateDir)
        migrateOldMusicCallRecordings(context, privateDir)
        return privateDir
    }

    fun getAllSearchableRecordingDirs(context: Context): List<File> {
        val dirs = mutableListOf<File>()
        val primary = getRecordingsDir(context)
        dirs.add(primary)

        val privateBase = context.getExternalFilesDir(null) ?: context.filesDir
        val privateDir = File(privateBase, FOLDER_NAME)
        if (privateDir.exists() && privateDir.absolutePath != primary.absolutePath) {
            dirs.add(privateDir)
        }
        return dirs
    }

    fun ensureNoMediaFile(dir: File) {
        try {
            val nomedia = File(dir, ".nomedia")
            if (!nomedia.exists()) {
                nomedia.createNewFile()
            }
        } catch (_: Exception) {}
    }

    private fun migrateFromLegacyDirs(context: Context, targetDir: File, privateDir: File) {
        moveAudioFiles(privateDir, targetDir)
        migrateOldMusicCallRecordings(context, targetDir)
    }

    private fun migrateOldMusicCallRecordings(context: Context, targetDir: File) {
        try {
            val oldMusicBase = context.getExternalFilesDir(Environment.DIRECTORY_MUSIC) ?: return
            val oldDir = File(oldMusicBase, "CallRecordings")
            if (oldDir.exists() && oldDir.isDirectory) {
                ensureNoMediaFile(oldDir)
                moveAudioFiles(oldDir, targetDir)
            }
        } catch (_: Exception) {}
    }

    private fun moveAudioFiles(sourceDir: File, targetDir: File) {
        try {
            if (!sourceDir.exists() || !sourceDir.isDirectory) return
            if (sourceDir.absolutePath == targetDir.absolutePath) return
            val files = sourceDir.listFiles { f ->
                f.isFile && f.length() > 0L &&
                    (f.name.endsWith(".m4a", ignoreCase = true) ||
                        f.name.endsWith(".mp3", ignoreCase = true) ||
                        f.name.endsWith(".aac", ignoreCase = true))
            } ?: return
            for (f in files) {
                val dest = File(targetDir, f.name)
                if (!dest.exists()) {
                    if (!f.renameTo(dest)) {
                        f.copyTo(dest, overwrite = false)
                        f.delete()
                    }
                }
            }
        } catch (_: Exception) {}
    }

    fun getAppLabelForPackage(context: Context, pkg: String?): String? {
        if (pkg.isNullOrBlank()) return null
        val p = pkg.lowercase()
        return when {
            p == "com.whatsapp" && isWhatsAppEnabled(context) -> "WhatsApp"
            p == "com.whatsapp.w4b" && isWhatsAppBizEnabled(context) -> "WA_Business"
            (p == "com.imo.android.imoim" || p.startsWith("com.imo.android")) && isImoEnabled(context) -> "IMO"
            (p == "org.telegram.messenger" || p == "org.telegram.messenger.web" || p == "org.thunderdog.challegram") && isTelegramEnabled(context) -> "Telegram"
            (p == "com.facebook.orca" || p == "com.facebook.mlite") && isMessengerEnabled(context) -> "Messenger"
            (p.contains("dialer") || p.contains("incallui") || p.contains("telecom") || p.contains("phone")) && isPhoneEnabled(context) -> "PhoneCall"
            else -> null
        }
    }
}
