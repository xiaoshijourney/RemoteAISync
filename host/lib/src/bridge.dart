import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:remote_ai_sync/src/domain/models.dart';
import 'package:remote_ai_sync/src/domain/transport_protocol.dart';
import 'agent_executable_resolver.dart';
import 'codex_api.dart';
import 'claude_code_api.dart';
import 'codex_hook_broker.dart';
import 'codex_hook_runtime.dart';
import 'open_code_api.dart';
import 'upload_store.dart';
import 'beta_policy.dart';

class AgentBridge {
  AgentBridge._({
    required this.projectDirectory,
    required this.workspaceAccessRoot,
    required this.openCodeExecutable,
    required this.codexExecutable,
    required this.claudeExecutable,
    required this.openCodeCommandRunner,
    required this.openCodeDiscoveryRetryInterval,
    required this.api,
    required this.codex,
    required this.openCodeVersion,
    required this.openCodeUnavailableReason,
    required this.openCodeUnavailableAvailability,
    required this.codexUnavailableReason,
    required this.codexUnavailableAvailability,
    required this.claude,
    required this.claudeUnavailableReason,
    required this.claudeUnavailableAvailability,
    required this.pairingToken,
    required this.uploads,
    required this.hookBroker,
    required this.hookToken,
    required this.websocketPort,
    required this.bindAddress,
    required this.publicHostEnabled,
    required this.publicHostUrl,
    required this.publicAllowedOrigins,
    required this.allowLocalDevConfig,
    required this.securityContext,
    required this.betaEnabled,
    required this.betaAccessToken,
  }) : _openCodeReachable = api != null,
       _codexReachable = codex != null,
       _workspaceDirectory = workspaceAccessRoot ?? projectDirectory;

  final String projectDirectory;
  final String? workspaceAccessRoot;
  final String openCodeExecutable;
  final String codexExecutable;
  final String claudeExecutable;
  final OpenCodeCommandRunner? openCodeCommandRunner;
  final Duration openCodeDiscoveryRetryInterval;
  OpenCodeApi? api;
  CodexApi? codex;
  String? openCodeVersion;
  String? openCodeUnavailableReason;
  String openCodeUnavailableAvailability;
  String? codexUnavailableReason;
  String codexUnavailableAvailability;
  ClaudeCodeApi? claude;
  String? claudeUnavailableReason;
  String claudeUnavailableAvailability;
  final String pairingToken;
  final UploadStore uploads;
  final CodexHookBroker hookBroker;
  final String hookToken;
  final int websocketPort;
  final InternetAddress? bindAddress;
  final bool publicHostEnabled;
  final String? publicHostUrl;
  final Set<String> publicAllowedOrigins;
  final bool allowLocalDevConfig;
  final SecurityContext? securityContext;
  final bool betaEnabled;
  final String? betaAccessToken;
  bool _openCodeReachable;
  bool _codexReachable;
  String _workspaceDirectory;
  bool _allSessions = false;
  DateTime? _lastOpenCodeDiscoveryAttempt = DateTime.now();
  DateTime? _lastCodexDiscoveryAttempt = DateTime.now();
  DateTime? _lastClaudeDiscoveryAttempt = DateTime.now();
  bool _hookRuntimeReady = false;
  late final _RemoteSocketServer _server;
  late final Timer _refreshTimer;
  Timer? _eventDebounce;
  bool _eventRefreshQueued = false;
  bool _closed = false;
  Future<void>? _refreshTask;
  List<HostSession> _sessions = const [];
  final Map<String, List<AgentMessage>> _messages = {};
  final Map<String, String?> _messageHistoryCursors = {};
  final Map<String, bool> _messageHistoryHasMore = {};
  final Map<String, ({String sessionId, AgentMessagePage page})>
  _pendingHistoryPages = {};
  final Map<String, List<StagedAttachment>> _sessionAttachments = {};
  Future<void> _attachmentIndexWrite = Future.value();
  final Map<String, String> _openCodeModels = {};
  final Map<String, String> _openCodeVariants = {};
  final Map<String, List<AgentForm>> _forms = {};
  final Map<String, List<AgentPermission>> _permissions = {};
  final Map<String, String> _approvalModes = {};
  final Set<String> _autoApprovalsInFlight = {};
  final Map<String, List<AgentQueuedMessage>> _queuedMessages = {};
  final Map<String, String> _queueWarnings = {};
  final Set<String> _runningOpenCodeSessions = {};
  final Map<String, _RelayChannelBinding> _relayChannels = {};
  String? relayUrl;
  String? relayRoom;
  String? relayClientToken;
  bool relayConnected = false;
  DateTime? relayConnectedAt;
  DateTime? relayHeartbeatAt;
  Map<String, Object?>? relayTopology;
  String? _pairingInvite;
  DateTime? _pairingInviteExpiresAt;
  final Map<String, _RemoteClient> _pendingPairings = {};
  final Map<String, Map<String, String>> _pairedDevices = {};
  final Map<String, String> _betaSessionOwners = {};

