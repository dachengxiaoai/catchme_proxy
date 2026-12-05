import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme/skin_tokens.dart';
import '../../core/models/proxy_models.dart';
import '../../core/state/app_controller.dart';

/// 全协议节点可视化 新增 / 编辑 弹窗
class NodeEditorDialog extends ConsumerStatefulWidget {
  final SkinPalette palette;
  final ProxyNode? editingNode;
  final void Function(String message) onShowToast;

  const NodeEditorDialog({
    super.key,
    required this.palette,
    this.editingNode,
    required this.onShowToast,
  });

  static Future<void> show(
    BuildContext context, {
    required SkinPalette palette,
    ProxyNode? editingNode,
    required void Function(String message) onShowToast,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => NodeEditorDialog(
        palette: palette,
        editingNode: editingNode,
        onShowToast: onShowToast,
      ),
    );
  }

  @override
  ConsumerState<NodeEditorDialog> createState() => _NodeEditorDialogState();
}

class _NodeEditorDialogState extends ConsumerState<NodeEditorDialog> {
  late ProxyProtocol _proto;
  late TextEditingController _nameCtrl;
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  late TextEditingController _uuidCtrl;
  late TextEditingController _passwordCtrl;
  late TextEditingController _usernameCtrl;
  late TextEditingController _methodCtrl;
  late TextEditingController _sniCtrl;
  late TextEditingController _wsPathCtrl;
  late TextEditingController _wsHostCtrl;
  late TextEditingController _grpcSvcCtrl;
  late TextEditingController _realityPbkCtrl;
  late TextEditingController _realitySidCtrl;
  late TextEditingController _obfsTypeCtrl;
  late TextEditingController _obfsPwdCtrl;
  late TextEditingController _wgPrivCtrl;
  late TextEditingController _wgPeerPubCtrl;
  late TextEditingController _wgAddrCtrl;
  late TextEditingController _wgMtuCtrl;

  late String _transport;
  late String _flow;
  late String _fingerprint;
  late bool _tlsEnabled;
  late bool _insecure;
  late bool _realityEnabled;

  bool get _isEditing => widget.editingNode != null;

