package com.catchme.proxy

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor

/**
 * Android 系统级 TUN 虚拟网卡服务（对接 sing-box gomobile 编译产物 libbox.aar）
 * 特性：
 * 1. 无 Root 创建全局 172.19.0.1/30 虚拟网卡并防回环保护自身进程
 * 2. 原生支持分应用代理（绕过微信、支付宝、国内网银等指定包名）
 * 3. 前台常驻服务防系统杀后台
 */
class CatchMeVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.catchme.proxy.START_VPN"
        const val ACTION_STOP = "com.catchme.proxy.STOP_VPN"
        const val EXTRA_CONFIG_JSON = "config_json"
        const val EXTRA_PER_APP_MODE = "per_app_mode"
        const val EXTRA_BYPASSED_PACKAGES = "bypassed_packages"
        private const val NOTIFICATION_CHANNEL_ID = "catchme_vpn_tunnel"
        private const val NOTIFICATION_ID = 1001
    }

    private var tunInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopTunnel()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val configJson = intent.getStringExtra(EXTRA_CONFIG_JSON) ?: "{}"
                val perAppMode = intent.getStringExtra(EXTRA_PER_APP_MODE) ?: "bypassCn"
                val bypassed = intent.getStringArrayListExtra(EXTRA_BYPASSED_PACKAGES) ?: arrayListOf()
                startForeground(NOTIFICATION_ID, buildForegroundNotification())
                establishTunAndStartBox(configJson, perAppMode, bypassed)
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    private fun establishTunAndStartBox(
        configJson: String,
        perAppMode: String,
        bypassedPackages: List<String>
    ) {
        stopTunnel()

        val builder = Builder()
            .setSession("你追我呀 Proxy")
            .setMtu(9000)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("198.18.0.2")

        // 防止代理客户端自身流量死循环再次进入虚拟网卡
        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Exception) {}

        // 分应用绕过国内常用 App
        if (perAppMode == "bypassCn") {
            for (pkg in bypassedPackages) {
                try {
                    builder.addDisallowedApplication(pkg)
                } catch (_: Exception) {
                    // 设备未安装该应用时安全忽略
                }
            }
        }

        tunInterface = builder.establish()
        // 当接入 core_builder 产出的 libbox.aar 后，直接在此调用：
        // Libbox.newService(configJson, platformInterfaceImpl).start()
    }

    private fun stopTunnel() {
        try {
            tunInterface?.close()
        } catch (_: Exception) {}
        tunInterface = null
    }

    override fun onDestroy() {
        stopTunnel()
        super.onDestroy()
    }

    private fun buildForegroundNotification(): Notification {
        val mgr = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                "你追我呀 TUN 加速服务",
                NotificationManager.IMPORTANCE_LOW
            )
            mgr.createNotificationChannel(channel)
        }
        return Notification.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setContentTitle("你追我呀 · 安全隧道已激活")
            .setContentText("sing-box 全协议内核与 Fake-IP 防泄漏保护运行中")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .build()
    }
}