  void _startBackgroundTasks() {
    _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_refresh());
    });
    unawaited(_watchEvents());
    final currentCodex = codex;
    if (currentCodex != null) unawaited(_watchCodexEvents(currentCodex));
    unawaited(_watchHookEvents());
  }

  static Future<AgentBridge> start({
    required String projectDirectory,
    required int websocketPort,
    String? workspaceAccessRoot,
    String? pairingToken,
    bool allowLocalDevConfig = false,
    Future<void> Function()? onLocalDevShutdown,
    String executable = 'opencode',
    OpenCodeCommandRunner? openCodeCommandRunner,
    Duration openCodeDiscoveryRetryInterval = const Duration(seconds: 10),
    String codexExecutable = 'codex',
    String claudeExecutable = 'claude',
    ClaudeCodeApi? claudeApi,
    InternetAddress? bindAddress,
    bool publicHostEnabled = false,
    String? publicHostUrl,
    Set<String> publicAllowedOrigins = const {},
    SecurityContext? securityContext,
    bool betaEnabled = false,
    String? betaAccessToken,
  }) async {
    final directory = Directory(p.normalize(p.absolute(projectDirectory)));
    if (!await directory.exists()) {
      throw ArgumentError.value(projectDirectory, 'projectDirectory');
    }
    final accessRoot = workspaceAccessRoot == null
        ? null
        : await _resolveAccessRoot(workspaceAccessRoot);
    if (accessRoot != null && _containsInternalDataPath(accessRoot)) {
      throw ArgumentError.value(
        workspaceAccessRoot,
        'workspaceAccessRoot',
        '不能将 RemoteAISync 内部数据目录设为客户端工作目录。',
      );
    }
    if (betaEnabled && accessRoot == null) {
      throw ArgumentError.value(
        workspaceAccessRoot,
        'workspaceAccessRoot',
        '启用公开 Beta 前，请先选择并限制共享工作目录。',
      );
    }
    if (betaEnabled && (betaAccessToken?.trim().length ?? 0) < 32) {
      throw ArgumentError.value(
        betaAccessToken,
        'betaAccessToken',
        'Beta 体验密钥至少需要 32 个字符。',
      );
    }
    final normalizedPublicHostUrl = _normalizePublicHostUrl(publicHostUrl);
    if (betaEnabled) {
      final publicUri = Uri.tryParse(normalizedPublicHostUrl ?? '');
      final hasHttpsOrigin = publicAllowedOrigins.any((origin) {
        final uri = Uri.tryParse(origin);
        return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
      });
      if (!publicHostEnabled ||
          publicUri == null ||
          publicUri.scheme != 'wss' ||
          publicUri.host.isEmpty ||
          publicUri.path != '/ws' ||
          !hasHttpsOrigin) {
        throw ArgumentError('公开 Beta 需要已启用的 WSS 主机地址和 HTTPS 网页来源。');
      }
    }

    OpenCodeApi? api;
    String? version;
    String? openCodeUnavailableReason;
    var openCodeAvailability = 'unavailable';
    try {
      final service = await OpenCodeServiceConnection.discover(
        executable: executable,
        workingDirectory: directory.path,
        commandRunner: openCodeCommandRunner,
      );
      api = OpenCodeApi(
        baseUri: service.baseUri,
        password: service.password,
        projectDirectory: directory.path,
        executable: executable,
      );
      version = await api.version();
    } catch (error) {
      await api?.close();
      api = null;
      openCodeUnavailableReason = _openCodeFailureDetail(error);
      if (error is ProcessException ||
          error is AgentExecutableNotFoundException) {
        openCodeAvailability = 'notInstalled';
      }
    }
    CodexApi? codex;
    String? codexUnavailableReason;
    var codexAvailability = 'unavailable';
    try {
      codex = await CodexApi.start(
        projectDirectory: directory.path,
        executable: codexExecutable,
      );
    } catch (error) {
      codexUnavailableReason = 'Codex app-server 启动失败：$error';
      if (error is AgentExecutableNotFoundException) {
        codexAvailability = 'notInstalled';
        codexUnavailableReason = '未找到 Codex CLI（$codexExecutable）。';
      }
    }
    ClaudeCodeApi? claude = claudeApi;
    String? claudeUnavailableReason;
    var claudeAvailability = 'unavailable';
    if (claude == null) {
      try {
        claude = await ClaudeCodeApi.start(executable: claudeExecutable);
      } catch (error) {
        claudeUnavailableReason = 'Claude Code 未启动：$error';
        if (error is AgentExecutableNotFoundException) {
          claudeAvailability = 'notInstalled';
          claudeUnavailableReason = '未找到 Claude Code CLI（$claudeExecutable）。';
        }
      }
    }
    final hookBroker = CodexHookBroker();
    try {
      final bridge = AgentBridge._(
        projectDirectory: directory.path,
        workspaceAccessRoot: accessRoot,
        openCodeExecutable: executable,
        codexExecutable: codexExecutable,
        claudeExecutable: claudeExecutable,
        openCodeCommandRunner: openCodeCommandRunner,
        openCodeDiscoveryRetryInterval: openCodeDiscoveryRetryInterval,
        api: api,
        codex: codex,
        openCodeVersion: version,
        openCodeUnavailableReason: openCodeUnavailableReason,
        openCodeUnavailableAvailability: openCodeAvailability,
        codexUnavailableReason: codexUnavailableReason,
        codexUnavailableAvailability: codexAvailability,
        claude: claude,
        claudeUnavailableReason: claudeUnavailableReason,
        claudeUnavailableAvailability: claudeAvailability,
        pairingToken: pairingToken ?? _randomSecret(),
        uploads: UploadStore(directory.path),
        hookBroker: hookBroker,
        hookToken: _randomSecret(),
        websocketPort: websocketPort,
        bindAddress: bindAddress,
        publicHostEnabled: publicHostEnabled,
        publicHostUrl: normalizedPublicHostUrl,
        publicAllowedOrigins: Set.unmodifiable(publicAllowedOrigins),
        allowLocalDevConfig: allowLocalDevConfig,
        securityContext: securityContext,
        betaEnabled: betaEnabled,
        betaAccessToken: betaAccessToken?.trim(),
      );
      if (accessRoot != null) {
        api?.setProjectDirectory(accessRoot);
        codex?.setSessionScopeDirectory(accessRoot);
      }
      bridge._server = await _RemoteSocketServer.bind(
        port: websocketPort,
        bindAddress: bindAddress,
        securityContext: securityContext,
        bridge: bridge,
        onLocalDevShutdown: onLocalDevShutdown,
      );
      await bridge._loadPairedDevices();
      await bridge._loadBetaSessionOwners();
      await bridge._loadSessionAttachments();
      if (bridge.codex != null) await bridge._ensureCodexHookRuntime();
      bridge._startBackgroundTasks();
      return bridge;
    } catch (_) {
      await hookBroker.close();
      await api?.close();
      await codex?.close();
      rethrow;
    }
  }

  String get pairingTokenValue => pairingToken;
  List<String> get lanAddresses => _server.lanAddresses;
  bool get codexHookRuntimeReady => _hookRuntimeReady;
  String? get codexVersion => codex?.version;
  String? get relayClientTokenValue => relayClientToken;

  static Future<String> _resolveAccessRoot(String path) async {
    final directory = Directory(p.normalize(p.absolute(path)));
    if (!await directory.exists()) {
      throw ArgumentError.value(path, 'workspaceAccessRoot', '目录不存在。');
    }
    return p.normalize(await directory.resolveSymbolicLinks());
  }

  Future<String> _resolveWorkspacePath(
    String requestedPath, {
    bool allowMissing = false,
  }) async {
    final absolute = p.normalize(p.absolute(requestedPath));
    final root = workspaceAccessRoot;
    if (root == null) return absolute;

    final type = await FileSystemEntity.type(absolute, followLinks: false);
    late final String resolved;
    if (type == FileSystemEntityType.notFound) {
      if (!allowMissing) {
        throw const FileSystemException('文件或目录不存在。');
      }
      final parent = await _resolveWorkspacePath(p.dirname(absolute));
      resolved = p.normalize(p.join(parent, p.basename(absolute)));
    } else {
      resolved = p.normalize(await File(absolute).resolveSymbolicLinks());
    }

    if (_containsInternalDataPath(resolved)) {
      throw FileSystemException(
        'RemoteAISync 内部数据目录不能通过客户端文件功能访问。',
        requestedPath,
      );
    }

    final relative = p.relative(resolved, from: root);
    if (p.isAbsolute(relative) ||
        relative == '..' ||
        relative.startsWith('..${p.separator}')) {
      throw FileSystemException(
        '主机已限制客户端文件访问范围，只允许访问所选文件夹及其子目录。',
        requestedPath,
      );
    }
    return resolved;
  }

  static bool _containsInternalDataPath(String path) => p
      .split(p.normalize(path))
      .any((segment) => segment.toLowerCase() == '.remoteaisync');

  String _workspaceForClient(_RemoteClient client) => client.isBeta
      ? client.workspaceDirectory ?? workspaceAccessRoot!
      : _workspaceDirectory;

  void registerRelayChannel(
    String channelId, {
    required void Function(String data) sendData,
    required void Function() onDone,
  }) {
    _relayChannels[channelId] = _RelayChannelBinding(
      sendData: sendData,
      onDone: onDone,
    );
  }

  void unregisterRelayChannel(String channelId) {
    _relayChannels.remove(channelId);
  }

  void setRelayConnection({
    required String url,
    required String room,
    required String clientToken,
    required bool connected,
  }) {
    final wasConnected = relayConnected;
    final changed =
        wasConnected != connected || relayUrl != url || relayRoom != room;
    relayUrl = url;
    relayRoom = room;
    relayClientToken = clientToken;
    relayConnected = connected;
    if (connected && !wasConnected) relayConnectedAt = DateTime.now().toUtc();
    if (connected) relayHeartbeatAt = DateTime.now().toUtc();
    if (!connected) {
      relayHeartbeatAt = null;
      relayTopology = null;
    }
    if (changed) {
      _server.markTopologyChanged();
      _server.broadcastTopology();
    }
  }

  void setRelayTopology(Map<String, dynamic>? topology) {
    relayTopology = topology == null
        ? null
        : Map<String, Object?>.from(topology);
    _server.markTopologyChanged();
    _server.broadcastTopology();
  }

  Future<Map<String, Object>> createPairingInvite() async {
    _pairingInvite = _randomSecret();
    _pairingInviteExpiresAt = DateTime.now().add(const Duration(minutes: 5));
    return {
      'invite': _pairingInvite!,
      'expiresAt': _pairingInviteExpiresAt!.toUtc().toIso8601String(),
    };
  }

  List<Map<String, String>> get pendingPairings => [
    for (final entry in _pendingPairings.entries)
      {'id': entry.key, 'name': entry.value.pairingDeviceName ?? '手机设备'},
  ];

  List<Map<String, String>> get pairedDevices => [
    for (final entry in _pairedDevices.entries)
      {'id': entry.key, 'name': entry.value['name'] ?? '手机设备'},
  ];

  Future<bool> resolvePairing(String id, {required bool approve}) async {
    final client = _pendingPairings.remove(id);
    if (client == null) return false;
    _pairingInvite = null;
    _pairingInviteExpiresAt = null;
    if (approve) {
      final token = client.pairingDeviceToken;
      if (token == null) {
        _pendingPairings.remove(id);
        await client.close();
        return false;
      }
      _pairedDevices[id] = {
        'name': client.pairingDeviceName ?? '手机设备',
        'token': token,
      };
      await _savePairedDevices();
      _completeClientHandshake(client, pairedDeviceId: id);
    } else {
      client.sendEvent('command.error', {'message': '电脑主机拒绝了此设备的配对请求。'});
      await client.close();
    }
    return true;
  }

  Future<void> revokePairedDevice(String id) async {
    final removed = _pairedDevices.remove(id) != null;
    await _savePairedDevices();
    if (removed) await _server.disconnectPairedDevice(id);
  }

  Future<void> _loadPairedDevices() async {
    final file = File(
      '$projectDirectory${Platform.pathSeparator}.remoteaisync'
      '${Platform.pathSeparator}paired-devices.json',
    );
    if (!await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          if (entry.value is Map) {
            final data = (entry.value as Map).map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            );
            if ((data['token'] ?? '').length >= 32) {
              _pairedDevices[entry.key.toString()] = data;
            }
          }
        }
      }
    } on FormatException {
      // Ignore damaged development pairing data; new devices can pair again.
    }
  }

  Future<void> _savePairedDevices() async {
    final file = File(
      '$projectDirectory${Platform.pathSeparator}.remoteaisync'
      '${Platform.pathSeparator}paired-devices.json',
    );
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(_pairedDevices), flush: true);
  }

  Future<File> _betaSessionOwnersFile() async {
    final directory = Directory(
      '$projectDirectory${Platform.pathSeparator}.remoteaisync',
    );
    await directory.create(recursive: true);
    return File(
      '${directory.path}${Platform.pathSeparator}beta-session-owners.json',
    );
  }

  Future<void> _loadBetaSessionOwners() async {
    try {
      final file = await _betaSessionOwnersFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final sessionId = entry.key.toString();
          final ownerId = entry.value?.toString() ?? '';
          if (sessionId.isNotEmpty && ownerId.isNotEmpty) {
            _betaSessionOwners[sessionId] = ownerId;
          }
        }
      }
    } on Object {
      // A damaged owner index must not prevent the host from starting.
    }
  }

  Future<void> _saveBetaSessionOwners() async {
    final file = await _betaSessionOwnersFile();
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(_betaSessionOwners), flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  Future<File> _sessionAttachmentsFile() async {
    final directory = Directory(
      '$projectDirectory${Platform.pathSeparator}.remoteaisync',
    );
    await directory.create(recursive: true);
    return File(
      '${directory.path}${Platform.pathSeparator}session-attachments.json',
    );
  }

  Future<void> _loadSessionAttachments() async {
    try {
      final file = await _sessionAttachmentsFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final sessionId = entry.key.toString();
        final rows = entry.value is List ? entry.value as List : const [];
        final attachments = rows
            .whereType<Map>()
            .map((row) {
              final id = row['id']?.toString() ?? '';
              final path = row['path']?.toString() ?? '';
              final name = row['name']?.toString() ?? '';
              final size = row['sizeBytes'];
              if (id.isEmpty || path.isEmpty || name.isEmpty || size is! num) {
                return null;
              }
              return StagedAttachment(
                id: id,
                clientId: row['clientId']?.toString() ?? 'persisted',
                sessionId: row['sessionId']?.toString() ?? sessionId,
                name: name,
                sizeBytes: size.toInt(),
                mimeType: row['mimeType']?.toString(),
                path: path,
                isCodexImage: row['isCodexImage'] == true,
              );
            })
            .whereType<StagedAttachment>()
            .where((attachment) => File(attachment.path).existsSync())
            .toList(growable: false);
        if (attachments.isNotEmpty) {
          _sessionAttachments[sessionId] = attachments;
        }
      }
    } on Object {
      // Damaged attachment metadata should not prevent the host from starting.
    }
  }

  Future<void> _saveSessionAttachments() {
    final write = _attachmentIndexWrite.then((_) => _writeSessionAttachments());
    _attachmentIndexWrite = write.catchError((Object error) {
      stderr.writeln('Unable to save RemoteAISync attachment index: $error');
    });
    return write;
  }

  Future<void> _writeSessionAttachments() async {
    final file = await _sessionAttachmentsFile();
    final payload = <String, Object?>{
      for (final entry in _sessionAttachments.entries)
        entry.key: [
          for (final attachment in entry.value)
            {
              'id': attachment.id,
              'clientId': attachment.clientId,
              'sessionId': attachment.sessionId,
              'name': attachment.name,
              'sizeBytes': attachment.sizeBytes,
              'mimeType': attachment.mimeType,
              'path': attachment.path,
              'isCodexImage': attachment.isCodexImage,
            },
        ],
    };
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(payload), flush: true);
    await temporary.rename(file.path);
  }

  bool _clientCanAccessSession(_RemoteClient client, String sessionId) {
    final ownerId = _betaSessionOwners[sessionId];
    return client.isBeta
        ? ownerId != null && ownerId == client.betaOwnerId
        : ownerId == null;
  }

  List<Map<String, Object?>> get agentStatuses => [
    _agentStatus(
      id: 'opencode',
      name: 'OpenCode',
      availability: api == null
          ? openCodeUnavailableAvailability
          : _openCodeReachable
          ? 'available'
          : 'degraded',
      version: openCodeVersion,
      detail: api == null
          ? openCodeUnavailableReason ?? 'OpenCode 状态未知'
          : _openCodeReachable
          ? 'OpenCode 本地服务连接正常'
          : 'OpenCode 本地服务暂不可访问',
    ),
    _agentStatus(
      id: 'codex',
      name: 'Codex CLI',
      availability: codex == null
          ? codexUnavailableAvailability
          : _codexReachable
          ? 'available'
          : 'degraded',
      version: codexVersion,
      detail: codex == null
          ? codexUnavailableReason ?? 'Codex 状态未知'
          : _codexReachable
          ? 'Codex app-server 已启动'
          : 'Codex app-server 暂不可访问',
    ),
    _agentStatus(
      id: 'claude',
      name: 'Claude Code CLI',
      availability: claude == null
          ? claudeUnavailableAvailability
          : 'available',
      version: claude?.version,
      detail: claude == null
          ? claudeUnavailableReason ?? 'Claude Code 不可用'
          : 'Claude Code CLI 与本地会话记录可用',
    ),
  ];

  Map<String, Object?> _agentStatus({
    required String id,
    required String name,
    required String availability,
    required String? version,
    required String detail,
  }) => {
    'id': id,
    'name': name,
    'availability': availability,
    'version': version,
    'detail': detail,
  };

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _eventDebounce?.cancel();
    _refreshTimer.cancel();
    await hookBroker.close();
    await _server.close();
    _relayChannels.clear();
    if (_hookRuntimeReady) {
      await deleteCodexHookRuntimeIfOwned(
        port: websocketPort,
        token: hookToken,
      );
    }
    await uploads.close();
    await api?.close();
    await codex?.close();
  }

  Future<void> _watchCodexEvents(CodexApi source) async {
    await for (final _ in source.events) {
      if (_closed) return;
      if (!identical(codex, source)) return;
      _scheduleRefresh();
    }
  }

  Future<void> _watchHookEvents() async {
    await for (final _ in hookBroker.events) {
      if (_closed) return;
      _scheduleRefresh();
    }
  }

  Future<void> _watchEvents() async {
    while (!_closed) {
      final source = api;
      if (source == null) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      try {
        await for (final event in source.events()) {
          if (_closed) return;
          if (!identical(source, api)) break;
          final eventType = event['type']?.toString();
          if (eventType == 'session.idle' && event['properties'] is Map) {
            final properties = event['properties'] as Map;
            final sessionId = properties['sessionID']?.toString();
            if (sessionId != null) _runningOpenCodeSessions.remove(sessionId);
          }
          if (eventType != null && eventType != 'server.connected') {
            _scheduleRefresh();
          }
        }
      } catch (_) {
        if (_closed) return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  void _scheduleRefresh() {
    if (_closed) return;
    _eventRefreshQueued = true;
    if (_eventDebounce?.isActive == true) return;
    _eventDebounce = Timer(const Duration(milliseconds: 250), () {
      _eventDebounce = null;
      if (_refreshTask != null) return;
      _eventRefreshQueued = false;
      unawaited(_refresh(forceSessions: true));
    });
  }

  Future<void> _refresh({
    bool forceSessions = false,
    bool forceAgentDiscovery = false,
  }) async {
    if (_closed) return Future<void>.value();
    final running = _refreshTask;
    if (running != null) {
      if (!forceSessions && !forceAgentDiscovery) return running;
      await running;
      return _refresh(
        forceSessions: forceSessions,
        forceAgentDiscovery: forceAgentDiscovery,
      );
    }
    if (forceAgentDiscovery) refreshAgentExecutableSearchPaths();
    if (forceSessions) codex?.invalidateSessionCache();
    return _refreshTask ??=
        _performRefresh(
          forceAgentDiscovery: forceAgentDiscovery,
          refreshSelectedMessages: forceSessions,
        ).whenComplete(() {
          _refreshTask = null;
          if (_eventRefreshQueued) _scheduleRefresh();
        });
  }

  Future<void> refreshAgentStatuses() async {
    await _refresh(forceSessions: true, forceAgentDiscovery: true);
  }

  Future<void> _performRefresh({
    bool forceAgentDiscovery = false,
    bool refreshSelectedMessages = false,
  }) async {
    try {
      await _maybeDiscoverOpenCode(force: forceAgentDiscovery);
      await _maybeDiscoverCodex(force: forceAgentDiscovery);
      await _maybeDiscoverClaude(force: forceAgentDiscovery);
      List<OpenCodeSession>? openCodeSessions;
      if (api != null) {
        try {
          openCodeSessions = await api!.listSessions(
            directory: _workspaceDirectory,
            global: _allSessions,
          );
          _openCodeReachable = true;
        } catch (_) {
          _openCodeReachable = false;
        }
      }
      List<HostSession>? codexSessions;
      if (codex != null) {
        try {
          codex!.setSessionScopeDirectory(
            _allSessions ? '*' : _workspaceDirectory,
          );
          codexSessions = await codex!.listSessions();
          _codexReachable = true;
        } catch (_) {
          _codexReachable = false;
        }
      }
      List<HostSession> claudeSessions = _sessions
          .where((session) => session.agentId == 'claude')
          .toList(growable: false);
      if (claude != null) {
        try {
          claudeSessions = await claude!.listSessions(
            directory: _workspaceDirectory,
            global: _allSessions,
          );
        } catch (_) {
          // Keep the last known Claude sessions during transient file errors.
        }
      }
      final openCodeHostSessions = openCodeSessions == null
          ? _sessions.where((session) => session.agentId == 'opencode')
          : openCodeSessions.map(
              (session) => HostSession(
                id: session.id,
                title: session.title,
                updatedAt: session.updatedAt,
                directory: session.directory,
              ),
            );
      _sessions = [
        ...openCodeHostSessions,
        ...(codexSessions ??
            _sessions.where((session) => session.agentId == 'codex')),
        ...claudeSessions,
      ];
      if (!refreshSelectedMessages && _messages.isNotEmpty) {
        for (final id in _messages.keys.toList()) {
          if (!_sessions.any((session) => session.id == id)) {
            _messages.remove(id);
            _messageHistoryCursors.remove(id);
            _messageHistoryHasMore.remove(id);
          }
        }
      } else {
        _messages.clear();
        _messageHistoryCursors.clear();
        _messageHistoryHasMore.clear();
      }
      final selectedIds = _server.readyClients
          .map((client) => client.selectedSessionId)
          .whereType<String>()
          .where((id) => _sessions.any((session) => session.id == id))
          .toSet();
      final idsToLoad = refreshSelectedMessages
          ? selectedIds
          : selectedIds.where((id) => !_messages.containsKey(id)).toSet();
      for (final id in idsToLoad) {
        try {
          final values = await _loadSession(id);
          final page = await _limitHistoryPage(
            id,
            values[0] as AgentMessagePage,
          );
          _messages[id] = page.messages;
          _messageHistoryCursors[id] = page.nextCursor;
          _messageHistoryHasMore[id] = page.hasMore;
          _forms[id] = values[1] as List<AgentForm>;
          _permissions[id] = values[2] as List<AgentPermission>;
          _queuedMessages[id] = values[3] as List<AgentQueuedMessage>;
          final pendingApprovalKeys = (values[2] as List<AgentPermission>)
              .map((permission) => _approvalKey(id, permission.id))
              .toSet();
          _autoApprovalsInFlight.removeWhere(
            (key) =>
                key.startsWith('$id::') && !pendingApprovalKeys.contains(key),
          );
          if (id.startsWith('codex:') && _approvalModes[id] == 'automatic') {
            for (final permission in values[2] as List<AgentPermission>) {
              unawaited(_autoApproveCodexPermission(id, permission));
            }
          }
        } catch (_) {
          // A failed selection does not block other selected sessions.
        }
      }
      _queuedMessages.removeWhere((id, _) => !selectedIds.contains(id));
      _queueWarnings.removeWhere((id, _) => !selectedIds.contains(id));
      for (final client in _server.readyClients) {
        _sendHostSnapshot(client);
        final selectedId = client.selectedSessionId;
        if (selectedId != null && _messages.containsKey(selectedId)) {
          _sendSessionSnapshot(client, selectedId);
        }
      }
    } catch (error) {
      for (final client in _server.readyClients) {
        client.sendEvent('host.warning', {'message': _safeError(error)});
      }
    }
  }

  Future<void> _maybeDiscoverOpenCode({bool force = false}) async {
    if (_closed || (!force && api != null && _openCodeReachable)) return;
    final now = DateTime.now();
    final lastAttempt = _lastOpenCodeDiscoveryAttempt;
    if (lastAttempt != null &&
        !force &&
        now.difference(lastAttempt) < openCodeDiscoveryRetryInterval) {
      return;
    }
    _lastOpenCodeDiscoveryAttempt = now;

    OpenCodeApi? candidate;
    try {
      final service = await OpenCodeServiceConnection.discover(
        executable: openCodeExecutable,
        workingDirectory: projectDirectory,
        commandRunner: openCodeCommandRunner,
      );
      candidate = OpenCodeApi(
        baseUri: service.baseUri,
        password: service.password,
        projectDirectory: projectDirectory,
        executable: openCodeExecutable,
      );
      final version = await candidate.version();
      final previous = api;
      api = candidate;
      candidate = null;
      openCodeVersion = version;
      openCodeUnavailableReason = null;
      _openCodeReachable = true;
      await previous?.close();
    } catch (error) {
      await candidate?.close();
      openCodeUnavailableReason = _openCodeFailureDetail(error);
      openCodeUnavailableAvailability =
          error is ProcessException || error is AgentExecutableNotFoundException
          ? 'notInstalled'
          : 'unavailable';
    }
  }

  Future<void> _maybeDiscoverCodex({bool force = false}) async {
    if (_closed || (codex != null && !codex!.isClosed)) return;
    final now = DateTime.now();
    final lastAttempt = _lastCodexDiscoveryAttempt;
    if (lastAttempt != null &&
        !force &&
        now.difference(lastAttempt) < openCodeDiscoveryRetryInterval) {
      return;
    }
    _lastCodexDiscoveryAttempt = now;

    final previous = codex;
    CodexApi candidate;
    try {
      candidate = await CodexApi.start(
        projectDirectory: projectDirectory,
        executable: codexExecutable,
      );
    } catch (error) {
      if (previous == null || previous.isClosed) codex = null;
      _codexReachable = false;
      codexUnavailableReason = error is AgentExecutableNotFoundException
          ? '未找到 Codex CLI（$codexExecutable）。请安装 Codex CLI，或在启动配置中指定可执行文件路径。'
          : 'Codex app-server 启动失败：$error';
      codexUnavailableAvailability =
          error is ProcessException || error is AgentExecutableNotFoundException
          ? 'notInstalled'
          : 'unavailable';
      return;
    }

    if (workspaceAccessRoot != null) {
      candidate.setSessionScopeDirectory(workspaceAccessRoot!);
    }
    codex = candidate;
    _codexReachable = true;
    codexUnavailableReason = null;
    codexUnavailableAvailability = 'available';
    unawaited(_watchCodexEvents(candidate));
    if (previous != null) {
      try {
        await previous.close();
      } catch (_) {
        // A process that exited unexpectedly may already have closed stdin.
      }
    }
    await _ensureCodexHookRuntime();
  }

  Future<void> _maybeDiscoverClaude({bool force = false}) async {
    if (_closed || claude != null) return;
    final now = DateTime.now();
    final lastAttempt = _lastClaudeDiscoveryAttempt;
    if (lastAttempt != null &&
        !force &&
        now.difference(lastAttempt) < openCodeDiscoveryRetryInterval) {
      return;
    }
    _lastClaudeDiscoveryAttempt = now;

    try {
      claude = await ClaudeCodeApi.start(executable: claudeExecutable);
      claudeUnavailableReason = null;
      claudeUnavailableAvailability = 'available';
    } catch (error) {
      claudeUnavailableReason = error is AgentExecutableNotFoundException
          ? '未找到 Claude Code CLI（$claudeExecutable）。请安装 Claude Code，或在启动配置中指定可执行文件路径。'
          : 'Claude Code 未启动：$error';
      claudeUnavailableAvailability =
          error is ProcessException || error is AgentExecutableNotFoundException
          ? 'notInstalled'
          : 'unavailable';
    }
  }

  Future<void> _ensureCodexHookRuntime() async {
    if (codex == null || _hookRuntimeReady) return;
    try {
      await writeCodexHookRuntime(
        port: websocketPort,
        projectDirectory: projectDirectory,
        token: hookToken,
      );
      _hookRuntimeReady = true;
    } catch (_) {
      // Desktop hooks remain optional if the runtime file is unavailable.
    }
  }

  Future<List<Object>> _loadSession(String id) {
    if (id.startsWith('codex:')) {
      final adapter = codex;
      if (adapter == null) throw const CodexApiException('Codex 适配器未运行。');
      return Future.wait<Object>([
        adapter.listMessagePage(id),
        Future.value(adapter.listForms(id)),
        Future.value([
          ...adapter.listPermissions(id),
          ...hookBroker.listPermissions(id),
        ]),
        _sessions.any((session) => session.id == id && !session.remoteManaged)
            ? _listDesktopQueue(adapter, id)
            : Future.value(const <AgentQueuedMessage>[]),
      ]);
    }
    if (id.startsWith('claude:')) {
      final adapter = claude;
      if (adapter == null) {
        throw const ClaudeCodeException('Claude Code 适配器未运行。');
      }
      return Future.wait<Object>([
        adapter.listMessagePage(id),
        Future.value(const <AgentForm>[]),
        Future.value(const <AgentPermission>[]),
        Future.value(const <AgentQueuedMessage>[]),
      ]);
    }
    final adapter = api;
    if (adapter == null) throw const OpenCodeApiException('OpenCode 适配器未运行。');
    final directory = _sessionDirectory(id);
    return Future.wait<Object>([
      adapter.listMessagePage(id, directory: directory),
      adapter.listForms(id, directory: directory),
      adapter.listPermissions(id, directory: directory),
      Future.value(const <AgentQueuedMessage>[]),
    ]);
  }

  Future<AgentMessagePage> _loadOlderSessionMessages(
    String sessionId,
    String cursor,
  ) {
    if (sessionId.startsWith('codex:')) {
      final adapter = codex;
      if (adapter == null) {
        throw const CodexApiException('Codex 适配器未运行。');
      }
      return adapter.listMessagePage(sessionId, cursor: cursor);
    }
    if (sessionId.startsWith('claude:')) {
      final adapter = claude;
      if (adapter == null) {
        throw const ClaudeCodeException('Claude Code 适配器未运行。');
      }
      return adapter.listMessagePage(sessionId, cursor: cursor);
    }
    final adapter = api;
    if (adapter == null) {
      throw const OpenCodeApiException('OpenCode 适配器未运行。');
    }
    return adapter.listMessagePage(
      sessionId,
      directory: _sessionDirectory(sessionId),
      cursor: cursor,
    );
  }

  String _sessionDirectory(String sessionId) {
    final match = _sessions.where((session) => session.id == sessionId);
    return match.isNotEmpty && match.first.directory != null
        ? match.first.directory!
        : _workspaceDirectory;
  }

  Future<String> _resolveAttachmentWorkspace(_RemoteClient client) async {
    final resolved = await _resolveWorkspacePath(_workspaceForClient(client));
    if (!await Directory(resolved).exists()) {
      throw const UploadException('文件页设置的工作目录不存在。');
    }
    return resolved;
  }

  Future<AgentMessagePage> _limitHistoryPage(
    String sessionId,
    AgentMessagePage page,
  ) async {
    // Relay wraps the event in another JSON frame. Leave room for escaping
    // and for the forms and other state carried with the latest messages.
    const pageBudget = 320 * 1024;
    const messageBudget = 80 * 1024;
    final source = page.messages;
    await _recoverLegacyAttachments(sessionId, source);
    final attachments = _sessionAttachments[sessionId] ?? const [];
    final newestFirst = <AgentMessage>[];
    var used = 0;
    var index = source.length - 1;
    for (; index >= 0; index--) {
      var message = source[index];
      int sizeOf(AgentMessage item) =>
          utf8.encode(jsonEncode(_messageToJson(item, attachments))).length + 1;
      var size = sizeOf(message);
      if (size > messageBudget) {
        var length = min(message.text.length, 12000);
        // Do not cut a Unicode surrogate pair in half.
        if (length > 0 &&
            message.text.codeUnitAt(length - 1) >= 0xd800 &&
            message.text.codeUnitAt(length - 1) <= 0xdbff) {
          length--;
        }
        message = AgentMessage(
          id: message.id,
          author: message.author,
          text: '${message.text.substring(0, length)}\n…内容过长，请在主机查看全文。',
          time: message.time,
          groupId: message.groupId,
          attachments: message.attachments,
        );
        size = sizeOf(message);
      }
      if (newestFirst.isNotEmpty && used + size > pageBudget) break;
      newestFirst.add(message);
      used += size;
    }
    var cursor = page.nextCursor;
    if (index >= 0) {
      if (_pendingHistoryPages.length >= 128) {
        _pendingHistoryPages.remove(_pendingHistoryPages.keys.first);
      }
      final pendingCursor = 'ras-page:${_newId()}';
      _pendingHistoryPages[pendingCursor] = (
        sessionId: sessionId,
        page: AgentMessagePage(
          messages: source.sublist(0, index + 1),
          nextCursor: cursor,
        ),
      );
      cursor = pendingCursor;
    }
    return AgentMessagePage(
      messages: newestFirst.reversed.toList(growable: false),
      nextCursor: cursor,
    );
  }

  Future<void> _recoverLegacyAttachments(
    String sessionId,
    List<AgentMessage> messages,
  ) async {
    // Old clients stored only the path in the user message. Never infer
    // attachment ownership this way for public beta sessions.
    if (_betaSessionOwners.containsKey(sessionId)) return;
    final legacyRoot = p.join(projectDirectory, '.remoteaisync', 'inbox');
    final prefix = '：$legacyRoot${p.separator}';
    final known = {
      for (final item in _sessionAttachments[sessionId] ?? const []) item.id,
    };
    final recovered = <StagedAttachment>[];
    for (final message in messages) {
      if (message.author != MessageAuthor.user) continue;
      final marker = message.text.lastIndexOf(_attachmentMarker);
      if (marker < 0) continue;
      final lines = const LineSplitter().convert(
        message.text.substring(marker + _attachmentMarker.length),
      );
      for (final line in lines.take(24)) {
        final start = line.indexOf(prefix);
        if (!line.startsWith('- ') || start < 2) continue;
        final path = line.substring(start + 1);
        if (!p.isAbsolute(path) ||
            path != p.normalize(path) ||
            !p.isWithin(legacyRoot, path)) {
          continue;
        }
        final parts = p.split(p.relative(path, from: legacyRoot));
        if (parts.length != 2 ||
            !_legacyUploadId.hasMatch(parts.first) ||
            known.contains(parts.first) ||
            line != '- ${parts.last}：$path') {
          continue;
        }
        final attachment = StagedAttachment(
          id: parts.first,
          clientId: 'legacy',
          sessionId: sessionId,
          name: parts.last,
          sizeBytes: 0,
          mimeType: null,
          path: path,
          isCodexImage: false,
        );
        try {
          final file = await _resolveStoredAttachment(attachment);
          final size = await file.length();
          if (known.add(attachment.id)) {
            recovered.add(
              StagedAttachment(
                id: attachment.id,
                clientId: attachment.clientId,
                sessionId: attachment.sessionId,
                name: attachment.name,
                sizeBytes: size,
                mimeType: null,
                path: attachment.path,
                isCodexImage: false,
              ),
            );
          }
        } on FileSystemException {
          // The old attachment has since been deleted or moved.
        } on UploadException {
          // The file is outside the currently permitted attachment directory.
        }
      }
    }
    if (recovered.isNotEmpty) {
      final existing = _sessionAttachments[sessionId] ?? const [];
      final ids = existing.map((item) => item.id).toSet();
      _sessionAttachments[sessionId] = [
        ...existing,
        ...recovered.where((item) => ids.add(item.id)),
      ];
    }
  }

  Future<File> _resolveStoredAttachment(StagedAttachment attachment) async {
    final absolute = p.normalize(p.absolute(attachment.path));
    final parts = p.split(absolute);
    if (parts.length < 5 ||
        parts[parts.length - 2] != attachment.id ||
        parts[parts.length - 3] != 'inbox' ||
        parts[parts.length - 4] != '.remoteaisync') {
      throw const UploadException('附件记录无效。');
    }
    final file = File(absolute);
    final resolved = p.normalize(await file.resolveSymbolicLinks());
    final root = workspaceAccessRoot;
    if (!p.equals(absolute, resolved) ||
        (root != null && !p.isWithin(root, resolved)) ||
        await FileSystemEntity.type(resolved, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const UploadException('附件不在主机允许的目录内。');
    }
    return file;
  }

  Future<List<AgentQueuedMessage>> _listDesktopQueue(
    CodexApi adapter,
    String sessionId,
  ) async {
    try {
      final queued = await adapter.listQueuedMessages(sessionId);
      _queueWarnings.remove(sessionId);
      return queued;
    } catch (error) {
      _queueWarnings[sessionId] = _safeError(error);
      return _queuedMessages[sessionId] ?? const [];
    }
  }

  void _sendHostSnapshot(_RemoteClient client) {
    client.sendEvent('host.snapshot', {
      'workspaceDirectory': _workspaceForClient(client),
      'allSessions': _allSessions,
      'agents': agentStatuses,
      'connectedClients': _server.connectedClientCount,
      'topology': _server.topologySnapshot(),
      'sessions': _sessions
          .where((session) => _clientCanAccessSession(client, session.id))
          .map(
            (session) => {
              'id': session.id,
              'agentId': session.agentId,
              'remoteManaged': session.remoteManaged,
              'pendingCount': session.agentId == 'codex'
                  ? (codex?.pendingCountFor(session.id) ?? 0) +
                        hookBroker.pendingCountFor(session.id)
                  : 0,
              'title': session.title,
              'updatedAt': session.updatedAt,
              'directory': session.directory,
            },
          )
          .toList(),
    });
  }

  void _sendSessionSnapshot(
    _RemoteClient client,
    String sessionId, {
    int? selectionGeneration,
  }) {
    final matching = _sessions.where((item) => item.id == sessionId);
    final session = matching.isEmpty ? null : matching.first;
    if (session == null || !_clientCanAccessSession(client, sessionId)) return;
    client.sendEvent('session.snapshot', {
      'sessionId': session.id,
      'title': session.title,
      'messages': (_messages[sessionId] ?? const [])
          .map(
            (message) => _messageToJson(
              message,
              _sessionAttachments[sessionId] ?? const [],
            ),
          )
          .toList(),
      'historyCursor': _messageHistoryCursors[sessionId],
      'historyHasMore': _messageHistoryHasMore[sessionId] == true,
      'forms': (_forms[sessionId] ?? const []).map(_formToJson).toList(),
      'permissions': (_permissions[sessionId] ?? const [])
          .map(_permissionToJson)
          .toList(),
      'approvalMode': _approvalModes[sessionId] ?? 'manual',
      'queuedMessages': (_queuedMessages[sessionId] ?? const [])
          .map(
            (item) => {
              'id': item.id,
              'text': item.text,
              'imageCount': item.imageCount,
            },
          )
          .toList(),
      'queueWarning': _queueWarnings[sessionId],
      'selectionGeneration': selectionGeneration ?? client.selectionGeneration,
    }, sessionId: sessionId);
  }

  Future<void> _handleMessage(
    _RemoteClient client,
    Map<String, dynamic> frame,
  ) async {
    final commandId = frame['commandId']?.toString();
    final kind = frame['kind']?.toString();
    final payload = frame['payload'];
    final schemaVersion = frame['schemaVersion'];
    if ((schemaVersion != 1 && schemaVersion != 2) ||
        kind == null ||
        payload is! Map) {
      client.sendEvent('command.error', {
        'commandId': commandId,
        'message': '无效的协议消息。',
      });
      return;
    }

    if (kind == 'client.hello') {
      client.protocolVersion =
          (payload['protocolVersion'] as num?)?.toInt() ?? 1;
      final deviceId = payload['deviceId']?.toString() ?? '';
      final deviceToken = payload['deviceToken']?.toString() ?? '';
      final deviceName = _normalizeClientDeviceName(
        payload['deviceName']?.toString(),
      );
      if (payload['betaClient'] == true) {
        final configuredBetaKey = betaAccessToken ?? '';
        final suppliedBetaKey = payload['betaAccessToken']?.toString() ?? '';
        if (!betaEnabled) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'code': 'beta_access_required',
            'message': '此主机未启用体验服访问。',
          });
          await client.close();
          return;
        }
        if (configuredBetaKey.isEmpty ||
            !_constantTimeEquals(suppliedBetaKey, configuredBetaKey) ||
            deviceId.length < 12 ||
            deviceToken.length < 32 ||
            deviceName == null ||
            deviceName.isEmpty) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'code': 'beta_access_invalid',
            'message': '体验访问密钥无效，请检查体验服配置。',
          });
          await client.close();
          return;
        }
        final ownerId = betaOwnerIdFor(
          deviceId: deviceId,
          deviceToken: deviceToken,
        );
        client
          ..isBeta = true
          ..betaOwnerId = ownerId
          ..workspaceDirectory = workspaceAccessRoot
          ..pairingDeviceName = 'Beta · $deviceName';
        _completeClientHandshake(client, pairedDeviceId: 'beta:$ownerId');
        return;
      }
      final pairedToken = _pairedDevices[deviceId]?['token'];
      if (deviceId.isNotEmpty &&
          pairedToken != null &&
          _constantTimeEquals(deviceToken, pairedToken)) {
        final pairedDevice = _pairedDevices[deviceId]!;
        final savedName = pairedDevice['name'];
        client.pairingDeviceName = deviceName ?? savedName;
        if (deviceName != null && deviceName != savedName) {
          pairedDevice['name'] = deviceName;
          try {
            await _savePairedDevices();
          } catch (_) {
            // A name update must not interrupt a valid device reconnect.
          }
        }
        _completeClientHandshake(client, pairedDeviceId: deviceId);
        return;
      }
      final invite = payload['pairingToken']?.toString() ?? '';
      final inviteValid =
          _pairingInvite != null &&
          _pairingInviteExpiresAt?.isAfter(DateTime.now()) == true &&
          _constantTimeEquals(invite, _pairingInvite!);
      final pendingDeviceId = _pendingPairings.keys.firstOrNull;
      if (!inviteValid ||
          (pendingDeviceId != null && pendingDeviceId != deviceId) ||
          deviceId.length < 12 ||
          deviceToken.length < 32 ||
          deviceName == null ||
          deviceName.isEmpty) {
        final pairingRequired = invite.isEmpty;
        client.sendEvent('command.error', {
          'commandId': commandId,
          'code': pairingRequired
              ? 'pairing_required'
              : 'pairing_invite_invalid',
          'message': pairingRequired
              ? '此设备尚未配对或已被主机撤销，请扫描新的主机配对二维码。'
              : '配对邀请无效或已过期，请在电脑端重新生成。',
        });
        await client.close();
        return;
      }
      final previous = _pendingPairings[deviceId];
      if (previous != null && !identical(previous, client)) {
        await previous.close();
      }
      client
        ..pairingDeviceId = deviceId
        ..pairingDeviceToken = deviceToken
        ..pairingDeviceName = deviceName;
      _pendingPairings[deviceId] = client;
      client.sendEvent('pairing.pending', {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'message': '等待电脑主机批准此设备。',
      });
      return;
    }
    if (!client.isReady) {
      client.sendEvent('command.error', {
        'commandId': commandId,
        'message': '请先完成协议握手。',
      });
      return;
    }

    final data = payload.cast<String, dynamic>();
    switch (kind) {
      case 'topology.pong':
        client.recordHeartbeat(data['sentAt']?.toString());
        _server.markTopologyChanged();
        return;
      case 'workspace.list':
        try {
          final requested = data['path']?.toString();
          final roots = requested == '@roots';
          final directoryPath = roots
              ? workspaceAccessRoot
              : await _resolveWorkspacePath(
                  requested == null || requested.isEmpty
                      ? _workspaceForClient(client)
                      : requested,
                );
          final directory = directoryPath == null
              ? null
              : Directory(directoryPath);
          if (directory != null && !await directory.exists()) {
            throw const FileSystemException('此目录不存在。');
          }
          final entries = <Map<String, Object?>>[];
          if (roots && workspaceAccessRoot != null) {
            entries.add({
              'name': p.basename(workspaceAccessRoot!),
              'path': workspaceAccessRoot!,
              'isDirectory': true,
            });
          } else if (roots && Platform.isWindows) {
            for (var code = 65; code <= 90; code++) {
              final letter = String.fromCharCode(code);
              final root = '$letter:${Platform.pathSeparator}';
              if (await Directory(root).exists()) {
                entries.add({
                  'name': '$letter:',
                  'path': root,
                  'isDirectory': true,
                });
              }
            }
          } else if (directory != null) {
            await for (final entity in directory.list(followLinks: false)) {
              try {
                final entryPath = p.normalize(p.absolute(entity.path));
                if (p.basename(entryPath).toLowerCase() == '.remoteaisync') {
                  continue;
                }
                if (workspaceAccessRoot != null) {
                  await _resolveWorkspacePath(entryPath);
                }
                final stat = await entity.stat();
                final isDirectory = stat.type == FileSystemEntityType.directory;
                entries.add({
                  'name': p.basename(entity.path),
                  'path': entryPath,
                  'isDirectory': isDirectory,
                  if (!isDirectory) 'sizeBytes': stat.size,
                  'modifiedAt': stat.modified.toIso8601String(),
                });
              } on FileSystemException {
                continue;
              }
            }
          }
          entries.sort((a, b) {
            if (a['isDirectory'] != b['isDirectory']) {
              return a['isDirectory'] == true ? -1 : 1;
            }
            return (a['name'] as String).toLowerCase().compareTo(
              (b['name'] as String).toLowerCase(),
            );
          });
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'path': directory?.path ?? '@roots',
            'entries': entries,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.read':
        try {
          final file = File(
            await _resolveWorkspacePath(data['path']?.toString() ?? ''),
          );
          if (!await file.exists()) throw const FileSystemException('文件不存在。');
          final extension = p.extension(file.path).toLowerCase();
          final imageTypes = const {
            '.png': 'image/png',
            '.jpg': 'image/jpeg',
            '.jpeg': 'image/jpeg',
            '.gif': 'image/gif',
            '.webp': 'image/webp',
            '.bmp': 'image/bmp',
          };
          final isPdf = extension == '.pdf';
          final isImage = imageTypes.containsKey(extension);
          final stat = await file.stat();
          if (isPdf || isImage) {
            if (stat.size > 15 * 1024 * 1024) {
              throw const FileSystemException('预览仅支持不超过 15 MiB 的图片或 PDF。');
            }
            client.sendEvent('command.result', {
              'commandId': commandId,
              'ok': true,
              'previewKind': isPdf ? 'pdf' : 'image',
              'mimeType': isPdf ? 'application/pdf' : imageTypes[extension],
              'bytes': base64Encode(await file.readAsBytes()),
            });
            return;
          }
          if (stat.size > 1024 * 1024) {
            throw const FileSystemException('仅支持预览不超过 1 MiB 的文本文件。');
          }
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'path': file.path,
            'previewKind': 'text',
            'text': await file.readAsString(),
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.download':
        try {
          final path = await _resolveWorkspacePath(
            data['path']?.toString() ?? '',
          );
          final offset = data['offset'];
          final length = data['length'];
          if (offset is! int ||
              offset < 0 ||
              length is! int ||
              length < 1 ||
              length > 640 * 1024) {
            throw const FileSystemException('下载位置无效。');
          }
          final file = File(path);
          if (!await file.exists() ||
              await FileSystemEntity.type(path, followLinks: false) !=
                  FileSystemEntityType.file) {
            throw const FileSystemException('只能下载可访问的普通文件。');
          }
          final stat = await file.stat();
          if (offset > stat.size) {
            throw const FileSystemException('下载位置超出文件大小。');
          }
          final end = (offset + length).clamp(0, stat.size).toInt();
          final bytes = await file
              .openRead(offset, end)
              .expand((part) => part)
              .toList();
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'fileName': p.basename(path),
            'totalBytes': stat.size,
            'offset': offset,
            'data': base64Encode(bytes),
            'done': end >= stat.size,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.write':
        try {
          final path = await _resolveWorkspacePath(
            data['path']?.toString() ?? '',
          );
          final content = data['content'];
          if (content is! String || utf8.encode(content).length > 1024 * 1024) {
            throw const FileSystemException('仅支持保存不超过 1 MiB 的文本文件。');
          }
          final file = File(path);
          if (!await file.exists()) {
            throw const FileSystemException('只能保存已存在的文件。');
          }
          final existing = await file.readAsBytes();
          if (existing.length > 1024 * 1024 ||
              existing.any(
                (byte) =>
                    (byte < 9) ||
                    (byte > 10 && byte < 32 && byte != 13) ||
                    byte == 127,
              )) {
            throw const FileSystemException('仅支持保存不超过 1 MiB 的文本文件。');
          }
          try {
            utf8.decode(existing);
          } on FormatException {
            throw const FileSystemException('目标文件不是 UTF-8 文本，拒绝覆盖。');
          }
          await file.writeAsString(content, flush: true);
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.delete':
        try {
          final path = await _resolveWorkspacePath(
            data['path']?.toString() ?? '',
          );
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.file) {
            throw const FileSystemException('只能删除普通文件，不支持删除目录或链接。');
          }
          await File(path).delete();
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.mkdir':
        try {
          final parent = await _resolveWorkspacePath(
            data['parent']?.toString() ?? '',
          );
          final name = data['name']?.toString().trim() ?? '';
          if (name.isEmpty ||
              name == '.' ||
              name == '..' ||
              p.basename(name) != name) {
            throw const FileSystemException('文件夹名称无效。');
          }
          final target = await _resolveWorkspacePath(
            p.join(parent, name),
            allowMissing: true,
          );
          await Directory(target).create();
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'workspace.select':
        try {
          final directory = await _resolveWorkspacePath(
            data['path']?.toString() ?? '',
          );
          if (!await Directory(directory).exists()) {
            throw const FileSystemException('工作目录不存在。');
          }
          final scopeChanged =
              !client.isBeta && _allSessions != (data['sessionScope'] == 'all');
          if (client.isBeta) {
            client.workspaceDirectory = directory;
          } else {
            _workspaceDirectory = directory;
            _allSessions = data['sessionScope'] == 'all';
            api?.setProjectDirectory(directory);
            codex?.setSessionScopeDirectory(
              data['sessionScope'] == 'all' ? '*' : directory,
            );
          }
          await _refresh(forceSessions: true);
          if (scopeChanged) {
            for (final ready in _server.readyClients) {
              _sendHostSnapshot(ready);
            }
          }
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'attachment.begin':
        final sessionId = data['sessionId']?.toString();
        final size = data['sizeBytes'];
        if (sessionId == null ||
            sessionId != client.selectedSessionId ||
            !_sessions.any((session) => session.id == sessionId) ||
            !_clientCanAccessSession(client, sessionId) ||
            size is! int ||
            data['name'] is! String) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': '请先选择会话，并提供有效的文件信息。',
          });
          return;
        }
        try {
          final uploadId = await uploads.begin(
            clientId: client.id,
            sessionId: sessionId,
            workspaceDirectory: await _resolveAttachmentWorkspace(client),
            name: data['name'] as String,
            sizeBytes: size,
            mimeType: data['mimeType']?.toString(),
          );
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'uploadId': uploadId,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'attachment.chunk':
        final uploadId = data['uploadId'];
        final offset = data['offset'];
        final bytes = data['data'];
        if (uploadId is! String || offset is! int || bytes is! String) {
          _sendCommandError(
            client,
            commandId,
            const UploadException('文件块信息无效。'),
          );
          return;
        }
        try {
          final received = await uploads.append(
            clientId: client.id,
            uploadId: uploadId,
            offset: offset,
            data: bytes,
          );
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'receivedBytes': received,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'attachment.finish':
        final uploadId = data['uploadId'];
        if (uploadId is! String) {
          _sendCommandError(
            client,
            commandId,
            const UploadException('上传任务 ID 无效。'),
          );
          return;
        }
        try {
          final file = await uploads.finish(
            clientId: client.id,
            uploadId: uploadId,
          );
          final existing = _sessionAttachments[file.sessionId] ?? const [];
          _sessionAttachments[file.sessionId] = [
            ...existing.where((item) => item.id != file.id),
            file,
          ];
          await _saveSessionAttachments();
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'attachmentId': file.id,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'attachment.download':
        try {
          final sessionId = data['sessionId']?.toString();
          final attachmentId = data['attachmentId'];
          final offset = data['offset'];
          final length = data['length'];
          if (sessionId == null ||
              client.selectedSessionId != sessionId ||
              !_clientCanAccessSession(client, sessionId) ||
              !_sessions.any((session) => session.id == sessionId) ||
              attachmentId is! String ||
              offset is! int ||
              offset < 0 ||
              length is! int ||
              length < 1 ||
              length > 640 * 1024) {
            throw const UploadException('附件请求无效或会话已切换。');
          }
          final attachment = (_sessionAttachments[sessionId] ?? const [])
              .where((item) => item.id == attachmentId)
              .firstOrNull;
          if (attachment == null) {
            throw const UploadException('找不到此会话的附件。');
          }
          final file = await _resolveStoredAttachment(attachment);
          final size = await file.length();
          if (size != attachment.sizeBytes || offset > size) {
            throw const UploadException('附件已被修改，无法继续读取。');
          }
          final end = min(offset + length, size);
          final bytes = await file
              .openRead(offset, end)
              .expand((part) => part)
              .toList();
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'fileName': attachment.name,
            'totalBytes': size,
            'offset': offset,
            'data': base64Encode(bytes),
            'done': end == size,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'attachment.cancel':
        final uploadId = data['uploadId'];
        if (uploadId is! String) {
          _sendCommandError(
            client,
            commandId,
            const UploadException('上传任务 ID 无效。'),
          );
          return;
        }
        try {
          await uploads.cancel(clientId: client.id, uploadId: uploadId);
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.create':
        final agentId = data['agentId']?.toString() ?? '';
        final useDefaultDirectory =
            !client.isBeta &&
            agentId == 'codex' &&
            data['useDefaultDirectory'] == true;
        final sessionDirectory = await _resolveWorkspacePath(
          data['directory']?.toString() ?? _workspaceForClient(client),
        );
        if (!useDefaultDirectory &&
            !await Directory(sessionDirectory).exists()) {
          _sendCommandError(
            client,
            commandId,
            const FileSystemException('工作目录不存在。'),
          );
          return;
        }
        if (!useDefaultDirectory && !client.isBeta) {
          _workspaceDirectory = sessionDirectory;
        }
        if (agentId == 'opencode' && api == null) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': 'OpenCode 适配器未运行。',
          });
          return;
        }
        if (agentId == 'codex' && codex == null) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': 'Codex 适配器未运行。',
          });
          return;
        }
        if (agentId == 'claude' && claude == null) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': 'Claude Code CLI 不可用。',
          });
          return;
        }
        if (agentId != 'codex' &&
            agentId != 'opencode' &&
            agentId != 'claude') {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': '当前主机不支持此 Agent。',
          });
          return;
        }
        try {
          if (agentId == 'codex') {
            final sessionId = await codex!.createSession(
              ephemeral: data['ephemeral'] == true,
              directory: useDefaultDirectory ? null : sessionDirectory,
            );
            _announceSession(
              client,
              commandId,
              HostSession(
                id: sessionId,
                agentId: 'codex',
                remoteManaged: true,
                title: '新建 Codex 会话',
                updatedAt: _currentTimeLabel(),
                directory: useDefaultDirectory ? null : sessionDirectory,
              ),
            );
          } else if (agentId == 'opencode') {
            final session = await api!.createSession(
              title: '新建 OpenCode 会话',
              directory: sessionDirectory,
            );
            _announceSession(
              client,
              commandId,
              HostSession(
                id: session.id,
                agentId: 'opencode',
                title: session.title,
                updatedAt: session.updatedAt,
                directory: sessionDirectory,
              ),
            );
          } else {
            final sessionId = await claude!.createSession(sessionDirectory);
            _announceSession(
              client,
              commandId,
              HostSession(
                id: sessionId,
                agentId: 'claude',
                remoteManaged: true,
                title: '新建 Claude Code 会话',
                updatedAt: _currentTimeLabel(),
                directory: sessionDirectory,
              ),
            );
          }
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.controls':
        final sessionId = data['sessionId']?.toString();
        final selected = _sessions.where((item) => item.id == sessionId);
        if (sessionId == null ||
            sessionId != client.selectedSessionId ||
            selected.isEmpty) {
          _sendCommandError(
            client,
            commandId,
            const OpenCodeApiException('请先选择 Agent 会话。'),
          );
          return;
        }
        try {
          late final List<Map<String, Object?>> models;
          late final List<String> skills;
          late final Map<String, Object?> settings;
          if (selected.first.agentId == 'codex' && codex != null) {
            models = await codex!.listModels();
            skills = await codex!.listSkills(
              directory: selected.first.directory,
            );
            try {
              settings = await codex!.readSettings(sessionId);
            } catch (_) {
              settings = {'model': null, 'effort': null, 'running': false};
            }
          } else if (selected.first.agentId == 'opencode' && api != null) {
            final controls = await api!.listControls();
            models = controls.models
                .map(
                  (model) => <String, Object?>{
                    'id': model.id,
                    'name': model.name,
                    'efforts': model.efforts,
                    'defaultEffort': model.defaultEffort,
                  },
                )
                .toList(growable: false);
            skills = const [];
            settings = {
              'model': _openCodeModels[sessionId] ?? controls.model,
              'effort': _openCodeVariants[sessionId] ?? controls.effort,
              'running': _runningOpenCodeSessions.contains(sessionId),
            };
          } else if (selected.first.agentId == 'claude' && claude != null) {
            final controls = await claude!.controls(sessionId);
            models = (controls['models'] as List).cast<Map<String, Object?>>();
            skills = const [];
            settings = (controls['settings'] as Map).cast<String, Object?>();
          } else {
            throw const OpenCodeApiException('当前 Agent 不支持模型设置。');
          }
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'models': models,
            'skills': skills,
            'settings': settings,
          });
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.settings.update':
        final sessionId = data['sessionId']?.toString();
        final selected = _sessions.where((item) => item.id == sessionId);
        if (sessionId == null ||
            sessionId != client.selectedSessionId ||
            selected.isEmpty ||
            (selected.first.agentId != 'claude' &&
                selected.first.agentId != 'opencode' &&
                !selected.first.remoteManaged)) {
          _sendCommandError(
            client,
            commandId,
            const OpenCodeApiException('当前会话不支持远程切换模型。'),
          );
          return;
        }
        try {
          if (selected.first.agentId == 'claude' && claude != null) {
            claude!.updateSettings(
              sessionId,
              model: data['model']?.toString() ?? '',
              effort: data['effort']?.toString() ?? '',
            );
          } else if (selected.first.agentId == 'codex' && codex != null) {
            await codex!.updateSettings(
              sessionId,
              model: data['model']?.toString() ?? '',
              effort: data['effort']?.toString() ?? '',
            );
          } else if (selected.first.agentId == 'opencode' && api != null) {
            final model = data['model']?.toString().trim() ?? '';
            final effort = data['effort']?.toString().trim() ?? '';
            if (model.isEmpty) {
              _openCodeModels.remove(sessionId);
            } else {
              _openCodeModels[sessionId] = model;
            }
            if (effort.isEmpty) {
              _openCodeVariants.remove(sessionId);
            } else {
              _openCodeVariants[sessionId] = effort;
            }
          } else {
            throw const OpenCodeApiException('当前 Agent 不支持远程切换模型。');
          }
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.action':
        final sessionId = data['sessionId']?.toString();
        if (codex == null ||
            sessionId == null ||
            sessionId != client.selectedSessionId ||
            !_sessions.any(
              (session) =>
                  session.id == sessionId &&
                  session.agentId == 'codex' &&
                  session.remoteManaged,
            )) {
          _sendCommandError(
            client,
            commandId,
            const CodexApiException('此操作仅适用于 RemoteAISync 控制的 Codex 会话。'),
          );
          return;
        }
        try {
          if (kind == 'session.action') {
            switch (data['action']) {
              case 'compact':
                await codex!.compact(sessionId);
                break;
              case 'review':
                await codex!.reviewUncommitted(sessionId);
                break;
              default:
                throw const CodexApiException('不支持此 Codex 操作。');
            }
          } else {
            final model = data['model']?.toString() ?? '';
            final effort = data['effort']?.toString() ?? '';
            await codex!.updateSettings(
              sessionId,
              model: model,
              effort: effort,
            );
          }
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.interrupt':
        final sessionId = data['sessionId']?.toString();
        final session = _sessions.where((item) => item.id == sessionId);
        if (sessionId == null ||
            sessionId != client.selectedSessionId ||
            session.isEmpty ||
            (session.first.agentId != 'codex' &&
                session.first.agentId != 'opencode' &&
                session.first.agentId != 'claude')) {
          _sendCommandError(
            client,
            commandId,
            const OpenCodeApiException('当前会话不支持远程停止。'),
          );
          return;
        }
        try {
          if (session.first.agentId == 'opencode') {
            await api!.abortSession(
              sessionId,
              directory: _sessionDirectory(sessionId),
            );
            _runningOpenCodeSessions.remove(sessionId);
          } else if (session.first.agentId == 'codex') {
            await codex!.interruptIfRunning(sessionId);
          } else {
            await claude!.interruptSession(sessionId);
          }
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.select':
        final sessionId = data['sessionId']?.toString();
        if (sessionId == null ||
            !_sessions.any((session) => session.id == sessionId) ||
            !_clientCanAccessSession(client, sessionId)) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': '找不到此 Agent 会话。',
          });
          return;
        }
        final requestedGeneration = data['selectionGeneration'];
        final selectionGeneration = requestedGeneration is num
            ? requestedGeneration.toInt()
            : client.selectionGeneration + 1;
        client.selectedSessionId = sessionId;
        client.selectionGeneration = selectionGeneration;
        try {
          final values = await _loadSession(sessionId);
          final page = await _limitHistoryPage(
            sessionId,
            values[0] as AgentMessagePage,
          );
          _messages[sessionId] = page.messages;
          _messageHistoryCursors[sessionId] = page.nextCursor;
          _messageHistoryHasMore[sessionId] = page.hasMore;
          _forms[sessionId] = values[1] as List<AgentForm>;
          _permissions[sessionId] = values[2] as List<AgentPermission>;
          _queuedMessages[sessionId] = values[3] as List<AgentQueuedMessage>;
          if (client.selectedSessionId == sessionId &&
              client.selectionGeneration == selectionGeneration) {
            _sendSessionSnapshot(
              client,
              sessionId,
              selectionGeneration: selectionGeneration,
            );
          }
          _sendCommandResult(client, commandId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.history.load':
        final sessionId = data['sessionId']?.toString();
        final cursor = data['cursor']?.toString();
        if (sessionId == null ||
            sessionId != client.selectedSessionId ||
            !_sessions.any((session) => session.id == sessionId) ||
            !_clientCanAccessSession(client, sessionId)) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': '会话已切换或无法访问。',
          });
          return;
        }
        if (cursor == null || cursor.isEmpty) {
          client.sendEvent('command.error', {
            'commandId': commandId,
            'message': '没有更多历史消息可加载。',
          });
          return;
        }
        try {
          final pending = _pendingHistoryPages[cursor];
          if (cursor.startsWith('ras-page:') &&
              (pending == null || pending.sessionId != sessionId)) {
            throw StateError('历史页已过期，请刷新会话后重试。');
          }
          final page = await _limitHistoryPage(
            sessionId,
            pending?.page ?? await _loadOlderSessionMessages(sessionId, cursor),
          );
          if (client.selectedSessionId != sessionId) {
            client.sendEvent('command.error', {
              'commandId': commandId,
              'message': '会话已切换，请重试。',
            });
            return;
          }
          client.sendEvent('command.result', {
            'commandId': commandId,
            'ok': true,
            'messages': page.messages
                .map(
                  (message) => _messageToJson(
                    message,
                    _sessionAttachments[sessionId] ?? const [],
                  ),
                )
                .toList(),
            'historyCursor': page.nextCursor,
            'historyHasMore': page.hasMore,
          }, sessionId: sessionId);
        } catch (error) {
          _sendCommandError(client, commandId, error);
        }
        return;
      case 'session.refresh':
        await _refresh(forceSessions: true);
        _sendCommandResult(client, commandId);
        return;
      case 'session.reply':
        await _sendReply(client, commandId, data);
        return;
      case 'session.queue.delete':
        await _deleteQueuedMessage(client, commandId, data);
        return;
      case 'session.form.reply':
        await _replyToForm(client, commandId, data);
        return;
      case 'session.permission.reply':
        await _replyToPermission(client, commandId, data);
        return;
      case 'session.approval.set':
        await _setSessionApprovalMode(client, commandId, data);
        return;
      default:
        client.sendEvent('command.error', {
          'commandId': commandId,
          'message': '当前主机不支持此操作。',
        });
    }
  }

  void _completeClientHandshake(
    _RemoteClient client, {
    required String pairedDeviceId,
  }) {
    for (final previous
        in _server.readyClients
            .where((candidate) => candidate.pairedDeviceId == pairedDeviceId)
            .toList(growable: false)) {
      previous.isReady = false;
      unawaited(previous.close());
    }
    client.pairedDeviceId = pairedDeviceId;
    client.pairingDeviceName ??= _pairedDevices[pairedDeviceId]?['name'];
    final previousConnections =
        _server._deviceConnectionCounts[pairedDeviceId] ?? 0;
    client.reconnects = previousConnections;
    _server._deviceConnectionCounts[pairedDeviceId] = previousConnections + 1;
    client.isReady = true;
    client.sendEvent('host.ready', {
      'protocolVersion': 1,
      'transportProtocolVersion': 2,
      'pairedDeviceId': pairedDeviceId,
      'workspaceDirectory': _workspaceForClient(client),
      'allSessions': _allSessions,
      'agents': agentStatuses,
      'connectedClients': _server.connectedClientCount,
      'topology': _server.topologySnapshot(),
      'openCodeVersion': openCodeVersion,
      'codexVersion': codex?.version,
      'capabilities': {
        'sessionRead': true,
        'sessionReply': true,
        'forms': true,
        'approvals': true,
        'codexDesktopHookApprovals': _hookRuntimeReady,
        'attachments': true,
        'remoteAccess': false,
      },
      if (client.isBeta) 'betaMode': true,
    });
    _server.markTopologyChanged();
    _server.broadcastTopology();
    unawaited(_refresh());
  }

  Future<void> _sendReply(
    _RemoteClient client,
    String? commandId,
    Map<String, dynamic> data,
  ) async {
    final sessionId = data['sessionId']?.toString();
    final text = data['text']?.toString().trim() ?? '';
    final rawIds = data['attachmentIds'];
    if (rawIds != null &&
        (rawIds is! List || rawIds.any((id) => id is! String))) {
      _sendCommandError(
        client,
        commandId,
        const UploadException('附件 ID 列表无效。'),
      );
      return;
    }
    final attachmentIds = (rawIds as List? ?? const []).cast<String>();
    if (sessionId == null ||
        sessionId != client.selectedSessionId ||
        !_sessions.any((session) => session.id == sessionId) ||
        !_clientCanAccessSession(client, sessionId)) {
      _sendCommandError(
        client,
        commandId,
        const OpenCodeApiException('会话未选中或已不存在。'),
      );
      return;
    }
    final desktopCodex = _sessions.any(
      (session) =>
          session.id == sessionId &&
          session.agentId == 'codex' &&
          !session.remoteManaged,
    );
    final claudeSession = _sessions.any(
      (session) => session.id == sessionId && session.agentId == 'claude',
    );
    if (text.isEmpty && attachmentIds.isEmpty) {
      client.sendEvent('command.error', {
        'commandId': commandId,
        'message': '请输入回复或选择文件。',
      });
      return;
    }
    try {
      final attachments = uploads.resolve(
        clientId: client.id,
        sessionId: sessionId,
        attachmentIds: attachmentIds,
      );
      final replyText = _replyWithAttachmentPaths(text, attachments);
      final betaWorkspace = client.isBeta ? workspaceAccessRoot! : null;
      final agentText = betaWorkspace != null && !claudeSession
          ? prependBetaPolicy(replyText, workspace: betaWorkspace)
          : replyText;
      String? queuedId;
      if (sessionId.startsWith('codex:')) {
        if (desktopCodex) {
          queuedId = await codex!.sendDesktopMessage(
            sessionId,
            agentText,
            directory: _sessionDirectory(sessionId),
            localImages: attachments
                .where((attachment) => attachment.isCodexImage)
                .map((attachment) => attachment.path)
                .toList(),
          );
        } else {
          await codex!.sendReply(
            sessionId,
            agentText,
            directory: _sessionDirectory(sessionId),
            approvalPolicy: _approvalModes[sessionId] == 'automatic'
                ? 'never'
                : 'on-request',
            localImages: attachments
                .where((attachment) => attachment.isCodexImage)
                .map((attachment) => attachment.path)
                .toList(),
          );
        }
      } else if (claudeSession) {
        await claude!.sendMessage(
          sessionId,
          agentText,
          directory: _sessionDirectory(sessionId),
          onTranscriptChanged: _scheduleRefresh,
          systemInstructions: betaWorkspace == null
              ? null
              : betaWorkspacePolicy(betaWorkspace),
        );
      } else {
        await api!.sendReply(
          sessionId,
          agentText,
          model: data['model']?.toString().trim().isNotEmpty == true
              ? data['model']?.toString()
              : _openCodeModels[sessionId],
          variant: data['effort']?.toString().trim().isNotEmpty == true
              ? data['effort']?.toString()
              : _openCodeVariants[sessionId],
          directory: _sessionDirectory(sessionId),
        );
        _runningOpenCodeSessions.add(sessionId);
      }
      if (desktopCodex) {
        client.sendEvent('command.result', {
          'commandId': commandId,
          'ok': true,
          'delivery': queuedId == null ? 'sent' : 'queued',
          'queuedSubmissionId': ?queuedId,
        });
      } else {
        _sendCommandResult(client, commandId);
      }
      _scheduleRefresh();
    } catch (error) {
      _sendCommandError(client, commandId, error);
    }
  }

  Future<void> _deleteQueuedMessage(
    _RemoteClient client,
    String? commandId,
    Map<String, dynamic> data,
  ) async {
    final sessionId = data['sessionId'];
    final queuedId = data['queuedSubmissionId'];
    if (sessionId is! String ||
        sessionId != client.selectedSessionId ||
        !_sessions.any(
          (session) =>
              session.id == sessionId &&
              session.agentId == 'codex' &&
              !session.remoteManaged,
        ) ||
        queuedId is! String ||
        queuedId.isEmpty) {
      _sendCommandError(
        client,
        commandId,
        const CodexApiException('只能撤回当前选中桌面会话的排队消息。'),
      );
      return;
    }
    try {
      final deleted = await codex!.deleteQueuedMessage(sessionId, queuedId);
      if (!deleted) {
        throw const CodexApiException('消息已被 Codex 处理或撤回，无法再次撤回。');
      }
      _queuedMessages[sessionId] = (_queuedMessages[sessionId] ?? const [])
          .where((item) => item.id != queuedId)
          .toList(growable: false);
      for (final ready in _server.readyClients) {
        if (ready.selectedSessionId == sessionId) {
          _sendSessionSnapshot(ready, sessionId);
        }
      }
      _sendCommandResult(client, commandId);
    } catch (error) {
      _sendCommandError(client, commandId, error);
    } finally {
      _scheduleRefresh();
    }
  }

  Future<void> _replyToForm(
    _RemoteClient client,
    String? commandId,
    Map<String, dynamic> data,
  ) async {
    final sessionId = data['sessionId']?.toString();
    final formId = data['formId']?.toString();
    final answer = data['answer'];
    final formIsPending =
        sessionId != null &&
        (_forms[sessionId] ?? const []).any((form) => form.id == formId);
    if (sessionId == null ||
        sessionId != client.selectedSessionId ||
        !_sessions.any((session) => session.id == sessionId) ||
        formId == null ||
        !formIsPending ||
        answer is! Map) {
      _sendCommandError(
        client,
        commandId,
        const OpenCodeApiException('此表单已过期或不属于当前会话。'),
      );
      return;
    }
    try {
      if (sessionId.startsWith('codex:')) {
        await codex!.replyToForm(
          sessionId,
          formId,
          answer.cast<String, Object?>(),
        );
      } else {
        await api!.replyToForm(
          sessionId,
          formId,
          answer.cast<String, Object?>(),
          directory: _sessionDirectory(sessionId),
        );
      }
      _sendCommandResult(client, commandId);
      _scheduleRefresh();
    } catch (error) {
      _sendCommandError(client, commandId, error);
    }
  }

  Future<void> _replyToPermission(
    _RemoteClient client,
    String? commandId,
    Map<String, dynamic> data,
  ) async {
    final sessionId = data['sessionId']?.toString();
    final requestId = data['requestId']?.toString();
    final decision = data['decision']?.toString();
    final requestIsPending =
        sessionId != null &&
        (_permissions[sessionId] ?? const []).any(
          (permission) => permission.id == requestId,
        );
    if (sessionId == null ||
        sessionId != client.selectedSessionId ||
        !_sessions.any((session) => session.id == sessionId) ||
        requestId == null ||
        !requestIsPending ||
        (decision != 'once' && decision != 'reject')) {
      _sendCommandError(
        client,
        commandId,
        const OpenCodeApiException('此审批已过期或不属于当前会话。'),
      );
      return;
    }
    try {
      if (sessionId.startsWith('codex:')) {
        if (hookBroker.hasRequest(sessionId, requestId)) {
          if (!hookBroker.resolve(
            sessionId,
            requestId,
            allow: decision == 'once',
          )) {
            throw const CodexApiException('此桌面审批已失效。');
          }
        } else {
          await codex!.replyToPermission(
            sessionId,
            requestId,
            decision: decision!,
          );
        }
      } else {
        await api!.replyToPermission(
          sessionId,
          requestId,
          decision: decision!,
          directory: _sessionDirectory(sessionId),
        );
      }
      _sendCommandResult(client, commandId);
      _scheduleRefresh();
    } catch (error) {
      _sendCommandError(client, commandId, error);
    }
  }

  Future<void> _setSessionApprovalMode(
    _RemoteClient client,
    String? commandId,
    Map<String, dynamic> data,
  ) async {
    final sessionId = data['sessionId']?.toString();
    final mode = data['mode']?.toString();
    final matches = _sessions.where((item) => item.id == sessionId);
    if (sessionId == null ||
        sessionId != client.selectedSessionId ||
        matches.isEmpty ||
        (mode != 'manual' && mode != 'automatic')) {
      _sendCommandError(
        client,
        commandId,
        const OpenCodeApiException('审批设置无效，或会话已切换。'),
      );
      return;
    }
    final session = matches.first;
    final supportsApprovalMode =
        session.agentId == 'opencode' ||
        (session.agentId == 'codex' && session.remoteManaged);
    if (!supportsApprovalMode) {
      _sendCommandError(
        client,
        commandId,
        const OpenCodeApiException('此会话类型不支持远程切换审批模式。'),
      );
      return;
    }
    try {
      if (session.agentId == 'opencode') {
        await api!.updateSessionPermissions(sessionId, [
          {
            // OpenCode v2 permission rules use action/resource/effect. The
            // older permission/pattern/action shape is silently rejected by
            // current servers, which made automatic approval look broken.
            'action': '*',
            'resource': '*',
            'effect': mode == 'automatic' ? 'allow' : 'ask',
          },
        ], directory: _sessionDirectory(sessionId));
      }
      _approvalModes[sessionId] = mode!;
      _sendCommandResult(client, commandId);
      _sendSessionSnapshot(client, sessionId);
      if (mode == 'automatic' && session.agentId == 'codex') {
        for (final permission in _permissions[sessionId] ?? const []) {
          unawaited(_autoApproveCodexPermission(sessionId, permission));
        }
      }
      _scheduleRefresh();
    } catch (error) {
      _sendCommandError(client, commandId, error);
    }
  }

  String _approvalKey(String sessionId, String requestId) =>
      '$sessionId::$requestId';

  Future<void> _autoApproveCodexPermission(
    String sessionId,
    AgentPermission permission,
  ) async {
    final key = _approvalKey(sessionId, permission.id);
    if (!_autoApprovalsInFlight.add(key) || codex == null) return;
    try {
      if (hookBroker.hasRequest(sessionId, permission.id)) {
        if (!hookBroker.resolve(sessionId, permission.id, allow: true)) {
          throw const CodexApiException('审批请求已失效。');
        }
      } else {
        await codex!.replyToPermission(
          sessionId,
          permission.id,
          decision: 'once',
        );
      }
      _scheduleRefresh();
    } catch (_) {
      _autoApprovalsInFlight.remove(key);
    }
  }

  Future<void> _handleCodexHookApproval(HttpRequest request) async {
    final response = request.response;
    Future<void> reply(String decision, {int status = HttpStatus.ok}) async {
      response.statusCode = status;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode({'decision': decision}));
      await response.close();
    }

    try {
      if (request.connectionInfo?.remoteAddress.isLoopback != true) {
        await reply('fallback', status: HttpStatus.notFound);
        return;
      }
      final suppliedToken =
          request.headers.value('x-remoteaisync-hook-token') ?? '';
      if (!_constantTimeEquals(suppliedToken, hookToken)) {
        await reply('fallback', status: HttpStatus.forbidden);
        return;
      }
      if (request.contentLength > 1024 * 1024) {
        await reply('fallback', status: HttpStatus.requestEntityTooLarge);
        return;
      }
      final bytes = <int>[];
      await for (final chunk in request.timeout(const Duration(seconds: 5))) {
        if (bytes.length + chunk.length > 1024 * 1024) {
          await reply('fallback', status: HttpStatus.requestEntityTooLarge);
          return;
        }
        bytes.addAll(chunk);
      }
      final input = jsonDecode(utf8.decode(bytes));
      if (input is! Map || input['hook_event_name'] != 'PermissionRequest') {
        await reply('fallback', status: HttpStatus.badRequest);
        return;
      }
      final threadId = input['session_id']?.toString() ?? '';
      final cwd = input['cwd']?.toString() ?? '';
      final toolName = input['tool_name']?.toString() ?? '';
      if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(threadId) ||
          toolName.isEmpty ||
          codex == null ||
          !_sameProjectDirectory(cwd, codex!.projectDirectory) ||
          _server.readyClients.isEmpty) {
        await reply('fallback');
        return;
      }
      await _refresh(forceSessions: true);
      final sessionId = 'codex:$threadId';
      if (!_sessions.any((session) => session.id == sessionId)) {
        await reply('fallback');
        return;
      }
      final allow = await hookBroker.request(
        sessionId: sessionId,
        toolName: toolName,
        toolInput: input['tool_input'],
      );
      await reply(
        allow == null
            ? 'fallback'
            : allow
            ? 'allow'
            : 'deny',
      );
    } catch (_) {
      try {
        await reply('fallback', status: HttpStatus.badRequest);
      } catch (_) {
        // The hook process may have exited while waiting for a decision.
      }
    }
  }

  void _announceSession(
    _RemoteClient client,
    String? commandId,
    HostSession session,
  ) {
    _sessions = [session, ..._sessions.where((item) => item.id != session.id)];
    if (client.isBeta && client.betaOwnerId != null) {
      _betaSessionOwners[session.id] = client.betaOwnerId!;
      unawaited(_saveBetaSessionOwners());
    }
    for (final readyClient in _server.readyClients) {
      _sendHostSnapshot(readyClient);
    }
    client.sendEvent('command.result', {
      'commandId': commandId,
      'ok': true,
      'sessionId': session.id,
    });
    _scheduleRefresh();
  }

  void _sendCommandResult(_RemoteClient client, String? commandId) {
    client.sendEvent('command.result', {'commandId': commandId, 'ok': true});
  }

  void _sendCommandError(
    _RemoteClient client,
    String? commandId,
    Object error,
  ) {
    client.sendEvent('command.error', {
      'commandId': commandId,
      'code': _errorCode(error),
      'message': _safeError(error),
    });
  }
}

