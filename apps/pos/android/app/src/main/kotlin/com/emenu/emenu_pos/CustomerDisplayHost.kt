package com.emenu.emenu_pos

import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.WindowManager
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** Owns only the public presentation engine; cashier activity remains interactive. */
class CustomerDisplayHost(private val activity: Activity, engine: FlutterEngine) : DisplayManager.DisplayListener {
    private val displays = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "emenu/customer_display")
    private var presentation: CustomerPresentation? = null
    private var latest: Any = mapOf("mode" to "idle")
    private var disposed = false

    init {
        displays.registerDisplayListener(this, Handler(Looper.getMainLooper()))
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "screens" -> result.success(available().map { display ->
                        val metrics = android.util.DisplayMetrics()
                        @Suppress("DEPRECATION")
                        display.getRealMetrics(metrics)
                        mapOf("id" to display.displayId.toString(), "name" to display.name,
                            "width" to metrics.widthPixels, "height" to metrics.heightPixels)
                    })
                    "open" -> {
                        val id = call.argument<String>("id")?.toIntOrNull()
                        val display = available().firstOrNull { it.displayId == id }
                            ?: throw IllegalArgumentException("Customer display is disconnected")
                        if (presentation?.display?.displayId != id) {
                            close()
                            val next = CustomerPresentation(activity, display)
                            presentation = next
                            next.setOnDismissListener {
                                next.release()
                                if (presentation === next) {
                                    presentation = null
                                    if (!disposed) channel.invokeMethod("closed", "system")
                                }
                            }
                            try { next.show() } catch (error: Exception) {
                                presentation = null
                                next.release()
                                throw error
                            }
                        }
                        result.success(null)
                    }
                    "close" -> { close(); result.success(null) }
                    "status", "stopMedia" -> {
                        val current = presentation
                        if (current == null) result.success(null) else current.forward(call.method, result)
                    }
                    "publish" -> {
                        latest = call.arguments ?: mapOf("mode" to "idle")
                        presentation?.send(latest)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) { result.error("customer_display", error.message, null) }
        }
    }

    @Suppress("DEPRECATION")
    private fun available(): List<Display> {
        val cashier = activity.windowManager.defaultDisplay.displayId
        return displays.displays.filter { it.isValid && it.displayId != cashier }
            .sortedBy { it.displayId }
    }

    private fun close() {
        val previous = presentation
        presentation = null
        previous?.dismiss()
        previous?.release()
    }

    private fun changed() {
        val current = presentation
        if (current != null && available().none { it.displayId == current.display.displayId }) close()
        if (!disposed) channel.invokeMethod("displaysChanged", null)
    }
    override fun onDisplayAdded(displayId: Int) = changed()
    override fun onDisplayRemoved(displayId: Int) = changed()
    override fun onDisplayChanged(displayId: Int) = changed()

    fun dispose() {
        disposed = true
        displays.unregisterDisplayListener(this)
        close()
        channel.setMethodCallHandler(null)
    }

    private inner class CustomerPresentation(context: Context, display: Display) : Presentation(context, display, android.R.style.Theme_Material_Light_NoActionBar_Fullscreen) {
        private var engine: FlutterEngine? = null
        private var view: FlutterView? = null
        private var receiver: MethodChannel? = null
        private var ready = false

        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
            val displayEngine = FlutterEngine(context)
            engine = displayEngine
            receiver = MethodChannel(displayEngine.dartExecutor.binaryMessenger, "emenu/customer_display").apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "ready") {
                        ready = true
                        result.success(latest)
                    } else result.notImplemented()
                }
            }
            view = FlutterView(context).also {
                it.attachToFlutterEngine(displayEngine)
                setContentView(it)
            }
            window?.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
            displayEngine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(
                FlutterInjector.instance().flutterLoader().findAppBundlePath(), "package:emenu_pos/features/customer_display/customer_display_entrypoint.dart", "customerDisplayMain"))
            displayEngine.lifecycleChannel.appIsResumed()
        }

        fun send(value: Any) { if (ready) receiver?.invokeMethod("state", value) }

        fun forward(method: String, result: MethodChannel.Result) {
            val current = receiver
            if (!ready || current == null) { result.success(null); return }
            current.invokeMethod(method, null, object : MethodChannel.Result {
                override fun success(value: Any?) = result.success(value)
                override fun error(code: String, message: String?, details: Any?) = result.error(code, message, details)
                override fun notImplemented() = result.notImplemented()
            })
        }

        fun release() {
            val oldEngine = engine ?: return
            val oldView = view
            val oldReceiver = receiver
            val wasReady = ready
            ready = false
            receiver = null
            view = null
            engine = null
            var finished = false
            fun finish() {
                if (finished) return
                finished = true
                oldReceiver?.setMethodCallHandler(null)
                oldView?.detachFromFlutterEngine()
                oldEngine.lifecycleChannel.appIsDetached()
                oldEngine.destroy()
            }
            if (!wasReady || oldReceiver == null) { finish(); return }
            oldReceiver.invokeMethod("stopMedia", null, object : MethodChannel.Result {
                override fun success(value: Any?) = finish()
                override fun error(code: String, message: String?, details: Any?) = finish()
                override fun notImplemented() = finish()
            })
            Handler(Looper.getMainLooper()).postDelayed({ finish() }, 2000)
        }
    }
}
