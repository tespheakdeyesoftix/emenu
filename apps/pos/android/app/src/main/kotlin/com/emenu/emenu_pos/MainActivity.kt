package com.emenu.emenu_pos

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import io.flutter.plugin.common.StandardMethodCodec
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import java.security.NoSuchAlgorithmException

class MainActivity : FlutterActivity() {
    private var notificationTone: Ringtone? = null
    private var receiptPrinter: AndroidReceiptPrinter? = null
    private var customerDisplay: CustomerDisplayHost? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        customerDisplay = CustomerDisplayHost(this, flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "emenu/pin", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                if (call.method != "derive") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val pin = call.argument<String>("pin")!!.toCharArray()
                val spec = PBEKeySpec(pin, call.argument<ByteArray>("salt")!!,
                    call.argument<Int>("iterations")!!, call.argument<Int>("bits")!!)
                pin.fill('\u0000')
                try {
                    result.success(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded)
                } catch (_: NoSuchAlgorithmException) {
                    result.notImplemented()
                } finally {
                    spec.clearPassword()
                }
            }
        receiptPrinter = AndroidReceiptPrinter(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "emenu/notification_sound")
            .setMethodCallHandler { call, result ->
                if (call.method != "play") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    notificationTone?.stop()
                    notificationTone = RingtoneManager.getRingtone(
                        applicationContext,
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                    )?.apply {
                        audioAttributes = AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                        play()
                    }
                    result.success(null)
                } catch (error: Exception) {
                    result.error("notification_sound", error.message, null)
                }
            }
    }

    override fun onDestroy() {
        customerDisplay?.dispose()
        customerDisplay = null
        receiptPrinter?.dispose()
        receiptPrinter = null
        notificationTone?.stop()
        notificationTone = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        receiptPrinter?.onPermissionResult(requestCode, grantResults)
    }
}
