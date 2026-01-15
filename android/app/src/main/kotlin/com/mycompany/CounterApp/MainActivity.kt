package com.mycompany.CounterApp

import android.os.Build
import android.telephony.SmsManager
import android.content.Intent
import android.net.Uri
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.pm.PackageManager

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.safeher/sms"
    private val CONFIG_CHANNEL = "com.safeher/config"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Log.d("SafeHer", "Configuring Flutter Engine and registering channel: $CHANNEL")
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            Log.d("SafeHer", "Method called: ${call.method}")
            when (call.method) {
                "sendSms" -> {
                    val args = call.arguments as? Map<*, *>
                    val phone = args?.get("phone") as? String
                    val message = args?.get("message") as? String
                    
                    if (phone.isNullOrBlank() || message.isNullOrBlank()) {
                        result.error("ARG_ERROR", "phone or message missing", null)
                        return@setMethodCallHandler
                    }
                    
                    try {
                        val smsManager: SmsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            this.getSystemService(SmsManager::class.java)!!
                        } else {
                            @Suppress("DEPRECATION")
                            SmsManager.getDefault()
                        }
                        smsManager.sendTextMessage(phone, null, message, null, null)
                        Log.d("SafeHer", "SMS sent successfully to $phone")
                        result.success(true)
                    } catch (e: SecurityException) {
                        Log.e("SafeHer", "Permission denied: ${e.message}")
                        result.error("PERMISSION_DENIED", e.localizedMessage, null)
                    } catch (e: Exception) {
                        Log.e("SafeHer", "SMS failed: ${e.message}")
                        result.error("SMS_FAILED", e.localizedMessage, null)
                    }
                }
                "composeSms" -> {
                    val args = call.arguments as? Map<*, *>
                    val phone = args?.get("phone") as? String
                    val message = args?.get("message") as? String
                    if (phone.isNullOrBlank()) {
                        result.error("ARG_ERROR", "phone missing", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_SENDTO).apply {
                            data = Uri.parse("smsto:$phone")
                            putExtra("sms_body", message ?: "")
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("COMPOSE_FAILED", e.localizedMessage, null)
                    }
                }
                else -> {
                    Log.w("SafeHer", "Method not implemented: ${call.method}")
                    result.notImplemented()
                }
            }
        }

        // Config channel to expose Maps API key from AndroidManifest meta-data
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CONFIG_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getApiKey" -> {
                    try {
                        val pm = applicationContext.packageManager
                        val ai = pm.getApplicationInfo(applicationContext.packageName, PackageManager.GET_META_DATA)
                        val meta = ai.metaData
                        var key: String? = null
                        if (meta != null) {
                            key = meta.getString("com.google.android.geo.API_KEY")
                            if (key.isNullOrBlank()) {
                                key = meta.getString("com.google.android.gms.maps.API_KEY")
                            }
                        }
                        result.success(key ?: "")
                    } catch (e: Exception) {
                        Log.e("SafeHer", "Failed to read API key: ${e.message}")
                        result.success("")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
