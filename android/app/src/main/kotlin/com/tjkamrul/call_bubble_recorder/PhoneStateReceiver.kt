package com.tjkamrul.call_bubble_recorder

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.telephony.TelephonyManager

class PhoneStateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        if (!AppPrefs.isServiceEnabled(context) || !AppPrefs.isPhoneEnabled(context)) return
        if (!Settings.canDrawOverlays(context)) return

        val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
        when (state) {
            TelephonyManager.EXTRA_STATE_RINGING,
            TelephonyManager.EXTRA_STATE_OFFHOOK -> {
                FloatingRecorderService.showBubble(context, "PhoneCall", isTest = false)
            }
            TelephonyManager.EXTRA_STATE_IDLE -> {
                FloatingRecorderService.notifyCallEnded(context)
            }
        }
    }
}