  @override
  void initState() {
    super.initState();
    final n = widget.editingNode;
    _proto = n?.protocol ?? ProxyProtocol.vless;
    _nameCtrl = TextEditingController(text: n?.name ?? '');
    _hostCtrl = TextEditingController(text: n?.server ?? '');
    _portCtrl = TextEditingController(text: (n?.serverPort ?? 443).toString());
    _uuidCtrl = TextEditingController(text: n?.uuid ?? '');
    _passwordCtrl = TextEditingController(text: n?.password ?? '');
    _usernameCtrl = TextEditingController(text: n?.uuid ?? '');
    _methodCtrl = TextEditingController(text: n?.method ?? 'aes-256-gcm');
    _sniCtrl = TextEditingController(text: n?.sni ?? '');
    _wsPathCtrl = TextEditingController(text: n?.wsPath ?? '/');
    _wsHostCtrl = TextEditingController(text: n?.wsHost ?? '');
    _grpcSvcCtrl = TextEditingController(text: n?.grpcServiceName ?? '');
    _realityPbkCtrl = TextEditingController(text: n?.realityPublicKey ?? '');
    _realitySidCtrl = TextEditingController(text: n?.realityShortId ?? '');
    _obfsTypeCtrl = TextEditingController(text: n?.obfsType ?? '');
    _obfsPwdCtrl = TextEditingController(text: n?.obfsPassword ?? '');
    _wgPrivCtrl = TextEditingController(text: n?.wgPrivateKey ?? '');
    _wgPeerPubCtrl = TextEditingController(text: n?.wgPeerPublicKey ?? '');
    _wgAddrCtrl = TextEditingController(text: (n?.wgLocalAddress ?? const ['172.16.0.2/32']).join(','));
    _wgMtuCtrl = TextEditingController(text: (n?.wgMtu ?? 1408).toString());

    const allowedTransports = {'tcp', 'ws', 'grpc', 'httpupgrade'};
    final rawTransport = (n?.transportType ?? 'tcp').toLowerCase();
    _transport = allowedTransports.contains(rawTransport) ? rawTransport : 'tcp';
    _flow = (n?.flow == 'xtls-rprx-vision') ? 'xtls-rprx-vision' : 'none';
    const allowedFps = {'chrome', 'safari', 'firefox', 'ios', 'randomized', 'none'};
    final rawFp = (n?.utlsFingerprint ?? 'chrome').toLowerCase();
    _fingerprint = allowedFps.contains(rawFp) ? rawFp : 'chrome';

    _tlsEnabled = n?.tlsEnabled ?? (_proto != ProxyProtocol.socks && _proto != ProxyProtocol.http && _proto != ProxyProtocol.shadowsocks);
    _insecure = n?.insecure ?? false;
    _realityEnabled = n?.realityEnabled ?? false;
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _hostCtrl,
      _portCtrl,
      _uuidCtrl,
      _passwordCtrl,
      _usernameCtrl,
      _methodCtrl,
      _sniCtrl,
      _wsPathCtrl,
      _wsHostCtrl,
      _grpcSvcCtrl,
      _realityPbkCtrl,
      _realitySidCtrl,
      _obfsTypeCtrl,
      _obfsPwdCtrl,
      _wgPrivCtrl,
      _wgPeerPubCtrl,
      _wgAddrCtrl,
      _wgMtuCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isSocksOrHttp = _proto == ProxyProtocol.socks || _proto == ProxyProtocol.http;
    final isVless = _proto == ProxyProtocol.vless;
    final isVmess = _proto == ProxyProtocol.vmess;
    final isTrojan = _proto == ProxyProtocol.trojan;
    final isSs = _proto == ProxyProtocol.shadowsocks;
    final isHy2 = _proto == ProxyProtocol.hysteria2;
    final isTuic = _proto == ProxyProtocol.tuic;
    final isWg = _proto == ProxyProtocol.wireguard;
    final supportsTransport = isVless || isVmess || isTrojan;
    final supportsTlsToggle = isVless || isVmess || _proto == ProxyProtocol.http;
    final forceTls = isTrojan || isHy2 || isTuic || _proto == ProxyProtocol.anytls;

    return Dialog(
      backgroundColor: p.surfaceSolid,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: p.borderStrong),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(22),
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
                    child: Icon(_isEditing ? Icons.edit_rounded : Icons.add_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEditing ? '编辑代理节点' : '新增自定义节点',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textPrimary),
                        ),
                        Text(
                          '修改后自动持久化，连接中会自动热重载内核生效',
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
              const SizedBox(height: 14),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _label('代理协议', p),
                      _dropdown<ProxyProtocol>(
                        p: p,
                        value: _proto,
                        items: ProxyProtocol.values
                            .map((pr) => DropdownMenuItem(
                                  value: pr,
                                  child: Text(pr.displayName, style: TextStyle(fontSize: 13, color: p.textPrimary)),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _proto = v;
                            if (!_isEditing) {
                              if (v == ProxyProtocol.socks) _portCtrl.text = '1080';
                              else if (v == ProxyProtocol.http) _portCtrl.text = '8080';
                              else if (v == ProxyProtocol.wireguard) _portCtrl.text = '51820';
                              else _portCtrl.text = '443';
                            }
                            if (v == ProxyProtocol.socks || v == ProxyProtocol.shadowsocks || v == ProxyProtocol.wireguard) {
                              _tlsEnabled = false;
                            } else if (v == ProxyProtocol.trojan || v == ProxyProtocol.hysteria2 || v == ProxyProtocol.tuic || v == ProxyProtocol.anytls) {
                              _tlsEnabled = true;
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      _label('节点备注名称', p),
                      _input(_nameCtrl, '例如：香港 IEPL 专线 / 美国住宅落地', p),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _label('服务器地址 (IP / 域名)', p),
                                _input(_hostCtrl, 'example.com 或 1.2.3.4', p, mono: true),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _label('端口', p),
                                _input(_portCtrl, '443', p, mono: true),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // 认证参数区
                      if (isSocksOrHttp) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('用户名 (可选)', p),
                                  _input(_usernameCtrl, '留空无认证', p, mono: true),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('密码 (可选)', p),
                                  _input(_passwordCtrl, '留空无认证', p, mono: true),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ] else if (isVless || isVmess || isTuic) ...[
                        _label('UUID', p),
                        _input(_uuidCtrl, '9f4c8a10-6b2e-4f1a-9d31-cc82e7a109b4', p, mono: true),
                        if (isTuic) ...[
                          const SizedBox(height: 10),
                          _label('TUIC 密码', p),
                          _input(_passwordCtrl, '输入 TUIC 密码', p, mono: true),
                        ],
                        if (isVmess) ...[
                          const SizedBox(height: 10),
                          _label('加密方式 (Security)', p),
                          _input(_methodCtrl, 'auto / aes-128-gcm / chacha20-poly1305', p, mono: true),
                        ],
                      ] else if (isSs) ...[
                        _label('Shadowsocks 加密方式', p),
                        _input(_methodCtrl, '2022-blake3-aes-256-gcm / aes-256-gcm', p, mono: true),
                        const SizedBox(height: 10),
                        _label('密码', p),
                        _input(_passwordCtrl, '输入密码', p, mono: true),
                      ] else if (isWg) ...[
                        _label('PrivateKey (私钥)', p),
                        _input(_wgPrivCtrl, 'WireGuard 本机私钥', p, mono: true),
                        const SizedBox(height: 10),
                        _label('Peer PublicKey (对端公钥)', p),
                        _input(_wgPeerPubCtrl, '服务端公钥', p, mono: true),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('内网地址 (CIDR)', p),
                                  _input(_wgAddrCtrl, '172.16.0.2/32', p, mono: true),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('MTU', p),
                                  _input(_wgMtuCtrl, '1408', p, mono: true),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        _label('密码 / 密钥', p),
                        _input(_passwordCtrl, '输入认证密码', p, mono: true),
                      ],

                      if (isHy2) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('混淆类型 (可选)', p),
                                  _input(_obfsTypeCtrl, '留空或 salamander', p, mono: true),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('混淆密码 (可选)', p),
                                  _input(_obfsPwdCtrl, '留空', p, mono: true),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],

                      // 传输层参数区
                      if (supportsTransport) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('传输协议 (Transport)', p),
                                  _dropdown<String>(
                                    p: p,
                                    value: _transport,
                                    items: const ['tcp', 'ws', 'grpc', 'httpupgrade']
                                        .map((t) => DropdownMenuItem(
                                              value: t,
                                              child: Text(t.toUpperCase(), style: TextStyle(fontSize: 12, color: p.textPrimary)),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) setState(() => _transport = v);
                                    },
                                  ),
                                ],
                              ),
                            ),
                            if (isVless) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _label('流控 (Flow)', p),
                                    _dropdown<String>(
                                      p: p,
                                      value: _flow,
                                      items: const [
                                        DropdownMenuItem(value: 'none', child: Text('无 (None)', style: TextStyle(fontSize: 12))),
                                        DropdownMenuItem(
                                          value: 'xtls-rprx-vision',
                                          child: Text('xtls-rprx-vision', style: TextStyle(fontSize: 12)),
                                        ),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) setState(() => _flow = v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (_transport == 'ws' || _transport == 'httpupgrade') ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _label('WebSocket Path', p),
                                    _input(_wsPathCtrl, '/ 或 /?ed=2048', p, mono: true),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _label('Host 伪装头 (可选)', p),
                                    _input(_wsHostCtrl, 'cdn.example.com', p, mono: true),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ] else if (_transport == 'grpc') ...[
                          const SizedBox(height: 10),
                          _label('gRPC ServiceName', p),
                          _input(_grpcSvcCtrl, 'grpc', p, mono: true),
                        ],
                      ],

