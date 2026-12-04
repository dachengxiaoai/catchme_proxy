package com.catchme.proxy

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket

/**
 * Android 系统级无 Root TUN 虚拟网卡服务：
 * 架构：VpnService (tunFd) -> hev-socks5-tunnel (lwIP + mapdns) -> libsingbox.so (127.0.0.1:mixedPort)
 * 1. 通过 addDisallowedApplication(packageName) 彻底防止代理进程流量回环死锁
 * 2. 原生支持分应用绕过微信、支付宝等国内应用
 * 3. 前台常驻通知保护，防止后台被系统回收
 */
class CatchMeVpnService : VpnService() {
    companion object {
        private const val TAG = "CatchMeVpnService"
        const val ACTION_START = "com.catchme.proxy.START_VPN"
        const val ACTION_STOP = "com.catchme.proxy.STOP_VPN"
        const val EXTRA_CONFIG_JSON = "config_json"
        const val EXTRA_MIXED_PORT = "mixed_port"
        const val EXTRA_PER_APP_MODE = "per_app_mode"
        const val EXTRA_BYPASSED_PACKAGES = "bypassed_packages"
        private const val NOTIFICATION_CHANNEL_ID = "catchme_vpn_tunnel"
        private const val NOTIFICATION_ID = 1001
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var singBoxProcess: Process? = null
    private var tproxyRunning: Boolean = false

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
                val mixedPort = intent.getIntExtra(EXTRA_MIXED_PORT, 7890)
                val perAppMode = intent.getStringExtra(EXTRA_PER_APP_MODE) ?: "bypassCn"
                val bypassed = intent.getStringArrayListExtra(EXTRA_BYPASSED_PACKAGES) ?: arrayListOf()
                startForeground(NOTIFICATION_ID, buildForegroundNotification())
                Thread {
                    establishTunAndStartBox(configJson, mixedPort, perAppMode, bypassed)
                }.start()
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    @Synchronized
    private fun establishTunAndStartBox(
        configJson: String,
        mixedPort: Int,
        perAppMode: String,
        bypassedPackages: List<String>
    ) {
        stopTunnel()

        // 1. 写入 sing-box 配置文件并拉起 libsingbox.so
        val configFile = File(filesDir, "active_singbox_config.json")
        configFile.writeText(configJson)

        val singBoxBin = File(applicationInfo.nativeLibraryDir, "libsingbox.so")
        if (!singBoxBin.exists()) {
            Log.e(TAG, "libsingbox.so not found in ${applicationInfo.nativeLibraryDir}")
            stopSelf()
            return
        }
        if (!singBoxBin.canExecute()) {
            singBoxBin.setExecutable(true, false)
        }

        val logFile = File(filesDir, "singbox.log")
        try {
            val pb = ProcessBuilder(singBoxBin.absolutePath, "run", "-c", configFile.absolutePath)
                .directory(filesDir)
                .redirectErrorStream(true)
                .redirectOutput(logFile)
            singBoxProcess = pb.start()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start libsingbox.so", e)
            stopTunnel()
            stopSelf()
            return
        }

        // 2. 等待 sing-box 监听 127.0.0.1:mixedPort 就绪 (最多 3 秒)
        if (!waitForLocalPort(mixedPort, 3000)) {
            Log.e(TAG, "sing-box failed to bind port $mixedPort")
            stopTunnel()
            stopSelf()
            return
        }

        // 3. 建立系统级 VpnService 虚拟网卡，排除自身进程防止流量回环
        val builder = Builder()
            .setSession("你追我呀 Proxy")
            .setMtu(8500)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("198.18.0.2")

        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Exception) {}

        if (perAppMode == "bypassCn") {
            for (pkg in bypassedPackages) {
                try {
                    builder.addDisallowedApplication(pkg)
                } catch (_: Exception) {}
            }
        }

        val established = builder.establish()
        if (established == null) {
            Log.e(TAG, "VpnService.Builder.establish() returned null")
            stopTunnel()
            stopSelf()
            return
        }
        tunInterface = established

        // 4. 写入 hev-socks5-tunnel 配置并接通 TUN fd -> 127.0.0.1:mixedPort
        val tproxyConfig = File(filesDir, "tproxy.yml")
        tproxyConfig.writeText(
            """
            tunnel:
              mtu: 8500
            socks5:
              port: $mixedPort
              address: 127.0.0.1
              udp: 'udp'
            mapdns:
              address: 198.18.0.2
              port: 53
              network: 240.0.0.0
              netmask: 240.0.0.0
              cache-size: 10000
            misc:
              task-stack-size: 81920
              log-level: warn
            """.trimIndent()
        )

        if (!startHevTunnel(tproxyConfig.absolutePath, established.fd)) {
            Log.e(TAG, "Failed to start hev-socks5-tunnel")
            stopTunnel()
            stopSelf()
        }
    }

    private fun waitForLocalPort(port: Int, timeoutMs: Int): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            try {
                Socket().use { sock ->
                    sock.connect(InetSocketAddress("127.0.0.1", port), 150)
                    return true
                }
            } catch (_: Exception) {
                if (singBoxProcess?.isAlive == false) return false
                try {
                    Thread.sleep(100)
                } catch (_: InterruptedException) {
                    return false
                }
            }
        }
        return false
    }

    private fun startHevTunnel(configPath: String, fd: Int): Boolean {
        return try {
            try {
                System.loadLibrary("hev-socks5-tunnel")
            } catch (_: UnsatisfiedLinkError) {}

            val cls = Class.forName("hev.htproxy.TProxyService")
            val method = cls.getDeclaredMethod("TProxyStartService", String::class.java, Int::class.javaPrimitiveType)
            method.isAccessible = true
            val res = method.invoke(null, configPath, fd)
            tproxyRunning = if (res is Boolean) res else true
            tproxyRunning
        } catch (e: Exception) {
            Log.e(TAG, "TProxyStartService reflection failed", e)
            false
        }
    }

    private fun stopHevTunnel() {
        if (!tproxyRunning) return
        try {
            val cls = Class.forName("hev.htproxy.TProxyService")
            val method = cls.getDeclaredMethod("TProxyStopService")
            method.isAccessible = true
            method.invoke(null)
        } catch (e: Exception) {
            Log.w(TAG, "TProxyStopService error: ${e.message}")
        } finally {
            tproxyRunning = false
        }
    }

    @Synchronized
    private fun stopTunnel() {
        stopHevTunnel()
        try {
            tunInterface?.close()
        } catch (_: Exception) {}
        tunInterface = null
        try {
            singBoxProcess?.destroy()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                singBoxProcess?.destroyForcibly()
            }
        } catch (_: Exception) {}
        singBoxProcess = null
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
            .setContentText("sing-box 全协议内核与智能分流保护运行中")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .build()
    }
}
