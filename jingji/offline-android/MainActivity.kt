package cn.jingji.jingji

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.*
import android.print.PrintManager
import android.view.*
import android.webkit.*
import org.json.*
import java.util.concurrent.Executors

class MainActivity : Activity() {
    private lateinit var web: WebView
    private val io = Executors.newSingleThreadExecutor()
    private val calendar by lazy { PeriodCalendar(applicationContext) }
    private val prefs by lazy { getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE) }
    private val records = "flutter.jingji.encrypted.v1"
    private val duration = "flutter.jingji.defaultDuration"
    private val target = "flutter.jingji.calendar"
    private val notify = "flutter.jingji.reminder.enabled"
    private val permissions = arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
    private val origin = "https://appassets.androidplatform.net/"
    private var upload: ValueCallback<Array<Uri>>? = null
    private var pending: ByteArray? = null
    private var printable: WebView? = null
    private var nextAlarm = 0L

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        web = WebView(this)
        web.setBackgroundColor(Color.rgb(255,250,250))
        web.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            javaScriptCanOpenWindowsAutomatically = false
            cacheMode = WebSettings.LOAD_NO_CACHE
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = request.url.toString() != origin+"index.html"
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                val file = request.url.toString().removePrefix(origin)
                val type = when (file) {
                    "index.html" -> "text/html"
                    "motion.css" -> "text/css"
                    "dates.js", "storage.js" -> "application/javascript"
                    else -> return WebResourceResponse("text/plain", "utf-8", null)
                }
                return WebResourceResponse(type,"utf-8",assets.open(file))
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
                upload?.onReceiveValue(null)
                upload = callback
                try {
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "*/*"; addCategory(Intent.CATEGORY_OPENABLE)
                    }, 11)
                } catch (_: Exception) { upload = null; callback.onReceiveValue(null); message("无法打开文件选择器") }
                return true
            }
        }
        web.addJavascriptInterface(Bridge(), "JournalAndroid")
        val frame = android.widget.FrameLayout(this).apply { addView(web) }
        setContentView(frame)
        frame.setOnApplyWindowInsetsListener { v, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                val edges = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
                v.setPadding(edges.left,edges.top,edges.right,edges.bottom)
            }
            insets
        }
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            window.insetsController?.setSystemBarsAppearance(24,24)
        }
        web.loadUrl(origin+"index.html")
    }

    private fun emit(name:String, value:String) = runOnUiThread {
        if (!isDestroyed) web.evaluateJavascript("window.$name("+JSONObject.quote(value)+")",null)
    }
    private fun message(text:String) = emit("toast",text)
    private fun allowed() = permissions.all { checkSelfPermission(it)==PackageManager.PERMISSION_GRANTED }
    private fun listCalendars() = io.execute {
        try { emit("chooseCalendar",JSONArray(calendar.calendars()).toString()) }
        catch (_:Exception) { message("无法读取日历，请检查权限") }
    }
    private fun alarm(time:Long) {
        val manager = getSystemService(AlarmManager::class.java)
        val intent = PendingIntent.getBroadcast(this,7104,Intent(this,ReminderReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager.cancel(intent)
        if (time>System.currentTimeMillis()) manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,time,intent)
    }
    inner class Bridge {
        @JavascriptInterface fun read():String = JSONObject()
            .put("raw",prefs.getString(records,null))
            .put("duration",(prefs.all[duration] as? Number)?.toInt() ?: 7)
            .put("target",prefs.getString(target,null))
            .put("notify",prefs.getBoolean(notify,false)).toString()

        @JavascriptInterface fun write(raw:String, days:Int):Boolean {
            if (days !in 1..180) return false
            val editor = prefs.edit().putLong(duration,days.toLong())
            if (raw.isEmpty()) editor.remove(records) else editor.putString(records,raw)
            return editor.commit()
        }
        @JavascriptInterface fun save(name:String, data:String) = runOnUiThread {
            if (pending != null) return@runOnUiThread
            pending=data.toByteArray()
            try {
                startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    type = if(name.endsWith(".txt")) "text/plain" else "application/octet-stream"
                    putExtra(Intent.EXTRA_TITLE,name); addCategory(Intent.CATEGORY_OPENABLE)
                },12)
            } catch (_:Exception) { pending=null; message("无法打开保存窗口") }
        }
        @JavascriptInterface fun printReport(html:String) = runOnUiThread {
            printable?.destroy()
            printable=WebView(this@MainActivity).apply {
                settings.blockNetworkLoads=true
                settings.allowFileAccess=false
                settings.allowContentAccess=false
                webViewClient=object:WebViewClient(){
                    override fun onPageFinished(view:WebView,url:String) {
                        val title="经期一记-就医摘要"
                        getSystemService(PrintManager::class.java).print(title,view.createPrintDocumentAdapter(title),null)
                    }
                }
                loadDataWithBaseURL(null,"<meta charset=utf-8><style>body{padding:24px}p{white-space:pre-wrap;overflow-wrap:anywhere}</style>"+html,"text/html","UTF-8",null)
            }
        }
        @JavascriptInterface fun calendars() = runOnUiThread {
            if(allowed()) listCalendars() else requestPermissions(permissions,13)
        }
        @JavascriptInterface fun sync(json:String, times:String, mode:String) {
            io.execute {
                try {
                    val obj=JSONObject(json)
                    val dates=JSONArray(times)
                    val selection=obj.keys().asSequence().associateWith { obj.getString(it) }
                    calendar.sync(selection,List(dates.length()){dates.getLong(it)})
                    if(mode!="auto"){
                        val saved=if(mode=="off") null else json
                        check(prefs.edit().putString(target,saved).commit())
                        emit("calendarUpdated",saved?:"")
                    }
                } catch (_:Exception) { message("日历未同步，请检查日历权限和所选日历") }
            }
        }
        @JavascriptInterface fun schedule(time:Long, enable:Boolean, explicit:Boolean) = runOnUiThread {
            nextAlarm=time
            if(enable && explicit && Build.VERSION.SDK_INT>=33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),14)
            } else {
                alarm(if(enable) time else 0)
                if(explicit){
                    prefs.edit().putBoolean(notify,enable).apply()
                    emit("notificationUpdated",enable.toString())
                }
            }
        }
    }

    override fun onRequestPermissionsResult(code:Int, names:Array<out String>, results:IntArray){
        super.onRequestPermissionsResult(code,names,results)
        when(code){
            13->if(allowed())listCalendars() else message("请在系统设置中允许读写日历")
            14->if(results.firstOrNull()==PackageManager.PERMISSION_GRANTED)Bridge().schedule(nextAlarm,true,true) else message("未获得通知权限")
        }
    }
    override fun onActivityResult(code:Int,status:Int,data:Intent?){
        super.onActivityResult(code,status,data)
        val uri=if(status==RESULT_OK)data?.data else null
        if(code==11){
            upload?.onReceiveValue(uri?.let{arrayOf(it)})
            upload=null
        }
        if(code==12){
            val bytes=pending
            pending=null
            if(uri!=null && bytes!=null)io.execute{
                try {
                    requireNotNull(contentResolver.openOutputStream(uri,"wt")).use{it.write(bytes)}
                    message("已导出文件")
                }catch(_:Exception){message("无法保存文件，请重试")}
            }
        }
    }
    @Deprecated("WebView navigation")
    override fun onBackPressed(){
        web.evaluateJavascript("if(document.querySelector('dialog[open]')){document.querySelector('dialog').close();true}else{false}"){
            if(it!="true")moveTaskToBack(true)
        }
    }
    override fun onDestroy(){
        io.shutdown()
        printable?.destroy()
        web.destroy()
        super.onDestroy()
    }
}
