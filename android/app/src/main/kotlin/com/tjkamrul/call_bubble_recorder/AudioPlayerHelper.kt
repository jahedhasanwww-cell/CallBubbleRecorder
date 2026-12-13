package com.tjkamrul.call_bubble_recorder

import android.media.AudioAttributes
import android.media.MediaPlayer
import java.io.File

class AudioPlayerHelper {
    private var mediaPlayer: MediaPlayer? = null
    private var currentPath: String? = null
    private var isPrepared = false

    fun play(path: String): Boolean {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return false
        stop()
        return try {
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            mp.setDataSource(path)
            mp.prepare()
            mp.start()
            mp.setOnCompletionListener {
                try {
                    it.seekTo(0)
                } catch (_: Exception) {}
            }
            mediaPlayer = mp
            currentPath = path
            isPrepared = true
            true
        } catch (e: Exception) {
            stop()
            false
        }
    }

    fun pause() {
        try {
            if (isPrepared && mediaPlayer?.isPlaying == true) {
                mediaPlayer?.pause()
            }
        } catch (_: Exception) {}
    }

    fun resume() {
        try {
            if (isPrepared && mediaPlayer?.isPlaying == false) {
                mediaPlayer?.start()
            }
        } catch (_: Exception) {}
    }

    fun seekTo(ms: Int) {
        try {
            if (isPrepared) {
                mediaPlayer?.seekTo(ms.coerceAtLeast(0))
            }
        } catch (_: Exception) {}
    }

    fun stop() {
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
        currentPath = null
        isPrepared = false
    }

    fun getState(): Map<String, Any?> {
        val mp = mediaPlayer
        return if (mp != null && isPrepared) {
            val playing = try { mp.isPlaying } catch (_: Exception) { false }
            val pos = try { mp.currentPosition } catch (_: Exception) { 0 }
            val dur = try { mp.duration } catch (_: Exception) { 0 }
            mapOf(
                "isPlaying" to playing,
                "positionMs" to pos,
                "durationMs" to dur,
                "currentPath" to currentPath
            )
        } else {
            mapOf(
                "isPlaying" to false,
                "positionMs" to 0,
                "durationMs" to 0,
                "currentPath" to null
            )
        }
    }
}
