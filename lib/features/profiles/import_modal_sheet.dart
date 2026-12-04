import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';
import '../../core/storage/app_file_helper.dart';

/// 三合一导入弹窗：
/// 1. 订阅 URL / 剪贴板单节点与多节点 URI 导入
/// 2. 二维码扫码 (移动端原生相机 + 桌面端/全平台本地截图图片离线解码)
/// 3. 全协议节点可视化手动配置表单
class ImportModalSheet extends ConsumerStatefulWidget {
  final SkinPalette palette;
  final void Function(String message) onShowToast;

  const ImportModalSheet({
    super.key,
    required this.palette,
    required this.onShowToast,
  });

  @override
  ConsumerState<ImportModalSheet> createState() => _ImportModalSheetState();
}

class _ImportModalSheetState extends ConsumerState<ImportModalSheet> {
  int _tabIndex = 0;
  bool _submitting = false;

  final _subNameCtrl = TextEditingController();
  final _subUrlCtrl = TextEditingController();

  ProxyProtocol _manualProto = ProxyProtocol.vless;
  final _manualNameCtrl = TextEditingController(text: '东京 IIJ · 自建低延迟 01');
  final _manualHostCtrl = TextEditingController(text: 'tyo-direct.catchme.network');
  final _manualPortCtrl = TextEditingController(text: '443');
  final _manualSecretCtrl = TextEditingController(text: 'a81f49c0-9d21-48b2-b712-90c82e114af0');
  final _manualUsernameCtrl = TextEditingController();
  final _manualPasswordCtrl = TextEditingController();
  final _manualSniCtrl = TextEditingController(text: 'www.apple.com');
  bool _manualHttpTls = false;