String? _normalizePublicHostUrl(String? value) {
  if (value == null || value.trim().isEmpty) return value;
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.scheme != 'wss' || uri.host.isEmpty) return value;
  if (uri.path.isEmpty || uri.path == '/') {
    return uri.replace(path: '/ws').toString();
  }
  return value.trim();
}

String _errorCode(Object error) => switch (error) {
  UploadException() => 'attachment_error',
  ClaudeCodeException() => 'agent_unavailable',
  CodexApiException() => 'agent_unavailable',
  OpenCodeApiException() => 'agent_unavailable',
  StateError() => 'invalid_state',
  _ => 'internal_error',
};

String _currentTimeLabel() {
  final now = DateTime.now();
  return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
}

class _RemoteSocketServer {
  _RemoteSocketServer._({
    required this.httpServer,
    required this.bridge,
    required this.allowedOriginHosts,
    required this.lanAddresses,
    required this.onLocalDevShutdown,
    required this.secure,
  }) {
    httpServer.listen(_handleRequest);
  }

  final HttpServer httpServer;
  final AgentBridge bridge;
  Set<String> allowedOriginHosts;
  List<String> lanAddresses;
  final Future<void> Function()? onLocalDevShutdown;
  final bool secure;
  final Set<_RemoteClient> _clients = {};
  final Map<String, int> _sequences = {};
  final Map<String, int> _deviceConnectionCounts = {};
  Timer? _networkRefreshTimer;
  Timer? _heartbeatTimer;
  int _topologyRevision = 0;

