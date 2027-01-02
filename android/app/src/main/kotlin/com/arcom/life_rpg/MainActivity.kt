package com.arcom.life_rpg

import android.Manifest
import android.app.AppOpsManager
import android.appwidget.AppWidgetManager
import android.app.usage.UsageStatsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.arcom.life_rpg/widget"
    private val AUTO_VERIFY_CHANNEL = "com.arcom.life_rpg/auto_verify"
    private val LOCATION_CHANNEL = "com.arcom.life_rpg/location"
    private val LOCATION_EVENTS_CHANNEL = "com.arcom.life_rpg/location_events"
    private val ACTIVITY_RECOGNITION_REQUEST = 4311
    private val LOCATION_PERMISSION_REQUEST = 4312
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingLocationResult: MethodChannel.Result? = null
    private var locationEventSink: EventChannel.EventSink? = null
    private var locationListener: LocationListener? = null
    private val backgroundExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    // Capteur de pas gardé actif après le premier relevé (capteur basse
    // consommation) : les contrôles suivants sont immédiats, même immobile.
    private var stepSensorListener: SensorEventListener? = null
    private var latestStepTotal: Int? = null
    private val pendingStepResults = mutableListOf<PendingStepResult>()

    private class PendingStepResult(
        val result: MethodChannel.Result,
        val timeout: Runnable,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        setupAutoVerifyChannel(flutterEngine)
        setupLocationChannel(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialAction" -> {
                    val action = intent?.action
                    val questId = intent?.getStringExtra("quest_id")
                    if (action == "com.arcom.life_rpg.TOGGLE_QUEST" && questId != null) {
                        result.success("TOGGLE_QUEST:$questId")
                    } else {
                        result.success(action)
                    }
                }
                "updateWidget" -> {
                    val level = call.argument<String>("level")
                    val streak = call.argument<String>("streak")
                    val coins = call.argument<String>("coins")
                    updateWidget(QuestWidget::class.java) { context, manager, id ->
                        QuestWidget.updateAppWidget(context, manager, id, level, streak, coins)
                    }
                    result.success(true)
                }
                "updateProgressWidget" -> {
                    val level = call.argument<String>("level")
                    val xp = call.argument<String>("xp")
                    val xpForCurrent = call.argument<String>("xpForCurrent")
                    val xpForNext = call.argument<String>("xpForNext")
                    val streak = call.argument<String>("streak")
                    val coins = call.argument<String>("coins")
                    val title = call.argument<String>("title")
                    updateWidget(ProgressWidget::class.java) { context, manager, id ->
                        ProgressWidget.updateAppWidget(context, manager, id, level, xp, xpForCurrent, xpForNext, streak, coins, title)
                    }
                    result.success(true)
                }
                "updateDailyQuestsWidget" -> {
                    val quests = call.argument<String>("quests")
                    updateWidget(DailyQuestWidget::class.java) { context, manager, id ->
                        DailyQuestWidget.updateAppWidget(context, manager, id, quests)
                    }
                    result.success(true)
                }
                "updateCalendarWidget" -> {
                    val year = call.argument<String>("year")
                    val month = call.argument<String>("month")
                    val todayDay = call.argument<String>("todayDay")
                    val quests = call.argument<String>("quests")
                    updateWidget(CalendarWidget::class.java) { context, manager, id ->
                        CalendarWidget.updateAppWidget(context, manager, id, year, month, todayDay, quests)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    // ===== Vérification automatique des quêtes =====
    // Toutes les méthodes ci-dessous sont appelées à la demande de
    // l'utilisateur : aucune autorisation n'est demandée au démarrage.

    private fun setupAutoVerifyChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUTO_VERIFY_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "stepsToday" -> readStepsToday(result)
                        "requestActivityRecognition" -> requestActivityRecognition(result)
                        "hasUsageAccess" -> result.success(hasUsageAccess())
                        "requestUsageAccess" -> {
                            openUsageAccessSettings()
                            result.success(true)
                        }
                        "appUsageMinutesToday" -> {
                            val pkg = call.argument<String>("package") ?: ""
                            backgroundExecutor.execute {
                                val minutes: Int? = try {
                                    appUsageMinutesToday(pkg)
                                } catch (_: Exception) {
                                    null
                                }
                                mainHandler.post { result.success(minutes) }
                            }
                        }
                        "appStreak" -> {
                            val pkg = call.argument<String>("package") ?: ""
                            backgroundExecutor.execute {
                                val streak: Int? = try {
                                    appStreak(pkg)
                                } catch (_: Exception) {
                                    null
                                }
                                mainHandler.post { result.success(streak) }
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("auto_verify", e.message, null)
                }
            }
    }

    // ===== Position GPS (LocationManager natif, sans Play Services) =====
    // Utilisé seulement pendant une session de distance lancée par
    // l'utilisateur. Aucune position n'est lue en dehors de cette session.

    private fun setupLocationChannel(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, LOCATION_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "locationServiceEnabled" -> result.success(locationServiceEnabled())
                    "checkPermission" -> result.success(locationPermissionStatus())
                    "requestPermission" -> requestLocationPermission(result)
                    "canTrackLocation" -> result.success(canTrackLocation())
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("location", e.message, null)
            }
        }
        EventChannel(messenger, LOCATION_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    locationEventSink = events
                    startLocationUpdates()
                }

                override fun onCancel(arguments: Any?) {
                    locationEventSink = null
                    stopLocationUpdates()
                }
            }
        )
    }

    private fun locationManager(): LocationManager? =
        getSystemService(Context.LOCATION_SERVICE) as? LocationManager

    private fun locationServiceEnabled(): Boolean {
        val manager = locationManager() ?: return false

        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try {
                if (manager.isProviderEnabled(provider)) return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    /// Vrai si un fournisseur utilisable existe avec l'autorisation accordée.
    private fun canTrackLocation(): Boolean {
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) return false
        val manager = locationManager() ?: return false
        val enabled = try {
            manager.getProviders(true)
        } catch (_: Exception) {
            emptyList()
        }
        if (fine && LocationManager.GPS_PROVIDER in enabled) return true
        return LocationManager.NETWORK_PROVIDER in enabled
    }

    private fun locationAskedBefore(): Boolean =
        getSharedPreferences("location_permission", Context.MODE_PRIVATE)
            .getBoolean("asked", false)

    /// "granted", "denied" ou "deniedForever".
    private fun locationPermissionStatus(): String {
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (fine || coarse) return "granted"
        if (locationAskedBefore() &&
            !shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)
        ) {
            return "deniedForever"
        }
        return "denied"
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (locationPermissionStatus() == "granted") {
            result.success("granted")
            return
        }
        if (pendingLocationResult != null) {
            result.success(locationPermissionStatus())
            return
        }
        pendingLocationResult = result
        getSharedPreferences("location_permission", Context.MODE_PRIVATE)
            .edit().putBoolean("asked", true).apply()
        requestPermissions(
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            LOCATION_PERMISSION_REQUEST,
        )
    }

    private fun startLocationUpdates() {
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) return
        if (locationListener != null) return
        val manager = locationManager() ?: return
        val listener = LocationListener { location -> emitLocation(location) }
        val enabledProviders = try {
            manager.getProviders(true)
        } catch (_: Exception) {
            emptyList()
        }
        // Un seul fournisseur à la fois : avec GPS et réseau ensemble, les
        // allers-retours entre deux positions différentes faussaient la
        // distance (et le réseau seul est trop imprécis pour des mètres).
        val providers = when {
            fine && LocationManager.GPS_PROVIDER in enabledProviders ->
                listOf(LocationManager.GPS_PROVIDER)
            LocationManager.NETWORK_PROVIDER in enabledProviders ->
                listOf(LocationManager.NETWORK_PROVIDER)
            else -> emptyList()
        }
        var registered = false
        // Le fournisseur réseau n'existe pas sur toutes les ROMs sans services
        // Google : il est simplement ignoré s'il manque.
        for (provider in providers) {
            try {
                // Pas de getLastKnownLocation : un ancien point (parfois à des
                // kilomètres) faussait la distance dès le début de la session.
                manager.requestLocationUpdates(
                    provider,
                    1000L,
                    5f,
                    listener,
                    Looper.getMainLooper(),
                )
                registered = true
            } catch (_: SecurityException) {
            } catch (_: Exception) {
            }
        }
        if (registered) {
            locationListener = listener
        }
    }

    private fun stopLocationUpdates() {
        val listener = locationListener ?: return
        try {
            locationManager()?.removeUpdates(listener)
        } catch (_: SecurityException) {
        }
        locationListener = null
    }

    private fun emitLocation(location: Location) {
        locationEventSink?.success(
            mapOf(
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "accuracy" to if (location.hasAccuracy()) location.accuracy.toDouble() else 0.0,
                "time" to location.time,
            )
        )
    }

    private fun hasActivityRecognition(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        return checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestActivityRecognition(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(true)
            return
        }
        if (hasActivityRecognition()) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.success(false)
            return
        }
        pendingPermissionResult = result
        requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), ACTIVITY_RECOGNITION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == ACTIVITY_RECOGNITION_REQUEST) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
        if (requestCode == LOCATION_PERMISSION_REQUEST) {
            pendingLocationResult?.success(locationPermissionStatus())
            pendingLocationResult = null
        }
    }

    /// Pas relevés depuis le premier contrôle de la journée.
    /// `-1` : autorisation manquante. `null` : pas de capteur ou aucun relevé.
    private fun readStepsToday(result: MethodChannel.Result) {
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val sensor = sensorManager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (sensorManager == null || sensor == null) {
            result.success(null)
            return
        }
        if (!hasActivityRecognition()) {
            result.success(-1)
            return
        }
        latestStepTotal?.let {
            result.success(stepsFromTotal(it))
            return
        }
        if (!ensureStepListener(sensorManager, sensor)) {
            result.success(null)
            return
        }
        val timeout = Runnable {
            val index = pendingStepResults.indexOfFirst { it.result === result }
            if (index >= 0) {
                pendingStepResults.removeAt(index)
                result.success(null)
            }
        }
        pendingStepResults.add(PendingStepResult(result, timeout))
        mainHandler.postDelayed(timeout, 3000)
    }

    private fun ensureStepListener(manager: SensorManager, sensor: Sensor): Boolean {
        if (stepSensorListener != null) return true
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val total = event.values.firstOrNull()?.toInt() ?: return
                latestStepTotal = total
                if (pendingStepResults.isEmpty()) return
                val pending = pendingStepResults.toList()
                pendingStepResults.clear()
                for (item in pending) {
                    mainHandler.removeCallbacks(item.timeout)
                    item.result.success(stepsFromTotal(total))
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }
        val registered = try {
            manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        } catch (_: Exception) {
            false
        }
        if (!registered) return false
        stepSensorListener = listener
        return true
    }

    /// Base de pas enregistrée au premier relevé de la journée.
    private fun stepsFromTotal(total: Int): Int {
        val prefs = getSharedPreferences("auto_verify", Context.MODE_PRIVATE)
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val savedDay = prefs.getString("steps_day", null)
        val savedBaseline = prefs.getInt("steps_baseline", -1)
        val baseline = when {
            // Premier relevé de la journée : on repart du compteur actuel.
            savedDay != today -> total
            // Compteur plus bas que la base : le téléphone a redémarré, les
            // pas depuis le redémarrage comptent.
            savedBaseline < 0 || savedBaseline > total -> 0
            else -> savedBaseline
        }
        prefs.edit().putString("steps_day", today).putInt("steps_baseline", baseline).apply()
        return (total - baseline).coerceAtLeast(0)
    }

    private fun hasUsageAccess(): Boolean {
        val appOps = getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return false
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun openUsageAccessSettings() {
        try {
            startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (_: Exception) {
            }
        }
    }

    private fun usageMillisFor(pkg: String, start: Long, end: Long): Long {
        if (pkg.isEmpty()) return 0L
        val manager = getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager ?: return 0L
        val stats = manager.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, start, end) ?: return 0L
        return stats.filter { it.packageName == pkg }.sumOf { it.totalTimeInForeground }
    }

    private fun startOfToday(): Calendar {
        val calendar = Calendar.getInstance()
        calendar.set(Calendar.HOUR_OF_DAY, 0)
        calendar.set(Calendar.MINUTE, 0)
        calendar.set(Calendar.SECOND, 0)
        calendar.set(Calendar.MILLISECOND, 0)
        return calendar
    }

    /// Minutes d'usage de [pkg] aujourd'hui. `-1` : accès aux stats refusé.
    private fun appUsageMinutesToday(pkg: String): Int {
        if (!hasUsageAccess()) return -1
        val millis = usageMillisFor(pkg, startOfToday().timeInMillis, System.currentTimeMillis())
        return (millis / 60000L).toInt()
    }

    /// Jours consécutifs d'usage de [pkg], aujourd'hui inclus (`-1` : refusé).
    /// Un jour compte dès que l'appli a été utilisée.
    private fun appStreak(pkg: String): Int {
        if (!hasUsageAccess()) return -1
        var days = 0
        // Bornes exactes des journées locales (heure d'été comprise), et
        // aujourd'hui s'arrête à l'heure actuelle au lieu de demain.
        val calendar = startOfToday()
        var dayStart = calendar.timeInMillis
        var dayEnd = System.currentTimeMillis()
        for (offset in 0 until 60) {
            if (usageMillisFor(pkg, dayStart, dayEnd) <= 0L) break
            days++
            calendar.timeInMillis = dayStart
            calendar.add(Calendar.DAY_OF_YEAR, -1)
            dayEnd = dayStart
            dayStart = calendar.timeInMillis
        }
        return days
    }

    private fun <T> updateWidget(widgetClass: Class<T>, updater: (android.content.Context, AppWidgetManager, Int) -> Unit) {
        val appWidgetManager = AppWidgetManager.getInstance(this)
        val componentName = ComponentName(this, widgetClass)
        val appWidgetIds = appWidgetManager.getAppWidgetIds(componentName)
        for (appWidgetId in appWidgetIds) {
            updater(this, appWidgetManager, appWidgetId)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.action
        val questId = intent.getStringExtra("quest_id")

        when {
            action == "com.arcom.life_rpg.ADD_QUEST" -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "com.arcom.life_rpg.ADD_QUEST")
                }
            }
            action == "com.arcom.life_rpg.TOGGLE_QUEST" && questId != null -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "TOGGLE_QUEST:$questId")
                }
            }
            action == "com.arcom.life_rpg.QUICK_ADD_EASY" -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "com.arcom.life_rpg.QUICK_ADD_EASY")
                }
            }
            action == "com.arcom.life_rpg.QUICK_ADD_MEDIUM" -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "com.arcom.life_rpg.QUICK_ADD_MEDIUM")
                }
            }
            action == "com.arcom.life_rpg.QUICK_ADD_HARD" -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "com.arcom.life_rpg.QUICK_ADD_HARD")
                }
            }
            action == "com.arcom.life_rpg.QUICK_ADD_LEGENDARY" -> {
                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                    MethodChannel(it, CHANNEL).invokeMethod("triggerAction", "com.arcom.life_rpg.QUICK_ADD_LEGENDARY")
                }
            }
        }
    }

    override fun onDestroy() {
        stopLocationUpdates()
        stepSensorListener?.let { listener ->
            try {
                (getSystemService(Context.SENSOR_SERVICE) as? SensorManager)
                    ?.unregisterListener(listener)
            } catch (_: Exception) {
            }
        }
        stepSensorListener = null
        pendingStepResults.clear()
        backgroundExecutor.shutdown()
        super.onDestroy()
    }
}
