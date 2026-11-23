package com.pouchai.pouchai

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.ServiceInfo
import android.location.Location
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * Foreground service that watches the phone's location and rings an alarm once the phone
 * is within [radius] metres of the chosen zone (a point, a circle or a polygon).
 * It keeps running when the app is swiped away and the screen is locked, and restores the
 * trip from saved prefs if the system restarts it.
 */
class TrackingService : Service() {

    companion object {
        private const val TAG = "PouchaiTracking"

        const val ACTION_START = "com.pouchai.START"
        const val ACTION_STOP = "com.pouchai.STOP"
        const val ACTION_DISMISS = "com.pouchai.DISMISS"
        /** Debug builds only: `adb shell am broadcast -a com.pouchai.DEBUG_LOCATION --ed lat X --ed lng Y` */
        const val ACTION_DEBUG_LOCATION = "com.pouchai.DEBUG_LOCATION"

        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val EXTRA_NAME = "name"
        const val EXTRA_RADIUS = "radius"
        const val EXTRA_LANG = "lang"
        const val EXTRA_ZONE_TYPE = "zoneType"
        const val EXTRA_ZONE_POINTS = "zonePoints"
        const val EXTRA_ZONE_RADIUS = "zoneRadius"

        private const val CH_TRACK = "pouchai_tracking"
        private const val CH_ALARM = "pouchai_alarm_v1"
        private const val NOTIF_TRACK = 1001
        private const val PREFS = "pouchai_trip"

        @Volatile var isRunning = false
        @Volatile var isAlarming = false
        @Volatile var lastState: Map<String, Any?>? = null
        var listener: ((Map<String, Any?>) -> Unit)? = null

        private val main = Handler(Looper.getMainLooper())

        fun emit(state: Map<String, Any?>) {
            lastState = state
            main.post { listener?.invoke(state) }
        }

        fun start(
            ctx: Context, lat: Double, lng: Double, name: String, radius: Double, lang: String,
            zoneType: String, zonePoints: DoubleArray, zoneRadius: Double,
        ) {
            val i = Intent(ctx, TrackingService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_LAT, lat)
                putExtra(EXTRA_LNG, lng)
                putExtra(EXTRA_NAME, name)
                putExtra(EXTRA_RADIUS, radius)
                putExtra(EXTRA_LANG, lang)
                putExtra(EXTRA_ZONE_TYPE, zoneType)
                putExtra(EXTRA_ZONE_POINTS, zonePoints)
                putExtra(EXTRA_ZONE_RADIUS, zoneRadius)
            }
            ContextCompat.startForegroundService(ctx, i)
        }

