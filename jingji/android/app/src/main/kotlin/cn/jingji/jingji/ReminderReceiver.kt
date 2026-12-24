package cn.jingji.jingji

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel("journal", "记录提醒", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, "journal")
        } else { @Suppress("DEPRECATION") Notification.Builder(context) }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(7104, builder.setSmallIcon(R.mipmap.ic_launcher).setContentTitle("经期一记").setContentText("你的记录提醒到了").setContentIntent(open).setAutoCancel(true).build())
    }
}