  Iterable<_RemoteClient> get readyClients sync* {
    final latestByDevice = <String, _RemoteClient>{};
    for (final client in _clients.where((client) => client.isReady)) {
      final deviceId = client.pairedDeviceId;
      final key = deviceId == null ? 'socket:${client.id}' : 'device:$deviceId';
      final previous = latestByDevice[key];
      if (previous == null ||
          client.connectedAt.isAfter(previous.connectedAt)) {
        latestByDevice[key] = client;
      }
    }
    yield* latestByDevice.values;
  }

  int get connectedClientCount => readyClients.length;

  void markTopologyChanged() {
    _topologyRevision++;
  }

  Map<String, Object?> topologySnapshot() {
    final now = DateTime.now().toUtc();
    final clients = readyClients.toList(growable: false);
    final relayClientsByChannel = <String, _RemoteClient>{
      for (final client in clients)
        if (client.route == 'relay' && client.routeId != null)
          client.routeId!: client,
    };
    final upstream = bridge.relayTopology;
    final upstreamNodes = (upstream?['nodes'] as List? ?? const [])
        .whereType<Map>()
        .map((node) => node.cast<String, dynamic>())
        .toList(growable: false);
    final upstreamLinks = (upstream?['links'] as List? ?? const [])
        .whereType<Map>()
        .map((link) => link.cast<String, dynamic>())
        .toList(growable: false);
    final relayNodes = upstreamNodes.where((node) => node['id'] == 'relay');
    final upstreamRelay = relayNodes.isEmpty ? null : relayNodes.first;
    final nodes = <Map<String, Object?>>[
      {
        'id': 'host',
        'role': 'host',
        'online': true,
        'protocol': secure
            ? 'wss'
            : bridge.publicHostEnabled
            ? 'ws+wss'
            : 'ws',
        'address': bridge.publicHostUrl ?? 'local:${bridge.websocketPort}',
        'heartbeatAt': now.toIso8601String(),
        'health': 'healthy',
      },
      if (bridge.relayUrl != null && bridge.relayUrl!.isNotEmpty)
        {
          ...?upstreamRelay,
          'id': 'relay',
          'role': 'relay',
          'online': bridge.relayConnected && upstreamRelay?['online'] != false,
          'protocol': _protocolLabel(bridge.relayUrl),
          'address': bridge.relayUrl,
          'connectedAt': bridge.relayConnectedAt?.toIso8601String(),
          if (upstreamRelay?['heartbeatAt'] == null &&
              bridge.relayHeartbeatAt != null)
            'heartbeatAt': bridge.relayHeartbeatAt!.toIso8601String(),
          'route': 'relay',
          'health': !bridge.relayConnected
              ? 'offline'
              : upstreamRelay?['health']?.toString() ?? 'healthy',
        },
      for (final client in clients)
        {
          'id': 'client:${client.pairedDeviceId ?? client.id}',
          'role': 'client',
          'online': true,
          if (client.pairingDeviceName?.isNotEmpty == true)
            'name': client.pairingDeviceName,
          'protocol': client.protocolLabel,
          'route': client.route,
          'connectedAt': client.connectedAt.toIso8601String(),
          'heartbeatAt': client.lastHeartbeatAt?.toIso8601String(),
          'rttMs': client.rttMs,
          'bytesIn': client.bytesIn,
          'bytesOut': client.bytesOut,
          'reconnects': client.reconnects,
          'health': client.healthy ? 'healthy' : 'degraded',
        },
    ];
    final links = <Map<String, Object?>>[];
    for (final client in clients.where((client) => client.route == 'direct')) {
      final clientId = 'client:${client.pairedDeviceId ?? client.id}';
      links.add({
        'id': 'host-client:${client.pairedDeviceId ?? client.id}',
        'from': 'host',
        'to': clientId,
        'online': true,
        'protocol': client.protocolLabel,
        'route': 'direct',
        'rttMs': client.rttMs,
        'bytesIn': client.bytesIn,
        'bytesOut': client.bytesOut,
        'reconnects': client.reconnects,
        'health': client.healthy ? 'healthy' : 'degraded',
      });
    }
    for (final upstreamLink in upstreamLinks) {
      final from = _mapRelayTopologyNode(
        upstreamLink['from']?.toString(),
        relayClientsByChannel,
      );
      final to = _mapRelayTopologyNode(
        upstreamLink['to']?.toString(),
        relayClientsByChannel,
      );
      if (from == null || to == null) continue;
      links.add({
        ...upstreamLink,
        'id': from == 'host' && to == 'relay'
            ? 'host-relay'
            : 'relay-client:$to',
        'from': from,
        'to': to,
        'route': 'relay',
      });
    }
    for (final client in clients.where((client) => client.route == 'relay')) {
      final clientId = 'client:${client.pairedDeviceId ?? client.id}';
      if (links.any(
        (link) => link['from'] == 'relay' && link['to'] == clientId,
      )) {
        continue;
      }
      links.add({
        'id': 'relay-client:$clientId',
        'from': 'relay',
        'to': clientId,
        'online': bridge.relayConnected,
        'protocol': client.protocolLabel,
        'route': 'relay',
        'rttMs': client.rttMs,
        'bytesIn': client.bytesIn,
        'bytesOut': client.bytesOut,
        'reconnects': client.reconnects,
        'health': bridge.relayConnected && client.healthy
            ? 'healthy'
            : 'degraded',
      });
    }
    if (bridge.relayUrl != null &&
        bridge.relayUrl!.isNotEmpty &&
        !links.any((link) => link['from'] == 'host' && link['to'] == 'relay')) {
      links.add({
        'id': 'host-relay',
        'from': 'host',
        'to': 'relay',
        'online': bridge.relayConnected,
        'protocol': _protocolLabel(bridge.relayUrl),
        'route': 'relay',
        'health': bridge.relayConnected ? 'healthy' : 'offline',
      });
    }
    return {
      'revision': _topologyRevision,
      'updatedAt': now.toIso8601String(),
      'nodes': nodes,
      'links': links,
    };
  }

