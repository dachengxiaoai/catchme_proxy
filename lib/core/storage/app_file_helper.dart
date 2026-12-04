import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// 跨平台轻量文件存储与系统原生对话框工具（零 C++ 插件 DLL 依赖）
class AppFileHelper {
  static const MethodChannel _nativeChannel = MethodChannel('com.catchme.proxy/vpn');
  static String? cachedAndroidFilesDir;

  /// 获取跨平台持久化数据目录
  static Future<Directory> getAppSupportDir() async {
    String basePath;
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
      basePath = p.join(appData, 'CatchMeProxy');
    } else if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      basePath = p.join(home, 'Library', 'Application Support', 'CatchMeProxy');
    } else if (Platform.isLinux) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      basePath = p.join(home, '.config', 'catchme_proxy');
    } else if (Platform.isAndroid) {
      if (cachedAndroidFilesDir == null) {
        try {
          cachedAndroidFilesDir = await _nativeChannel.invokeMethod<String>('getAppFilesDir');
        } catch (_) {}
      }
      basePath = cachedAndroidFilesDir ?? p.join(Directory.systemTemp.path, 'catchme_proxy');
    } else {
      basePath = p.join(Directory.systemTemp.path, 'catchme_proxy');
    }
    final dir = Directory(basePath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 读取本地持久化状态 JSON
  static Future<Map<String, dynamic>?> readPersistedState() async {
    try {
      final dir = await getAppSupportDir();
      final file = File(p.join(dir.path, 'app_state.json'));
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      return jsonDecode(content) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// 保存本地持久化状态 JSON
  static Future<void> writePersistedState(Map<String, dynamic> data) async {
    try {
      final dir = await getAppSupportDir();
      final file = File(p.join(dir.path, 'app_state.json'));
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    } catch (_) {}
  }

  /// 唤起系统原生图片文件选择器（用于选择二维码截图文件）
  static Future<String?> pickImageFile() async {
    if (Platform.isWindows) {
      try {
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-STA',
          '-Command',
          'Add-Type -AssemblyName System.Windows.Forms; '
              r'$dlg = New-Object System.Windows.Forms.OpenFileDialog; '
              r'$dlg.Title = "选择包含节点或订阅二维码的图片"; '
              r'$dlg.Filter = "图片文件 (*.png;*.jpg;*.jpeg;*.bmp;*.webp)|*.png;*.jpg;*.jpeg;*.bmp;*.webp|所有文件 (*.*)|*.*"; '
              r'if ($dlg.ShowDialog() -eq "OK") { Write-Output $dlg.FileName }'
        ]);
        final out = res.stdout.toString().trim();
        return out.isNotEmpty ? out : null;
      } catch (_) {
        return null;
      }
    } else if (Platform.isMacOS) {
      try {
        final res = await Process.run('osascript', [
          '-e',
          'POSIX path of (choose file of type {"public.image"} with prompt "选择包含二维码的图片")'
        ]);
        final out = res.stdout.toString().trim();
        return out.isNotEmpty ? out : null;
      } catch (_) {
        return null;
      }
    } else {
      try {
        return await _nativeChannel.invokeMethod<String>('pickQrImage');
      } catch (_) {
        return null;
      }
    }
  }

  /// 移动端唤起原生摄像头扫码
  static Future<String?> scanQrWithMobileCamera() async {
    try {
      return await _nativeChannel.invokeMethod<String>('scanQrCamera');
    } catch (_) {
      return null;
    }
  }

  /// 查询当前 Windows / macOS 是否已开启开机自启
  static Future<bool> isLaunchAtStartupEnabled() async {
    try {
      if (Platform.isWindows) {
        final res = await Process.run(
          'reg',
          ['query', r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run', '/v', 'CatchMeProxy'],
        );
        return res.exitCode == 0;
      } else if (Platform.isMacOS) {
        final home = Platform.environment['HOME'] ?? '';
        if (home.isEmpty) return false;
        return File(p.join(home, 'Library', 'LaunchAgents', 'com.catchme.proxy.plist')).existsSync();
      }
    } catch (_) {}
    return false;
  }

  /// 设置或取消 Windows / macOS 开机自启
  static Future<bool> setLaunchAtStartup(bool enabled) async {
    try {
      if (Platform.isWindows) {
        const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
        if (enabled) {
          final exePath = Platform.resolvedExecutable;
          final res = await Process.run(
            'reg',
            ['add', regPath, '/v', 'CatchMeProxy', '/t', 'REG_SZ', '/d', '"$exePath"', '/f'],
          );
          return res.exitCode == 0;
        } else {
          final res = await Process.run('reg', ['delete', regPath, '/v', 'CatchMeProxy', '/f']);
          return res.exitCode == 0 || res.stderr.toString().isNotEmpty;
        }
      } else if (Platform.isMacOS) {
        final home = Platform.environment['HOME'] ?? '';
        if (home.isEmpty) return false;
        final agentDir = Directory(p.join(home, 'Library', 'LaunchAgents'));
        final plistFile = File(p.join(agentDir.path, 'com.catchme.proxy.plist'));
        if (enabled) {
          if (!await agentDir.exists()) await agentDir.create(recursive: true);
          final exePath = Platform.resolvedExecutable;
          final plistContent = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.catchme.proxy</string>
  <key>ProgramArguments</key>
  <array>
    <string>$exePath</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
''';
          await plistFile.writeAsString(plistContent);
          return true;
        } else {
          if (await plistFile.exists()) await plistFile.delete();
          return true;
        }
      }
    } catch (_) {}
    return false;
  }
}
