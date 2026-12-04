package com.catchme.proxy

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.catchme.proxy/vpn"
        private const val VPN_PERMISSION_REQUEST_CODE = 2048
        private const val PICK_IMAGE_REQUEST_CODE = 2049
    }

    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingConfigJson: String? = null
    private var pendingMixedPort: Int = 7890
    private var pendingPerAppMode: String = "bypassCn"
    private var pendingBypassedPackages: ArrayList<String> = arrayListOf()

    private var pendingImageResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppFilesDir" -> {
                        result.success(filesDir.absolutePath)
                    }
                    "prepareRules" -> {
                        result.success(extractBundledSrsRules())
                    }
                    "pickQrImage" -> {
                        pendingImageResult = result
                        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                            type = "image/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        startActivityForResult(
                            Intent.createChooser(intent, "选择包含节点或订阅二维码的图片"),
                            PICK_IMAGE_REQUEST_CODE
                        )
                    }
                    "startVpn" -> {
                        val configJson = call.argument<String>("configJson") ?: "{}"
                        val mixedPort = call.argument<Int>("mixedPort") ?: 7890
                        val perAppMode = call.argument<String>("perAppMode") ?: "bypassCn"
                        val bypassed = call.argument<List<String>>("bypassedPackages") ?: emptyList()

                        extractBundledSrsRules()

                        val prepareIntent = VpnService.prepare(this)
                        if (prepareIntent != null) {
                            pendingVpnResult = result
                            pendingConfigJson = configJson
                            pendingMixedPort = mixedPort
                            pendingPerAppMode = perAppMode
                            pendingBypassedPackages = ArrayList(bypassed)
                            startActivityForResult(prepareIntent, VPN_PERMISSION_REQUEST_CODE)
                        } else {
                            launchVpnService(configJson, mixedPort, perAppMode, ArrayList(bypassed))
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

    private fun extractBundledSrsRules(): String {
        val rulesDir = File(filesDir, "rules")
        if (!rulesDir.exists()) {
            rulesDir.mkdirs()
        }
        val names = listOf("geosite-cn.srs", "geoip-cn.srs", "geosite-category-ads-all.srs")
        for (name in names) {
            val outFile = File(rulesDir, name)
            if (outFile.exists() && outFile.length() > 1024) continue
            try {
                assets.open("flutter_assets/assets/rules/$name").use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
            } catch (_: Exception) {
                // 资产未打包时将自动回退远程 rule_set 下载
            }
        }
        return rulesDir.absolutePath
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_PERMISSION_REQUEST_CODE) {
            val res = pendingVpnResult
            pendingVpnResult = null
            if (resultCode == Activity.RESULT_OK && pendingConfigJson != null) {
                launchVpnService(
                    pendingConfigJson!!,
                    pendingMixedPort,
                    pendingPerAppMode,
                    pendingBypassedPackages
                )
                res?.success(true)
            } else {
                res?.success(false)
            }
        } else if (requestCode == PICK_IMAGE_REQUEST_CODE) {
            val res = pendingImageResult
            pendingImageResult = null
            val uri = data?.data
            if (resultCode == Activity.RESULT_OK && uri != null) {
                try {
                    val outFile = File(cacheDir, "picked_qr_${System.currentTimeMillis()}.png")
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(outFile).use { output ->
                            input.copyTo(output)
                        }
                    }
                    res?.success(outFile.absolutePath)
                } catch (_: Exception) {
                    res?.success(null)
                }
            } else {
                res?.success(null)
            }
        }
    }

    private fun launchVpnService(
        configJson: String,
        mixedPort: Int,
        perAppMode: String,
        bypassedPackages: ArrayList<String>
    ) {
        val intent = Intent(this, CatchMeVpnService::class.java).apply {
            action = CatchMeVpnService.ACTION_START
            putExtra(CatchMeVpnService.EXTRA_CONFIG_JSON, configJson)
            putExtra(CatchMeVpnService.EXTRA_MIXED_PORT, mixedPort)
            putExtra(CatchMeVpnService.EXTRA_PER_APP_MODE, perAppMode)
            putStringArrayListExtra(CatchMeVpnService.EXTRA_BYPASSED_PACKAGES, bypassedPackages)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }
}