  String? _mapRelayTopologyNode(
    String? upstreamId,
    Map<String, _RemoteClient> relayClientsByChannel,
  ) {
    if (upstreamId == 'relay') return 'relay';
    if (upstreamId == 'host' || upstreamId == 'host:${bridge.relayRoom}') {
      return 'host';
    }
    final room = bridge.relayRoom;
    if (upstreamId == null || room == null) return null;
    final prefix = 'client:$room:';
    if (!upstreamId.startsWith(prefix)) return null;
    final channelId = upstreamId.substring(prefix.length);
    final client = relayClientsByChannel[channelId];
    return client == null
        ? null
        : 'client:${client.pairedDeviceId ?? client.id}';
  }

  void broadcastTopology() {
    for (final client in readyClients) {
      client.sendEvent('topology.snapshot', {
        'topology': topologySnapshot(),
      }, channel: 'telemetry');
    }
  }

  Future<void> disconnectPairedDevice(String deviceId) async {
    final clients = _clients
        .where((client) => client.pairedDeviceId == deviceId)
        .toList();
    for (final client in clients) {
      await client.close();
    }
  }

  void _onClientClosed(_RemoteClient client) {
    _clients.remove(client);
    bridge._pendingPairings.removeWhere((_, value) => identical(value, client));
  }

