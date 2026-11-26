package com.example.dhapp

import android.content.ComponentName
import android.content.Context
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.service.notification.NotificationListenerService
import android.util.Log

class MediaNotificationListener : NotificationListenerService() {
    companion object {
        var isConnected: Boolean = false

        fun getActiveControllers(context: Context): List<MediaController> {
            return try {
                val mediaSessionManager = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
                val componentName = ComponentName(context, MediaNotificationListener::class.java)
                mediaSessionManager?.getActiveSessions(componentName) ?: emptyList()
            } catch (e: Exception) {
                Log.e("MediaNotificationListener", "Error getting active sessions: ${e.message}")
                emptyList()
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        Log.d("MediaNotificationListener", "Notification listener connected.")
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        isConnected = false
        Log.d("MediaNotificationListener", "Notification listener disconnected.")
    }
}
