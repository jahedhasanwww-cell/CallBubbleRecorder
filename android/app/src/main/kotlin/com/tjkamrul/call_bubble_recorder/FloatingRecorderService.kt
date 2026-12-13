package com.tjkamrul.call_bubble_recorder

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

class FloatingRecorderService : Service() {

    companion object {
        const val ACTION_SHOW_BUBBLE = "com.tjkamrul.call_bubble_recorder.SHOW_BUBBLE"
        const val ACTION_HIDE_BUBBLE = "com.tjkamrul.call_bubble_recorder.HIDE_BUBBLE"
        const val ACTION_CALL_ENDED = "com.tjkamrul.call_bubble_recorder.CALL_ENDED"
        const val EXTRA_APP_LABEL = "app_label"
        const val EXTRA_IS_TEST = "is_test"

        private const val CHANNEL_ID = "call_bubble_recorder_channel"
        private const val NOTIFICATION_ID = 4102

        @Volatile
        var isBubbleShowing: Boolean = false

        @Volatile
        var isCurrentlyRecording: Boolean = false

        fun showBubble(context: Context, appLabel: String, isTest: Boolean = false) {
            if (!Settings.canDrawOverlays(context)) return
            val intent = Intent(context, FloatingRecorderService::class.java).apply {
                action = ACTION_SHOW_BUBBLE
                putExtra(EXTRA_APP_LABEL, appLabel)
                putExtra(EXTRA_IS_TEST, isTest)
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
                try {
                    context.startService(intent)
                } catch (_: Exception) {}
            }
        }

        fun hideBubble(context: Context) {
            val intent = Intent(context, FloatingRecorderService::class.java).apply {
                action = ACTION_HIDE_BUBBLE
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {}
        }

        fun notifyCallEnded(context: Context) {
            if (!isBubbleShowing && !isCurrentlyRecording) return
            val intent = Intent(context, FloatingRecorderService::class.java).apply {
                action = ACTION_CALL_ENDED
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {}
        }
    }

    private lateinit var windowManager: WindowManager
    private lateinit var audioManager: AudioManager
    private val handler = Handler(Looper.getMainLooper())

    private var rootView: View? = null
    private var layoutParams: WindowManager.LayoutParams? = null

    private var idleContainer: FrameLayout? = null
    private var recordingPill: LinearLayout? = null
    private var timerText: TextView? = null
    private var speakerBtn: TextView? = null
    private var pulseDot: View? = null

    private var mediaRecorder: MediaRecorder? = null
    private var currentOutputFile: File? = null
    private var currentAppLabel: String = "Call"
    private var isTestMode: Boolean = false
    private var isRecording: Boolean = false
    private var isSpeakerForced: Boolean = false
    private var recordStartTimeMs: Long = 0L
    private var pulseVisible: Boolean = true

    private val timerRunnable = object : Runnable {
        override fun run() {
            if (!isRecording) return
            val elapsedSec = ((System.currentTimeMillis() - recordStartTimeMs) / 1000L).coerceAtLeast(0L)
            val mins = elapsedSec / 60
            val secs = elapsedSec % 60
            timerText?.text = String.format(Locale.US, "%02d:%02d", mins, secs)
            pulseVisible = !pulseVisible
            pulseDot?.alpha = if (pulseVisible) 1.0f else 0.25f
            handler.postDelayed(this, 500L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_SHOW_BUBBLE
        when (action) {
            ACTION_SHOW_BUBBLE -> {
                currentAppLabel = intent?.getStringExtra(EXTRA_APP_LABEL) ?: "Call"
                isTestMode = intent?.getBooleanExtra(EXTRA_IS_TEST, false) ?: false
                startForegroundSafe(buildNotification(isRecording), isRecording)
                showOverlayView()
                if (!isTestMode && !isRecording && AppPrefs.isAutoRecord(this)) {
                    handler.postDelayed({
                        if (isBubbleShowing && !isRecording) {
                            startRecording()
                        }
                    }, 350L)
                }
            }
            ACTION_CALL_ENDED -> {
                if (isTestMode) return START_NOT_STICKY
                if (isRecording) {
                    stopRecording(showSavedToast = true)
                }
                if (AppPrefs.isAutoHide(this)) {
                    removeOverlayAndStop()
                }
            }
            ACTION_HIDE_BUBBLE -> {
                if (isRecording) {
                    stopRecording(showSavedToast = true)
                }
                removeOverlayAndStop()
            }
        }
        return START_NOT_STICKY
    }

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()
    }

    private fun showOverlayView() {
        if (rootView != null) {
            updateOverlayUi()
            return
        }
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val screenWidth = resources.displayMetrics.widthPixels
        val screenHeight = resources.displayMetrics.heightPixels

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = screenWidth - dp(84)
            y = (screenHeight * 0.34f).toInt()
        }
        layoutParams = params

        val wrapper = FrameLayout(this)

        // --- IDLE BUBBLE (Circle Mic Icon + Small Close Badge) ---
        val idle = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(66), dp(66))
        }

        val bubbleBtn = MicCircleView(this).apply {
            layoutParams = FrameLayout.LayoutParams(dp(58), dp(58), Gravity.BOTTOM or Gravity.START)
        }
        attachDragAndClick(bubbleBtn) {
            startRecording()
        }

        val closeBadge = TextView(this).apply {
            text = "×"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#334155"))
                setStroke(dp(1), Color.parseColor("#94A3B8"))
            }
            layoutParams = FrameLayout.LayoutParams(dp(22), dp(22), Gravity.TOP or Gravity.END)
            setOnClickListener {
                removeOverlayAndStop()
            }
        }

