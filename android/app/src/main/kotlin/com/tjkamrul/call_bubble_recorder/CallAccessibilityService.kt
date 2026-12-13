package com.tjkamrul.call_bubble_recorder

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.telephony.TelephonyManager
import android.view.accessibility.AccessibilityEvent

class CallAccessibilityService : AccessibilityService() {

    private lateinit var audioManager: AudioManager
    private lateinit var telephonyManager: TelephonyManager
    private lateinit var powerManager: PowerManager
    private val handler = Handler(Looper.getMainLooper())

    private var lastDetectedAppLabel: String = "Call"
    private var lastVoipActiveTimestamp: Long = 0L
    private var isCallActive: Boolean = false
    private var idleCounter: Int = 0
    private var modeChangedListener: Any? = null

    private val callScreenKeywords = listOf(
        "voip", "incall", "callactivity", "videocall", "audiocall",
        "avcall", "callscreen", "voipcall", "callui", "rtc", "ringing"
    )

    private val monitorRunnable = object : Runnable {
        override fun run() {
            try {
                if (powerManager.isInteractive || isCallActive) {
                    evaluateAudioAndCallState()
                }
            } catch (_: Exception) {
            }
            val delay = if (isCallActive) 1200L else 2000L
            handler.postDelayed(this, delay)
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val listener = AudioManager.OnModeChangedListener { mode ->
                    handler.post { handleAudioMode(mode) }
                }
                audioManager.addOnModeChangedListener(mainExecutor, listener)
                modeChangedListener = listener
            } catch (_: Exception) {
            }
        }

        handler.removeCallbacks(monitorRunnable)
        handler.postDelayed(monitorRunnable, 1500L)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        if (!AppPrefs.isServiceEnabled(this)) return
        if (!Settings.canDrawOverlays(this)) return

        val pkg = event.packageName?.toString() ?: return
        val cls = event.className?.toString()?.lowercase() ?: ""
        val appLabel = AppPrefs.getAppLabelForPackage(this, pkg)

        if (appLabel != null) {
            lastDetectedAppLabel = appLabel
            lastVoipActiveTimestamp = System.currentTimeMillis()
        }

        // 1. Check if a known calling app opened a call screen
        if (appLabel != null && callScreenKeywords.any { cls.contains(it) }) {
            triggerCallBubble(appLabel)
            return
        }

        // 2. Check incoming/ongoing call notifications from WhatsApp / IMO / Messenger / Telegram
        if (appLabel != null && event.eventType == AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) {
            val text = event.text.joinToString(" ").lowercase()
            if (text.contains("call") || text.contains("calling") || text.contains("ringing") || text.contains("কল")) {
                triggerCallBubble(appLabel)
                return
            }
        }

        // 3. Check live audio mode whenever a monitored app window updates
        if (appLabel != null) {
            val mode = audioManager.mode
            if (isCallAudioMode(mode)) {
                triggerCallBubble(appLabel)
            }
        }
    }

    private fun handleAudioMode(mode: Int) {
        if (!AppPrefs.isServiceEnabled(this)) return
        if (!Settings.canDrawOverlays(this)) return

        if (isCallAudioMode(mode)) {
            val label = resolveBestAppLabel(mode)
            if (label != null) {
                triggerCallBubble(label)
            }
        } else if (isCallActive) {
            evaluateAudioAndCallState()
        }
    }

    private fun evaluateAudioAndCallState() {
        if (!AppPrefs.isServiceEnabled(this)) return

        val mode = audioManager.mode
        val simInCall = isSimCallActive()

        if (simInCall && AppPrefs.isPhoneEnabled(this)) {
            idleCounter = 0
            triggerCallBubble("PhoneCall")
            return
        }

        if (isCallAudioMode(mode)) {
            idleCounter = 0
            val label = resolveBestAppLabel(mode)
            if (label != null) {
                triggerCallBubble(label)
            }
            return
        }

        if (isCallActive) {
            idleCounter++
            if (idleCounter >= 2) {
                isCallActive = false
                idleCounter = 0
                FloatingRecorderService.notifyCallEnded(this)
            }
        }
    }

    private fun resolveBestAppLabel(mode: Int): String? {
        if (isSimCallActive() || mode == AudioManager.MODE_IN_CALL) {
            return if (AppPrefs.isPhoneEnabled(this)) "PhoneCall" else null
        }
        val recent = (System.currentTimeMillis() - lastVoipActiveTimestamp) < 120_000L
        return if (recent) lastDetectedAppLabel else "Call"
    }

    private fun isCallAudioMode(mode: Int): Boolean {
        return mode == AudioManager.MODE_RINGTONE ||
            mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION
    }

    private fun isSimCallActive(): Boolean {
        return try {
            @Suppress("DEPRECATION")
            val state = telephonyManager.callState
            state == TelephonyManager.CALL_STATE_RINGING || state == TelephonyManager.CALL_STATE_OFFHOOK
        } catch (_: SecurityException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun triggerCallBubble(appLabel: String) {
        idleCounter = 0
        if (!isCallActive) {
            isCallActive = true
            FloatingRecorderService.showBubble(this, appLabel, isTest = false)
        }
    }

    override fun onInterrupt() {
        // Required override
    }

    override fun onDestroy() {
        handler.removeCallbacks(monitorRunnable)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && modeChangedListener != null) {
            try {
                audioManager.removeOnModeChangedListener(modeChangedListener as AudioManager.OnModeChangedListener)
            } catch (_: Exception) {
            }
        }
        super.onDestroy()
    }
}
