package com.nightshift.night_shift

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.telephony.SmsManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Emergency actions Flutter plugins don't cover: placing a call directly (ACTION_CALL;
 * url_launcher's tel: only opens the dialler) and sending SMS without a compose screen.
 * Both need runtime permissions, requested together.
 */
class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null
    private var savedAlarmVolume: Int? = null
    private var screenWake: PowerManager.WakeLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Keep monitoring (and the alarm logic) running when the screen goes off.
        startForegroundService(Intent(this, MonitorService::class.java))
    }

    override fun onDestroy() {
        if (isFinishing) {
            stopService(Intent(this, MonitorService::class.java))
            alarmOff()
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "night_shift/alarm").setMethodCallHandler { call, result ->
            when (call.method) {
                "alarmOn" -> {
                    alarmOn(
                        call.argument<String>("title").orEmpty(),
                        call.argument<String>("body").orEmpty(),
                        call.argument<Boolean>("loud") ?: true,
                    )
                    result.success(null)
                }
                "alarmOff" -> {
                    alarmOff()
                    result.success(null)
                }
                // Crib camera station: the screen must stay on or the camera stops.
                "keepScreenOn" -> {
                    val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.argument<Boolean>("on") == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                // Both switches an alarm needs to take over the screen. Opens the settings page for the
                // first one still off (one page per launch, so the parent is never stacked two deep).
                "ensureFullScreenAlerts" -> {
                    val fullScreen = canFullScreen()
                    val overlay = Settings.canDrawOverlays(this)
                    val page = when {
                        !fullScreen -> Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT
                        !overlay -> Settings.ACTION_MANAGE_OVERLAY_PERMISSION
                        else -> null
                    }
                    page?.let { runCatching { startActivity(Intent(it, Uri.parse("package:$packageName"))) } }
                    result.success(mapOf("fullScreen" to fullScreen, "overlay" to overlay))
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "night_shift/emergency").setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> {
                    val missing = PERMISSIONS.filterNot(::granted)
                    when {
                        missing.isEmpty() -> result.success(status())
                        pendingPermission != null -> result.success(status()) // a prompt is already showing
                        else -> {
                            pendingPermission = result
                            requestPermissions(missing.toTypedArray(), REQUEST_CODE)
                        }
                    }
                }
                "call" -> {
                    val number = call.argument<String>("number")
                    if (number.isNullOrBlank() || !granted(Manifest.permission.CALL_PHONE)) {
                        result.success(false)
                    } else {
                        result.success(runCatching {
                            startActivity(Intent(Intent.ACTION_CALL, Uri.fromParts("tel", number, null)))
                        }.isSuccess)
                    }
                }
                "sendSms" -> {
                    val numbers = call.argument<List<String>>("numbers").orEmpty()
                    val text = call.argument<String>("text").orEmpty()
                    if (!granted(Manifest.permission.SEND_SMS) || text.isBlank()) {
                        result.success(emptyList<String>())
                    } else {
                        val sms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            getSystemService(SmsManager::class.java)
                        } else {
                            @Suppress("DEPRECATION") SmsManager.getDefault()
                        }
                        // Returns the numbers handed to the SMS service. Delivery isn't confirmed.
                        result.success(numbers.filter { n ->
                            runCatching { sms.sendMultipartTextMessage(n, null, sms.divideMessage(text), null, null) }.isSuccess
                        })
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Makes an alarm impossible to sleep through: alarm volume to maximum (restored on dismiss),
     * the screen switched on, the app shown over the lock screen, and a full-screen alarm
     * notification for when another app is in front.
     */
    private fun alarmOn(title: String, body: String, loud: Boolean) {
        if (loud) {
            val audio = getSystemService(AudioManager::class.java)
            if (savedAlarmVolume == null) savedAlarmVolume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
            audio.setStreamVolume(AudioManager.STREAM_ALARM, audio.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
            AlarmSound.start(this)
        }
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        // With "Display over other apps" Android lets the app bring itself to the front from the
        // background, so the alarm takes over the screen even while another app is in use.
        if (Settings.canDrawOverlays(this)) {
            runCatching {
                startActivity(
                    Intent(this, MainActivity::class.java).addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP,
                    ),
                )
            }
        }
        if (screenWake == null) {
            @Suppress("DEPRECATION") // the only way to switch the screen on from a background alarm
            screenWake = getSystemService(PowerManager::class.java).newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                "nightshift:alarm",
            ).apply { acquire(10 * 60 * 1000L) }
        }
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(ALARM_CHANNEL, "Alarms", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "No breathing, heart rate, temperature and emergency alarms"
                setSound(null, null) // the app plays its own alarm sound on the alarm stream
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        val open = PendingIntent.getActivity(
            this, 2,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        nm.notify(
            ALARM_ID,
            Notification.Builder(this, ALARM_CHANNEL)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setCategory(Notification.CATEGORY_ALARM)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setFullScreenIntent(open, true)
                .setContentIntent(open)
                .setOngoing(true)
                .build(),
        )
    }

    private fun canFullScreen(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            getSystemService(NotificationManager::class.java).canUseFullScreenIntent()

    private fun alarmOff() {
        AlarmSound.stop(this)
        savedAlarmVolume?.let { getSystemService(AudioManager::class.java).setStreamVolume(AudioManager.STREAM_ALARM, it, 0) }
        savedAlarmVolume = null
        screenWake?.takeIf { it.isHeld }?.release()
        screenWake = null
        setShowWhenLocked(false)
        setTurnScreenOn(false)
        getSystemService(NotificationManager::class.java).cancel(ALARM_ID)
    }

    private fun granted(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun status() = mapOf(
        "call" to granted(Manifest.permission.CALL_PHONE),
        "sms" to granted(Manifest.permission.SEND_SMS),
    )

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CODE) {
            pendingPermission?.success(status())
            pendingPermission = null
        }
    }

    private companion object {
        const val REQUEST_CODE = 4211
        const val ALARM_CHANNEL = "alarms"
        const val ALARM_ID = 7002
        val PERMISSIONS = listOf(Manifest.permission.CALL_PHONE, Manifest.permission.SEND_SMS)
    }
}