                      // TLS & Reality 参数区
                      if (supportsTlsToggle) ...[
                        const SizedBox(height: 10),
                        _switchRow('启用 TLS 安全传输', _tlsEnabled, p, (v) => setState(() => _tlsEnabled = v)),
                      ],
                      if (forceTls || (supportsTlsToggle && _tlsEnabled)) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('TLS SNI 域名 (留空默认服务器地址)', p),
                                  _input(_sniCtrl, 'www.apple.com', p, mono: true),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _label('uTLS 指纹', p),
                                  _dropdown<String>(
                                    p: p,
                                    value: _fingerprint,
                                    items: const ['chrome', 'safari', 'firefox', 'ios', 'randomized', 'none']
                                        .map((f) => DropdownMenuItem(
                                              value: f,
                                              child: Text(f, style: TextStyle(fontSize: 12, color: p.textPrimary)),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) setState(() => _fingerprint = v);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _switchRow('跳过证书验证 (Allow Insecure)', _insecure, p, (v) => setState(() => _insecure = v)),
                        if (isVless || isTrojan) ...[
                          _switchRow('启用 Reality 抗审查模式', _realityEnabled, p, (v) => setState(() => _realityEnabled = v)),
                          if (_realityEnabled) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('Reality PublicKey (pbk)', p),
                                      _input(_realityPbkCtrl, 'Reality 公钥', p, mono: true),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('ShortId (sid)', p),
                                      _input(_realitySidCtrl, '6ba8', p, mono: true),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('取消', style: TextStyle(color: p.textMuted)),
                  ),
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(gradient: p.brandGradient, borderRadius: BorderRadius.circular(12)),
                    child: ElevatedButton(
                      onPressed: _onSave,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                      ),
                      child: Text(
                        _isEditing ? '保存修改' : '添加节点',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onSave() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) {
      widget.onShowToast('服务器地址不能为空');
      return;
    }

    final defaultPort = _proto == ProxyProtocol.socks
        ? 1080
        : (_proto == ProxyProtocol.http ? 8080 : (_proto == ProxyProtocol.wireguard ? 51820 : 443));
    final port = int.tryParse(_portCtrl.text.trim()) ?? defaultPort;
    final name = _nameCtrl.text.trim().isEmpty ? '${_proto.displayName}-$host' : _nameCtrl.text.trim();

    final isSocksOrHttp = _proto == ProxyProtocol.socks || _proto == ProxyProtocol.http;
    final forceTls = _proto == ProxyProtocol.trojan ||
        _proto == ProxyProtocol.hysteria2 ||
        _proto == ProxyProtocol.tuic ||
        _proto == ProxyProtocol.anytls;
    final tls = forceTls || ((_proto == ProxyProtocol.vless || _proto == ProxyProtocol.vmess || _proto == ProxyProtocol.http) && _tlsEnabled);

    final badge = switch (_proto) {
      ProxyProtocol.vless => _realityEnabled
          ? 'VLESS · Reality'
          : (_flow == 'xtls-rprx-vision' ? 'VLESS · Vision' : 'VLESS · ${_transport.toUpperCase()}'),
      ProxyProtocol.vmess => 'VMess · ${_transport.toUpperCase()}',
      ProxyProtocol.trojan => _realityEnabled ? 'Trojan · Reality' : 'Trojan · TLS',
      ProxyProtocol.http => tls ? 'HTTPS' : 'HTTP',
      ProxyProtocol.shadowsocks => _methodCtrl.text.trim().startsWith('2022-') ? 'SS-2022' : 'Shadowsocks',
      _ => _proto.displayName,
    };

    final old = widget.editingNode;
    final node = ProxyNode(
      id: old?.id ?? 'manual_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      regionCode: (old != null && old.server == host) ? old.regionCode : ProxyNode.inferRegionCode(name),
      protocol: _proto,
      protocolBadge: badge,
      server: host,
      serverPort: port,
      uuid: isSocksOrHttp
          ? (_usernameCtrl.text.trim().isEmpty ? null : _usernameCtrl.text.trim())
          : (_uuidCtrl.text.trim().isEmpty ? null : _uuidCtrl.text.trim()),
      password: _passwordCtrl.text.trim().isEmpty ? null : _passwordCtrl.text.trim(),
      method: _methodCtrl.text.trim().isEmpty ? null : _methodCtrl.text.trim(),
      alterId: old?.alterId ?? 0,
      tlsEnabled: tls,
      sni: tls ? (_sniCtrl.text.trim().isEmpty ? host : _sniCtrl.text.trim()) : null,
      insecure: _insecure,
      alpn: old?.alpn ?? const [],
      utlsFingerprint: (tls && _fingerprint != 'none') ? _fingerprint : null,
      flow: (_proto == ProxyProtocol.vless && _flow != 'none') ? _flow : null,
      realityEnabled: tls && _realityEnabled && (_proto == ProxyProtocol.vless || _proto == ProxyProtocol.trojan),
      realityPublicKey: _realityPbkCtrl.text.trim().isEmpty ? null : _realityPbkCtrl.text.trim(),
      realityShortId: _realitySidCtrl.text.trim().isEmpty ? null : _realitySidCtrl.text.trim(),
      transportType: (_proto == ProxyProtocol.vless || _proto == ProxyProtocol.vmess || _proto == ProxyProtocol.trojan)
          ? _transport
          : 'tcp',
      wsPath: _wsPathCtrl.text.trim().isEmpty ? '/' : _wsPathCtrl.text.trim(),
      wsHost: _wsHostCtrl.text.trim().isEmpty ? null : _wsHostCtrl.text.trim(),
      grpcServiceName: _grpcSvcCtrl.text.trim().isEmpty ? null : _grpcSvcCtrl.text.trim(),
      obfsType: _obfsTypeCtrl.text.trim().isEmpty ? null : _obfsTypeCtrl.text.trim(),
      obfsPassword: _obfsPwdCtrl.text.trim().isEmpty ? null : _obfsPwdCtrl.text.trim(),
      congestionControl: old?.congestionControl,
      wgPrivateKey: _wgPrivCtrl.text.trim().isEmpty ? null : _wgPrivCtrl.text.trim(),
      wgPeerPublicKey: _wgPeerPubCtrl.text.trim().isEmpty ? null : _wgPeerPubCtrl.text.trim(),
      wgLocalAddress: _wgAddrCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      wgMtu: int.tryParse(_wgMtuCtrl.text.trim()) ?? 1408,
      latencyMs: old?.latencyMs ?? -1,
      packetLossRate: old?.packetLossRate ?? 0.0,
      consumedBytes: old?.consumedBytes ?? 0,
      multiplier: old?.multiplier ?? '自建',
      profileId: old?.profileId ?? 'local',
      ipLocation: (old != null && old.server == host) ? old.ipLocation : null,
      resolvedIp: (old != null && old.server == host) ? old.resolvedIp : null,
      rawSingBoxOutbound: null, // 编辑后清理原始 JSON 兜底，确保修改字段生效
    );

    final ctrl = ref.read(appControllerProvider.notifier);
    final msg = _isEditing ? await ctrl.updateNode(node) : await ctrl.addManualNode(node);
    widget.onShowToast(msg);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _label(String text, SkinPalette p) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.textMuted)),
      );

  Widget _input(TextEditingController ctrl, String hint, SkinPalette p, {bool mono = false}) => TextField(
        controller: ctrl,
        style: TextStyle(fontSize: 12, fontFamily: mono ? 'monospace' : null, color: p.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 11, color: p.textMuted.withValues(alpha: 0.65)),
          filled: true,
          fillColor: p.bgPrimary,
          contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: BorderSide(color: p.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(11),
            borderSide: BorderSide(color: p.accentPrimary),
          ),
        ),
      );

  Widget _dropdown<T>({
    required SkinPalette p,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: p.bgPrimary,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: p.borderSubtle),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            dropdownColor: p.surfaceSolid,
            isExpanded: true,
            items: items,
            onChanged: onChanged,
          ),
        ),
      );

  Widget _switchRow(String title, bool value, SkinPalette p, ValueChanged<bool> onChanged) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
          Switch.adaptive(value: value, activeTrackColor: p.accentPrimary, onChanged: onChanged),
        ],
      );
}
