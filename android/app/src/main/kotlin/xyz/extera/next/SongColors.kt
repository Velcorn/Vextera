package xyz.extera.next

import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.database.ContentObserver
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import androidx.core.app.NotificationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// Android requires an enabled notification listener to access other apps' media sessions.
class SongColorsListenerService : NotificationListenerService()

class SongColorsChannel(private val context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {
    private val component = ComponentName(context, SongColorsListenerService::class.java)
    private val manager = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var controllers = emptyList<MediaController>()
    private var current: MediaSession.Token? = null
    private var lastPixels: IntArray? = null
    private var sent = false
    private var worker = Executors.newSingleThreadExecutor()
    @Volatile private var generation = 0

    private val callback = object : MediaController.Callback() {
        override fun onMetadataChanged(metadata: MediaMetadata?) = update()
        override fun onPlaybackStateChanged(state: PlaybackState?) = update(playbackOnly = true)
        override fun onSessionDestroyed() = refresh()
    }
    private val listener = MediaSessionManager.OnActiveSessionsChangedListener { refresh() }
    private val accessObserver = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) = refresh()
    }

    init {
        val name = "xyz.extera.next/song_colors"
        MethodChannel(messenger, name).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasAccess" -> result.success(hasAccess())
                "openAccessSettings" -> {
                    openSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "$name/covers").setStreamHandler(this)
    }

    private fun hasAccess(): Boolean = try {
        if (Build.VERSION.SDK_INT >= 27) {
            val notifications = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notifications.isNotificationListenerAccessGranted(component)
        } else {
            context.packageName in NotificationManagerCompat.getEnabledListenerPackages(context)
        }
    } catch (_: SecurityException) {
        false
    }

    private fun openSettings() {
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                    .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, component.flattenToString())
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: ActivityNotFoundException) {
                // Some Android builds only provide the list.
            }
        }
        try {
            context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: ActivityNotFoundException) {
            // Notification access settings are unavailable on this device.
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        sent = false
        lastPixels = null
        if (worker.isShutdown) worker = Executors.newSingleThreadExecutor()
        try {
            context.contentResolver.registerContentObserver(
                Settings.Secure.getUriFor("enabled_notification_listeners"), false, accessObserver
            )
            manager.addOnActiveSessionsChangedListener(listener, component, main)
            refresh()
        } catch (_: SecurityException) {
            clearSessions()
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        context.contentResolver.unregisterContentObserver(accessObserver)
        try {
            manager.removeOnActiveSessionsChangedListener(listener)
        } catch (_: SecurityException) {
            // Access was revoked.
        }
        clearSessions()
        worker.shutdownNow()
    }

    private fun clearSessions() {
        generation++
        current = null
        lastPixels = null
        controllers.forEach { it.unregisterCallback(callback) }
        controllers = emptyList()
        sink?.success(null)
    }

    private fun refresh() {
        if (sink == null) return
        try {
            if (!hasAccess()) return clearSessions()
            val active = manager.getActiveSessions(component).filter { it.packageName != context.packageName }
            controllers.forEach { it.unregisterCallback(callback) }
            controllers = active
            controllers.forEach { it.registerCallback(callback, main) }
            update()
        } catch (_: SecurityException) {
            clearSessions()
        }
    }

    private fun update(playbackOnly: Boolean = false) {
        if (sink == null) return
        try {
            // Players can keep paused sessions open for hours.
            val playing = controllers.filter {
                when (it.playbackState?.state) {
                    PlaybackState.STATE_PLAYING,
                    PlaybackState.STATE_BUFFERING,
                    PlaybackState.STATE_FAST_FORWARDING,
                    PlaybackState.STATE_REWINDING,
                    PlaybackState.STATE_SKIPPING_TO_PREVIOUS,
                    PlaybackState.STATE_SKIPPING_TO_NEXT,
                    PlaybackState.STATE_SKIPPING_TO_QUEUE_ITEM -> true
                    else -> false
                }
            }
            val session = playing.firstOrNull { it.sessionToken == current } ?: playing.firstOrNull()
            if (playbackOnly && sent && current == session?.sessionToken) return
            val metadata = session?.metadata
            val bitmap = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            sent = true
            current = session?.sessionToken
            val request = ++generation
            if (bitmap == null) {
                lastPixels = null
                sink?.success(null)
                return
            }
            worker.execute {
                if (request != generation) return@execute
                val pixels = try {
                    pixelsFrom(bitmap)
                } catch (_: RuntimeException) {
                    null
                }
                main.post {
                    if (request != generation) return@post
                    if (pixels != null && pixels.contentEquals(lastPixels)) return@post
                    lastPixels = pixels
                    sink?.success(pixels)
                }
            }
        } catch (_: SecurityException) {
            clearSessions()
        }
    }
}

private fun pixelsFrom(bitmap: Bitmap): IntArray? {
    val source = if (bitmap.config == Bitmap.Config.ARGB_8888) bitmap
        else bitmap.copy(Bitmap.Config.ARGB_8888, false) ?: return null
    val scale = 128.0 / maxOf(source.width, source.height)
    val cover = if (scale >= 1) source else Bitmap.createScaledBitmap(
        source, maxOf(1, (source.width * scale).toInt()), maxOf(1, (source.height * scale).toInt()), true
    )
    return IntArray(cover.width * cover.height).also {
        cover.getPixels(it, 0, cover.width, 0, 0, cover.width, cover.height)
    }
}
