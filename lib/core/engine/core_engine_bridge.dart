import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/proxy_models.dart';
import '../storage/app_file_helper.dart';

typedef _InternetSetOptionNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Void> hInternet,
  ffi.Uint32 dwOption,
  ffi.Pointer<ffi.Void> lpBuffer,
  ffi.Uint32 dwBufferLength,
);
typedef _InternetSetOptionDart = int Function(
  ffi.Pointer<ffi.Void> hInternet,
  int dwOption,
  ffi.Pointer<ffi.Void> lpBuffer,
  int dwBufferLength,
);

/// 启动内核返回结果
class EngineStartResult {
  final bool success;
  final bool runningRealCore;
  final String message;

  const EngineStartResult({
    required this.success,
    required this.runningRealCore,
    required this.message,
  });
}

/// 四端统一内核生命周期与系统网络权限桥接层
class CoreEngineBridge {
  static const MethodChannel _mobileChannel = MethodChannel('com.catchme.proxy/vpn');

  Process? _desktopProcess;
  bool _systemProxyApplied = false;
  bool _macOsTunDnsApplied = false;

  bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// 清理内核输出中的 ANSI 终端颜色控制符，避免 UI 吐司显示乱码
  static String stripAnsiCodes(String input) =>
      input.replaceAll(RegExp(r'\x1B\[[0-9;]*[a-zA-Z]'), '');