        fun send(ctx: Context, action: String) {
            if (!isRunning) return
            ctx.startService(Intent(ctx, TrackingService::class.java).setAction(action))
        }
    }

    private lateinit var fused: FusedLocationProviderClient
    private var destLat = 0.0
    private var destLng = 0.0
    private var destName = ""
    private var radius = 1000.0
    private var zone = Zone.point(0.0, 0.0)
    private var en = false

    /** Bangla or English, following the app language chosen in Flutter. */
    private fun t(bn: String, enText: String) = if (en) enText else bn
    private var startDistance = -1.0
    private var currentInterval = 0L

    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var savedAlarmVolume = -1
    private var debugReceiver: BroadcastReceiver? = null

    private val callback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            result.lastLocation?.let { onLocation(it) }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        fused = LocationServices.getFusedLocationProviderClient(this)
        createChannels()
        registerDebugReceiver()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP, ACTION_DISMISS -> { finish(); return START_NOT_STICKY }
            ACTION_START -> {
                destLat = intent.getDoubleExtra(EXTRA_LAT, 0.0)
                destLng = intent.getDoubleExtra(EXTRA_LNG, 0.0)
                destName = intent.getStringExtra(EXTRA_NAME) ?: "Destination"
                radius = intent.getDoubleExtra(EXTRA_RADIUS, 1000.0)
                en = intent.getStringExtra(EXTRA_LANG) == "en"
                zone = Zone.of(
                    intent.getStringExtra(EXTRA_ZONE_TYPE),
                    intent.getDoubleArrayExtra(EXTRA_ZONE_POINTS),
                    intent.getDoubleExtra(EXTRA_ZONE_RADIUS, 0.0),
                    destLat, destLng,
                )
                startDistance = -1.0
                stopAlarmSound()
                saveTrip()
            }
            else -> {
                // Restarted by the system after being killed — restore the trip.
                if (!restoreTrip()) { stopSelf(); return START_NOT_STICKY }
                Log.i(TAG, "Restored trip after restart: $destName")
            }
        }

        createChannels()
        val notif = trackingNotification(t("লোকেশন খোঁজা হচ্ছে…", "Finding your location…"), 0)
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
        try {
            ServiceCompat.startForeground(this, NOTIF_TRACK, notif, type)
        } catch (e: Exception) {
            Log.e(TAG, "startForeground failed", e)
            stopSelf(); return START_NOT_STICKY
        }
        isRunning = true
        isAlarming = false
        currentInterval = 0L
        requestUpdates(10_000L)
        emit(state(null))
        return START_STICKY
    }

    /** Swiping the app away from Recents must NOT stop the trip. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "Task removed — service keeps running (alarming=$isAlarming)")
        super.onTaskRemoved(rootIntent)
    }

    // ---------------------------------------------------------------- location

    @SuppressLint("MissingPermission")
    private fun requestUpdates(interval: Long) {
        if (interval == currentInterval) return
        currentInterval = interval
        fused.removeLocationUpdates(callback)
        val req = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, interval)
            .setMinUpdateIntervalMillis(interval / 2)
            .setWaitForAccurateLocation(false)
            .build()
        try {
            fused.requestLocationUpdates(req, callback, Looper.getMainLooper())
        } catch (e: SecurityException) {
            Log.e(TAG, "Location permission lost", e)
            finish()
        }
    }

    private fun onLocation(loc: Location) {
        if (isAlarming || !isRunning) return
        val dist = zone.distanceFrom(loc.latitude, loc.longitude)
        if (startDistance < 0 || dist > startDistance) startDistance = dist

        // Poll faster as we get closer — saves battery on long trips.
        val remaining = dist - radius
        requestUpdates(
            when {
                remaining > 30_000 -> 45_000L
                remaining > 10_000 -> 20_000L
                remaining > 3_000 -> 10_000L
                else -> 4_000L
            }
        )

        if (dist <= radius) {
            triggerAlarm(dist)
            emit(state(loc, dist))
            return
        }

        val span = (startDistance - radius).coerceAtLeast(1.0)
        val progress = (((startDistance - dist) / span) * 100).toInt().coerceIn(0, 100)
        notify(NOTIF_TRACK, trackingNotification(t("আর ${formatDistance(remaining)} বাকি", "${formatDistance(remaining)} to go"), progress))
        emit(state(loc, dist))
    }

    private fun state(loc: Location?, dist: Double? = null): Map<String, Any?> = mapOf(
        "tracking" to true,
        "alarming" to isAlarming,
        "destLat" to destLat,
        "destLng" to destLng,
        "destName" to destName,
        "radius" to radius,
        "distance" to dist,
        "startDistance" to if (startDistance < 0) null else startDistance,
        "lat" to loc?.latitude,
        "lng" to loc?.longitude,
        "speed" to loc?.speed?.toDouble(),
        "zoneType" to zone.type,
        "zonePoints" to zone.pointsAsList(),
        "zoneRadius" to zone.circleRadius,
    )

    /** Lets `adb` feed fake positions into debug builds to test the alarm without travelling. */
    private fun registerDebugReceiver() {
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!debuggable) return
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                val lat = i.getDoubleExtra("lat", Double.NaN)
                val lng = i.getDoubleExtra("lng", Double.NaN)
                if (lat.isNaN() || lng.isNaN()) return
                Log.i(TAG, "DEBUG location $lat,$lng")
                onLocation(Location("debug").apply { latitude = lat; longitude = lng })
            }
        }
        ContextCompat.registerReceiver(this, r, IntentFilter(ACTION_DEBUG_LOCATION), ContextCompat.RECEIVER_EXPORTED)
        debugReceiver = r
    }

    // ------------------------------------------------------------------- alarm

    private fun triggerAlarm(dist: Double) {
        isAlarming = true
        fused.removeLocationUpdates(callback)
        Log.i(TAG, "ALARM: within ${dist.toInt()} m of $destName")

        val pm = getSystemService(POWER_SERVICE) as PowerManager
        @Suppress("DEPRECATION")
        wakeLock = pm.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
            "pouchai:alarm"
        ).apply { acquire(10 * 60 * 1000L) }

        ensureAudibleVolume()
        startVibration()
        startSound()

        val full = PendingIntent.getActivity(
            this, 2, alarmActivityIntent(),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val text = if (dist <= 0.0)
            t("আপনি $destName এলাকার ভেতরে। এখনই নামার প্রস্তুতি নিন।", "You're inside $destName. Get ready to get off.")
        else
            t("$destName — ${formatDistance(dist)} দূরে। এখনই নামার প্রস্তুতি নিন।", "$destName is ${formatDistance(dist)} away. Get ready to get off.")
        val n = NotificationCompat.Builder(this, CH_ALARM)
            .setSmallIcon(android.R.drawable.ic_dialog_map)
            .setContentTitle(t("আপনি পৌঁছে গেছেন! 🚏", "You're almost there! 🚏"))
            .setContentText(text)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setFullScreenIntent(full, true)
            .setContentIntent(full)
            .setOngoing(true)
            .setColor(0xFF6C4DFF.toInt())
            .addAction(0, t("থামান", "Stop"), servicePending(ACTION_DISMISS, 3))
            .build()
        notify(NOTIF_TRACK, n)

        // Works when allowed (screen on / app visible); otherwise the full-screen intent opens it.
        try { startActivity(alarmActivityIntent()) } catch (e: Exception) { Log.w(TAG, "Direct alarm launch blocked", e) }
    }

    private fun alarmActivityIntent() = Intent(this, AlarmActivity::class.java).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
        putExtra(EXTRA_NAME, destName)
        putExtra(EXTRA_LANG, if (en) "en" else "bn")
    }

    /** If the alarm stream is muted or very low, raise it for the alarm and restore it afterwards. */
    private fun ensureAudibleVolume() {
        try {
            val am = getSystemService(AUDIO_SERVICE) as AudioManager
            val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            val cur = am.getStreamVolume(AudioManager.STREAM_ALARM)
            val min = (max * 0.7).toInt().coerceAtLeast(1)
            if (cur < min) {
                savedAlarmVolume = cur
                am.setStreamVolume(AudioManager.STREAM_ALARM, min, 0)
            }
        } catch (e: Exception) { Log.w(TAG, "Could not adjust alarm volume", e) }
    }

    private fun restoreVolume() {
        if (savedAlarmVolume < 0) return
        try {
            (getSystemService(AUDIO_SERVICE) as AudioManager)
                .setStreamVolume(AudioManager.STREAM_ALARM, savedAlarmVolume, 0)
        } catch (_: Exception) {}
        savedAlarmVolume = -1
    }

    private fun startVibration() {
        vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(VIBRATOR_SERVICE) as Vibrator
        }
        val pattern = longArrayOf(0, 800, 400, 800, 400, 1200, 800)
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        @Suppress("DEPRECATION")
        vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0), attrs)
    }

    private fun startSound() {
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                setDataSource(this@TrackingService, uri)
                isLooping = true
                prepare()
                start()
            }
        } catch (e: Exception) { Log.w(TAG, "Alarm sound failed; vibration still on", e) }
    }

    private fun stopAlarmSound() {
        try { player?.stop() } catch (_: Exception) {}
        player?.release(); player = null
        vibrator?.cancel(); vibrator = null
        wakeLock?.let { if (it.isHeld) it.release() }; wakeLock = null
        restoreVolume()
    }

    private fun finish() {
        stopAlarmSound()
        fused.removeLocationUpdates(callback)
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().clear().apply()
        isRunning = false
        isAlarming = false
        emit(mapOf("tracking" to false, "alarming" to false))
        AlarmActivity.closeIfOpen()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        stopAlarmSound()
        fused.removeLocationUpdates(callback)
        debugReceiver?.let { try { unregisterReceiver(it) } catch (_: Exception) {} }
        isRunning = false
        super.onDestroy()
    }

    // ----------------------------------------------------------- notifications

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CH_TRACK, t("যাত্রা ট্র্যাকিং", "Trip tracking"), NotificationManager.IMPORTANCE_LOW).apply {
                description = t("গন্তব্যের দূরত্ব দেখায়", "Shows distance to your stop")
                setShowBadge(false)
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_ALARM, t("গন্তব্য অ্যালার্ম", "Destination alarm"), NotificationManager.IMPORTANCE_HIGH).apply {
                description = t("গন্তব্যের কাছে এলে বাজে", "Rings when you are near your stop")
                setSound(null, null) // sound is played by MediaPlayer on the alarm stream
                enableVibration(false)
                setBypassDnd(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
    }

    private fun trackingNotification(text: String, progress: Int): Notification {
        val open = PendingIntent.getActivity(
            this, 1, Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CH_TRACK)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle("🚌 $destName")
            .setContentText(text)
            .setSubText(t("নিশ্চিন্তে ঘুমান", "Sleep easy"))
            .setProgress(100, progress, false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setColor(0xFF6C4DFF.toInt())
            .setContentIntent(open)
            .addAction(0, t("যাত্রা বাতিল", "Cancel trip"), servicePending(ACTION_STOP, 4))
            .build()
    }

    private fun servicePending(action: String, code: Int): PendingIntent =
        PendingIntent.getService(
            this, code, Intent(this, TrackingService::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    private fun notify(id: Int, n: Notification) {
        try { getSystemService(NotificationManager::class.java).notify(id, n) } catch (_: SecurityException) {}
    }

    private fun formatDistance(m: Double): String =
        if (m >= 1000) String.format("%.1f %s", m / 1000, t("কিমি", "km")) else "${m.toInt()} ${t("মিটার", "m")}"

    // ------------------------------------------------------------- persistence

    private fun saveTrip() {
        getSharedPreferences(PREFS, MODE_PRIVATE).edit()
            .putString("lat", destLat.toString())
            .putString("lng", destLng.toString())
            .putString("name", destName)
            .putString("radius", radius.toString())
            .putBoolean("en", en)
            .putString("zoneType", zone.type)
            .putString("zonePoints", zone.serialize())
            .putString("zoneRadius", zone.circleRadius.toString())
            .apply()
    }

    private fun restoreTrip(): Boolean {
        val p = getSharedPreferences(PREFS, MODE_PRIVATE)
        destLat = p.getString("lat", null)?.toDoubleOrNull() ?: return false
        destLng = p.getString("lng", null)?.toDoubleOrNull() ?: return false
        destName = p.getString("name", "Destination") ?: "Destination"
        radius = p.getString("radius", null)?.toDoubleOrNull() ?: 1000.0
        en = p.getBoolean("en", false)
        val pts = p.getString("zonePoints", null)
            ?.split(",")?.mapNotNull { it.toDoubleOrNull() }?.toDoubleArray()
        zone = Zone.of(
            p.getString("zoneType", null), pts,
            p.getString("zoneRadius", null)?.toDoubleOrNull() ?: 0.0,
            destLat, destLng,
        )
        return true
    }
}
