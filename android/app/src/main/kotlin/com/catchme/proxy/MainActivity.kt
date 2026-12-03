package com.catchme.proxy

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.catchme.proxy/vpn"
        private const val VPN_PERMISSION_REQUEST_CODE = 2048
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingConfigJson: String? = null
    private var pendingPerAppMode: String = "bypassCn"
    private var pendingBypassedPackages: ArrayList<String> = arrayListOf()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVpn" -> {
                        val configJson = call.argument<String>("configJson") ?: "{}"
                        val perAppMode = call.argument<String>("perAppMode") ?: "bypassCn"
                        val bypassed = call.argument<List<String>>("bypassedPackages") ?: emptyList()

                        val prepareIntent = VpnService.prepare(this)
                        if (prepareIntent != null) {
                            pendingResult = result
                            pendingConfigJson = configJson
                            pendingPerAppMode = perAppMode
                            pendingBypassedPackages = ArrayList(bypassed)
                            startActivityForResult(prepareIntent, VPN_PERMISSION_REQUEST_CODE)
                        } else {
                            launchVpnService(configJson, perAppMode, ArrayList(bypassed))
                            result.success(true)
                        }
                    }
                    "stopVpn" -> {
                        val stopIntent = Intent(this, CatchMeVpnService::class.java).apply {
                            action = CatchMeVpnService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_PERMISSION_REQUEST_CODE) {
            val res = pendingResult
            pendingResult = null
            if (resultCode == Activity.RESULT_OK && pendingConfigJson != null) {
                launchVpnService(pendingConfigJson!!, pendingPerAppMode, pendingBypassedPackages)
                res?.success(true)
            } else {
                res?.success(false)
            }
        }
    }

    private fun launchVpnService(
        configJson: String,
        perAppMode: String,
        bypassedPackages: ArrayList<String>
    ) {
        val intent = Intent(this, CatchMeVpnService::class.java).apply {
            action = CatchMeVpnService.ACTION_START
            putExtra(CatchMeVpnService.EXTRA_CONFIG_JSON, configJson)
            putExtra(CatchMeVpnService.EXTRA_PER_APP_MODE, perAppMode)
            putStringArrayListExtra(CatchMeVpnService.EXTRA_BYPASSED_PACKAGES, bypassedPackages)
        }
        startForegroundService(intent)
    }
}
