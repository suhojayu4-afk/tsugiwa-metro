package jp.tsugiwa.tsugiwa_metro

import android.app.NotificationManager
import android.media.AudioManager
import android.media.MediaRouter
import android.speech.tts.TextToSpeech
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * "tsugiwa/live" channel: Dart sends trip snapshots here; this shows them on
 * the lock screen (see LiveNotification) and keeps tracking alive with
 * TripLiveService. The notification's 終了 button comes back as "endRequested".
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var serviceStarted = false
    private var speech: TextToSpeech? = null
    private var ready = false
    private var waiting: Pair<String, String>? = null

    @Suppress("DEPRECATION")
    private fun privateAudio(): Boolean {
        val audio = getSystemService(AudioManager::class.java)
        val route = getSystemService(MediaRouter::class.java).getSelectedRoute(MediaRouter.ROUTE_TYPE_LIVE_AUDIO)
        if (route.playbackType != MediaRouter.RouteInfo.PLAYBACK_TYPE_LOCAL) return false
        if (Build.VERSION.SDK_INT >= 24 && route.deviceType == MediaRouter.RouteInfo.DEVICE_TYPE_SPEAKER) return false
        return audio.isWiredHeadsetOn || audio.isBluetoothA2dpOn
    }

    private val unplugged = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: Intent) {
            waiting = null
            speech?.stop()
        }
    }

    private fun announce(args: Map<String, Any?>) {
        if (args["speak"] != true || !privateAudio()) return
        waiting = Pair(args["lang"] as? String ?: "ja", listOf(args["title"], args["text"]).joinToString(". "))
        if (speech == null) {
            val filter = android.content.IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= 33) registerReceiver(unplugged, filter, RECEIVER_NOT_EXPORTED)
            else registerReceiver(unplugged, filter)
            speech = TextToSpeech(applicationContext) { status ->
                runOnUiThread {
                    ready = status == TextToSpeech.SUCCESS
                    speakPending()
                }
            }
        } else speakPending()
    }

    private fun speakPending() {
        val engine = speech ?: return
        val (lang, words) = waiting ?: return
        if (!ready) return
        waiting = null
        if (!privateAudio()) return
        val voice = engine.voices?.firstOrNull { it.locale.language == lang && !it.isNetworkConnectionRequired } ?: return
        engine.voice = voice
        engine.speak(words, TextToSpeech.QUEUE_FLUSH, null, "trip-stop")
    }

    override fun onDestroy() {
        if (speech != null) unregisterReceiver(unplugged)
        speech?.shutdown()
        speech = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tsugiwa/live")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start", "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as Map<String, Any?>
                        @Suppress("UNCHECKED_CAST")
                        val names = args["channelNames"] as? Map<String, String> ?: emptyMap()
                        LiveNotification.createChannels(this, names)
                        val n = LiveNotification.build(this, LiveNotification.Payload.from(args))
                        // Also on updates: the first try waits for the location permission.
                        if (!serviceStarted) serviceStarted = TripLiveService.start(this, n)
                        notificationManager().notify(LiveNotification.TRIP_ID, n)
                        result.success(null)
                    }
                    "alert" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as Map<String, Any?>
                        runCatching { announce(args) }
                        val n = LiveNotification.alert(
                            this,
                            args["kind"] as? String ?: "approaching",
                            args["title"] as? String ?: "",
                            args["text"] as? String ?: "",
                            (args["color"] as? Number)?.toInt() ?: 0xFF80C241.toInt(),
                            args["dest"] as? String ?: "",
                            args["more"] as? String ?: "",
                        )
                        notificationManager().notify(LiveNotification.ALERT_ID, n)
                        result.success(null)
                    }
                    "end" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        TripLiveService.stop(this)
                        serviceStarted = false
                        if (args != null && args["title"] != null) {
                            // Leave a short "arrived" card that the user can swipe away.
                            val n = LiveNotification.build(this, LiveNotification.Payload.from(args))
                            notificationManager().notify(LiveNotification.TRIP_ID, n)
                        } else {
                            notificationManager().cancel(LiveNotification.TRIP_ID)
                        }
                        result.success(null)
                    }
                    "lastTrainAlarm" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as Map<String, Any?>
                        LastTrainAlarm.set(
                            applicationContext,
                            args["slot"] as? String ?: "last",
                            (args["minute"] as Number).toInt(),
                            args["title"] as? String ?: "",
                            args["text"] as? String ?: "",
                            args["channel"] as? String ?: "",
                        )
                        result.success(null)
                    }
                    "lastTrainAlarmOff" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        LastTrainAlarm.clear(applicationContext, args?.get("slot") as? String ?: "last")
                        result.success(null)
                    }
                    // Read after the permission prompt closed: are notifications on?
                    "notificationsAllowed" -> result.success(notificationManager().areNotificationsEnabled())
                    "ensureNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 77)
                            result.success(false)
                        } else {
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("live", e.message, null)
            }
        }
        handleEnd(intent)

        // "tsugiwa/sound": departure melodies.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tsugiwa/sound").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "play" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as Map<String, Any?>
                        MelodyPlayer.play(applicationContext, args["asset"] as String, args["force"] == true)
                        result.success(null)
                    }
                    "stop" -> {
                        MelodyPlayer.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("sound", e.message, null)
            }
        }

        // "tsugiwa/share": the share card (PNG or GIF) through the phone's share
        // menu. Done here because share_plus's JNI path breaks in release builds.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tsugiwa/share").setMethodCallHandler { call, result ->
            try {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as Map<String, Any?>
                val dir = java.io.File(cacheDir, "share_plus").apply { mkdirs() }
                val file = java.io.File(dir, args["name"] as String)
                file.writeBytes(args["bytes"] as ByteArray)
                val uri = androidx.core.content.FileProvider.getUriForFile(
                    this, "$packageName.flutter.share_provider", file,
                )
                val send = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                    type = args["mime"] as String
                    putExtra(android.content.Intent.EXTRA_STREAM, uri)
                    (args["text"] as String?)?.let { putExtra(android.content.Intent.EXTRA_TEXT, it) }
                    addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(android.content.Intent.createChooser(send, null))
                result.success(true)
            } catch (e: Exception) {
                result.error("share", e.message, null)
            }
        }

        // "tsugiwa/widget": pictures and weather for the home screen widget.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tsugiwa/widget").setMethodCallHandler { call, result ->
            try {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                when (call.method) {
                    "diagnostics" -> {
                        val manager = android.appwidget.AppWidgetManager.getInstance(this)
                        val installed = listOf(MyStationWidget::class.java, BoardWidget::class.java, NextWidget::class.java)
                            .sumOf { manager.getAppWidgetIds(android.content.ComponentName(this, it)).size }
                        val prefs = getSharedPreferences("widget_info", MODE_PRIVATE)
                        result.success(mapOf("installed" to installed, "shared" to filesDir.canWrite(), "data" to prefs.contains("route")))
                    }
                    "pictures" -> {
                        val pngs = args.mapNotNull { (k, v) -> (v as? ByteArray)?.let { k to it } }.toMap()
                        Thread { MyStationWidget.savePictures(applicationContext, pngs) }.start()
                        result.success(null)
                    }
                    "nextArt" -> {
                        val pngs = args.mapNotNull { (k, v) -> (v as? ByteArray)?.let { k to it } }.toMap()
                        Thread { NextWidget.saveArt(applicationContext, pngs) }.start()
                        result.success(null)
                    }
                    "info" -> {
                        WidgetInfo.save(applicationContext, args)
                        result.success(null)
                    }
                    "weather" -> {
                        MyStationWidget.saveWeather(applicationContext, args["text"] as? String ?: "")
                        result.success(null)
                    }
                    "pin" -> {
                        val manager = android.appwidget.AppWidgetManager.getInstance(this)
                        val ok = Build.VERSION.SDK_INT >= 26 && manager.isRequestPinAppWidgetSupported &&
                            manager.requestPinAppWidget(
                                android.content.ComponentName(
                                    this,
                                    when (args["kind"]) {
                                        "board" -> BoardWidget::class.java
                                        "next" -> NextWidget::class.java
                                        else -> MyStationWidget::class.java
                                    },
                                ),
                                null,
                                null,
                            )
                        result.success(ok)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("widget", e.message, null)
            }
        }

        // "tsugiwa/monthly": 月間乗車レポート on the 1st of the month (see
        // MonthlyReport). Tapping it opens the MY tab: "takeOpenMy" when the
        // app started from it, "openMy" when it was already running.
        val monthly = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tsugiwa/monthly")
        monthlyChannel = monthly
        monthly.setMethodCallHandler { call, result ->
            try {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                when (call.method) {
                    "schedule" -> {
                        @Suppress("UNCHECKED_CAST")
                        MonthlyReport.set(
                            applicationContext,
                            (args["months"] as? List<String>) ?: emptyList(),
                            (args["titles"] as? List<String>) ?: emptyList(),
                            args["text"] as? String ?: "",
                            args["channel"] as? String ?: "",
                        )
                        result.success(null)
                    }
                    "cancel" -> {
                        MonthlyReport.clear(applicationContext)
                        result.success(null)
                    }
                    "takeOpenMy" -> {
                        val open = intent?.action == MonthlyReport.ACTION_OPEN_MY
                        if (open) intent.action = null
                        result.success(open)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("monthly", e.message, null)
            }
        }
    }

    private var monthlyChannel: MethodChannel? = null

    private fun handleOpenMy(intent: Intent?) {
        if (intent?.action == MonthlyReport.ACTION_OPEN_MY) {
            intent.action = null
            monthlyChannel?.invokeMethod("openMy", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleEnd(intent)
        handleOpenMy(intent)
    }

    private fun handleEnd(intent: Intent?) {
        if (intent?.action == LiveNotification.ACTION_END) {
            intent.action = null
            channel?.invokeMethod("endRequested", null)
        }
    }

    private fun notificationManager() = getSystemService(NotificationManager::class.java)
}
