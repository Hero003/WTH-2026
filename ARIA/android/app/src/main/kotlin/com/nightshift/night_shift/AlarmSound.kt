package com.nightshift.night_shift

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.VibratorManager

/**
 * The alarm itself, played the way alarm-clock apps do: natively, on the alarm stream, looping
 * until dismissed. Owned by the process (not the Flutter screen), so it keeps ringing with the
 * screen off, the phone locked, or the app in the background.
 */
object AlarmSound {
    private var player: MediaPlayer? = null
    private var vibrating = false

    fun start(context: Context) {
        val app = context.applicationContext
        if (player == null) {
            player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                setDataSource(app, Uri.parse("android.resource://${app.packageName}/${R.raw.night_shift_alarm}"))
                isLooping = true
                prepare()
                start()
            }
        }
        if (!vibrating) {
            val vibrator = app.getSystemService(VibratorManager::class.java).defaultVibrator
            val pattern = VibrationEffect.createWaveform(longArrayOf(0, 800, 400), 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                vibrator.vibrate(pattern, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_ALARM))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(pattern, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            }
            vibrating = true
        }
    }

    fun stop(context: Context) {
        player?.run {
            runCatching { stop() }
            release()
        }
        player = null
        if (vibrating) {
            context.applicationContext.getSystemService(VibratorManager::class.java).defaultVibrator.cancel()
            vibrating = false
        }
    }
}
