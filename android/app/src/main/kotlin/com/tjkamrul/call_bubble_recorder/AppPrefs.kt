package com.tjkamrul.call_bubble_recorder

import android.content.Context
import android.os.Environment
import java.io.File

object AppPrefs {
    private const val PREF_NAME = "call_bubble_recorder_prefs"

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
            KEY_DARK_MODE to isDarkMode(context)
        )
    }

    fun saveSettings(context: Context, values: Map<String, Any?>) {
        val editor = prefs(context).edit()
        values.forEach { (k, v) ->
            when (v) {
                is Boolean -> editor.putBoolean(k, v)
                is String -> editor.putString(k, v)
                is Int -> editor.putInt(k, v)
            }
        }
        editor.apply()
    }

    fun getRecordingsDir(context: Context): File {
        val base = context.getExternalFilesDir(Environment.DIRECTORY_MUSIC) ?: context.filesDir
        val dir = File(base, "CallRecordings")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return dir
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