  @override
  void dispose() {
    _subNameCtrl.dispose();
    _subUrlCtrl.dispose();
    _manualNameCtrl.dispose();
    _manualHostCtrl.dispose();
    _manualPortCtrl.dispose();
    _manualSecretCtrl.dispose();
    _manualUsernameCtrl.dispose();
    _manualPasswordCtrl.dispose();
    _manualSniCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Dialog(
      backgroundColor: p.surfaceSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: p.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: p.brandGradient,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '导入订阅或自建节点',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '自动识别 Clash YAML / sing-box JSON / Base64 / 单节点 URI',
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.bgPrimary,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      _buildTabBtn(0, '链接 / 订阅导入'),
                      _buildTabBtn(1, '二维码扫码识别'),
                      _buildTabBtn(2, '手动配置全协议'),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (_tabIndex == 0) _buildUrlImportTab(p),
                if (_tabIndex == 1) _buildQrCodeScanTab(p),
                if (_tabIndex == 2) _buildManualNodeTab(p),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBtn(int idx, String title) {
    final p = widget.palette;
    final active = _tabIndex == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tabIndex = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: active ? p.brandGradient : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? Colors.white : p.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUrlImportTab(SkinPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldLabel('配置分组名称（可选）', p),
        _styledInput(_subNameCtrl, '例如：主力高速订阅 / 自建韩国专线', p),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _fieldLabel('订阅地址 URL 或 多行节点分享链接', p),
            TextButton.icon(
              onPressed: () async {
                final clip = await Clipboard.getData(Clipboard.kTextPlain);
                if (clip?.text != null && clip!.text!.trim().isNotEmpty) {
                  _subUrlCtrl.text = clip.text!.trim();
                  widget.onShowToast('已从剪贴板读取内容');
                }
              },
              icon: Icon(Icons.content_paste_rounded, size: 14, color: p.accentPrimary),
              label: Text('粘贴剪贴板', style: TextStyle(fontSize: 12, color: p.accentPrimary)),
            ),
          ],
        ),
        _styledInput(
          _subUrlCtrl,
          '支持 https:// 订阅地址，或 vless://, hy2://, tuic://, trojan://, vmess://, ss://, wg://',
          p,
          maxLines: 3,
          monospace: true,
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () {
                _subNameCtrl.text = '首尔 Reality 极速专线';
                _subUrlCtrl.text =
                    'vless://7c9d2b11-8a1e-44e2-a119-0092bc81e7f1@seoul-edge.example.com:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.apple.com&fp=chrome&pbk=bmXOC-F1FxEMF9dyiK2H5_1SUtzH0JuVo51h2wPfgyo&sid=6ba8#韩国首尔 Reality 专线 01';
              },
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: p.borderSubtle),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('填入示例 VLESS-Reality', style: TextStyle(fontSize: 12, color: p.textPrimary)),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: p.brandGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: ElevatedButton(
                onPressed: _submitting
                    ? null
                    : () async {
                        setState(() => _submitting = true);
                        final msg = await ref.read(appControllerProvider.notifier).importFromUrlOrRawText(
                              rawInput: _subUrlCtrl.text,
                              customName: _subNameCtrl.text,
                            );
                        setState(() => _submitting = false);
                        widget.onShowToast(msg);
                        if (mounted && msg.startsWith('成功')) {
                          Navigator.of(context).pop();
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  _submitting ? '正在解析...' : '解析并立即导入',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQrCodeScanTab(SkinPalette p) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.bgPrimary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.borderStrong),
      ),
      child: Column(
        children: [
          Container(
            width: 118,
            height: 118,
            decoration: BoxDecoration(
              color: p.surfaceGlass,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.accentPrimary, width: 2),
            ),
            child: Icon(Icons.qr_code_scanner_rounded, size: 54, color: p.accentPrimary),
          ),
          const SizedBox(height: 14),
          Text(
            '全平台离线二维码识别引擎',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            '桌面端可直接选择截图或本地二维码图片毫秒级离线解码；移动端支持调起系统相机实时扫码。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.textMuted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: p.brandGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ElevatedButton.icon(
                  onPressed: _pickAndAnalyzeQrImage,
                  icon: const Icon(Icons.image_search_rounded, size: 16, color: Colors.white),
                  label: const Text(
                    '选择二维码图片 / 截图识别',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                  ),
                ),
              ),
              if (Platform.isAndroid || Platform.isIOS)
                OutlinedButton.icon(
                  onPressed: () async {
                    final raw = await AppFileHelper.scanQrWithMobileCamera();
                    if (raw != null && raw.isNotEmpty) {
                      final msg = await ref
                          .read(appControllerProvider.notifier)
                          .importFromUrlOrRawText(rawInput: raw);
                      widget.onShowToast(msg);
                      if (mounted) Navigator.of(context).pop();
                    }
                  },
                  icon: Icon(Icons.camera_alt_rounded, size: 16, color: p.textPrimary),
                  label: Text('开启相机扫码', style: TextStyle(fontSize: 12, color: p.textPrimary)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.borderSubtle),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndAnalyzeQrImage() async {
    final filePath = await AppFileHelper.pickImageFile();
    if (filePath == null) return;

    try {
      final bytes = await File(filePath).readAsBytes();
      final decodedImg = img.decodeImage(bytes);
      if (decodedImg == null) {
        widget.onShowToast('无法读取该图片格式');
        return;
      }
      final luminance = RGBLuminanceSource(
        decodedImg.width,
        decodedImg.height,
        decodedImg
            .convert(numChannels: 4)
            .getBytes(order: img.ChannelOrder.abgr)
            .buffer
            .asInt32List(),
      );
      final bitmap = BinaryBitmap(GlobalHistogramBinarizer(luminance));
      final reader = QRCodeReader();
      final result = reader.decode(bitmap);
      final raw = result.text.trim();

      if (raw.isNotEmpty) {
        final msg = await ref.read(appControllerProvider.notifier).importFromUrlOrRawText(rawInput: raw);
        widget.onShowToast(msg);
        if (mounted) Navigator.of(context).pop();
      } else {
        widget.onShowToast('未在该图片中识别到有效二维码');
      }
    } catch (_) {
      widget.onShowToast('未在该图片中识别到有效二维码，请确保二维码清晰完整');
    }
  }

  Widget _buildManualNodeTab(SkinPalette p) {
    final isSocksOrHttp = _manualProto == ProxyProtocol.socks || _manualProto == ProxyProtocol.http;
    final isHttp = _manualProto == ProxyProtocol.http;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldLabel('代理协议类型', p),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: p.bgPrimary,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.borderSubtle),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<ProxyProtocol>(
              value: _manualProto,
              dropdownColor: p.surfaceSolid,
              isExpanded: true,
              items: ProxyProtocol.values.map((proto) {
                return DropdownMenuItem(
                  value: proto,
                  child: Text(
                    proto.displayName,
                    style: TextStyle(fontSize: 13, color: p.textPrimary),
                  ),
                );
              }).toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _manualProto = v;
                    if (v == ProxyProtocol.socks && (_manualPortCtrl.text == '443' || _manualPortCtrl.text == '8080')) {
                      _manualPortCtrl.text = '1080';
                    } else if (v == ProxyProtocol.http && (_manualPortCtrl.text == '443' || _manualPortCtrl.text == '1080')) {
                      _manualPortCtrl.text = '8080';
                    } else if (v != ProxyProtocol.socks && v != ProxyProtocol.http && (_manualPortCtrl.text == '1080' || _manualPortCtrl.text == '8080')) {
                      _manualPortCtrl.text = '443';
                    }
                  });
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        _fieldLabel('节点显示名称', p),
        _styledInput(_manualNameCtrl, '例如：美国住宅落地 / 日本东京自建专线', p),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('服务器地址 (IP / 域名)', p),
                  _styledInput(_manualHostCtrl, 'example.com', p, monospace: true),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('端口', p),
                  _styledInput(_manualPortCtrl, isSocksOrHttp ? '1080' : '443', p, monospace: true),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (isSocksOrHttp) ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('用户名 (可选)', p),
                    _styledInput(_manualUsernameCtrl, '留空表示无认证', p, monospace: true),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('密码 (可选)', p),
                    _styledInput(_manualPasswordCtrl, '留空表示无认证', p, monospace: true),
                  ],
                ),
              ),
            ],
          ),
          if (isHttp) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('启用 TLS (HTTPS 代理)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
                Switch.adaptive(
                  value: _manualHttpTls,
                  activeTrackColor: p.accentPrimary,
                  onChanged: (v) => setState(() => _manualHttpTls = v),
                ),
              ],
            ),
            if (_manualHttpTls) ...[
              const SizedBox(height: 6),
              _fieldLabel('TLS SNI 域名 (可选)', p),
              _styledInput(_manualSniCtrl, '留空默认使用服务器地址', p, monospace: true),
            ],
          ],
        ] else ...[
          _fieldLabel('UUID / 密码 / 私钥', p),
          _styledInput(_manualSecretCtrl, '输入认证密钥或 UUID', p, monospace: true),
          const SizedBox(height: 10),
          _fieldLabel('TLS SNI 伪装域名', p),
          _styledInput(_manualSniCtrl, 'www.apple.com', p, monospace: true),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: p.brandGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ElevatedButton(
              onPressed: () async {
                final name = _manualNameCtrl.text.trim().isEmpty ? '自建节点' : _manualNameCtrl.text.trim();
                final host = _manualHostCtrl.text.trim();
                final defaultPort = _manualProto == ProxyProtocol.socks
                    ? 1080
                    : (_manualProto == ProxyProtocol.http ? 8080 : 443);
                final port = int.tryParse(_manualPortCtrl.text.trim()) ?? defaultPort;

                final String? userOrUuid = isSocksOrHttp
                    ? (_manualUsernameCtrl.text.trim().isEmpty ? null : _manualUsernameCtrl.text.trim())
                    : _manualSecretCtrl.text.trim();
                final String? pass = isSocksOrHttp
                    ? (_manualPasswordCtrl.text.trim().isEmpty ? null : _manualPasswordCtrl.text.trim())
                    : _manualSecretCtrl.text.trim();
                final bool useTls = isSocksOrHttp ? (isHttp && _manualHttpTls) : true;
                final String? sni = useTls
                    ? (_manualSniCtrl.text.trim().isEmpty ? host : _manualSniCtrl.text.trim())
                    : null;

                final node = ProxyNode(
                  id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
                  name: name,
                  regionCode: ProxyNode.inferRegionCode(name),
                  protocol: _manualProto,
                  protocolBadge: isHttp ? (useTls ? 'HTTPS' : 'HTTP') : _manualProto.displayName,
                  server: host,
                  serverPort: port,
                  uuid: userOrUuid,
                  password: pass,
                  tlsEnabled: useTls,
                  sni: sni,
                  multiplier: '自建',
                );
                final msg = await ref.read(appControllerProvider.notifier).addManualNode(node);
                widget.onShowToast(msg);
                if (mounted) Navigator.of(context).pop();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
              ),
              child: const Text(
                '保存并激活节点',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(String text, SkinPalette p) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textMuted),
      ),
    );
  }

  Widget _styledInput(
    TextEditingController controller,
    String hint,
    SkinPalette p, {
    int maxLines = 1,
    bool monospace = false,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: TextStyle(
        fontSize: 12,
        fontFamily: monospace ? 'monospace' : null,
        color: p.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 12, color: p.textMuted.withValues(alpha: 0.65)),
        filled: true,
        fillColor: p.bgPrimary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.accentPrimary),
        ),
      ),
    );
  }
}
