package xyz.extera.next

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

import android.content.ComponentName
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var scrollChannel: MethodChannel? = null
    private var previousRefreshRate: Float? = null

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
    }


    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return provideEngine(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        GalleryPicker.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        scrollChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "xyz.extera.next/scroll")
        scrollChannel?.setMethodCallHandler { call, result ->
            if (call.method != "setScrolling") {
                result.notImplemented()
            } else {
                setScrolling(call.arguments == true)
                result.success(null)
            }
        }
    }

    private fun setScrolling(active: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val params = window.attributes
        if (active) {
            if (previousRefreshRate != null || params.preferredDisplayModeId != 0) return
            val screen = window.decorView.display ?: return
            val current = screen.mode
            val rate = screen.supportedModes
                .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
                .maxOfOrNull { it.refreshRate } ?: return
            if (rate < 61f || rate <= params.preferredRefreshRate) return
            previousRefreshRate = params.preferredRefreshRate
            params.preferredRefreshRate = rate
        } else {
            params.preferredRefreshRate = previousRefreshRate ?: return
            previousRefreshRate = null
        }
        window.attributes = params
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        scrollChannel?.setMethodCallHandler(null)
        scrollChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        GalleryPicker.onActivityResult(this, requestCode, resultCode, data)
    }

    override fun onDestroy() {
        GalleryPicker.detach(this)
        super.onDestroy()
    }

    companion object {
        var engine: FlutterEngine? = null
        fun provideEngine(context: Context): FlutterEngine {
            engine?.let { return it }
            val eng = FlutterEngine(context, emptyArray(), true, false)
            registerLauncherIconChannel(eng, context.applicationContext)
            registerBridgeCallChannel(eng, context.applicationContext)
            SongColorsChannel(context.applicationContext, eng.dartExecutor.binaryMessenger)
            engine = eng
            return eng
        }

        private const val LAUNCHER_ICON_CHANNEL = "xyz.extera.next/launcher_icon"

        private fun registerBridgeCallChannel(engine: FlutterEngine, context: Context) {
            MethodChannel(engine.dartExecutor.binaryMessenger, "xyz.extera.next/bridge_call")
                .setMethodCallHandler { call, result ->
                    val packages = when (call.method) {
                        "whatsapp" -> listOf("com.whatsapp", "com.whatsapp.w4b")
                        "signal" -> listOf("org.thoughtcrime.securesms")
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    val link = call.arguments as? String
                    // Keep the address inside the intended app. A UUID or group
                    // without a phone link opens the app's conversation list.
                    result.success(packages.any { target ->
                        val intent = if (link == null) {
                            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                        } else {
                            Intent(Intent.ACTION_VIEW, android.net.Uri.parse(link))
                        }
                        try {
                            context.startActivity(intent.setPackage(target).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            true
                        } catch (_: ActivityNotFoundException) {
                            false
                        } catch (_: SecurityException) {
                            false
                        }
                    })
                }
        }

        // Activity aliases in AndroidManifest.xml, one per launcher icon
        private val launcherIconAliases = mapOf(
            "default" to "DefaultIconAlias",
            "minimal" to "MinimalIconAlias",
        )

        private fun registerLauncherIconChannel(engine: FlutterEngine, context: Context) {
            MethodChannel(engine.dartExecutor.binaryMessenger, LAUNCHER_ICON_CHANNEL)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "get" -> result.success(currentLauncherIcon(context))
                        "set" -> {
                            val icon = call.argument<String>("icon")
                            if (icon == null || icon !in launcherIconAliases) {
                                result.error("Bad arguments", "Unknown icon: $icon", null)
                            } else {
                                setLauncherIcon(context, icon)
                                result.success(null)
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
        }

        private fun aliasComponent(context: Context, alias: String): ComponentName {
            // Aliases live in the namespace of this class, which differs from
            // the application id in some builds.
            val namespace = MainActivity::class.java.name.substringBeforeLast('.')
            return ComponentName(context, "$namespace.$alias")
        }

        private fun currentLauncherIcon(context: Context): String {
            val minimal = aliasComponent(context, launcherIconAliases.getValue("minimal"))
            val state = context.packageManager.getComponentEnabledSetting(minimal)
            return if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) "minimal" else "default"
        }

        private fun setLauncherIcon(context: Context, icon: String) {
            val pm = context.packageManager
            // Enable the new alias before disabling the others, so that there is
            // always a launcher entry.
            val ordered = launcherIconAliases.entries.sortedBy { it.key != icon }
            for ((name, alias) in ordered) {
                val state = if (name == icon) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                }
                pm.setComponentEnabledSetting(
                    aliasComponent(context, alias),
                    state,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }
}