  static Future<_RemoteSocketServer> bind({
    required int port,
    required AgentBridge bridge,
    InternetAddress? bindAddress,
    Future<void> Function()? onLocalDevShutdown,
    SecurityContext? securityContext,
  }) async {
    final address = bindAddress ?? InternetAddress.anyIPv4;
    final httpServer = securityContext == null
        ? await HttpServer.bind(address, port)
        : await HttpServer.bindSecure(address, port, securityContext);
    final server = _RemoteSocketServer._(
      httpServer: httpServer,
      bridge: bridge,
      allowedOriginHosts: {
        'localhost',
        '127.0.0.1',
        '::1',
        ...bridge.publicAllowedOrigins
            .map((origin) => Uri.tryParse(origin)?.host.toLowerCase())
            .whereType<String>(),
      },
      lanAddresses: const [],
      onLocalDevShutdown: onLocalDevShutdown,
      secure: securityContext != null,
    );
    await server._refreshNetworkAddresses();
    server._networkRefreshTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(server._refreshNetworkAddresses()),
    );
    server._heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      for (final client in server.readyClients) {
        client.sendEvent('topology.ping', {
          'sentAt': DateTime.now().toUtc().toIso8601String(),
        }, channel: 'telemetry');
      }
      server.broadcastTopology();
    });
    return server;
  }

  Future<void> _refreshNetworkAddresses() async {
    try {
      final localHosts = <String>{'localhost', '127.0.0.1', '::1'};
      localHosts.addAll(
        bridge.publicAllowedOrigins
            .map((origin) => Uri.tryParse(origin)?.host.toLowerCase())
            .whereType<String>(),
      );
      final preferred = <String>{};
      final other = <String>{};
      // A loopback-only host (the recommended public WSS deployment) must not
      // advertise LAN addresses that the socket is not actually listening on.
      if (bridge.bindAddress?.isLoopback != true) {
        final interfaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLoopback: false,
        );
        for (final interface in interfaces) {
          final name = interface.name.toLowerCase();
          final isVirtual = const [
            'virtual',
            'vmware',
            'vethernet',
            'hyper-v',
            'virtualbox',
            'docker',
            'tailscale',
            'zerotier',
            'vpn',
          ].any(name.contains);
          for (final address in interface.addresses) {
            if (_isLanAddress(address)) {
              localHosts.add(address.address.toLowerCase());
              (isVirtual ? other : preferred).add(address.address);
            }
          }
        }
      }
      allowedOriginHosts = localHosts;
      lanAddresses = {...preferred, ...other}.toList(growable: false);
    } on SocketException {
      // A transient network enumeration failure should not stop the host.
    }
  }

  void _handleRequest(HttpRequest request) async {
    if (request.uri.path == '/dev-config' && request.method == 'GET') {
      await _handleLocalDevConfig(request);
      return;
    }
    if (request.uri.path == '/dev-shutdown' && request.method == 'POST') {
      await _handleLocalDevShutdown(request);
      return;
    }
    if (request.uri.path == '/agents/refresh' && request.method == 'POST') {
      await _handleLocalAgentRefresh(request);
      return;
    }
    if (request.uri.path.startsWith('/pairing/')) {
      await _handlePairingAdmin(request);
      return;
    }
    if (request.uri.path == '/health' && request.method == 'GET') {
      await _refreshNetworkAddresses();
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'status': 'ok',
            'protocolVersion': 1,
            'connectedClients': connectedClientCount,
          }),
        );
      await request.response.close();
      return;
    }
    if (request.uri.path == '/status' && request.method == 'GET') {
      if (request.connectionInfo?.remoteAddress.isLoopback != true) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      await _refreshNetworkAddresses();
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..headers.set('Cache-Control', 'no-store')
        ..write(
          jsonEncode({
            'status': 'ok',
            'protocolVersion': 1,
            'connectedClients': connectedClientCount,
            'agents': bridge.agentStatuses,
            'openCodeVersion': bridge.openCodeVersion,
            'codexVersion': bridge.codexVersion,
            'codexHookRuntimeReady': bridge.codexHookRuntimeReady,
            'lanAddresses': lanAddresses,
            'relay': {
              'connected': bridge.relayConnected,
              'url': bridge.relayUrl,
              'room': bridge.relayRoom,
              'clientToken': bridge.relayClientToken,
            },
            'pendingPairings': bridge.pendingPairings,
            'pairedDevices': bridge.pairedDevices,
            'publicHost': {
              'enabled': bridge.publicHostEnabled,
              'url': bridge.publicHostUrl,
            },
            'betaExperience': {'enabled': bridge.betaEnabled},
            'topology': topologySnapshot(),
          }),
        );
      await request.response.close();
      return;
    }
    if (request.uri.path == '/codex-hook/approval' &&
        request.method == 'POST') {
      await bridge._handleCodexHookApproval(request);
      return;
    }
    final pathSegments = request.uri.pathSegments;
    if (pathSegments.length == 2 && pathSegments.first == 'relay-channel') {
      final remoteAddress = request.connectionInfo?.remoteAddress;
      final channelId = pathSegments.last;
      final binding = bridge._relayChannels[channelId];
      if (request.method != 'GET' ||
          remoteAddress?.isLoopback != true ||
          binding == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      attachSocket(
        socket,
        sendData: binding.sendData,
        protocolLabel: _protocolLabel(bridge.relayUrl),
        route: 'relay',
        routeId: channelId,
        onDone: () {
          bridge.unregisterRelayChannel(channelId);
          binding.onDone();
        },
      );
      return;
    }
    if (request.uri.path != '/ws' ||
        request.method != 'GET' ||
        !isHostTransportPeerAllowed(
          privateNetworkPeer: _isLanAddress(
            request.connectionInfo?.remoteAddress,
          ),
          tlsListener: secure,
          publicHostEnabled: bridge.publicHostEnabled,
        ) ||
        !_isAllowedOrigin(
          request.headers.value('origin'),
          allowedOriginHosts,
          allowHostedLanClient: _isLanAddress(
            InternetAddress.tryParse(request.requestedUri.host),
          ),
        )) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final socket = await WebSocketTransformer.upgrade(request);
    final forwardedProtocol = request.headers
        .value('x-forwarded-proto')
        ?.split(',')
        .first
        .trim()
        .toLowerCase();
    final trustedProxy =
        request.connectionInfo?.remoteAddress.isLoopback == true;
    attachSocket(
      socket,
      protocolLabel: secure || (trustedProxy && forwardedProtocol == 'https')
          ? 'wss'
          : 'ws',
    );
  }

  void attachSocket(
    WebSocket socket, {
    void Function(String data)? sendData,
    String? protocolLabel,
    String route = 'direct',
    String? routeId,
    void Function()? onDone,
  }) {
    final client = _RemoteClient(
      socket,
      _nextSequence,
      sendData: sendData,
      protocolLabel: protocolLabel ?? (secure ? 'wss' : 'ws'),
      route: route,
      routeId: routeId,
    );
    _clients.add(client);
    markTopologyChanged();
    socket.listen(
      (data) {
        client.recordBytesIn(data);
        _receive(client, data);
      },
      onDone: () {
        _onClientClosed(client);
        onDone?.call();
        if (readyClients.isEmpty) bridge.hookBroker.fallBackPending();
        unawaited(bridge.uploads.discardPendingForClient(client.id));
        markTopologyChanged();
        broadcastTopology();
      },
      onError: (_) {
        _onClientClosed(client);
        onDone?.call();
        if (readyClients.isEmpty) bridge.hookBroker.fallBackPending();
        unawaited(bridge.uploads.discardPendingForClient(client.id));
        markTopologyChanged();
        broadcastTopology();
      },
      cancelOnError: true,
    );
  }

  Future<void> _handleLocalDevConfig(HttpRequest request) async {
    final origin = request.headers.value('origin');
    final parsedOrigin = Uri.tryParse(origin ?? '');
    final remoteAddress = request.connectionInfo?.remoteAddress;
    final isAllowedOrigin =
        origin == null ||
        (parsedOrigin != null &&
            parsedOrigin.scheme == 'http' &&
            const {
              'localhost',
              '127.0.0.1',
              '::1',
            }.contains(parsedOrigin.host.toLowerCase()) &&
            const {8888, 8911, 8912}.contains(parsedOrigin.port));
    if (!bridge.allowLocalDevConfig ||
        remoteAddress == null ||
        !remoteAddress.isLoopback ||
        !isAllowedOrigin) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..headers.set('Access-Control-Allow-Origin', origin ?? 'null')
      ..headers.set('Vary', 'Origin')
      ..headers.set('Cache-Control', 'no-store')
      ..write(
        jsonEncode({
          'port': bridge.websocketPort,
          'pairingToken': bridge.pairingToken,
          'openCodeVersion': bridge.openCodeVersion,
          'codexVersion': bridge.codexVersion,
          'codexHookRuntimeReady': bridge.codexHookRuntimeReady,
          'lanAddresses': bridge.lanAddresses,
          'relay': {
            'connected': bridge.relayConnected,
            'url': bridge.relayUrl,
            'room': bridge.relayRoom,
            'clientToken': bridge.relayClientToken,
          },
          'publicHost': {
            'enabled': bridge.publicHostEnabled,
            'url': bridge.publicHostUrl,
          },
        }),
      );
    await request.response.close();
  }

  Future<void> _handlePairingAdmin(HttpRequest request) async {
    final isLocal = request.connectionInfo?.remoteAddress.isLoopback == true;
    final isAllowedOrigin =
        request.headers.value('origin') == null ||
        request.headers.value('origin')!.startsWith('http://localhost:') ||
        request.headers.value('origin')!.startsWith('http://127.0.0.1:');
    if (!bridge.allowLocalDevConfig ||
        !isLocal ||
        !isAllowedOrigin ||
        request.headers.value('x-remoteaisync-token') != bridge.pairingToken) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final path = request.uri.path;
    if (request.method == 'POST' && path == '/pairing/invite') {
      final invite = await bridge.createPairingInvite();
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..headers.set('Cache-Control', 'no-store')
        ..write(jsonEncode(invite));
      await request.response.close();
      return;
    }
    final id = request.uri.queryParameters['id'] ?? '';
    if (request.method == 'POST' && path == '/pairing/approve') {
      final found = await bridge.resolvePairing(id, approve: true);
      request.response.statusCode = found ? HttpStatus.ok : HttpStatus.notFound;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': found}));
      await request.response.close();
      return;
    }
    if (request.method == 'POST' && path == '/pairing/reject') {
      final found = await bridge.resolvePairing(id, approve: false);
      request.response.statusCode = found ? HttpStatus.ok : HttpStatus.notFound;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': found}));
      await request.response.close();
      return;
    }
    if (request.method == 'DELETE' && path == '/pairing/device') {
      await bridge.revokePairedDevice(id);
      request.response.statusCode = HttpStatus.ok;
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> _handleLocalDevShutdown(HttpRequest request) async {
    final origin = request.headers.value('origin');
    final parsedOrigin = Uri.tryParse(origin ?? '');
    final remoteAddress = request.connectionInfo?.remoteAddress;
    final isLoopbackOrigin =
        origin == null ||
        (parsedOrigin != null &&
            parsedOrigin.scheme == 'http' &&
            const {
              'localhost',
              '127.0.0.1',
              '::1',
            }.contains(parsedOrigin.host.toLowerCase()));
    final authorized =
        bridge.allowLocalDevConfig &&
        remoteAddress?.isLoopback == true &&
        isLoopbackOrigin &&
        request.headers.value('x-remoteaisync-token') == bridge.pairingToken;
    if (!authorized || onLocalDevShutdown == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    request.response
      ..statusCode = HttpStatus.accepted
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'status': 'stopping'}));
    await request.response.close();
    unawaited(onLocalDevShutdown!());
  }

  Future<void> _handleLocalAgentRefresh(HttpRequest request) async {
    final origin = request.headers.value('origin');
    final parsedOrigin = Uri.tryParse(origin ?? '');
    final isLoopbackOrigin =
        origin == null ||
        (parsedOrigin != null &&
            parsedOrigin.scheme == 'http' &&
            const {
              'localhost',
              '127.0.0.1',
              '::1',
            }.contains(parsedOrigin.host.toLowerCase()));
    final authorized =
        bridge.allowLocalDevConfig &&
        request.connectionInfo?.remoteAddress.isLoopback == true &&
        isLoopbackOrigin &&
        request.headers.value('x-remoteaisync-token') == bridge.pairingToken;
    if (!authorized) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    await bridge.refreshAgentStatuses();
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..headers.set('Cache-Control', 'no-store')
      ..write(jsonEncode({'agents': bridge.agentStatuses}));
    await request.response.close();
  }

  void _receive(_RemoteClient client, Object? raw) async {
    if (raw is! String || raw.length > 1024 * 1024) {
      client.sendEvent('command.error', {
        'message': '仅支持不超过 1 MiB 的 JSON 控制消息。',
      });
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Expected object.');
      await bridge._handleMessage(client, decoded.cast<String, dynamic>());
    } on FormatException {
      client.sendEvent('command.error', {'message': 'JSON 消息格式无效。'});
    } catch (error) {
      client.sendEvent('command.error', {'message': _safeError(error)});
    }
  }

  int _nextSequence(String sessionId) {
    final next = (_sequences[sessionId] ?? 0) + 1;
    _sequences[sessionId] = next;
    return next;
  }

  Future<void> close() async {
    _networkRefreshTimer?.cancel();
    _heartbeatTimer?.cancel();
    for (final client in _clients.toList()) {
      await client.close();
    }
    await httpServer.close(force: true);
  }
}

