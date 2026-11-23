package com.pouchai.pouchai

import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Intent
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    @SuppressLint("MissingPermission")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "pouchai/trip").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val lat = call.argument<Double>("lat") ?: return@setMethodCallHandler result.error("args", "lat", null)
                    val lng = call.argument<Double>("lng") ?: return@setMethodCallHandler result.error("args", "lng", null)
                    val pts = call.argument<List<Double>>("zonePoints")?.toDoubleArray() ?: doubleArrayOf(lat, lng)
                    TrackingService.start(
                        this, lat, lng,
                        call.argument<String>("name") ?: "গন্তব্য",
                        call.argument<Double>("radius") ?: 1000.0,
                        call.argument<String>("lang") ?: "bn",
                        call.argument<String>("zoneType") ?: Zone.POINT,
                        pts,
                        call.argument<Double>("zoneRadius") ?: 0.0,
                    )
                    result.success(true)
                }
                "stop" -> { TrackingService.send(this, TrackingService.ACTION_STOP); result.success(true) }
                "state" -> result.success(
                    if (TrackingService.isRunning) TrackingService.lastState else mapOf("tracking" to false)
                )
                "locationEnabled" -> result.success(isLocationOn())
                "openLocationSettings" -> {
                    tryStart(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(null)
                }
                "lastLocation" -> lastKnown { result.success(it?.toMap()) }
                "currentLocation" -> freshLocation { result.success(it?.toMap()) }
                "isIgnoringBattery" -> {
                    val pm = getSystemService(POWER_SERVICE) as PowerManager
                    result.success(pm.isIgnoringBatteryOptimizations(packageName))
                }
                "requestIgnoreBattery" -> {
                    tryStart(
                        Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                            .setData(Uri.parse("package:$packageName"))
                    )
                    result.success(null)
                }
                "canFullScreen" -> {
                    if (Build.VERSION.SDK_INT >= 34) {
                        val nm = getSystemService(android.app.NotificationManager::class.java)
                        result.success(nm.canUseFullScreenIntent())
                    } else result.success(true)
                }
                "openFullScreenSettings" -> {
                    if (Build.VERSION.SDK_INT >= 34) {
                        tryStart(
                            Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT)
                                .setData(Uri.parse("package:$packageName"))
                        )
                    }
                    result.success(null)
                }
                "isXiaomi" -> result.success(
                    Build.MANUFACTURER.lowercase().let { it.contains("xiaomi") || it.contains("redmi") || it.contains("poco") }
                )
                "openAutostart" -> {
                    // Xiaomi/Redmi/POCO kill background apps unless "Autostart" is on.
                    val miui = Intent().setComponent(
                        ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")
                    )
                    if (!tryStart(miui)) {
                        tryStart(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(Uri.parse("package:$packageName")))
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "pouchai/updates").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                TrackingService.listener = { events.success(it) }
                TrackingService.lastState?.takeIf { TrackingService.isRunning }?.let { events.success(it) }
            }
            override fun onCancel(arguments: Any?) { TrackingService.listener = null }
        })
    }

    private fun tryStart(i: Intent): Boolean = try {
        startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    } catch (_: Exception) { false }

    private fun isLocationOn(): Boolean =
        LocationManagerCompat.isLocationEnabled(getSystemService(LOCATION_SERVICE) as LocationManager)

    private fun Location.toMap() = mapOf(
        "lat" to latitude, "lng" to longitude, "accuracy" to accuracy.toDouble(),
        "ageSec" to ((SystemClock.elapsedRealtimeNanos() - elapsedRealtimeNanos) / 1_000_000_000L).toDouble(),
    )

    /** Newest cached fix from Fused, else from any Android provider. Instant; may be old. */
    @SuppressLint("MissingPermission")
    private fun lastKnown(done: (Location?) -> Unit) {
        val fallback = {
            val lm = getSystemService(LOCATION_SERVICE) as LocationManager
            val best = try {
                lm.getProviders(true).mapNotNull { lm.getLastKnownLocation(it) }
                    .maxByOrNull { it.elapsedRealtimeNanos }
            } catch (_: SecurityException) { null }
            done(best)
        }
        try {
            LocationServices.getFusedLocationProviderClient(this).lastLocation
                .addOnSuccessListener { if (it != null) done(it) else fallback() }
                .addOnFailureListener { fallback() }
        } catch (_: SecurityException) { done(null) }
    }

    /**
     * A fresh high-accuracy fix (GPS allowed), giving up after 20 s. If nothing arrives
     * it falls back to the cached fix so the caller always gets an answer once.
     */
    @SuppressLint("MissingPermission")
    private fun freshLocation(done: (Location?) -> Unit) {
        var answered = false
        val reply = { l: Location? -> if (!answered) { answered = true; done(l) } }
        val giveUp = Runnable { lastKnown(reply) }
        val handler = Handler(Looper.getMainLooper())
        handler.postDelayed(giveUp, 22_000)
        try {
            val req = CurrentLocationRequest.Builder()
                .setPriority(Priority.PRIORITY_HIGH_ACCURACY)
                .setDurationMillis(20_000)
                .setMaxUpdateAgeMillis(30_000)
                .build()
            LocationServices.getFusedLocationProviderClient(this).getCurrentLocation(req, null)
                .addOnSuccessListener { loc ->
                    handler.removeCallbacks(giveUp)
                    if (loc != null) reply(loc) else lastKnown(reply)
                }
                .addOnFailureListener {
                    handler.removeCallbacks(giveUp)
                    lastKnown(reply)
                }
        } catch (_: SecurityException) {
            handler.removeCallbacks(giveUp)
            reply(null)
        }
    }
}
