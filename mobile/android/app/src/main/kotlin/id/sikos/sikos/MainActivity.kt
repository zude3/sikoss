package id.sikos.sikos

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.CalendarContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val notificationChannel = "sikos_updates"
    private val notificationIdExtra = "id.sikos.sikos.NOTIFICATION_ID"
    private val notificationDataExtra = "id.sikos.sikos.NOTIFICATION_DATA"
    private val notificationBillIdExtra = "id.sikos.sikos.NOTIFICATION_BILL_ID"
    private var deviceChannel: MethodChannel? = null
    private var linkChannel: MethodChannel? = null
    private var pendingLink: String? = null
    private val bookingPdf by lazy { BookingPdfExport(this) }

    private fun receiveLink(intent: Intent) {
        if (intent.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (uri.scheme != "https" && uri.scheme != "http") return
        // Android App Links verify both schemes. Use HTTPS for routing either one.
        pendingLink = uri.buildUpon().scheme("https").build().toString()
        intent.data = null
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == BookingPdfExport.CREATE_DOCUMENT) {
            bookingPdf.finishSave(resultCode, data?.data)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        receiveLink(intent)
        if (pendingLink != null) linkChannel?.invokeMethod("propertyLinkReceived", null)
        if (intent.hasExtra(notificationIdExtra) || intent.hasExtra(notificationDataExtra) || intent.hasExtra(notificationBillIdExtra)) {
            deviceChannel?.invokeMethod("notificationOpened", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        receiveLink(intent)
        linkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "id.sikos.sikos/links")
        linkChannel?.setMethodCallHandler { call, result ->
            if (call.method == "takeLink") {
                val link = pendingLink
                pendingLink = null
                result.success(link)
            } else {
                result.notImplemented()
            }
        }
        val notifications = getSystemService(NotificationManager::class.java)
        notifications.createNotificationChannel(NotificationChannel(
            notificationChannel, "Pembaruan SiKos", NotificationManager.IMPORTANCE_DEFAULT
        ))
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "id.sikos.sikos/device")
        deviceChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeNotification" -> {
                        val id = intent.getIntExtra(notificationIdExtra, -1)
                        intent.removeExtra(notificationIdExtra)
                        result.success(id.takeIf { it > 0 })
                    }
                    "takeNotificationData" -> {
                        val data = intent.getStringExtra(notificationDataExtra)
                        intent.removeExtra(notificationDataExtra)
                        if (data != null) intent.removeExtra(notificationIdExtra)
                        result.success(data)
                    }
                    "takeBillingNotification" -> {
                        val billId = intent.getLongExtra(notificationBillIdExtra, -1)
                        intent.removeExtra(notificationBillIdExtra)
                        result.success(billId.takeIf { it > 0 })
                    }
                    "calendar" -> {
                        val start = call.argument<Number>("start")?.toLong()
                        val title = call.argument<String>("title")
                        if (start == null || title.isNullOrBlank()) {
                            result.error("INVALID_CALENDAR", "Jadwal belum lengkap.", null)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                            .putExtra(CalendarContract.Events.TITLE, title)
                            .putExtra(CalendarContract.Events.EVENT_LOCATION, call.argument<String>("location"))
                            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
                            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, start + 86400000L)
                            .putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, true)
                        try {
                            startActivity(intent)
                            result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            result.error("NO_CALENDAR", "Kalender tidak tersedia.", null)
                        }
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text")
                        if (text.isNullOrBlank()) {
                            result.error("EMPTY_SHARE", "Info kos belum tersedia.", null)
                            return@setMethodCallHandler
                        }
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            call.argument<String>("title")?.let { putExtra(Intent.EXTRA_TITLE, it) }
                        }
                        try {
                            startActivity(Intent.createChooser(send, null))
                            result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            result.error("NO_SHARE_TARGET", "Menu berbagi tidak tersedia.", null)
                        }
                    }
                    "exportBookingPdf" -> bookingPdf.export(call, result)
                    "enableNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                            !getPreferences(MODE_PRIVATE).getBoolean("askedNotifications", false)
                        ) {
                            getPreferences(MODE_PRIVATE).edit().putBoolean("askedNotifications", true).apply()
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 100)
                        }
                        result.success(null)
                    }
                    "notification" -> {
                        val id = call.argument<Number>("id")?.toInt()
                        val title = call.argument<String>("title")
                        val body = call.argument<String>("body")
                        val billId = call.argument<Number>("billId")?.toLong()
                        val allowed = Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                        if (allowed && id != null && title != null && body != null) {
                            val open = Intent(this, MainActivity::class.java)
                                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                            val data = call.argument<String>("data")
                            if (data != null) {
                                open.putExtra(notificationDataExtra, data)
                            } else if (billId != null) {
                                open.putExtra(notificationBillIdExtra, billId)
                            } else {
                                open.putExtra(notificationIdExtra, id)
                            }
                            val pending = PendingIntent.getActivity(this, id, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                            val item = Notification.Builder(this, notificationChannel)
                                .setSmallIcon(android.R.drawable.ic_dialog_info)
                                .setContentTitle(title)
                                .setContentText(body)
                                .setStyle(Notification.BigTextStyle().bigText(body))
                                .setContentIntent(pending)
                                .setAutoCancel(true)
                                .build()
                            notifications.notify(id, item)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
