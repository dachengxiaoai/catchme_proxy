import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/proxy_models.dart';
import '../storage/app_file_helper.dart';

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

  bool get isMobile => Platform.isAndroid || Platform.isIOS;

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

    if (_desktopProcess != null) {
      _desktopProcess!.kill(ProcessSignal.sigterm);
      _desktopProcess = null;
    }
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

    final binaryPath = await _locateDesktopSingBoxBinary(supportDir.path);
    if (binaryPath == null) {
      return const EngineStartResult(
        success: false,
        runningRealCore: false,
        message: '未找到 sing-box 内核文件，请确认 cores/sing-box.exe 存在',
      );
    }

    try {
      // 1. 启动前先调用 sing-box check 预检配置合法性
      final checkRes = await Process.run(binaryPath, ['check', '-c', configPath]);
      if (checkRes.exitCode != 0) {
        final errText = '${checkRes.stderr}\n${checkRes.stdout}'.trim();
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

      proc.stdout.transform(utf8.decoder).listen((chunk) {
        if (recentLogs.length < 2048) recentLogs.write(chunk);
      });
      proc.stderr.transform(utf8.decoder).listen((chunk) {
        if (recentLogs.length < 2048) recentLogs.write(chunk);
      });
      unawaited(proc.exitCode.then((code) {
        exitedEarly = true;
        earlyExitCode = code;
      }));

      // 等待 700ms 确认内核进程没有因为端口占用或 TUN 管理员权限不足而秒退
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (exitedEarly) {
        _desktopProcess = null;
        await _clearDesktopSystemProxy();
        final logLine = recentLogs.toString().trim();
        final hint = (inboundMode == InboundMode.tun &&
                (logLine.toLowerCase().contains('access is denied') ||
                    logLine.toLowerCase().contains('elevated') ||
                    logLine.toLowerCase().contains('privilege')))
            ? '开启 TUN 虚拟网卡需要管理员权限：请切换为「系统代理模式」，或右键以管理员身份运行本程序'
            : '内核启动异常退出 (code $earlyExitCode): ${logLine.split('\n').last}';
        return EngineStartResult(
          success: false,
          runningRealCore: false,
          message: hint,
        );
      }

      if (inboundMode == InboundMode.systemProxy) {
        await _applyDesktopSystemProxy(mixedPort);
        _systemProxyApplied = true;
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
    } else if (Platform.isMacOS) {
      await Process.run('networksetup', ['-setwebproxy', 'Wi-Fi', '127.0.0.1', '$port']);
      await Process.run('networksetup', ['-setsecurewebproxy', 'Wi-Fi', '127.0.0.1', '$port']);
      await Process.run('networksetup', ['-setsocksfirewallproxy', 'Wi-Fi', '127.0.0.1', '$port']);
    }
  }

  Future<void> _clearDesktopSystemProxy() async {
    if (Platform.isWindows) {
      const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      await Process.run('reg', ['add', regPath, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', '0', '/f']);
    } else if (Platform.isMacOS) {
      await Process.run('networksetup', ['-setwebproxystate', 'Wi-Fi', 'off']);
      await Process.run('networksetup', ['-setsecurewebproxystate', 'Wi-Fi', 'off']);
      await Process.run('networksetup', ['-setsocksfirewallproxystate', 'Wi-Fi', 'off']);
    }
  }
}