  /// 探测本机回环 TCP 端口是否空闲可用
  static Future<bool> isLoopbackPortAvailable(int port) async {
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
        shared: false,
      );
      await server.close();
      return true;
    } on SocketException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 轮询等待端口被操作系统释放，防止内核刚关闭时端口短暂处于 TIME_WAIT / 退出中
  static Future<bool> waitUntilPortAvailable(
    int port, {
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await isLoopbackPortAvailable(port)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return isLoopbackPortAvailable(port);
  }

  /// 从首选端口开始探测可用端口，避免与其他代理软件或残留进程冲突
  static Future<int> findAvailablePort(
    int preferredPort, {
    Set<int> exclude = const {},
    int maxProbe = 30,
  }) async {
    for (int offset = 0; offset <= maxProbe; offset++) {
      final candidate = preferredPort + offset;
      if (candidate > 65535) break;
      if (exclude.contains(candidate)) continue;
      if (await isLoopbackPortAvailable(candidate)) {
        return candidate;
      }
    }
    return preferredPort;
  }

  /// 查找本地离线规则集目录 (cores/rules 或 Android filesDir/rules)
  static String? locateLocalRulesDir() {
    if (Platform.isAndroid) {
      final base = AppFileHelper.cachedAndroidFilesDir;
      if (base == null) return null;
      final dir = p.join(base, 'rules');
      if (Directory(dir).existsSync()) return dir;
      return null;
    }
    if (Platform.isIOS) return null;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(exeDir, 'cores', 'rules'),
      p.join(Directory.current.path, 'cores', 'rules'),
      r'D:\Tools\v2rayN-windows-64\v2rayN-windows-64\bin\srss',
    ];
    for (final dir in candidates) {
      if (Directory(dir).existsSync()) return dir;
    }
    return null;
  }

  /// 释放 Android 内置离线 .srs 规则集到 App 内部目录
  static Future<void> prepareAndroidAssets() async {
    if (!Platform.isAndroid) return;
    try {
      await AppFileHelper.getAppSupportDir();
      await _mobileChannel.invokeMethod<String>('prepareRules');
    } catch (_) {}
  }

  /// 启动代理内核并严格验证进程存活与端口就绪状态
  Future<EngineStartResult> start({
    required String compiledSingBoxJson,
    required InboundMode inboundMode,
    required int mixedPort,
    required PerAppProxyMode perAppMode,
    List<String> bypassedAndroidPackages = const [
      'com.tencent.mm',
      'com.eg.android.AlipayGphone',
      'com.ss.android.ugc.aweme',
      'com.taobao.taobao',
      'com.jingdong.app.mall',
    ],
  }) async {
    if (isMobile) {
      return _startMobileVpn(
        configJson: compiledSingBoxJson,
        mixedPort: mixedPort,
        perAppMode: perAppMode,
        bypassedPackages: bypassedAndroidPackages,
      );
    }
    return _startDesktopCore(
      configJson: compiledSingBoxJson,
      inboundMode: inboundMode,
      mixedPort: mixedPort,
    );
  }

  /// 停止代理内核并确保清理残留系统代理设置
  Future<void> stop() async {
    if (isMobile) {
      try {
        await _mobileChannel.invokeMethod('stopVpn');
      } catch (_) {}
      return;
    }

    if (_systemProxyApplied) {
      await _clearDesktopSystemProxy();
      _systemProxyApplied = false;
    }
    if (_macOsTunDnsApplied) {
      await _clearMacOsTunDns();
    }

    final proc = _desktopProcess;
    _desktopProcess = null;
    if (proc != null) {
      try {
        final signaled = proc.kill(ProcessSignal.sigterm);
        if (!signaled && Platform.isMacOS) {
          await Process.run('osascript', [
            '-e',
            'do shell script "kill -TERM ${proc.pid} 2>/dev/null || true" with administrator privileges',
          ]);
        }
        await proc.exitCode.timeout(const Duration(milliseconds: 2500));
      } catch (_) {
        try {
          final killed = proc.kill(ProcessSignal.sigkill);
          if (!killed && Platform.isMacOS) {
            await Process.run('osascript', [
              '-e',
              'do shell script "kill -KILL ${proc.pid} 2>/dev/null || true" with administrator privileges',
            ]);
          }
          await proc.exitCode.timeout(const Duration(seconds: 1));
        } catch (_) {}
      }
    }
  }

  static String escapeShellSingleQuote(String value) =>
      "'${value.replaceAll("'", "'\\''")}'";

  static String escapeAppleScriptDoubleQuote(String value) =>
      value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

  /// 解析 macOS `stat -f '%u %Op'` 输出，校验是否已具备 root (uid=0) 与 setuid (04000) 权限
  static bool isMacOsStatRootSetuid(String statOutput) {
    final parts = statOutput.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) return false;
    if (parts[0] != '0') return false;
    final octalMode = int.tryParse(parts[1], radix: 8);
    if (octalMode == null) return false;
    return (octalMode & 0x800) != 0;
  }

  Future<bool> _hasMacOsTunPrivilege(String binaryPath) async {
    try {
      final res = await Process.run('stat', ['-f', '%u %Op', binaryPath]);
      if (res.exitCode != 0) return false;
      return isMacOsStatRootSetuid(res.stdout.toString());
    } catch (_) {
      return false;
    }
  }

  /// macOS 方案 1：准备并按需通过系统弹窗授权专用的 setuid `sing-box-tun` 内核（系统代理仍保持非 root）
  Future<({String? binaryPath, String? errorMessage})> _prepareMacOsTunBinary(
    String sourceBinaryPath,
    String supportDirPath,
  ) async {
    final targetPath = p.join(supportDirPath, 'sing-box-tun');
    final sourceFile = File(sourceBinaryPath);
    final targetFile = File(targetPath);

    try {
      final sourceLen = await sourceFile.length();
      final needCopy = !await targetFile.exists() || await targetFile.length() != sourceLen;
      if (needCopy) {
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await sourceFile.copy(targetPath);
        await Process.run('chmod', ['+x', targetPath]);
      }

      if (await _hasMacOsTunPrivilege(targetPath)) {
        return (binaryPath: targetPath, errorMessage: null);
      }

      final qTarget = escapeShellSingleQuote(targetPath);
      final shellCmd = 'chown root:admin $qTarget && chmod 4755 $qTarget';
      final appleScript =
          'do shell script "${escapeAppleScriptDoubleQuote(shellCmd)}" '
          'with administrator privileges '
          'with prompt "「你追我呀 Proxy」需要管理员权限为 sing-box 内核授权，以开启 macOS TUN 虚拟网卡模式。"';

      final authRes = await Process.run('osascript', ['-e', appleScript]);
      if (authRes.exitCode != 0) {
        final err = authRes.stderr.toString().toLowerCase();
        if (err.contains('user canceled') || err.contains('-128')) {
          return (binaryPath: null, errorMessage: '已取消管理员授权，将继续使用系统代理模式');
        }
        return (
          binaryPath: null,
          errorMessage: '管理员授权失败: ${authRes.stderr.toString().trim()}',
        );
      }

      if (await _hasMacOsTunPrivilege(targetPath)) {
        return (binaryPath: targetPath, errorMessage: null);
      }
      return (binaryPath: null, errorMessage: '授权未生效，请切换为「系统代理模式」或重试');
    } catch (e) {
      return (binaryPath: null, errorMessage: '准备 macOS TUN 授权内核失败: $e');
    }
  }

  /// 仅清理本程序上次异常退出残留的 sing-box 孤儿进程，不影响用户本机其它代理软件
  Future<void> _killOrphanedCatchMeSingBox() async {
    try {
      if (Platform.isWindows) {
        await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          r'''Get-CimInstance Win32_Process -Filter "Name='sing-box.exe'" | Where-Object { $_.CommandLine -like '*active_singbox_config.json*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }''',
        ]);
      } else if (Platform.isMacOS || Platform.isLinux) {
        await Process.run('pkill', ['-f', 'active_singbox_config.json']);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await Process.run('pkill', ['-9', '-f', 'active_singbox_config.json']);
      }
    } catch (_) {}
  }

  /// 等待本地端口真正进入监听状态，避免内核尚未就绪或端口错位时盲目写入系统代理
  static Future<bool> waitUntilPortListening(
    int port, {
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      try {
        final socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          port,
          timeout: const Duration(milliseconds: 250),
        );
        socket.destroy();
        return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return false;
  }

  /// 启动桌面端内核前确保旧进程彻底退出、清理孤儿进程，并分配真正空闲的本地端口
  Future<({int mixedPort, int apiPort, bool mixedPortChanged})> prepareDesktopPorts({
    required int preferredMixedPort,
    required int preferredApiPort,
  }) async {
    if (isMobile) {
      return (
        mixedPort: preferredMixedPort,
        apiPort: preferredApiPort,
        mixedPortChanged: false,
      );
    }

    await stop();

    var mixedFree = await waitUntilPortAvailable(
      preferredMixedPort,
      timeout: const Duration(milliseconds: 1200),
    );
    final apiFree = await isLoopbackPortAvailable(preferredApiPort);

    if (!mixedFree || !apiFree) {
      await _killOrphanedCatchMeSingBox();
      if (!mixedFree) {
        mixedFree = await waitUntilPortAvailable(
          preferredMixedPort,
          timeout: const Duration(milliseconds: 1500),
        );
      }
    }

    final resolvedMixed = mixedFree
        ? preferredMixedPort
        : await findAvailablePort(preferredMixedPort);
    final resolvedApi = await findAvailablePort(
      preferredApiPort,
      exclude: {resolvedMixed},
    );

    return (
      mixedPort: resolvedMixed,
      apiPort: resolvedApi,
      mixedPortChanged: resolvedMixed != preferredMixedPort,
    );
  }

  Future<EngineStartResult> _startMobileVpn({
    required String configJson,
    required int mixedPort,
    required PerAppProxyMode perAppMode,
    required List<String> bypassedPackages,
  }) async {
    try {
      final ok = await _mobileChannel.invokeMethod<bool>('startVpn', {
        'configJson': configJson,
        'mixedPort': mixedPort,
        'perAppMode': perAppMode.name,
        'bypassedPackages': bypassedPackages,
        'appGroupId': 'group.com.catchme.proxy',
      });
      return EngineStartResult(
        success: ok ?? false,
        runningRealCore: ok ?? false,
        message: (ok ?? false) ? '系统 VPN 虚拟网卡隧道已建立' : '用户取消了 VPN 授权',
      );
    } on MissingPluginException {
      return const EngineStartResult(
        success: true,
        runningRealCore: false,
        message: '当前处于 UI 联调沙盒模式',
      );
    } catch (e) {
      return EngineStartResult(
        success: false,
        runningRealCore: false,
        message: '启动移动端 VPN 失败: $e',
      );
    }
  }

  Future<EngineStartResult> _startDesktopCore({
    required String configJson,
    required InboundMode inboundMode,
    required int mixedPort,
  }) async {
    await stop();

    final supportDir = await AppFileHelper.getAppSupportDir();
    final configPath = p.join(supportDir.path, 'active_singbox_config.json');
    await File(configPath).writeAsString(configJson);

    String? binaryPath = await _locateDesktopSingBoxBinary(supportDir.path);
    if (binaryPath == null) {
      return const EngineStartResult(
        success: false,
        runningRealCore: false,
        message: '未找到 sing-box 内核文件，请确认 cores/sing-box 存在',
      );
    }

    if (Platform.isMacOS && inboundMode == InboundMode.tun) {
      final prep = await _prepareMacOsTunBinary(binaryPath, supportDir.path);
      if (prep.binaryPath == null) {
        return EngineStartResult(
          success: false,
          runningRealCore: false,
          message: prep.errorMessage ?? 'macOS TUN 授权失败',
        );
      }
      binaryPath = prep.binaryPath!;
    }

    try {
      // 1. 启动前先调用 sing-box check 预检配置合法性
      final checkRes = await Process.run(binaryPath, ['check', '-c', configPath]);
      if (checkRes.exitCode != 0) {
        final errText = stripAnsiCodes('${checkRes.stderr}\n${checkRes.stdout}'.trim());
        return EngineStartResult(
          success: false,
          runningRealCore: false,
          message: '配置校验未通过: ${errText.split('\n').first}',
        );
      }

      // 2. 拉起 sing-box 主进程并收集早期错误日志
      final proc = await Process.start(
        binaryPath,
        ['run', '-c', configPath],
        workingDirectory: supportDir.path,
      );
      _desktopProcess = proc;

      final StringBuffer recentLogs = StringBuffer();
      bool exitedEarly = false;
      int? earlyExitCode;

      proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).listen(
        (chunk) {
          if (recentLogs.length < 2048) recentLogs.write(chunk);
        },
        onError: (_) {},
      );
      proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen(
        (chunk) {
          if (recentLogs.length < 2048) recentLogs.write(chunk);
        },
        onError: (_) {},
      );
      unawaited(proc.exitCode.then((code) {
        exitedEarly = true;
        earlyExitCode = code;
      }));

      // 等待 700ms 确认内核进程没有因为端口占用或 TUN 管理员权限不足而秒退
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (exitedEarly) {
        _desktopProcess = null;
        await _clearDesktopSystemProxy();
        await _clearMacOsTunDns();
        final logLine = stripAnsiCodes(recentLogs.toString()).trim();
        final lowerLog = logLine.toLowerCase();
        String hint;
        if (inboundMode == InboundMode.tun &&
            (lowerLog.contains('access is denied') ||
                lowerLog.contains('elevated') ||
                lowerLog.contains('privilege') ||
                lowerLog.contains('operation not permitted'))) {
          hint = '开启 TUN 虚拟网卡需要管理员/Root 权限：请切换为「系统代理模式」，或使用管理员权限运行本程序';
        } else if (lowerLog.contains('address already in use') ||
            lowerLog.contains('only one usage of each socket address')) {
          hint = '本地代理端口 127.0.0.1:$mixedPort 被占用，请点击重连（将自动清理残留并切换空闲端口）';
        } else {
          hint = '内核启动异常退出 (code $earlyExitCode): ${logLine.split('\n').last}';
        }
        return EngineStartResult(
          success: false,
          runningRealCore: false,
          message: hint,
        );
      }

      if (inboundMode == InboundMode.systemProxy) {
        final listening = await waitUntilPortListening(mixedPort);
        if (!listening) {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          _desktopProcess = null;
          await _clearDesktopSystemProxy();
          await _clearMacOsTunDns();
          return EngineStartResult(
            success: false,
            runningRealCore: false,
            message: '代理端口 127.0.0.1:$mixedPort 启动超时未就绪，请重试',
          );
        }
        await _clearMacOsTunDns();
        await _applyDesktopSystemProxy(mixedPort);
        _systemProxyApplied = true;
      } else if (inboundMode == InboundMode.tun && Platform.isMacOS) {
        await _applyMacOsTunDns();
      }

      return EngineStartResult(
        success: true,
        runningRealCore: true,
        message: inboundMode == InboundMode.tun
            ? 'sing-box TUN 虚拟网卡内核已成功接管全系统流量'
            : '系统代理已成功连接并监听 127.0.0.1:$mixedPort',
      );
    } catch (e) {
      await _clearDesktopSystemProxy();
      await _clearMacOsTunDns();
      return EngineStartResult(
        success: false,
        runningRealCore: false,
        message: '启动 sing-box 内核失败: $e',
      );
    }
  }

  Future<String?> _locateDesktopSingBoxBinary(String supportDirPath) async {
    final exeName = Platform.isWindows ? 'sing-box.exe' : 'sing-box';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(exeDir, 'cores', exeName),
      p.join(exeDir, exeName),
      p.join(supportDirPath, exeName),
      p.join(Directory.current.path, 'cores', exeName),
      if (Platform.isWindows) r'D:\Tools\v2rayN-windows-64\v2rayN-windows-64\bin\sing_box\sing-box.exe',
      if (Platform.isWindows) r'D:\Tools\v2rayN-windows-64\bin\sing_box\sing-box.exe',
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    return null;
  }

  Future<void> _applyDesktopSystemProxy(int port) async {
    if (Platform.isWindows) {
      const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      await Process.run('reg', ['add', regPath, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', '1', '/f']);
      await Process.run(
        'reg',
        ['add', regPath, '/v', 'ProxyServer', '/t', 'REG_SZ', '/d', '127.0.0.1:$port', '/f'],
      );
      await Process.run(
        'reg',
        [
          'add',
          regPath,
          '/v',
          'ProxyOverride',
          '/t',
          'REG_SZ',
          '/d',
          'localhost;127.*;10.*;172.16.*;192.168.*;<local>',
          '/f'
        ],
      );
      _notifyWindowsProxyChanged();
    } else if (Platform.isMacOS) {
      final services = await _listMacOsEnabledNetworkServices();
      for (final svc in services) {
        await Process.run('networksetup', ['-setwebproxy', svc, '127.0.0.1', '$port']);
        await Process.run('networksetup', ['-setsecurewebproxy', svc, '127.0.0.1', '$port']);
        await Process.run('networksetup', ['-setsocksfirewallproxy', svc, '127.0.0.1', '$port']);
        await Process.run('networksetup', [
          '-setproxybypassdomains',
          svc,
          '127.0.0.1',
          'localhost',
          '*.local',
          '10.0.0.0/8',
          '172.16.0.0/12',
          '192.168.0.0/16',
        ]);
      }
    }
  }

  Future<void> _clearDesktopSystemProxy() async {
    if (Platform.isWindows) {
      const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      await Process.run('reg', ['add', regPath, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', '0', '/f']);
      _notifyWindowsProxyChanged();
    } else if (Platform.isMacOS) {
      final services = await _listMacOsEnabledNetworkServices();
      for (final svc in services) {
        await Process.run('networksetup', ['-setwebproxystate', svc, 'off']);
        await Process.run('networksetup', ['-setsecurewebproxystate', svc, 'off']);
        await Process.run('networksetup', ['-setsocksfirewallproxystate', svc, 'off']);
      }
    }
  }

  Future<List<String>> _listMacOsEnabledNetworkServices() async {
    try {
      final res = await Process.run('networksetup', ['-listallnetworkservices']);
      if (res.exitCode == 0) {
        final lines = res.stdout
            .toString()
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && !e.startsWith('*') && !e.toLowerCase().startsWith('an asterisk'))
            .toList();
        if (lines.isNotEmpty) return lines;
      }
    } catch (_) {}
    return const ['Wi-Fi'];
  }

  /// 通知 Windows WinINet 立即刷新系统代理设置，避免浏览器或系统组件延迟生效
  void _notifyWindowsProxyChanged() {
    if (!Platform.isWindows) return;
    try {
      final wininet = ffi.DynamicLibrary.open('wininet.dll');
      final internetSetOption =
          wininet.lookupFunction<_InternetSetOptionNative, _InternetSetOptionDart>('InternetSetOptionW');
      const int internetOptionSettingsChanged = 39;
      const int internetOptionRefresh = 37;
      internetSetOption(ffi.nullptr, internetOptionSettingsChanged, ffi.nullptr, 0);
      internetSetOption(ffi.nullptr, internetOptionRefresh, ffi.nullptr, 0);
    } catch (_) {}
  }

  /// macOS TUN 模式下将活跃网络服务的 DNS 指向 TUN 内网网段 172.19.0.2，确保系统 DNS 强制进入 utunX 命中 hijack-dns / Fake-IP
  Future<void> _applyMacOsTunDns() async {
    if (!Platform.isMacOS) return;
    try {
      final services = await _listMacOsEnabledNetworkServices();
      for (final svc in services) {
        await Process.run('networksetup', ['-setdnsservers', svc, '172.19.0.2']);
      }
      _macOsTunDnsApplied = true;
    } catch (_) {}
  }

  /// 退出 macOS TUN 模式后还原活跃网络服务的默认 DHCP DNS
  Future<void> _clearMacOsTunDns() async {
    if (!Platform.isMacOS || !_macOsTunDnsApplied) return;
    try {
      final services = await _listMacOsEnabledNetworkServices();
      for (final svc in services) {
        await Process.run('networksetup', ['-setdnsservers', svc, 'Empty']);
      }
    } catch (_) {}
    _macOsTunDnsApplied = false;
  }
}
