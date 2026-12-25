package xyz.extera.next

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

internal object GalleryPicker {
    private const val REQUEST = 0x4750
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var activity: Activity? = null
    private lateinit var pendingPackage: String
    private var waitingForActivity = false
    private var pending: MethodChannel.Result? = null

    fun attach(current: Activity, messenger: BinaryMessenger) {
        activity = current
        if (waitingForActivity) {
            waitingForActivity = false
            pending?.let { launch(it) }
        }
        val context = current.applicationContext
        MethodChannel(messenger, "xyz.extera.next/gallery_picker").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(call.argument<String>("package"), result)
                "list" -> worker.execute {
                    try {
                        val apps = galleryApps(context)
                        main.post { result.success(apps) }
                    } catch (e: Exception) {
                        main.post { result.error("unavailable", e.message, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach(current: Activity) {
        if (activity !== current) return
        activity = null
        if (!current.isChangingConfigurations) {
            pending?.let { fail(it, "activity_destroyed", "Activity destroyed") }
        }
    }

    private fun pick(packageName: String?, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("already_active", "Gallery already active", null)
            return
        }
        val context = activity?.applicationContext
        if (context == null || packageName.isNullOrBlank()) {
            result.error("unavailable", "Missing activity or package", null)
            return
        }
        pendingPackage = packageName
        pending = result
        worker.execute {
            try {
                val cutoff = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(1)
                cache(context).listFiles()?.forEach {
                    if (it.lastModified() < cutoff) it.deleteRecursively()
                }
            } catch (e: Exception) {
                main.post { fail(result, "copy_failed", e.message) }
                return@execute
            }
            main.post { launch(result) }
        }
    }

    private fun launch(result: MethodChannel.Result) {
        if (pending !== result) return
        val current = activity
        if (current == null) {
            // Cache cleanup finished between configuration change and reattachment.
            waitingForActivity = true
            return
        }
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            setPackage(pendingPackage)
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        try {
            current.startActivityForResult(intent, REQUEST)
        } catch (e: ActivityNotFoundException) {
            fail(result, "unavailable", e.message)
        } catch (e: SecurityException) {
            fail(result, "unavailable", e.message)
        }
    }

    fun onActivityResult(current: Activity, request: Int, code: Int, data: Intent?) {
        if (request != REQUEST || activity !== current) return
        val result = pending ?: return
        if (code != Activity.RESULT_OK) {
            pending = null
            result.success(emptyList<Any>())
            return
        }

        val context = current.applicationContext
        val clip = data?.clipData
        val uris = if (clip != null) {
            List(clip.itemCount) { clip.getItemAt(it).uri }
        } else {
            listOf(data?.data)
        }
        worker.execute {
            try {
                val files = uris.map { copy(context, requireNotNull(it)) }
                main.post {
                    // Destruction may already have completed this request.
                    if (pending === result) {
                        pending = null
                        result.success(files)
                    }
                }
            } catch (e: Exception) {
                main.post { fail(result, "copy_failed", e.message) }
            }
        }
    }

    private fun fail(result: MethodChannel.Result, code: String, message: String?) {
        if (pending !== result) return
        pending = null
        result.error(code, message, null)
    }

    private fun cache(context: Context) = File(context.cacheDir, "gallery_picker")

    private fun copy(context: Context, uri: Uri): Map<String, String?> {
        val resolver = context.contentResolver
        val mime = resolver.getType(uri)
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        val displayName = resolver.query(uri, columns, null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        var name = displayName?.substringAfterLast('/')?.substringAfterLast('\\')
            ?.takeUnless { it.isBlank() || it == "." || it == ".." } ?: "media"
        if (name.substringAfterLast('.', "").isEmpty()) {
            MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)?.let {
                name = "${name.trimEnd('.')}.$it"
            }
        }
        val directory = File(cache(context), UUID.randomUUID().toString())
        if (!directory.mkdirs()) throw IOException("Cannot create gallery cache")
        val file = File(directory, name)
        val stream = resolver.openInputStream(uri) ?: throw IOException("Cannot open media")
        stream.use { input -> file.outputStream().use { input.copyTo(it) } }
        return mapOf("path" to file.absolutePath, "name" to name, "mimeType" to mime)
    }
}