class _RelayChannelBinding {
  const _RelayChannelBinding({required this.sendData, required this.onDone});

  final void Function(String data) sendData;
  final void Function() onDone;
}

class _RemoteClient {
  _RemoteClient(
    this.socket,
    this._nextSequence, {
    this.sendData,
    required this.protocolLabel,
    required this.route,
    this.routeId,
  });

  final WebSocket socket;
  final void Function(String data)? sendData;
  final String protocolLabel;
  final String route;
  final String? routeId;
  final String id = _newId();
  final int Function(String sessionId) _nextSequence;
  final DateTime connectedAt = DateTime.now().toUtc();
  bool _writeClosed = false;
  DateTime? lastHeartbeatAt;
  int? rttMs;
  int bytesIn = 0;
  int bytesOut = 0;
  int reconnects = 0;
  int protocolVersion = 1;
  bool healthy = true;
  bool isReady = false;
  bool isBeta = false;
  String? betaOwnerId;
  String? workspaceDirectory;
  String? pairedDeviceId;
  String? selectedSessionId;
  int selectionGeneration = 0;
  String? pairingDeviceId;
  String? pairingDeviceToken;
  String? pairingDeviceName;

  void recordBytesIn(Object? data) {
    if (data is String) bytesIn += utf8.encode(data).length;
    if (data is List<int>) bytesIn += data.length;
  }

