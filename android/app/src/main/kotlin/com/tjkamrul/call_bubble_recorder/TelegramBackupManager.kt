package com.tjkamrul.call_bubble_recorder

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import org.json.JSONObject
import java.io.BufferedReader
import java.io.DataOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

object TelegramBackupManager {
    private val executor = Executors.newSingleThreadExecutor()
    private val isSyncRunning = AtomicBoolean(false)
    private const val MAX_BOT_UPLOAD_BYTES = 49L * 1024L * 1024L // Telegram Bot API 50 MB limit

    private fun isNetworkReady(context: Context, respectWifiOnly: Boolean): Boolean {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            val hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            if (!hasInternet) return false
            if (respectWifiOnly && AppPrefs.isTelegramWifiOnly(context)) {
                return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
            }
            true
        } catch (_: Exception) {
            true
        }
    }

    fun testConnection(token: String, channelId: String, callback: (Boolean, String) -> Unit) {
        val cleanToken = token.trim().removePrefix("bot")
        val cleanChatId = channelId.trim()
        if (cleanToken.isEmpty() || cleanChatId.isEmpty()) {
            callback(false, "Bot Token এবং Channel ID (-100...) দুইটাই দিন")
            return
        }
        executor.execute {
            try {
                val url = URL("https://api.telegram.org/bot$cleanToken/sendMessage")
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 15000
                    readTimeout = 15000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                }
                val text = "✅ Device Care Telegram Backup সফলভাবে সংযুক্ত হয়েছে!"
                val postData = "chat_id=${URLEncoder.encode(cleanChatId, "UTF-8")}&text=${URLEncoder.encode(text, "UTF-8")}"
                conn.outputStream.use { it.write(postData.toByteArray(Charsets.UTF_8)) }

                val code = conn.responseCode
                val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
                conn.disconnect()

                val json = try { JSONObject(body) } catch (_: Exception) { null }
                if (code == 200 && json?.optBoolean("ok") == true) {
                    callback(true, "সংযোগ সফল হয়েছে ✓ আপনার প্রাইভেট চ্যানেলে টেস্ট মেসেজ গেছে।")
                } else {
                    val desc = json?.optString("description")?.ifBlank { "HTTP $code" } ?: "HTTP $code"
                    callback(false, "ব্যর্থ হয়েছে: $desc")
                }
            } catch (e: Exception) {
                callback(false, "ইন্টারনেট বা সংযোগ ত্রুটি: ${e.message ?: "Unknown"}")
            }
        }
    }

    fun uploadFileInBackground(context: Context, file: File) {
        val appCtx = context.applicationContext
        if (!AppPrefs.isTelegramBackupEnabled(appCtx)) return
        if (!AppPrefs.isTelegramConfigured(appCtx)) return
        if (!isNetworkReady(appCtx, respectWifiOnly = true)) return

        executor.execute {
            uploadSingleFileSync(appCtx, file)
        }
    }

    fun uploadSingleFileManual(context: Context, file: File, callback: (Boolean, String) -> Unit) {
        val appCtx = context.applicationContext
        if (!AppPrefs.isTelegramConfigured(appCtx)) {
            callback(false, "আগে সেটিংস -> স্টোরেজ ও টেলিগ্রাম ব্যাকআপ থেকে Bot Token ও Channel ID সেভ করুন")
            return
        }
        executor.execute {
            val (ok, msg) = uploadSingleFileSync(appCtx, file)
            callback(ok, msg)
        }
    }

    fun syncPendingFiles(context: Context, manual: Boolean, callback: ((Int, Int, String) -> Unit)? = null) {
        val appCtx = context.applicationContext
        if (!AppPrefs.isTelegramConfigured(appCtx)) {
            callback?.invoke(0, 0, "Telegram Bot Token ও Channel ID সেট করা নেই")
            return
        }
        if (!manual && !AppPrefs.isTelegramBackupEnabled(appCtx)) {
            callback?.invoke(0, 0, "Auto backup disabled")
            return
        }
        if (!isNetworkReady(appCtx, respectWifiOnly = !manual)) {
            callback?.invoke(0, 0, if (manual) "ইন্টারনেট সংযোগ নেই" else "Offline")
            return
        }
        if (!isSyncRunning.compareAndSet(false, true)) {
            callback?.invoke(0, 0, "ব্যাকআপ ইতিমধ্যেই চলছে...")
            return
        }

        executor.execute {
            var uploaded = 0
            var failed = 0
            var lastErr = ""
            try {
                val dirs = AppPrefs.getAllSearchableRecordingDirs(appCtx)
                val backedUp = AppPrefs.getBackedUpFileNames(appCtx)
                val pending = mutableListOf<File>()
                val seen = mutableSetOf<String>()

                for (dir in dirs) {
                    val files = dir.listFiles { f ->
                        f.isFile && f.length() > 1024L &&
                            (f.name.endsWith(".m4a", true) || f.name.endsWith(".mp3", true) || f.name.endsWith(".aac", true))
                    } ?: continue
                    for (f in files) {
                        if (seen.add(f.name) && !backedUp.contains(f.name)) {
                            pending.add(f)
                        }
                    }
                }

                pending.sortBy { it.lastModified() }
                for (f in pending) {
                    if (!isNetworkReady(appCtx, respectWifiOnly = !manual)) {
                        lastErr = "ইন্টারনেট বিচ্ছিন্ন হয়েছে"
                        break
                    }
                    val (ok, msg) = uploadSingleFileSync(appCtx, f)
                    if (ok) {
                        uploaded++
                    } else {
                        failed++
                        lastErr = msg
                    }
                }
                val summary = when {
                    pending.isEmpty() -> "সব ফাইল আগেই টেলিগ্রামে ব্যাকআপ করা আছে ✓"
                    uploaded > 0 && failed == 0 -> "${uploaded}টি ফাইল টেলিগ্রামে ব্যাকআপ সম্পন্ন হয়েছে ✓"
                    uploaded > 0 -> "${uploaded}টি আপলোড হয়েছে, ${failed}টি ব্যর্থ ($lastErr)"
                    else -> "ব্যাকআপ ব্যর্থ: $lastErr"
                }
                callback?.invoke(uploaded, failed, summary)
            } finally {
                isSyncRunning.set(false)
            }
        }
    }

    private fun uploadSingleFileSync(context: Context, file: File): Pair<Boolean, String> {
        if (!file.exists() || file.length() < 1024L) {
            return false to "ফাইলটি খালি বা পাওয়া যায়নি"
        }
        if (file.length() > MAX_BOT_UPLOAD_BYTES) {
            return false to "ফাইল সাইজ ৫০ MB-এর বেশি (ম্যানুয়ালি শেয়ার করুন)"
        }

        val token = AppPrefs.getTelegramBotToken(context).removePrefix("bot")
        val chatId = AppPrefs.getTelegramChannelId(context)
        if (token.isEmpty() || chatId.isEmpty()) {
            return false to "Token বা Channel ID খালি"
        }

        val boundary = "----DeviceCareBoundary${System.currentTimeMillis()}"
        val lineEnd = "\r\n"
        var conn: HttpURLConnection? = null

        return try {
            val url = URL("https://api.telegram.org/bot$token/sendAudio")
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doInput = true
                doOutput = true
                useCaches = false
                connectTimeout = 25000
                readTimeout = 60000
                setChunkedStreamingMode(64 * 1024)
                setRequestProperty("Connection", "Keep-Alive")
                setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
            }

            val dateStr = SimpleDateFormat("dd MMM yyyy, hh:mm a", Locale.US).format(Date(file.lastModified()))
            val sizeKb = (file.length() / 1024L).coerceAtLeast(1L)
            val caption = "📁 ${file.nameWithoutExtension}\n🕒 $dateStr • ${sizeKb} KB"

            DataOutputStream(conn.outputStream).use { out ->
                fun writeFormField(name: String, value: String) {
                    out.writeBytes("--$boundary$lineEnd")
                    out.writeBytes("Content-Disposition: form-data; name=\"$name\"$lineEnd$lineEnd")
                    out.write(value.toByteArray(Charsets.UTF_8))
                    out.writeBytes(lineEnd)
                }

                writeFormField("chat_id", chatId)
                writeFormField("title", file.nameWithoutExtension)
                writeFormField("caption", caption)

                out.writeBytes("--$boundary$lineEnd")
                out.writeBytes("Content-Disposition: form-data; name=\"audio\"; filename=\"${file.name}\"$lineEnd")
                out.writeBytes("Content-Type: audio/mp4$lineEnd$lineEnd")

                FileInputStream(file).use { fis ->
                    val buffer = ByteArray(16 * 1024)
                    var bytesRead: Int
                    while (fis.read(buffer).also { bytesRead = it } != -1) {
                        out.write(buffer, 0, bytesRead)
                    }
                }
                out.writeBytes(lineEnd)
                out.writeBytes("--$boundary--$lineEnd")
                out.flush()
            }

            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val responseBody = if (stream != null) {
                BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
            } else ""

            val json = try { JSONObject(responseBody) } catch (_: Exception) { null }
            if (code == 200 && json?.optBoolean("ok") == true) {
                AppPrefs.markFileBackedUp(context, file.name)
                true to "টেলিগ্রামে ব্যাকআপ হয়েছে ✓"
            } else {
                val desc = json?.optString("description")?.ifBlank { "HTTP $code" } ?: "HTTP $code"
                false to desc
            }
        } catch (e: Exception) {
            false to (e.message ?: "নেটওয়ার্ক ত্রুটি")
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }
    }
}
