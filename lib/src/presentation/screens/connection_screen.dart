import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../application/demo_controller.dart';
import '../../application/client_update_checker.dart';
import '../../application/background_connection_service.dart';
import '../../application/beta_build_config.dart';
import '../../application/saved_connection_profile.dart';
import '../../domain/models.dart';
import '../../domain/pairing_profile.dart';
import '../../domain/transport_protocol.dart';
import '../components/glass_surface.dart';
import '../components/rounded_text_field.dart';
import '../components/update_check_card.dart';
import '../shad_theme.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({
    required this.controller,
    this.savedConnection,
    super.key,
  });

  final DemoController controller;
  final Future<SavedConnectionProfile?>? savedConnection;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen>
    with AutomaticKeepAliveClientMixin<ConnectionScreen> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _hostController = TextEditingController();
  final _portController = TextEditingController(text: '8910');
  final _tokenController = TextEditingController();
  final _directUrlController = TextEditingController();
  final _relayUrlController = TextEditingController();
  final _relayRoomController = TextEditingController();
  final _relayTokenController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _validationMessage;
  bool _relayMode = false;
  bool _forceRelay = false;
  bool _showPairingInvite = false;
  List<String> _lanAddresses = const [];
  bool _hasSavedDeviceIdentity = false;
  bool _backgroundKeepAlive = false;
  bool _backgroundServiceBusy = false;
  List<SavedConnectionProfile> _savedProfiles = const [];
  String? _editingProfileId;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _hostController.text = '127.0.0.1';
    if (isBetaClient) {
      final betaUri = Uri.tryParse(betaHostUrl);
      if (betaUri != null &&
          betaUri.scheme == 'wss' &&
          betaUri.host.isNotEmpty) {
        _hostController.text = betaUri.host;
        _portController.text = '${betaUri.hasPort ? betaUri.port : 443}';
        _directUrlController.text = betaHostUrl;
      }
      _tokenController.text = betaAccessKey;
    }
    unawaited(_loadBackgroundKeepAlive());
    unawaited(_loadSavedConnection());
    unawaited(_loadLocalDevConfig());
  }

  Future<void> _loadBackgroundKeepAlive() async {
    final enabled = await BackgroundConnectionService.readEnabled();
    if (mounted) setState(() => _backgroundKeepAlive = enabled);
  }

  Future<void> _setBackgroundKeepAlive(bool enabled) async {
    if (_backgroundServiceBusy) return;
    setState(() => _backgroundServiceBusy = true);
    try {
      await BackgroundConnectionService.setEnabled(enabled);
      if (mounted) setState(() => _backgroundKeepAlive = enabled);
    } catch (error) {
      if (mounted) {
        ShadToaster.of(
          context,
        ).show(ShadToast(title: Text('无法更改后台连接设置：$error')));
      }
    } finally {
      if (mounted) setState(() => _backgroundServiceBusy = false);
    }
  }

  Future<void> _loadSavedConnection() async {
    try {
      final profile =
          await (widget.savedConnection ??
              SavedConnectionProfile.restore(widget.controller));
      final profiles = await SavedConnectionProfile.loadAll();
      if (!mounted) return;
      setState(() {
        _savedProfiles = profiles;
        if (profile != null) {
          _editingProfileId = profile.id;
          _setFormFromProfile(profile);
        }
      });
    } catch (_) {
      // Secure storage can be unavailable on web builds and restricted devices.
    }
  }

  Future<void> _saveConnection() async {
    try {
      final port = int.tryParse(_portController.text.trim()) ?? 8910;
      final profile = await SavedConnectionProfile.save(
        id: _editingProfileId,
        name: _savedProfiles
            .where((item) => item.id == _editingProfileId)
            .firstOrNull
            ?.name,
        host: _hostController.text.trim(),
        port: port,
        lanAddresses: _lanAddresses,
        directUrl: _directUrlController.text.trim(),
        relayUrl: _relayUrlController.text.trim(),
        relayRoom: _relayRoomController.text.trim(),
        relayToken: _relayTokenController.text.trim(),
        forceRelay: _forceRelay,
      );
      _editingProfileId = profile.id;
      _savedProfiles = await SavedConnectionProfile.loadAll();
    } catch (_) {
      // Keep the active connection even if route persistence is unavailable.
    }
  }

  void _setFormFromProfile(SavedConnectionProfile profile) {
    _hostController.text = profile.host;
    _portController.text = profile.port.toString();
    _directUrlController.text = profile.directUrl ?? '';
    _lanAddresses = profile.lanAddresses;
    _relayUrlController.text = profile.relayUrl ?? '';
    _relayRoomController.text = profile.relayRoom ?? '';
    _relayTokenController.text = profile.relayToken ?? '';
    _forceRelay = profile.forceRelay;
    _relayMode =
        _forceRelay ||
        (profile.host.isEmpty &&
            profile.lanAddresses.isEmpty &&
            _relayUrlController.text.isNotEmpty);
    _hasSavedDeviceIdentity = profile.hasDeviceIdentity;
    _tokenController.clear();
  }

  Future<void> _startAddingHost() async {
    if (widget.controller.isLive) await _saveConnection();
    setState(() {
      _editingProfileId = null;
      _hostController.clear();
      _portController.text = '8910';
      _tokenController.clear();
      _directUrlController.clear();
      _relayUrlController.clear();
      _relayRoomController.clear();
      _relayTokenController.clear();
      _lanAddresses = const [];
      _relayMode = false;
      _forceRelay = false;
      _hasSavedDeviceIdentity = false;
      _validationMessage = null;
    });
  }

  Future<void> _switchHost(SavedConnectionProfile profile) async {
    if (_editingProfileId == profile.id && widget.controller.isLive) return;
    setState(() {
      _editingProfileId = profile.id;
      _setFormFromProfile(profile);
      _validationMessage = '正在切换到 ${profile.name}…';
    });
    try {
      await SavedConnectionProfile.connectTo(widget.controller, profile);
      final profiles = await SavedConnectionProfile.loadAll();
      if (!mounted) return;
      setState(() {
        _savedProfiles = profiles;
        _validationMessage = widget.controller.isLive
            ? '已连接到 ${profile.name}。'
            : widget.controller.connectionError ?? '无法连接到 ${profile.name}。';
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _validationMessage =
            widget.controller.connectionError ?? '无法连接到 ${profile.name}。',
      );
    }
  }

  Future<void> _removeHost(SavedConnectionProfile profile) async {
    if (_editingProfileId == profile.id && widget.controller.isLive) {
      await widget.controller.disconnect();
    }
    await SavedConnectionProfile.remove(profile.id);
    final profiles = await SavedConnectionProfile.loadAll();
    if (!mounted) return;
    final wasEditing = _editingProfileId == profile.id;
    setState(() {
      _savedProfiles = profiles;
    });
    if (wasEditing) await _startAddingHost();
  }

  Future<void> _renameHost(SavedConnectionProfile profile) async {
    final nameController = TextEditingController(text: profile.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        title: const Text('重命名主机'),
        content: RoundedTextField(
          controller: nameController,
          autofocus: true,
          maxLength: 48,
          labelText: '显示名称',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, nameController.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.trim().isEmpty) return;
    await SavedConnectionProfile.rename(profile.id, name);
    final profiles = await SavedConnectionProfile.loadAll();
    if (mounted) setState(() => _savedProfiles = profiles);
  }

  Widget _savedHosts(bool compact) => GlassSurface(
    padding: EdgeInsets.all(compact ? 13 : 16),
    radius: 8,
    blur: 8,
    shadow: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '已配对主机',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ShadButton.outline(
              key: const Key('add-saved-host'),
              size: ShadButtonSize.sm,
              onPressed: _startAddingHost,
              leading: const Icon(LucideIcons.plus, size: 15),
              child: const Text('添加主机'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_savedProfiles.isEmpty)
          Text('配对成功的主机会显示在这里。', style: Theme.of(context).textTheme.bodySmall)
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final profile in _savedProfiles)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    profile.id == _editingProfileId
                        ? ShadButton(
                            key: Key('saved-host-${profile.id}'),
                            size: ShadButtonSize.sm,
                            onPressed: () => unawaited(_switchHost(profile)),
                            leading: const Icon(
                              LucideIcons.monitorCheck,
                              size: 15,
                            ),
                            child: Text(
                              profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          )
                        : ShadButton.outline(
                            key: Key('saved-host-${profile.id}'),
                            size: ShadButtonSize.sm,
                            onPressed: () => unawaited(_switchHost(profile)),
                            leading: const Icon(LucideIcons.monitor, size: 15),
                            child: Text(
                              profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    SizedBox(
                      width: 34,
                      height: 34,
                      child: ShadIconButton.ghost(
                        key: Key('rename-saved-host-${profile.id}'),
                        onPressed: () => unawaited(_renameHost(profile)),
                        icon: const Icon(LucideIcons.pencil, size: 14),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      height: 34,
                      child: ShadIconButton.ghost(
                        key: Key('remove-saved-host-${profile.id}'),
                        onPressed: () => unawaited(_removeHost(profile)),
                        icon: const Icon(LucideIcons.x, size: 15),
                      ),
                    ),
                  ],
                ),
            ],
          ),
      ],
    ),
  );

  Future<void> _loadLocalDevConfig() async {
    if (!kIsWeb) return;
    final pageUri = Uri.base;
    if (!_isLoopbackHost(pageUri.host)) return;
    final requestedPort = int.tryParse(
      pageUri.queryParameters['hostPort'] ?? '8910',
    );
    if (requestedPort == null || requestedPort < 1 || requestedPort > 65535) {
      return;
    }
    try {
      final apiHost = pageUri.host.toLowerCase() == 'localhost'
          ? '127.0.0.1'
          : pageUri.host;
      final response = await http.get(
        Uri(
          scheme: 'http',
          host: apiHost,
          port: requestedPort,
          path: '/dev-config',
        ),
      );
      if (response.statusCode != 200) return;
      final config = jsonDecode(response.body);
      if (config is! Map<String, dynamic>) return;
      final port = int.tryParse(config['port']?.toString() ?? '');
      if (port == null || port < 1 || port > 65535) {
        return;
      }
      if (!mounted) return;
      _portController.text = port.toString();
      _validationMessage = '本地调试配置已检测到。旧版长期配对令牌已停用，请在主机 GUI 生成新的配对邀请。';
    } catch (_) {
      // Automatic pairing is optional; manual connection remains available.
    }
  }

  bool _isLoopbackHost(String host) =>
      const {'localhost', '127.0.0.1', '::1'}.contains(host.toLowerCase());

  @override
  void dispose() {
    _scrollController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _tokenController.dispose();
    _directUrlController.dispose();
    _relayUrlController.dispose();
    _relayRoomController.dispose();
    _relayTokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final wide = viewportWidth >= 1118;
    final compact = viewportWidth < 420;
    final status = AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => _ConnectionStatus(controller: widget.controller),
    );
    final backgroundKeepAlive = BackgroundConnectionService.isSupported
        ? Container(
            key: const Key('background-connection-setting'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: shadMutedBackground.withValues(alpha: .55),
              border: Border.all(color: shadLine),
              borderRadius: BorderRadius.circular(
                clientCornerRadius(context, 16),
              ),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.bellRing, size: 18, color: shadMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '后台保持连接',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Text(
                        '常驻通知可减少断连；省电策略仍可能暂停网络。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                ShadSwitch(
                  key: const Key('background-connection-toggle'),
                  value: _backgroundKeepAlive,
                  enabled: !_backgroundServiceBusy,
                  onChanged: _setBackgroundKeepAlive,
                ),
              ],
            ),
          )
        : const SizedBox.shrink();
    final form = GlassSurface(
      padding: EdgeInsets.all(compact ? 14 : 18),
      radius: 8,
      blur: 8,
      shadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '设备配对',
            style: compact
                ? Theme.of(context).textTheme.titleMedium
                : Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            '扫描主机二维码，或手动填写配对信息。首次连接需在电脑端批准。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          SizedBox(
            key: const Key('connection-route-tabs-boundary'),
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tabWidth = constraints.maxWidth / 2;
                return ShadTabs<bool>(
                  key: const Key('connection-route-tabs'),
                  value: _relayMode,
                  gap: 0,
                  scrollable: false,
                  onChanged: (relayMode) => setState(() {
                    _relayMode = relayMode;
                    _forceRelay = relayMode;
                  }),
                  tabs: [
                    ShadTab<bool>(
                      value: false,
                      width: tabWidth,
                      content: const SizedBox.shrink(),
                      leading: const Icon(LucideIcons.wifi, size: 14),
                      child: const Text('局域网直连'),
                    ),
                    ShadTab<bool>(
                      value: true,
                      width: tabWidth,
                      content: const SizedBox.shrink(),
                      leading: const Icon(LucideIcons.network, size: 14),
                      child: const Text('自托管中继'),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Form(
            key: _formKey,
            child: Column(
              children: [
                if (isBetaClient) ...[
                  RoundedTextFormField(
                    key: const Key('beta-host-url'),
                    controller: _directUrlController,
                    readOnly: true,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    labelText: '体验主机 WSS',
                    prefixIcon: const Icon(LucideIcons.globe2),
                    hintText: '等待体验服配置',
                    validator: _validateDirectUrl,
                  ),
                  const SizedBox(height: 12),
                  RoundedTextFormField(
                    key: const Key('beta-access-key'),
                    controller: _tokenController,
                    readOnly: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    obscureText: true,
                    labelText: '体验访问密钥',
                    prefixIcon: const Icon(LucideIcons.keyRound),
                    validator: (_) =>
                        isBetaClientConfigured ? null : '体验服尚未配置 WSS 地址或访问密钥',
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('已预填体验服连接信息。点击连接即可进入共享体验工作区。'),
                  ),
                ] else if (_relayMode) ...[
                  RoundedTextFormField(
                    key: const Key('connection-relay-url'),
                    controller: _relayUrlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    labelText: '中继服务器地址',
                    prefixIcon: const Icon(LucideIcons.globe),
                    hintText: 'wss://relay.example.com',
                    validator: _validateRelayUrl,
                  ),
                  const SizedBox(height: 12),
                  RoundedTextFormField(
                    key: const Key('connection-relay-room'),
                    controller: _relayRoomController,
                    autocorrect: false,
                    labelText: '房间 ID',
                    prefixIcon: const Icon(LucideIcons.hash),
                    validator: (value) =>
                        RegExp(r'^[A-Za-z0-9_-]{12,96}$').hasMatch(value.trim())
                        ? null
                        : '请输入 12–96 位房间 ID',
                  ),
                  const SizedBox(height: 12),
                  RoundedTextFormField(
                    key: const Key('connection-relay-token'),
                    controller: _relayTokenController,
                    obscureText: true,
                    autocorrect: false,
                    labelText: '中继访问密钥',
                    prefixIcon: const Icon(LucideIcons.keyRound),
                    validator: (value) =>
                        value.trim().length < 32 ? '请输入中继配置的完整密钥' : null,
                  ),
                  const SizedBox(height: 12),
                  if (_hasSavedDeviceIdentity)
                    const _PairingSavedStatus()
                  else ...[
                    RoundedTextFormField(
                      key: const Key('connection-host-token'),
                      controller: _tokenController,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: !_showPairingInvite,
                      suffixIcon: _pairingInviteVisibilityButton(),
                      labelText: '电脑主机配对令牌',
                      prefixIcon: const Icon(LucideIcons.lockKeyhole),
                      validator: (value) =>
                          value.trim().length < 32 ? '请输入主机生成的限时配对邀请' : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '这是一次性邀请；连接成功后会自动清空，设备凭据已保存。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ] else ...[
                  RoundedTextFormField(
                    key: const Key('connection-host'),
                    controller: _hostController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    labelText: '主机地址',
                    prefixIcon: const Icon(LucideIcons.laptop),
                    hintText: '127.0.0.1',
                    validator: _validateHost,
                  ),
                  const SizedBox(height: 12),
                  RoundedTextFormField(
                    key: const Key('connection-port'),
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    labelText: '端口',
                    prefixIcon: const Icon(LucideIcons.radio),
                    validator: _validatePort,
                  ),
                  const SizedBox(height: 12),
                  if (_hasSavedDeviceIdentity)
                    const _PairingSavedStatus()
                  else ...[
                    RoundedTextFormField(
                      key: const Key('connection-token'),
                      controller: _tokenController,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: !_showPairingInvite,
                      suffixIcon: _pairingInviteVisibilityButton(),
                      labelText: '主机配对邀请',
                      prefixIcon: const Icon(LucideIcons.keyRound),
                      validator: (value) =>
                          _hasSavedDeviceIdentity || value.trim().length >= 32
                          ? null
                          : '请输入主机生成的限时配对邀请',
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '这是一次性邀请；连接成功后会自动清空，设备凭据已保存。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  RoundedTextFormField(
                    key: const Key('connection-direct-url'),
                    controller: _directUrlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    labelText: '公网主机 WSS（可选）',
                    prefixIcon: const Icon(LucideIcons.globe2),
                    hintText: 'wss://host.example.com/ws',
                    validator: _validateDirectUrl,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.start,
            spacing: 8,
            runSpacing: 8,
            children: [
              AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: widget.controller.isLive
                      ? ShadButton.outline(
                          key: const Key('disconnect-local-host'),
                          onPressed: _disconnect,
                          leading: const Icon(LucideIcons.unlink),
                          child: const Text('断开连接'),
                        )
                      : ShadButton(
                          key: const Key('connect-local-host'),
                          onPressed:
                              widget.controller.connectionStatus ==
                                  HostConnectionStatus.connecting
                              ? null
                              : _connect,
                          leading:
                              widget.controller.connectionStatus ==
                                  HostConnectionStatus.connecting
                              ? const SizedBox(
                                  width: 18,
                                  child: ShadProgress(minHeight: 2),
                                )
                              : const Icon(LucideIcons.link),
                          child: Text(
                            widget.controller.connectionStatus ==
                                    HostConnectionStatus.connecting
                                ? '正在连接'
                                : '连接本机主机',
                          ),
                        ),
                ),
              ),
              if (compact)
                Tooltip(
                  message: '扫描主机配对二维码',
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: ShadIconButton.outline(
                      key: const Key('scan-pairing-qr'),
                      onPressed: _scanPairingCode,
                      icon: const Icon(LucideIcons.scanLine),
                    ),
                  ),
                ),
              if (!compact)
                ShadButton.outline(
                  key: const Key('scan-pairing-qr'),
                  onPressed: _scanPairingCode,
                  leading: const Icon(LucideIcons.scanLine),
                  child: const Text('扫描主机配对二维码'),
                ),
            ],
          ),
          if (_validationMessage != null) ...[
            const SizedBox(height: 12),
            _ValidationResult(message: _validationMessage!),
          ],
        ],
      ),
    );
    final routes = AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => GlassSurface(
        padding: EdgeInsets.all(compact ? 14 : 18),
        radius: 8,
        blur: 8,
        shadow: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('连接路径', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _RouteRow(
              icon: LucideIcons.wifi,
              title: '局域网 / 本机直连',
              status: widget.controller.connectionRoute == '局域网直连'
                  ? '当前路线'
                  : '优先尝试',
              color: widget.controller.connectionRoute == '局域网直连'
                  ? shadSuccess
                  : shadMuted,
            ),
            _RouteRow(
              icon: LucideIcons.globe,
              title: 'IPv6 / 点对点直连',
              status: '暂不可用',
              color: shadMuted,
            ),
            _RouteRow(
              icon: LucideIcons.network,
              title: '自托管 WebSocket 中继',
              status: widget.controller.connectionRoute == '中继'
                  ? '当前路线'
                  : _relayMode
                  ? '手动优先'
                  : '自动兜底',
              color: widget.controller.connectionRoute == '中继'
                  ? shadSuccess
                  : shadMuted,
            ),
            const SizedBox(height: 14),
            const _SecurityNote(),
          ],
        ),
      ),
    );

    return ListView(
      key: const PageStorageKey<String>('connection-page-scroll'),
      controller: _scrollController,
      physics: const ClampingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        compact ? 14 : 18,
        compact ? 12 : 20,
        compact ? 14 : 18,
        compact ? 16 : 24,
      ),
      children: [
        if (wide)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      children: [
                        _savedHosts(false),
                        const SizedBox(height: 14),
                        form,
                      ],
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: [
                        status,
                        const SizedBox(height: 14),
                        backgroundKeepAlive,
                        const SizedBox(height: 14),
                        routes,
                        const SizedBox(height: 14),
                        AnimatedBuilder(
                          animation: widget.controller,
                          builder: (context, _) => _TopologyPanel(
                            topology: widget.controller.topology,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const _AgentAccessAbout(),
                        const SizedBox(height: 12),
                        UpdateCheckCard(
                          product: 'client',
                          target: kIsWeb ? 'web' : 'android',
                          currentVersion: ClientUpdateChecker.currentVersion,
                          currentBuild: ClientUpdateChecker.currentBuild
                              .toString(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Text(
            '连接设备',
            style: compact
                ? Theme.of(context).textTheme.titleLarge
                : Theme.of(context).textTheme.headlineSmall,
          ),
          SizedBox(height: compact ? 8 : 12),
          status,
          SizedBox(height: compact ? 10 : 14),
          _savedHosts(compact),
          if (BackgroundConnectionService.isSupported) ...[
            SizedBox(height: compact ? 10 : 14),
            backgroundKeepAlive,
          ],
          SizedBox(height: compact ? 10 : 14),
          form,
          SizedBox(height: compact ? 10 : 14),
          routes,
          SizedBox(height: compact ? 10 : 14),
          AnimatedBuilder(
            animation: widget.controller,
            builder: (context, _) =>
                _TopologyPanel(topology: widget.controller.topology),
          ),
          SizedBox(height: compact ? 10 : 14),
          const _AgentAccessAbout(),
          SizedBox(height: compact ? 10 : 12),
          UpdateCheckCard(
            product: 'client',
            target: kIsWeb ? 'web' : 'android',
            currentVersion: ClientUpdateChecker.currentVersion,
            currentBuild: ClientUpdateChecker.currentBuild.toString(),
          ),
        ],
      ],
    );
  }

  String? _validateHost(String value) {
    final host = value.trim();
    if (host.isEmpty && _directUrlController.text.trim().isNotEmpty) {
      return null;
    }
    if (_directUrlController.text.trim().isNotEmpty &&
        !host.contains(RegExp(r'[\s/]'))) {
      return null;
    }
    if (const {'localhost', '127.0.0.1', '::1'}.contains(host) ||
        (host.contains(':') && RegExp(r'^[0-9a-fA-F:.%]+$').hasMatch(host))) {
      return null;
    }
    final octets = host.split('.').map(int.tryParse).toList();
    if (octets.length != 4 ||
        octets.any((part) => part == null || part < 0 || part > 255)) {
      return '请输入电脑的 IPv4 地址';
    }
    final first = octets[0]!;
    final second = octets[1]!;
    final isPrivate =
        first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168);
    return isPrivate ? null : '当前版本仅允许本机或局域网地址';
  }

  String? _validatePort(String value) {
    final port = int.tryParse(value);
    if (port == null || port < 1 || port > 65535) return '端口需为 1–65535';
    return null;
  }

  String? _validateRelayUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !{'ws', 'wss'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      return '请输入 ws:// 或 wss:// 中继地址';
    }
    if (kIsWeb && Uri.base.scheme == 'https' && uri.scheme != 'wss') {
      return 'HTTPS 网页必须使用 WSS 中继地址';
    }
    if (!const {'localhost', '127.0.0.1', '::1'}.contains(uri.host) &&
        uri.scheme != 'wss') {
      return '公网中继必须使用 WSS';
    }
    return uri.path.isEmpty || uri.path == '/' || uri.path == '/relay'
        ? null
        : '中继地址路径请留空或使用 /relay';
  }

  String? _validateDirectUrl(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'wss' || uri.host.isEmpty) {
      return '公网主机必须使用 wss:// 地址';
    }
    return uri.path.isEmpty || uri.path == '/ws' ? null : '公网主机地址路径必须是 /ws';
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    if (isBetaClient && !isBetaClientConfigured) {
      setState(() => _validationMessage = '体验服尚未配置 WSS 地址或访问密钥。');
      return;
    }
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid) {
      setState(() => _validationMessage = null);
      return;
    }
    final port = int.tryParse(_portController.text.trim()) ?? 8910;
    final invitation = _tokenController.text.trim();
    final directUrl = _directUrlController.text.trim();
    final relayRoom = _relayRoomController.text.trim();
    final profileId = await SavedConnectionProfile.resolveId(
      preferredId: isBetaClient ? 'beta-experience-host' : _editingProfileId,
      host: _hostController.text,
      port: port,
      directUrl: directUrl,
      relayRoom: relayRoom,
    );
    if (!mounted) return;
    if (!isBetaClient && invitation.isNotEmpty && _hasSavedDeviceIdentity) {
      await widget.controller.host.clearSavedPairing(profileId: profileId);
      _hasSavedDeviceIdentity = false;
    }
    try {
      await widget.controller.connect(
        address: _hostController.text,
        port: port,
        pairingToken: isBetaClient ? '' : invitation,
        directUrl: directUrl.isEmpty ? null : directUrl,
        relayUrl: _relayUrlController.text.trim().isEmpty
            ? null
            : _relayUrlController.text.trim(),
        relayRoom: relayRoom.isEmpty ? null : relayRoom,
        relayToken: _relayTokenController.text.trim().isEmpty
            ? null
            : _relayTokenController.text.trim(),
        lanAddresses: _lanAddresses,
        forceRelay: _forceRelay,
        profileId: profileId,
        betaAccessToken: isBetaClient ? betaAccessKey : null,
      );
      if (!isBetaClient) _tokenController.clear();
      _hasSavedDeviceIdentity = true;
      _editingProfileId = profileId;
      await _saveConnection();
    } catch (_) {
      // The status panel displays the host client's sanitized error.
    }
    if (!mounted) return;
    setState(() {
      if (widget.controller.host.errorCode == 'pairing_required') {
        _hasSavedDeviceIdentity = false;
      }
      _validationMessage = widget.controller.isLive
          ? '已连接电脑主机。可选择 OpenCode、Codex 或 Claude Code 会话。'
          : widget.controller.connectionError ?? '连接未建立。';
    });
    if (widget.controller.host.errorCode == 'pairing_required') {
      await widget.controller.host.clearSavedPairing(profileId: profileId);
    }
  }

  Widget _pairingInviteVisibilityButton() => IconButton(
    key: const Key('toggle-pairing-invite-visibility'),
    tooltip: null,
    visualDensity: VisualDensity.compact,
    onPressed: () => setState(() => _showPairingInvite = !_showPairingInvite),
    icon: Icon(
      _showPairingInvite ? LucideIcons.eyeOff : LucideIcons.eye,
      size: 16,
      semanticLabel: _showPairingInvite ? '隐藏配对邀请' : '显示配对邀请',
    ),
  );

  Future<void> _scanPairingCode() async {
    if (kIsWeb) {
      // iOS Safari has inconsistent BarcodeDetector implementations. Use the
      // portable decoder there; other browsers can use the native detector
      // with the package's automatic fallback.
      MobileScannerPlatform.instance.setWebBarcodeReader(
        defaultTargetPlatform == TargetPlatform.iOS
            ? WebBarcodeReader.zxingWasm
            : WebBarcodeReader.auto,
      );
    }
    String? raw;
    try {
      raw = await showDialog<String>(
        context: context,
        builder: (dialogContext) => _PairingScannerDialog(
          onDetected: (value) {
            if (Navigator.of(dialogContext).canPop()) {
              Navigator.of(dialogContext).pop(value);
            }
          },
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _validationMessage = '扫码窗口已关闭：$error');
      }
      return;
    }
    if (raw == null || !mounted) return;
    try {
      final profile = PairingProfile.parse(raw);
      setState(() {
        // A QR invitation starts a deliberate pairing attempt. Do not reuse
        // whichever profile happened to be selected before opening the
        // scanner; resolveId will match an existing host by its route.
        _editingProfileId = null;
        _hasSavedDeviceIdentity = false;
        _tokenController.text = profile.invite;
        _portController.text = profile.port.toString();
        _directUrlController.text = profile.directUrl ?? '';
        _lanAddresses = profile.lanAddresses;
        _hostController.text = profile.lanAddresses.firstOrNull ?? '';
        _relayUrlController.text = profile.relayUrl ?? '';
        _relayRoomController.text = profile.relayRoom ?? '';
        _relayTokenController.text = profile.relayToken ?? '';
        _relayMode =
            profile.hasRelay &&
            profile.lanAddresses.isEmpty &&
            !profile.hasDirectPublicRoute;
        _forceRelay = false;
        _validationMessage = '二维码已识别，正在按局域网优先连接。首次连接需在电脑端批准。';
      });
      // Use the imported route immediately. The host still controls approval;
      // this only removes the redundant manual "连接" tap after scanning.
      await _connect();
    } on FormatException catch (error) {
      setState(() => _validationMessage = '二维码无效：${error.message}');
    } catch (_) {
      setState(() => _validationMessage = '无法读取配对二维码，请检查二维码后重试。');
    }
  }

  Future<void> _disconnect() async {
    await widget.controller.disconnect();
    if (!mounted) return;
    setState(() => _validationMessage = null);
  }
}