        idle.addView(bubbleBtn)
        idle.addView(closeBadge)
        idleContainer = idle

        // --- RECORDING PILL (Pulsing Dot + Timer + Speaker Toggle + Stop Button) ---
        val pill = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(8), dp(10), dp(8))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(28).toFloat()
                setColor(Color.parseColor("#F00F172A"))
                setStroke(dp(2), Color.parseColor("#EF4444"))
            }
            elevation = dp(8).toFloat()
            visibility = View.GONE
        }

        val dot = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#EF4444"))
            }
            layoutParams = LinearLayout.LayoutParams(dp(10), dp(10)).apply {
                marginEnd = dp(6)
            }
        }
        pulseDot = dot

        val timer = TextView(this).apply {
            text = "00:00"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.MONOSPACE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                marginEnd = dp(8)
            }
        }
        timerText = timer

        val spk = TextView(this).apply {
            text = "SPK"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(8), dp(5), dp(8), dp(5))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(14).toFloat()
                setColor(Color.parseColor("#334155"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                marginEnd = dp(8)
            }
            setOnClickListener {
                toggleSpeakerphone(!isSpeakerForced)
            }
        }
        speakerBtn = spk

        val stopBtn = StopCircleView(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
            setOnClickListener {
                stopRecording(showSavedToast = true)
                if (!isTestMode && AppPrefs.isAutoHide(this@FloatingRecorderService)) {
                    // Keep bubble ready until call ends or user closes it
                }
            }
        }

        pill.addView(dot)
        pill.addView(timer)
        pill.addView(spk)
        pill.addView(stopBtn)
        attachDragOnly(pill)
        recordingPill = pill

        wrapper.addView(idle)
        wrapper.addView(pill)
        rootView = wrapper

        try {
            windowManager.addView(wrapper, params)
            isBubbleShowing = true
            updateOverlayUi()
        } catch (_: Exception) {
            rootView = null
            stopSelf()
        }
    }

    private fun attachDragAndClick(view: View, onClick: () -> Unit) {
        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f
        var moved = false

        view.setOnTouchListener { _, event ->
            val params = layoutParams ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - touchX).toInt()
                    val dy = (event.rawY - touchY).toInt()
                    if (abs(dx) > 10 || abs(dy) > 10) {
                        moved = true
                    }
                    params.x = initialX + dx
                    params.y = initialY + dy
                    try {
                        rootView?.let { windowManager.updateViewLayout(it, params) }
                    } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        onClick()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun attachDragOnly(view: View) {
        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f

        view.setOnTouchListener { _, event ->
            val params = layoutParams ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = params.x
                    initialY = params.y
                    touchX = event.rawX
                    touchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    params.x = initialX + (event.rawX - touchX).toInt()
                    params.y = initialY + (event.rawY - touchY).toInt()
                    try {
                        rootView?.let { windowManager.updateViewLayout(it, params) }
                    } catch (_: Exception) {}
                    true
                }
                else -> false
            }
        }
    }

    private fun startRecording() {
        if (isRecording) return
        val hasMic = ContextCompat.checkSelfPermission(
            this, Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasMic) {
            Toast.makeText(this, "মাইক্রোফোন পারমিশন দিন (Microphone permission required)", Toast.LENGTH_LONG).show()
            return
        }

        // Upgrade foreground service type to microphone for Android 14+
        startForegroundSafe(buildNotification(true), isRecording = true)

        val dir = AppPrefs.getRecordingsDir(this)
        val ts = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val safeApp = currentAppLabel.replace(Regex("[^A-Za-z0-9_]"), "")
        val outFile = File(dir, "${ts}_${if (safeApp.isEmpty()) "Call" else safeApp}.m4a")

        val sourcesToTry = buildAudioSourceFallbackList(AppPrefs.getAudioSource(this))
        var started = false

        for (src in sourcesToTry) {
            var recorder: MediaRecorder? = null
            try {
                recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    MediaRecorder(this)
                } else {
                    @Suppress("DEPRECATION")
                    MediaRecorder()
                }
                recorder.setAudioSource(src)
                recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                recorder.setAudioSamplingRate(44100)
                recorder.setAudioEncodingBitRate(128000)
                recorder.setOutputFile(outFile.absolutePath)
                recorder.prepare()
                recorder.start()
                mediaRecorder = recorder
                currentOutputFile = outFile
                started = true
                break
            } catch (_: Exception) {
                try { recorder?.reset() } catch (_: Exception) {}
                try { recorder?.release() } catch (_: Exception) {}
                if (outFile.exists()) {
                    try { outFile.delete() } catch (_: Exception) {}
                }
            }
        }

        if (!started) {
            Toast.makeText(this, "রেকর্ডিং শুরু করা যায়নি — অন্য অডিও সোর্স চেষ্টা করুন", Toast.LENGTH_LONG).show()
            return
        }

        isRecording = true
        isCurrentlyRecording = true
        recordStartTimeMs = System.currentTimeMillis()

        if (AppPrefs.isAutoSpeaker(this)) {
            toggleSpeakerphone(true)
        } else {
            updateSpeakerUi()
        }

        updateOverlayUi()
        handler.removeCallbacks(timerRunnable)
        handler.post(timerRunnable)
        Toast.makeText(this, "রেকর্ডিং চালু হয়েছে ($currentAppLabel)", Toast.LENGTH_SHORT).show()
    }

    private fun stopRecording(showSavedToast: Boolean) {
        if (!isRecording) return
        isRecording = false
        isCurrentlyRecording = false
        handler.removeCallbacks(timerRunnable)

        val file = currentOutputFile
        try {
            mediaRecorder?.stop()
        } catch (_: Exception) {
            if (file != null && file.exists() && file.length() < 1024L) {
                try { file.delete() } catch (_: Exception) {}
            }
        }
        try {
            mediaRecorder?.reset()
            mediaRecorder?.release()
        } catch (_: Exception) {}
        mediaRecorder = null
        currentOutputFile = null

        if (isSpeakerForced) {
            toggleSpeakerphone(false)
        }

        updateOverlayUi()
        startForegroundSafe(buildNotification(false), isRecording = false)

        if (showSavedToast && file != null && file.exists() && file.length() > 1024L) {
            Toast.makeText(this, "রেকর্ডিং সেভ হয়েছে ✓", Toast.LENGTH_SHORT).show()
        }
    }

    private fun buildAudioSourceFallbackList(pref: String): List<Int> {
        return when (pref) {
            "voice_call" -> listOf(
                MediaRecorder.AudioSource.VOICE_CALL,
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                MediaRecorder.AudioSource.MIC
            )
            "voice_communication" -> listOf(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.MIC
            )
            "mic" -> listOf(
                MediaRecorder.AudioSource.MIC,
                MediaRecorder.AudioSource.VOICE_RECOGNITION
            )
            "voice_recognition" -> listOf(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.MIC
            )
            else -> listOf(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                MediaRecorder.AudioSource.MIC
            )
        }
    }

    private fun toggleSpeakerphone(enable: Boolean) {
        isSpeakerForced = enable
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (enable) {
                    val speaker = audioManager.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    if (speaker != null) {
                        audioManager.setCommunicationDevice(speaker)
                    }
                } else {
                    audioManager.clearCommunicationDevice()
                }
            }
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = enable
        } catch (_: Exception) {}
        updateSpeakerUi()
    }

    private fun updateSpeakerUi() {
        val bg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(14).toFloat()
            setColor(if (isSpeakerForced) Color.parseColor("#10B981") else Color.parseColor("#334155"))
        }
        speakerBtn?.background = bg
    }

    private fun updateOverlayUi() {
        idleContainer?.visibility = if (isRecording) View.GONE else View.VISIBLE
        recordingPill?.visibility = if (isRecording) View.VISIBLE else View.GONE
        if (!isRecording) {
            timerText?.text = "00:00"
        }
        // Keep pill inside screen width
        val params = layoutParams
        val rv = rootView
        if (params != null && rv != null) {
            val maxX = (resources.displayMetrics.widthPixels - dp(if (isRecording) 210 else 72)).coerceAtLeast(0)
            if (params.x > maxX) {
                params.x = maxX
            }
            try {
                windowManager.updateViewLayout(rv, params)
            } catch (_: Exception) {}
        }
    }

    private fun removeOverlayAndStop() {
        handler.removeCallbacks(timerRunnable)
        rootView?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Exception) {}
        }
        rootView = null
        isBubbleShowing = false
        isCurrentlyRecording = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        stopSelf()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Call Bubble Recorder",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "ভাসমান কল রেকর্ডার সার্ভিস নোটিফিকেশন"
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(recording: Boolean): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(
            this, 0, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = if (recording) "কল রেকর্ড হচ্ছে ($currentAppLabel)" else "ভাসমান রেকর্ডার প্রস্তুত ($currentAppLabel)"
        val text = if (recording) "বন্ধ করতে ভাসমান আইকনে ট্যাপ করুন" else "রেকর্ড শুরু করতে ভাসমান মাইক আইকনে ক্লিক করুন"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pi)
            .build()
    }

    private fun startForegroundSafe(notification: Notification, isRecording: Boolean) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val hasMic = ContextCompat.checkSelfPermission(
                    this, Manifest.permission.RECORD_AUDIO
                ) == PackageManager.PERMISSION_GRANTED
                val fgType = if (isRecording && hasMic) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                } else {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                }
                startForeground(NOTIFICATION_ID, notification, fgType)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            try {
                startForeground(NOTIFICATION_ID, notification)
            } catch (_: Exception) {}
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        if (isRecording) {
            stopRecording(showSavedToast = false)
        }
        rootView?.let {
            try {
                windowManager.removeView(it)
            } catch (_: Exception) {}
        }
        rootView = null
        isBubbleShowing = false
        isCurrentlyRecording = false
        super.onDestroy()
    }

    // Custom sharp canvas-drawn Mic Button
    private class MicCircleView(context: Context) : View(context) {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#E60F172A")
            style = Paint.Style.FILL
        }
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#EF4444")
            style = Paint.Style.STROKE
            strokeWidth = 6f
        }
        private val innerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#DC2626")
            style = Paint.Style.FILL
        }
        private val micPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        private val micStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeWidth = 5f
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            val r = (width.coerceAtMost(height) / 2f) - 4f

            canvas.drawCircle(cx, cy, r, bgPaint)
            ringPaint.strokeWidth = r * 0.11f
            canvas.drawCircle(cx, cy, r - ringPaint.strokeWidth / 2f, ringPaint)
            canvas.drawCircle(cx, cy, r * 0.74f, innerPaint)

            // Mic capsule
            val mw = r * 0.34f
            val mh = r * 0.52f
            val top = cy - r * 0.36f
            canvas.drawRoundRect(RectF(cx - mw / 2f, top, cx + mw / 2f, top + mh), mw / 2f, mw / 2f, micPaint)

            // Mic cradle arc
            micStroke.strokeWidth = r * 0.085f
            val arcR = r * 0.30f
            val arcRect = RectF(cx - arcR, top + r * 0.14f, cx + arcR, top + r * 0.14f + arcR * 2f)
            canvas.drawArc(arcRect, 0f, 180f, false, micStroke)

            // Stand
            val standTop = arcRect.bottom
            val standBot = standTop + r * 0.15f
            canvas.drawLine(cx, standTop, cx, standBot, micStroke)
            canvas.drawLine(cx - r * 0.18f, standBot, cx + r * 0.18f, standBot, micStroke)
        }
    }

    // Custom sharp canvas-drawn Stop Button
    private class StopCircleView(context: Context) : View(context) {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#EF4444")
            style = Paint.Style.FILL
        }
        private val sqPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            val r = width.coerceAtMost(height) / 2f
            canvas.drawCircle(cx, cy, r, bgPaint)
            val half = r * 0.38f
            canvas.drawRoundRect(RectF(cx - half, cy - half, cx + half, cy + half), 4f, 4f, sqPaint)
        }
    }
}
