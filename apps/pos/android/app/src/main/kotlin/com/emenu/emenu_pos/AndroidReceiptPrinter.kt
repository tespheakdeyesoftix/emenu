package com.emenu.emenu_pos

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Paired Classic Bluetooth / SPP receipt printers. Network jobs stay in Dart. */
class AndroidReceiptPrinter(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "emenu/receipt_printer")
    private val sunmi = SunmiReceiptPrinter(activity)
    private val jobs = Executors.newSingleThreadExecutor()
    private val timeouts = ScheduledThreadPoolExecutor(1).apply { removeOnCancelPolicy = true }
    private var permissionResult: MethodChannel.Result? = null
    @Volatile private var disposed = false
    @Volatile private var activeSocket: BluetoothSocket? = null
    private val permissionCode = 8312
    private val spp = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

    init { channel.setMethodCallHandler(::handle) }

    private fun permitted() = Build.VERSION.SDK_INT < 31 ||
        activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun adapter(): BluetoothAdapter {
        val adapter = activity.getSystemService(BluetoothManager::class.java)?.adapter
            ?: throw PrinterFailure("printer_bluetooth_unavailable")
        if (!adapter.isEnabled) throw PrinterFailure("printer_bluetooth_off")
        return adapter
    }

    private fun paired(result: MethodChannel.Result) {
        try {
            val devices = adapter().bondedDevices
                .filter { it.type != BluetoothDevice.DEVICE_TYPE_LE }
                .sortedBy { it.name ?: it.address }
                .map { device -> mapOf(
                    "name" to (device.name ?: device.address),
                    "host" to device.address,
                    "transport" to "bluetooth",
                    "escPos" to true,
                    "description" to "Bluetooth · ${device.address}"
                ) }
            result.success(mapOf("endpoints" to devices, "nearby" to emptyList<String>()))
        } catch (error: Exception) { fail(result, error) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Avoid asking for Nearby Devices access merely for opening settings.
            "devices", "printers" -> sunmi.discover(result, call.method == "printers")
            "sunmiGeometry" -> sunmi.geometry(result)
            "sunmiPrint" -> sunmi.print(call, result)
            "sunmiOpenDrawer" -> sunmi.openDrawer(result)
            "bluetoothSettings" -> try {
                activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                result.success(true)
            } catch (error: Exception) { fail(result, error) }
            "bluetoothPrinters" -> {
                if (permitted()) paired(result)
                else if (permissionResult != null) result.error("printer_bluetooth_permission", null, null)
                else {
                    permissionResult = result
                    activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), permissionCode)
                }
            }
            "bluetoothPrint" -> print(call, result)
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != permissionCode) return
        val result = permissionResult ?: return
        permissionResult = null
        if (grants.isNotEmpty() && grants.all { it == PackageManager.PERMISSION_GRANTED }) paired(result)
        else result.error("printer_bluetooth_permission", null, null)
    }

    private fun print(call: MethodCall, result: MethodChannel.Result) {
        if (!permitted()) {
            result.error("printer_bluetooth_permission", null, null)
            return
        }
        val address = call.argument<String>("address")
        val bytes = call.argument<ByteArray>("bytes")
        if (address == null || !BluetoothAdapter.checkBluetoothAddress(address) ||
            bytes == null || bytes.isEmpty() || bytes.size > 20 * 1024 * 1024) {
            result.error("receipt_invalid_printer", null, null)
            return
        }
        jobs.execute {
            try {
                val device = adapter().getRemoteDevice(address)
                if (device.bondState != BluetoothDevice.BOND_BONDED) {
                    throw PrinterFailure("printer_bluetooth_not_paired")
                }
                connectPrinter(device).use { socket ->
                    // Bound stalled I/O without timing out a large, progressing receipt.
                    fun deadline() = timeouts.schedule({ runCatching { socket.close() } }, 30, TimeUnit.SECONDS)
                    var timer = deadline()
                    try {
                        val output = socket.outputStream
                        var offset = 0
                        while (offset < bytes.size) {
                            timer.cancel(false)
                            timer = deadline()
                            val count = minOf(4096, bytes.size - offset)
                            output.write(bytes, offset, count)
                            offset += count
                        }
                        output.flush()
                    } finally {
                        timer.cancel(false)
                        activeSocket = null
                    }
                }
                activity.runOnUiThread { if (!disposed) result.success(bytes.size) }
            } catch (error: Exception) {
                activity.runOnUiThread { if (!disposed) fail(result, error) }
            }
        }
    }

    private fun connectPrinter(device: BluetoothDevice): BluetoothSocket {
        for (attempt in 1..3) {
            val socket = device.createRfcommSocketToServiceRecord(spp)
            activeSocket = socket
            val timer = timeouts.schedule({ runCatching { socket.close() } }, 15, TimeUnit.SECONDS)
            var connected = false
            try {
                socket.connect()
                connected = true
                return socket
            } catch (error: IOException) {
                if (attempt == 3 || disposed) throw error
            } finally {
                timer.cancel(false)
                if (!connected) {
                    runCatching { socket.close() }
                    activeSocket = null
                }
            }
            // Some printers release the last client's RFCOMM session slowly.
            // Repeat only the connection, never a partially written ticket.
            Thread.sleep(250L * attempt)
        }
        throw PrinterFailure("printer_bluetooth_connect_failed")
    }

    private fun fail(result: MethodChannel.Result, error: Exception) {
        val code = when (error) {
            is PrinterFailure -> error.message!!
            is SecurityException -> "printer_bluetooth_permission"
            else -> "printer_bluetooth_connect_failed"
        }
        result.error(code, error.message, null)
    }

    fun dispose() {
        disposed = true
        sunmi.dispose()
        channel.setMethodCallHandler(null)
        permissionResult?.error("printer_bluetooth_unavailable", null, null)
        permissionResult = null
        runCatching { activeSocket?.close() }
        jobs.shutdownNow()
        timeouts.shutdownNow()
    }

    private class PrinterFailure(code: String) : Exception(code)
}