class _PairingScannerDialog extends StatefulWidget {
  const _PairingScannerDialog({required this.onDetected});

  final ValueChanged<String> onDetected;

  @override
  State<_PairingScannerDialog> createState() => _PairingScannerDialogState();
}

class _PairingScannerDialogState extends State<_PairingScannerDialog>
    with WidgetsBindingObserver {
  late MobileScannerController _scannerController;
  int _scannerGeneration = 0;
  bool _resetControllerBeforeRetry = false;
  bool _permissionPromptInterruptedStart = false;
  bool _starting = false;
  bool _permissionRecoveryNeeded = false;
  bool _resumeAfterForeground = false;
  bool _retryWhenStartFinishes = false;
  int _webStartRetries = 0;
  String? _errorMessage;
  bool _detected = false;

  MobileScannerController _createScannerController() => MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  @override
  void initState() {
    super.initState();
    _scannerController = _createScannerController();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        // Safari may mark the page inactive while the permission prompt is
        // open. Keep the active request alive and refresh the stream on resume.
        if (kIsWeb && _starting) {
          _resumeAfterForeground = true;
          _permissionPromptInterruptedStart = true;
        }
        return;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _resumeAfterForeground =
            _scannerController.value.isRunning ||
            _starting ||
            _permissionRecoveryNeeded;
        unawaited(_scannerController.stop());
        return;
      case AppLifecycleState.resumed:
        if (_resumeAfterForeground || _permissionRecoveryNeeded) {
          _resumeAfterForeground = false;
          if (kIsWeb && _permissionPromptInterruptedStart) {
            _permissionPromptInterruptedStart = false;
            _resetControllerBeforeRetry = true;
            if (_starting) {
              _retryWhenStartFinishes = true;
            } else {
              unawaited(_restartCamera(recreateController: true));
            }
          } else if (kIsWeb && _permissionRecoveryNeeded) {
            unawaited(
              _restartCamera(recreateController: true, resetRetryCount: false),
            );
          } else {
            unawaited(_resumeCamera());
          }
        }
    }
  }

  Future<void> _resumeCamera() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || _scannerController.value.isRunning) return;
    if (_starting) {
      _retryWhenStartFinishes = true;
      return;
    }
    await _startCamera();
  }

  Future<void> _retryAfterForeground({bool recreateController = false}) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted ||
        _starting ||
        (!recreateController && _scannerController.value.isRunning)) {
      return;
    }
    await _restartCamera(
      recreateController: recreateController,
      resetRetryCount: false,
    );
  }

  Future<void> _restartCamera({
    bool recreateController = false,
    bool resetRetryCount = true,
  }) async {
    if (_starting || !mounted) return;
    if (resetRetryCount) _webStartRetries = 0;
    final previousController = _scannerController;
    try {
      await previousController.stop().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Continue with a fresh start when the previous camera session is stale.
    }
    if (!mounted) return;
    if (recreateController) {
      try {
        await previousController.dispose().timeout(const Duration(seconds: 2));
      } catch (_) {
        // A stale browser camera stream must not block the replacement.
      }
      if (!mounted) return;
      setState(() {
        _scannerController = _createScannerController();
        _scannerGeneration++;
      });
      await WidgetsBinding.instance.endOfFrame;
    }
    await _startCamera();
  }

  Future<void> _startCamera() async {
    if (_starting || _scannerController.value.isRunning || !mounted) return;
    setState(() {
      _starting = true;
      _errorMessage = null;
    });
    if (kIsWeb) _permissionRecoveryNeeded = true;
    try {
      await _scannerController.start();
      if (_scannerController.value.isRunning) {
        _permissionRecoveryNeeded = false;
        _webStartRetries = 0;
      } else if (kIsWeb) {
        _permissionRecoveryNeeded = true;
        _errorMessage = '相机权限已处理，正在重新启动扫码预览…';
        if (_webStartRetries < 2) {
          _webStartRetries++;
          _retryWhenStartFinishes = true;
          _resetControllerBeforeRetry = true;
        } else {
          _errorMessage = '相机预览没有启动，请点击下方“重试扫码”。';
        }
      }
    } on MobileScannerException catch (error) {
      if (!mounted) return;
      _permissionRecoveryNeeded =
          kIsWeb && error.errorCode != MobileScannerErrorCode.unsupported;
      setState(() => _errorMessage = _cameraErrorMessage(error));
      if (_permissionRecoveryNeeded && _webStartRetries < 2) {
        _webStartRetries++;
        _retryWhenStartFinishes = true;
        _resetControllerBeforeRetry = true;
      }
    } catch (error) {
      if (!mounted) return;
      _permissionRecoveryNeeded = kIsWeb;
      setState(() => _errorMessage = '相机启动失败：$error');
      if (_permissionRecoveryNeeded && _webStartRetries < 2) {
        _webStartRetries++;
        _retryWhenStartFinishes = true;
        _resetControllerBeforeRetry = true;
      }
    } finally {
      if (mounted) {
        setState(() => _starting = false);
        if (_retryWhenStartFinishes) {
          _retryWhenStartFinishes = false;
          final recreateController = _resetControllerBeforeRetry;
          _resetControllerBeforeRetry = false;
          if (!_scannerController.value.isRunning || recreateController) {
            unawaited(
              _retryAfterForeground(recreateController: recreateController),
            );
          }
        }
      }
    }
  }

  String _cameraErrorMessage(MobileScannerException error) {
    switch (error.errorCode) {
      case MobileScannerErrorCode.permissionDenied:
        return 'Safari 尚未授权相机。请允许相机访问，页面回到前台后会自动重试，无需刷新。';
      case MobileScannerErrorCode.unsupported:
        return '当前浏览器或设备不支持网页相机，请使用 Safari 或 Chrome 的 HTTPS 页面。';
      case MobileScannerErrorCode.controllerInitializing:
        return '相机正在启动，请稍候再试。';
      case MobileScannerErrorCode.genericError:
        final detail = error.errorDetails?.message;
        return detail == null || detail.isEmpty
            ? '扫码识别器启动失败。请检查网络后重试，或手动粘贴配对邀请。'
            : '扫码识别失败：$detail';
      default:
        final detail = error.errorDetails?.message;
        return detail == null || detail.isEmpty
            ? '相机启动失败，请点击“重新启动相机”重试。'
            : detail;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_scannerController.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      title: const Text('扫描主机配对二维码'),
      content: SizedBox(
        width: 320,
        height: 360,
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  clientCornerRadius(context, 16),
                ),
                child: ColoredBox(
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        key: ValueKey('pairing-scanner-$_scannerGeneration'),
                        controller: _scannerController,
                        useAppLifecycleState: false,
                        placeholderBuilder: (_) => const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(color: Colors.white),
                              SizedBox(height: 12),
                              Text(
                                '正在启动相机…',
                                style: TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                        onDetect: (capture) {
                          // Web camera streams can deliver a few more frames
                          // after the first match. Only close this dialog once;
                          // a second Navigator.pop would pop the connection
                          // page itself and leave Safari on a blank route.
                          if (_detected) return;
                          final value = capture.barcodes
                              .map((barcode) => barcode.rawValue)
                              .whereType<String>()
                              .map((value) => value.trim())
                              .where((value) => value.isNotEmpty)
                              .firstOrNull;
                          if (value == null) return;
                          _detected = true;
                          unawaited(_scannerController.stop());
                          widget.onDetected(value);
                        },
                        errorBuilder: (context, error) => ColoredBox(
                          color: Colors.black,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.cameraOff,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _cameraErrorMessage(error),
                                    textAlign: TextAlign.center,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '点击下方“重试扫码”继续，不需要刷新页面。',
                                    textAlign: TextAlign.center,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: Colors.white70,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_errorMessage case final message?)
                        ColoredBox(
                          color: Colors.black.withValues(alpha: .92),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.cameraOff,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    message,
                                    textAlign: TextAlign.center,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else if (_starting)
                        const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('允许相机访问后会自动继续扫码，无需刷新页面。', style: textTheme.bodySmall),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _starting
              ? null
              : () => _restartCamera(recreateController: kIsWeb),
          child: Text(_starting ? '启动中…' : '重试扫码'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class _PairingSavedStatus extends StatelessWidget {
  const _PairingSavedStatus();

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('pairing-device-saved'),
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    decoration: BoxDecoration(
      color: shadSuccess.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(clientCornerRadius(context, 14)),
      border: Border.all(color: shadSuccess.withValues(alpha: .2)),
    ),
    child: Row(
      children: [
        const Icon(LucideIcons.shieldCheck, color: shadSuccess, size: 18),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('设备已配对', style: Theme.of(context).textTheme.bodyMedium),
              Text(
                '一次性邀请已使用，设备凭据已保存，可自动重连。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({required this.controller});

  final DemoController controller;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 420;
    final connected =
        controller.connectionStatus == HostConnectionStatus.connected;
    final connecting =
        controller.connectionStatus == HostConnectionStatus.connecting;
    final reconnecting =
        controller.transportState == TransportState.reconnecting;
    final error = controller.connectionStatus == HostConnectionStatus.error;
    final waitingApproval =
        controller.pairingState == PairingState.waitingApproval;
    final statusColor = connected
        ? shadSuccess
        : error
        ? shadError
        : waitingApproval || connecting
        ? shadWarning
        : shadMuted;
    final title = connected
        ? '主机已连接'
        : waitingApproval
        ? '等待主机批准'
        : reconnecting
        ? '正在恢复连接'
        : connecting
        ? '正在连接主机'
        : error
        ? '连接失败'
        : '尚未连接';
    final subtitle = connected
        ? controller.connectionError ?? '设备凭据已保存 · Agent 状态已同步'
        : waitingApproval
        ? '请在电脑端的配对设备列表中批准此手机。'
        : controller.connectionError ?? '请在电脑上启动 RemoteAISync 主机程序';
    return GlassSurface(
      padding: EdgeInsets.all(compact ? 12 : 15),
      radius: 8,
      blur: 10,
      shadow: false,
      child: Row(
        children: [
          Container(
            width: compact ? 36 : 42,
            height: compact ? 36 : 42,
            decoration: BoxDecoration(
              color: shadMutedBackground,
              borderRadius: BorderRadius.circular(
                clientCornerRadius(context, 12),
              ),
            ),
            child: Icon(LucideIcons.laptop, color: statusColor),
          ),
          SizedBox(width: compact ? 9 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: compact
                      ? Theme.of(context).textTheme.titleSmall
                      : Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          ShadBadge.secondary(
            child: Text(
              connected
                  ? '在线'
                  : waitingApproval
                  ? '待批准'
                  : reconnecting
                  ? '恢复中'
                  : connecting
                  ? '连接中'
                  : error
                  ? '错误'
                  : '离线',
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.icon,
    required this.title,
    required this.status,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: shadLine)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Text(status, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _ValidationResult extends StatelessWidget {
  const _ValidationResult({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return ShadAlert(
      icon: const Icon(LucideIcons.info),
      title: const Text('连接信息'),
      description: Text(message),
    );
  }
}

class _SecurityNote extends StatelessWidget {
  const _SecurityNote();

  @override
  Widget build(BuildContext context) {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(LucideIcons.lockKeyhole, color: shadSuccess, size: 17),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            '公网中继使用 WSS 反向代理可加密传输。当前中继仅转发 Agent WebSocket 消息，尚不转发 WebRTC 视频流。',
            style: TextStyle(color: shadMuted, fontSize: 12, height: 1.4),
          ),
        ),
      ],
    );
  }
}

class _AgentAccessAbout extends StatelessWidget {
  const _AgentAccessAbout();

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.symmetric(horizontal: 15),
      radius: 18,
      blur: 8,
      shadow: false,
      child: ShadAccordion<String>(
        children: [
          ShadAccordionItem<String>(
            key: const Key('agent-access-about'),
            value: 'agent-access-about',
            padding: const EdgeInsets.symmetric(vertical: 11),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            title: const Row(
              children: [
                Icon(LucideIcons.info, size: 16),
                SizedBox(width: 8),
                Text('关于 Agent 接入'),
              ],
            ),
            child: const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AgentAccessLine(
                    title: 'OpenCode',
                    detail: '通过本机 Server API 创建和继续会话，支持模型设置、停止、提问与审批。',
                  ),
                  SizedBox(height: 10),
                  _AgentAccessLine(
                    title: 'Codex',
                    detail:
                        'RemoteAISync 创建的会话可完整控制。桌面历史线程会先尝试直接发送；若 Codex 正由桌面进程写入，消息会进入 Codex 队列。',
                  ),
                  SizedBox(height: 10),
                  _AgentAccessLine(
                    title: 'Claude Code',
                    detail: '远程新建与继续通过 CLI；本机已有记录可同步查看。可用操作取决于会话来源。',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentAccessLine extends StatelessWidget {
  const _AgentAccessLine({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 2),
        Text(detail, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _TopologyPanel extends StatefulWidget {
  const _TopologyPanel({required this.topology});

  final TopologySnapshot topology;

  @override
  State<_TopologyPanel> createState() => _TopologyPanelState();
}

class _TopologyPanelState extends State<_TopologyPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final topology = widget.topology;
    final nodes = topology.nodes;
    final links = topology.links;
    final onlineNodes = nodes.where((node) => node.online).length;
    final healthyLinks = links.where((link) => link.online).length;
    final route = _routeSummary(topology);
    final summary = nodes.isEmpty
        ? '连接后显示主机、中继和客户端状态'
        : '$onlineNodes/${nodes.length} 个节点在线 · '
              '${links.isEmpty ? '暂无链路' : '$healthyLinks/${links.length} 条链路健康'}';
    return GlassSurface(
      padding: const EdgeInsets.all(16),
      radius: 8,
      blur: 8,
      shadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('topology-panel-toggle'),
              borderRadius: BorderRadius.circular(
                clientCornerRadius(context, 12),
              ),
              onTap: nodes.isEmpty && links.isEmpty
                  ? null
                  : () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: shadMutedBackground,
                        borderRadius: BorderRadius.circular(
                          clientCornerRadius(context, 10),
                        ),
                        border: Border.all(color: shadLine),
                      ),
                      child: const Icon(LucideIcons.activity, size: 16),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '链路状态',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            route == null ? summary : '$summary · $route',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (topology.revision > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          '#${topology.revision}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (nodes.isNotEmpty || links.isNotEmpty)
                      AnimatedRotation(
                        turns: _expanded ? .5 : 0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: const Icon(LucideIcons.chevronDown, size: 17),
                      ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      children: [
                        for (final node in nodes) ...[
                          _TopologyNodeRow(node: node),
                          if (node != nodes.last) const SizedBox(height: 8),
                        ],
                        if (links.isNotEmpty) ...[
                          if (nodes.isNotEmpty) const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '链路明细',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final link in links) ...[
                            _TopologyLinkRow(
                              link: link,
                              fromLabel: _labelFor(link.from),
                              toLabel: _labelFor(link.to),
                            ),
                            if (link != links.last) const SizedBox(height: 6),
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String? _routeSummary(TopologySnapshot topology) {
    final route = topology.nodes
        .map((node) => node.route)
        .whereType<String>()
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (route == 'direct') return '直连';
    if (route == 'relay') return '中继';
    final protocol = topology.nodes
        .map((node) => node.protocol)
        .whereType<String>()
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (protocol.isNotEmpty) return protocol.toUpperCase();
    return null;
  }

  String _labelFor(String id) {
    final namedNode = widget.topology.nodes
        .where((node) => node.id == id)
        .firstOrNull;
    if (namedNode?.name?.trim().isNotEmpty == true) {
      return namedNode!.name!;
    }
    if (id == 'host') return '主机';
    if (id == 'relay') return '中继';
    if (id.startsWith('client:')) return '手机';
    return id;
  }
}

class _TopologyNodeRow extends StatefulWidget {
  const _TopologyNodeRow({required this.node});

  final TopologyNode node;

  @override
  State<_TopologyNodeRow> createState() => _TopologyNodeRowState();
}

class _TopologyNodeRowState extends State<_TopologyNodeRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final color = node.online && node.health == 'healthy'
        ? shadSuccess
        : node.online
        ? shadWarning
        : shadMuted;
    final icon = switch (node.role) {
      'host' => LucideIcons.laptop,
      'relay' => LucideIcons.network,
      'client' => LucideIcons.smartphone,
      _ => LucideIcons.circle,
    };
    final details = <String>[
      if (node.protocol?.isNotEmpty == true) node.protocol!.toUpperCase(),
      if (node.route == 'relay') '经中继',
      if (node.route == 'direct') '直连',
      if (node.rttMs != null) '${node.rttMs} ms',
      if (node.connectedAt != null) '已连 ${_elapsed(node.connectedAt!)}',
      if (node.heartbeatAt != null) '心跳 ${_elapsed(node.heartbeatAt!)} 前',
      if (node.bytesIn > 0 || node.bytesOut > 0)
        '${_bytes(node.bytesIn)} ↓ / ${_bytes(node.bytesOut)} ↑',
      if (node.reconnects > 0) '重连 ${node.reconnects} 次',
      if (node.address?.isNotEmpty == true) node.address!,
    ].join(' · ');
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('topology-node-${node.id}'),
          borderRadius: BorderRadius.circular(clientCornerRadius(context, 12)),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(
                      clientCornerRadius(context, 9),
                    ),
                    border: Border.all(color: color.withValues(alpha: .25)),
                  ),
                  child: Icon(icon, size: 15, color: color),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _nodeLabel(node),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (details.isNotEmpty)
                        AnimatedSize(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          alignment: Alignment.topLeft,
                          child: Text(
                            details,
                            maxLines: _expanded ? null : 1,
                            overflow: _expanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  node.online ? (node.health == 'healthy' ? '在线' : '降级') : '离线',
                  style: TextStyle(color: color, fontSize: 12),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(LucideIcons.chevronDown, size: 15),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _nodeLabel(TopologyNode node) {
    if (node.name?.trim().isNotEmpty == true) return node.name!;
    if (node.id == 'host') return '电脑主机';
    if (node.id == 'relay') return '中继服务器';
    if (node.role == 'client') return '手机客户端';
    return node.id;
  }

  String _elapsed(DateTime value) {
    final seconds = DateTime.now().toUtc().difference(value.toUtc()).inSeconds;
    if (seconds < 60) return '$seconds 秒';
    if (seconds < 3600) return '${seconds ~/ 60} 分';
    if (seconds < 86400) return '${seconds ~/ 3600} 小时';
    return '${seconds ~/ 86400} 天';
  }

  String _bytes(int value) {
    if (value < 1024) return '$value B';
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
    return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _TopologyLinkRow extends StatefulWidget {
  const _TopologyLinkRow({
    required this.link,
    required this.fromLabel,
    required this.toLabel,
  });

  final TopologyLink link;
  final String fromLabel;
  final String toLabel;

  @override
  State<_TopologyLinkRow> createState() => _TopologyLinkRowState();
}

class _TopologyLinkRowState extends State<_TopologyLinkRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    final fromLabel = widget.fromLabel;
    final toLabel = widget.toLabel;
    final healthy = link.online && link.health == 'healthy';
    final color = healthy
        ? shadSuccess
        : link.online
        ? shadWarning
        : shadMuted;
    final details = <String>[
      if (link.protocol?.isNotEmpty == true) link.protocol!.toUpperCase(),
      if (link.route == 'relay') '经中继',
      if (link.route == 'direct') '直连',
      if (link.rttMs != null) '${link.rttMs} ms',
      if (link.bytesIn > 0 || link.bytesOut > 0)
        '${link.bytesIn} B ↓ / ${link.bytesOut} B ↑',
      if (link.reconnects > 0) '重连 ${link.reconnects} 次',
    ].join(' · ');
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('topology-link-${link.from}-${link.to}'),
          borderRadius: BorderRadius.circular(clientCornerRadius(context, 10)),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              children: [
                Icon(LucideIcons.arrowRight, size: 13, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$fromLabel → $toLabel${details.isEmpty ? '' : ' · $details'}',
                    maxLines: _expanded ? null : 1,
                    overflow: _expanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  healthy
                      ? '健康'
                      : link.online
                      ? '降级'
                      : '断开',
                  style: TextStyle(color: color, fontSize: 11),
                ),
                const SizedBox(width: 3),
                AnimatedRotation(
                  turns: _expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(LucideIcons.chevronDown, size: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
