package cn.jingji.jingji

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var calendarPermission: MethodChannel.Result? = null
    private val calendarPermissions = arrayOf(android.Manifest.permission.READ_CALENDAR,
        android.Manifest.permission.WRITE_CALENDAR)
    private fun canUseCalendar() = calendarPermissions.all {
        checkSelfPermission(it) == android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    private var permissionResult: MethodChannel.Result? = null
    private var completion: MethodChannel.Result? = null
    private var payload: ByteArray? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val calendar = PeriodCalendar(applicationContext)
        MethodChannel(engine.dartExecutor.binaryMessenger, "cn.jingji/calendar").setMethodCallHandler { call, result ->
            when (call.method) {
                "authorize" -> when {
                    canUseCalendar() -> result.success(true)
                    calendarPermission != null -> result.error("busy", "正在请求权限", null)
                    else -> {
                        calendarPermission = result
                        requestPermissions(calendarPermissions, 7105)
                    }
                }
                "list", "sync" -> {
                    if (!canUseCalendar()) {
                        result.error("permission", "请允许读写日历", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val value = if (call.method == "list") calendar.calendars() else {
                                val target = requireNotNull(call.argument<Map<*, *>>("target"))
                                val times = requireNotNull(call.argument<List<Number>>("times"))
                                calendar.sync(target, times.map { it.toLong() })
                                null
                            }
                            runOnUiThread { result.success(value) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("calendar", "请检查日历权限和所选日历", null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger,"cn.jingji/reminder").setMethodCallHandler { call, result ->
            when(call.method) {
                "authorize" -> {
                    if(android.os.Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        permissionResult = result
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7103)
                    } else result.success(getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled())
                }
                "schedule" -> {
                    val alarm = getSystemService(android.app.AlarmManager::class.java)
                    val intent = android.app.PendingIntent.getBroadcast(this, 7104, Intent(this, ReminderReceiver::class.java), android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT)
                    alarm.cancel(intent)
                    val at = (call.arguments as? Number)?.toLong()
                    if(at != null) alarm.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, at, intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "cn.jingji/documents").setMethodCallHandler { call, result ->
            if (completion != null) {
                result.error("busy", "文件选择器已打开", null)
                return@setMethodCallHandler
            }
            val request = when (call.method) {
                "pick" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*" }
                "save" -> Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    val name = call.argument<String>("name").orEmpty()
                    type = if (name.endsWith(".pdf")) "application/pdf" else "application/octet-stream"
                    putExtra(Intent.EXTRA_TITLE, name)
                    payload = call.argument<ByteArray>("bytes")
                }
                else -> { result.notImplemented(); return@setMethodCallHandler }
            }
            completion = result
            try {
                request.addCategory(Intent.CATEGORY_OPENABLE)
                startActivityForResult(request, if (call.method == "pick") 7101 else 7102)
            } catch (e: Exception) {
                completion = null; payload = null
                result.error("document", e.message, null)
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 7105) {
            calendarPermission?.success(canUseCalendar())
            calendarPermission = null
        }
        if(code==7103) { permissionResult?.success(results.firstOrNull()==android.content.pm.PackageManager.PERMISSION_GRANTED);permissionResult=null }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in 7101..7102) return
        val callback = completion ?: return
        val bytes = payload
        completion = null; payload = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { callback.success(null); return }
        Thread {
            try {
                val value = if (requestCode == 7101) {
                    requireNotNull(contentResolver.openInputStream(uri)).use { it.readBytes() }
                } else {
                    requireNotNull(contentResolver.openOutputStream(uri)).use { it.write(requireNotNull(bytes)) }
                    null
                }
                runOnUiThread { callback.success(value) }
            } catch (e: Exception) {
                runOnUiThread { callback.error("document", e.message, null) }
            }
        }.start()
    }
}
