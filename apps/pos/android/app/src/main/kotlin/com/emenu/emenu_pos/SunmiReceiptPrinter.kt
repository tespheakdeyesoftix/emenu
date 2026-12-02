package com.emenu.emenu_pos

import android.app.Activity
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.sunmi.peripheral.printer.InnerPrinterCallback
import com.sunmi.peripheral.printer.InnerPrinterManager
import com.sunmi.peripheral.printer.InnerResultCallback
import com.sunmi.peripheral.printer.SunmiPrinterService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Uses SUNMI's service, not Bluetooth pairing, for the terminal's internal printer. */
class SunmiReceiptPrinter(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())
    private val jobs = Executors.newSingleThreadExecutor()
    private var service: SunmiPrinterService? = null
    private var bound = false
    @Volatile private var disposed = false
    private val waiting = mutableListOf<(SunmiPrinterService?) -> Unit>()

    private val connection = object : InnerPrinterCallback() {
        override fun onConnected(printer: SunmiPrinterService) {
            if (disposed) return
            jobs.execute {
                val available = runCatching {
                    InnerPrinterManager.getInstance().hasPrinter(printer)
                }.getOrDefault(false)
                main.post {
                    if (!disposed) {
                        service = if (available) printer else null
                        finishBinding(service)
                    }
                }
            }
        }

        override fun onDisconnected() {
            main.post {
                service = null
                finishBinding(null)
            }
        }
    }

    private fun finishBinding(printer: SunmiPrinterService?) {
        val callbacks = waiting.toList()
        waiting.clear()
        callbacks.forEach { it(printer) }
    }

    private fun connect(ready: (SunmiPrinterService?) -> Unit) {
        if (disposed) return
        service?.let { ready(it); return }
        waiting.add(ready)
        if (!bound) {
            bound = runCatching {
                InnerPrinterManager.getInstance().bindService(activity, connection)
            }.getOrDefault(false)
            if (!bound) {
                finishBinding(null)
                return
            }
        }
        main.postDelayed({
            if (waiting.remove(ready) && !disposed) ready(null)
        }, 5000)
    }

    private fun width(printer: SunmiPrinterService): Int {
        return when (runCatching { printer.getPrinterPaper() }.getOrDefault(0)) {
            1 -> 384 // 58 mm
            2 -> 576 // 80 mm
            // Older T2 services do not implement the paper query.
            else -> if (Build.MODEL.startsWith("T", true) || Build.MODEL.startsWith("S2", true)) 576 else 384
        }
    }

    fun discover(result: MethodChannel.Result, namesOnly: Boolean) {
        connect { printer ->
            if (printer == null) result.success(emptyList<Any>())
            else jobs.execute {
                try {
                    val name = "SUNMI Built-in Printer"
                    val row = mapOf(
                        "name" to name, "transport" to "sunmi", "escPos" to true,
                        "dpi" to 203, "widthDots" to width(printer),
                        "description" to "SUNMI ${Build.MODEL} · Built-in thermal printer"
                    )
                    main.post { if (!disposed) result.success(if (namesOnly) listOf(name) else listOf(row)) }
                } catch (error: Exception) { fail(result, error) }
            }
        }
    }

    fun geometry(result: MethodChannel.Result) {
        connect { printer ->
            if (printer == null) fail(result, PrinterFailure("printer_sunmi_unavailable"))
            else jobs.execute {
                try {
                    val caps = mapOf("dpi" to 203, "widthDots" to width(printer))
                    main.post { if (!disposed) result.success(caps) }
                } catch (error: Exception) { fail(result, error) }
            }
        }
    }

    private fun checkState(printer: SunmiPrinterService) {
        val code = when (printer.updatePrinterState()) {
            1, 8 -> return
            2 -> "printer_sunmi_preparing"
            4 -> "printer_sunmi_paper_out"
            5 -> "printer_sunmi_overheated"
            6 -> "printer_sunmi_cover_open"
            7 -> "printer_sunmi_cutter"
            9 -> "printer_sunmi_media"
            505 -> "printer_sunmi_unavailable"
            else -> "printer_sunmi_failed"
        }
        throw PrinterFailure(code)
    }

    private fun command(physical: Boolean = false, action: (InnerResultCallback) -> Unit) {
        val done = CountDownLatch(1)
        val failure = AtomicReference<Exception?>(null)
        fun failed(message: String?) {
            failure.compareAndSet(null, PrinterFailure("printer_sunmi_failed", message))
            done.countDown()
        }
        action(object : InnerResultCallback() {
            override fun onRunResult(success: Boolean) {
                if (!success) failed(null)
                else if (!physical) done.countDown()
            }
            override fun onReturnString(value: String?) {}
            override fun onRaiseException(code: Int, message: String?) { failed(message) }
            override fun onPrintResult(code: Int, message: String?) {
                if (code != 0) failed(message)
                else if (physical) done.countDown()
            }
        })
        if (!done.await(if (physical) 120 else 15, TimeUnit.SECONDS)) {
            throw PrinterFailure("printer_sunmi_timeout")
        }
        failure.get()?.let { throw it }
    }

    fun openDrawer(result: MethodChannel.Result) {
        connect { printer ->
            if (printer == null) fail(result, PrinterFailure("printer_sunmi_unavailable"))
            else jobs.execute {
                try {
                    command { printer.openDrawer(it) }
                    main.post { if (!disposed) result.success(true) }
                } catch (error: Exception) { fail(result, error) }
            }
        }
    }

    fun print(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty() || bytes.size > 8 * 1024 * 1024) {
            result.error("receipt_invalid_printer", null, null)
            return
        }
        connect { printer ->
            if (printer == null) fail(result, PrinterFailure("printer_sunmi_unavailable"))
            else jobs.execute {
                try {
                    checkState(printer)
                    printer.enterPrinterBuffer(true)
                    try {
                        val submissionError = AtomicReference<String?>(null)
                        val submission = object : InnerResultCallback() {
                            override fun onRunResult(success: Boolean) {
                                if (!success) submissionError.compareAndSet(null, "SUNMI rejected print data")
                            }
                            override fun onReturnString(value: String?) {}
                            override fun onRaiseException(code: Int, message: String?) {
                                submissionError.compareAndSet(null, message ?: "SUNMI error $code")
                            }
                            override fun onPrintResult(code: Int, message: String?) {
                                if (code != 0) submissionError.compareAndSet(null, message ?: "SUNMI printing failed")
                            }
                        }
                        // Stay below Android's Binder transaction limit for long raster receipts.
                        var offset = 0
                        while (offset < bytes.size) {
                            val end = minOf(offset + 32768, bytes.size)
                            val chunk = bytes.copyOfRange(offset, end)
                            // Execution callbacks may be deferred until the buffer is committed.
                            printer.sendRAWData(chunk, submission)
                            offset = end
                        }
                        // Acknowledgement comes from the printer's transaction result.
                        command(physical = true) { printer.exitPrinterBufferWithCallback(true, it) }
                        submissionError.get()?.let { throw PrinterFailure("printer_sunmi_failed", it) }
                    } finally {
                        runCatching { printer.exitPrinterBuffer(false) }
                    }
                    main.post { if (!disposed) result.success(bytes.size) }
                } catch (error: Exception) { fail(result, error) }
            }
        }
    }

    private fun fail(result: MethodChannel.Result, error: Exception) {
        val code = (error as? PrinterFailure)?.code ?: "printer_sunmi_failed"
        main.post { if (!disposed) result.error(code, error.message, null) }
    }

    fun dispose() {
        disposed = true
        waiting.clear()
        if (bound) runCatching { InnerPrinterManager.getInstance().unBindService(activity, connection) }
        service = null
        jobs.shutdownNow()
    }

    private class PrinterFailure(val code: String, message: String? = null) : Exception(message)
}