  void recordHeartbeat(String? sentAt) {
    final sent = DateTime.tryParse(sentAt ?? '');
    final now = DateTime.now().toUtc();
    lastHeartbeatAt = now;
    rttMs = sent == null ? null : now.difference(sent).inMilliseconds;
    healthy = rttMs == null || rttMs! < 5000;
  }

  void sendEvent(
    String kind,
    Map<String, Object?> payload, {
    String sessionId = '',
    String channel = 'control',
  }) {
    if (_writeClosed || socket.readyState != WebSocket.open) return;
    final sequence = _nextSequence(sessionId);
    final now = DateTime.now().toUtc();
    final data = jsonEncode({
      'schemaVersion': protocolVersion >= 2 ? 2 : 1,
      'eventId': _newId(),
      'messageId': _newId(),
      'deviceId': 'remoteaisync-host',
      'sessionId': sessionId,
      'seq': sequence,
      if (protocolVersion >= 2) 'sequence': sequence,
      'createdAt': now.toIso8601String(),
      if (protocolVersion >= 2) 'timestamp': now.toIso8601String(),
      if (protocolVersion >= 2) 'channel': channel,
      'kind': kind,
      'payload': payload,
    });
    final sender = sendData;
    try {
      if (sender == null) {
        socket.add(data);
      } else {
        sender(data);
      }
      bytesOut += utf8.encode(data).length;
    } on StateError {
      // A peer can close between the readyState check and add(). Dart's
      // WebSocket sink reports that race as "StreamSink is closed". A
      // dropped event must only affect this client, never the host process.
      _writeClosed = true;
      healthy = false;
    }
  }

  Future<void> close() async {
    _writeClosed = true;
    if (socket.readyState != WebSocket.open) return;
    try {
      await socket.close();
    } on StateError {
      // The peer may have completed the close handshake concurrently.
    } on IOException {
      // The connection may have been reset during shutdown.
    }
  }
}

String _protocolLabel(String? value) {
  final scheme = Uri.tryParse(value ?? '')?.scheme.toLowerCase();
  return scheme == 'wss' ? 'wss' : 'ws';
}

const _attachmentMarker = '附件文件（已保存到当前工作区）：';
final _legacyUploadId = RegExp(r'^[A-Za-z0-9_-]{24}$');

Map<String, Object?> _messageToJson(
  AgentMessage message,
  List<StagedAttachment> candidates,
) {
  final sanitizedText = removeBetaPolicy(message.text);
  final hasAttachmentBlock =
      message.author == MessageAuthor.user &&
      sanitizedText.contains(_attachmentMarker);
  final attachments = message.author == MessageAuthor.user
      ? _attachmentsForMessage(candidates, message.text)
      : const <StagedAttachment>[];
  final text = hasAttachmentBlock
      ? _removeAttachmentBlock(sanitizedText)
      : sanitizedText;
  return {
    'id': message.id,
    'author': message.author.name,
    'text': text,
    'time': message.time,
    if (message.groupId != null) 'groupId': message.groupId,
    if (attachments.isNotEmpty)
      'attachments': [
        for (final attachment in attachments)
          {
            'id': attachment.id,
            'name': attachment.name,
            'sizeBytes': attachment.sizeBytes,
            'mimeType': attachment.mimeType,
          },
      ],
  };
}

List<StagedAttachment> _attachmentsForMessage(
  List<StagedAttachment> candidates,
  String text,
) {
  if (!text.contains(_attachmentMarker)) return const [];
  return candidates
      .where((attachment) => text.contains(attachment.path))
      .toList(growable: false);
}

String _removeAttachmentBlock(String text) {
  final index = text.indexOf(_attachmentMarker);
  return index < 0 ? text : text.substring(0, index).trimRight();
}

Map<String, Object?> _formToJson(AgentForm form) => {
  'id': form.id,
  'sessionID': form.sessionId,
  'title': form.title,
  'fields': form.fields
      .map(
        (field) => {
          'key': field.key,
          'type': field.type.name,
          'title': field.title,
          'description': field.description,
          'required': field.required,
          'format': field.format,
          'placeholder': field.placeholder,
          'url': field.url,
          'minimum': field.minimum,
          'maximum': field.maximum,
          'minLength': field.minLength,
          'maxLength': field.maxLength,
          'minItems': field.minItems,
          'maxItems': field.maxItems,
          'default': field.defaultValue,
          'options': field.options
              .map(
                (option) => {
                  'value': option.value,
                  'label': option.label,
                  'description': option.description,
                },
              )
              .toList(),
          'when': field.conditions
              .map(
                (condition) => {
                  'key': condition.key,
                  'op': condition.operator,
                  'value': condition.value,
                },
              )
              .toList(),
          'custom': field.custom,
        },
      )
      .toList(),
};

Map<String, Object?> _permissionToJson(AgentPermission permission) => {
  'id': permission.id,
  'sessionID': permission.sessionId,
  'action': permission.action,
  'resources': permission.resources,
  'message': permission.message,
  'toolId': permission.toolId,
};

String _replyWithAttachmentPaths(
  String text,
  List<StagedAttachment> attachments,
) {
  if (attachments.isEmpty) return text;
  return [
    if (text.isNotEmpty) text,
    _attachmentMarker,
    for (final attachment in attachments)
      '- ${p.basename(attachment.path)}：${attachment.path}',
  ].join('\n');
}

String _safeError(Object error) {
  if (error is OpenCodeApiException) return error.message;
  if (error is CodexApiException) return error.message;
  if (error is UploadException) return error.message;
  return '无法完成操作，请检查本机 Agent 服务。';
}

bool _isAllowedOrigin(
  String? origin,
  Set<String> localHosts, {
  required bool allowHostedLanClient,
}) {
  if (origin == null) return true;
  // The official HTTPS client can also pair over a LAN transport in browsers
  // that grant local network access. The peer check and pairing still apply.
  if (allowHostedLanClient && origin == 'https://ras.xiaoshijourney.com') {
    return true;
  }
  final uri = Uri.tryParse(origin);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return false;
  }
  return localHosts.contains(uri.host.toLowerCase());
}

bool _isLanAddress(InternetAddress? address) {
  if (address == null) return false;
  if (address.isLoopback) return true;
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }
  if (address.type == InternetAddressType.IPv6) {
    return (bytes[0] & 0xfe) == 0xfc;
  }
  return false;
}

bool _constantTimeEquals(String left, String right) {
  var difference = left.length ^ right.length;
  final length = max(left.length, right.length);
  for (var i = 0; i < length; i++) {
    final a = i < left.length ? left.codeUnitAt(i) : 0;
    final b = i < right.length ? right.codeUnitAt(i) : 0;
    difference |= a ^ b;
  }
  return difference == 0;
}

String? _normalizeClientDeviceName(String? value) {
  final name = value?.trim();
  if (name == null ||
      name.isEmpty ||
      name.runes.length > 80 ||
      name.runes.any((rune) => rune < 0x20 || rune == 0x7f)) {
    return null;
  }
  return name;
}

bool _sameProjectDirectory(String left, String right) {
  if (left.isEmpty) return false;
  final normalizedLeft = p.normalize(p.absolute(left)).replaceAll('\\', '/');
  final normalizedRight = p.normalize(p.absolute(right)).replaceAll('\\', '/');
  return Platform.isWindows
      ? normalizedLeft.toLowerCase() == normalizedRight.toLowerCase()
      : normalizedLeft == normalizedRight;
}

String _randomSecret() {
  final random = Random.secure();
  return base64UrlEncode(
    List<int>.generate(32, (_) => random.nextInt(256)),
  ).replaceAll('=', '');
}

String _openCodeFailureDetail(Object error) {
  if (error is AgentExecutableNotFoundException) {
    return '未找到 OpenCode 命令（${error.executable}），请检查 Windows PATH 或在安装后重启控制台。';
  }
  if (error is OpenCodeApiException) {
    if (error.message.contains('后台服务未运行')) {
      return '未发现 OpenCode 本地服务，启动后主机会自动重试。';
    }
    return 'OpenCode 本地服务连接失败，将自动重试。原因：${error.message}';
  }
  return 'OpenCode 本地服务发现失败，主机会自动重试。';
}

String _newId() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
