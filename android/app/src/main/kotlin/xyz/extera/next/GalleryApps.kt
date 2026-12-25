package xyz.extera.next

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import java.io.ByteArrayOutputStream
import java.text.Collator

@Suppress("DEPRECATION")
private fun PackageManager.handlers(action: String, mime: String): Map<String, ResolveInfo> {
    val intent = Intent(action).apply {
        type = mime
        addCategory(Intent.CATEGORY_OPENABLE)
    }
    return queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
        .associateBy { it.activityInfo.packageName }
}

internal fun galleryApps(context: Context): List<Map<String, Any>> {
    val manager = context.packageManager
    val images = manager.handlers(Intent.ACTION_GET_CONTENT, "image/*")
    val videos = manager.handlers(Intent.ACTION_GET_CONTENT, "video/*")
    val excluded = manager.handlers(Intent.ACTION_OPEN_DOCUMENT, "*/*").keys + setOf(
        context.packageName,
        "com.android.providers.media.module",
        "com.google.android.providers.media.module",
        "com.android.photopicker",
        "com.google.android.photopicker",
    )
    val collator = Collator.getInstance()
    return (images.keys.intersect(videos.keys) - excluded).map { packageName ->
        val app = images.getValue(packageName).activityInfo.applicationInfo
        mapOf(
            "package" to packageName,
            "label" to app.loadLabel(manager).toString(),
            "icon" to app.loadIcon(manager).pngIcon(),
        )
    }.sortedWith { a, b -> collator.compare(a["label"], b["label"]) }
}

private fun Drawable.pngIcon(): ByteArray {
    val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
    setBounds(0, 0, bitmap.width, bitmap.height)
    draw(Canvas(bitmap))
    val bytes = ByteArrayOutputStream()
    bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
    return bytes.toByteArray()
}
