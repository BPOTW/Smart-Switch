package com.smartswitch.smart_switch

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

class NotificationController(private val context: Context) {
    private val manager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Smart Switch",
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            channel.description = "Switch timers, schedules, and connection status"
            manager.createNotificationChannel(channel)
        }
    }

    fun show(id: Int, title: String, text: String): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }

        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
        manager.notify(id, builder.build())
        return true
    }

    fun clear(id: Int) {
        manager.cancel(id)
    }

    companion object {
        private const val CHANNEL_ID = "smart_switch_events"
    }
}
