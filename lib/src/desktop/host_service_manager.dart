import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../domain/models.dart';
import '../domain/transport_protocol.dart';

enum HostRuntimeMode { host, relay }

class HostServiceSnapshot {
  const HostServiceSnapshot({
    this.reachable = false,
    this.mode = HostRuntimeMode.host,
    this.healthStatus,
    this.connectedClients,
    this.relayRooms,
    this.relayHosts,
    this.relayClients,
    this.pairingToken,
    this.relayRoom,
    this.relayClientToken,
    this.relayConnected = false,
    this.pairingInvite,
    this.pairingInviteExpiresAt,
    this.pendingPairings = const [],
    this.pairedDevices = const [],
    this.openCodeVersion,
    this.codexVersion,
    this.agentStatuses = const {},
    this.topology = TopologySnapshot.empty,
    this.codexHookRuntimeReady = false,
    this.lanAddresses = const [],
    this.publicHostUrl,
    this.publicHostEnabled = false,
    this.lastChecked,
    this.error,
  });

  final bool reachable;
  final HostRuntimeMode mode;
  final String? healthStatus;
  final int? connectedClients;
  final int? relayRooms;
  final int? relayHosts;
  final int? relayClients;
  final String? pairingToken;
  final String? relayRoom;
  final String? relayClientToken;
  final bool relayConnected;
  final String? pairingInvite;
  final String? pairingInviteExpiresAt;
  final List<Map<String, String>> pendingPairings;
  final List<Map<String, String>> pairedDevices;
  final String? openCodeVersion;
  final String? codexVersion;
  final Map<String, AgentRuntimeStatus> agentStatuses;
  final TopologySnapshot topology;
  final bool codexHookRuntimeReady;
  final List<String> lanAddresses;
  final String? publicHostUrl;
  final bool publicHostEnabled;
  final DateTime? lastChecked;
  final String? error;

  HostServiceSnapshot copyWith({
    bool? reachable,
    HostRuntimeMode? mode,
    String? healthStatus,
    int? connectedClients,
    int? relayRooms,
    int? relayHosts,
    int? relayClients,
    String? pairingToken,
    String? relayRoom,
    String? relayClientToken,
    bool? relayConnected,
    String? pairingInvite,
    String? pairingInviteExpiresAt,
    List<Map<String, String>>? pendingPairings,
    List<Map<String, String>>? pairedDevices,
    String? openCodeVersion,
    String? codexVersion,
    Map<String, AgentRuntimeStatus>? agentStatuses,
    TopologySnapshot? topology,
    bool? codexHookRuntimeReady,
    List<String>? lanAddresses,
    String? publicHostUrl,
    bool? publicHostEnabled,
    DateTime? lastChecked,
    String? error,
  }) {
    return HostServiceSnapshot(
      reachable: reachable ?? this.reachable,
      mode: mode ?? this.mode,
      healthStatus: healthStatus ?? this.healthStatus,
      connectedClients: connectedClients ?? this.connectedClients,
      relayRooms: relayRooms ?? this.relayRooms,
      relayHosts: relayHosts ?? this.relayHosts,
      relayClients: relayClients ?? this.relayClients,
      pairingToken: pairingToken ?? this.pairingToken,
      relayRoom: relayRoom ?? this.relayRoom,
      relayClientToken: relayClientToken ?? this.relayClientToken,
      relayConnected: relayConnected ?? this.relayConnected,
      pairingInvite: pairingInvite ?? this.pairingInvite,
      pairingInviteExpiresAt:
          pairingInviteExpiresAt ?? this.pairingInviteExpiresAt,
      pendingPairings: pendingPairings ?? this.pendingPairings,
      pairedDevices: pairedDevices ?? this.pairedDevices,
      openCodeVersion: openCodeVersion ?? this.openCodeVersion,
      codexVersion: codexVersion ?? this.codexVersion,
      agentStatuses: agentStatuses ?? this.agentStatuses,
      topology: topology ?? this.topology,
      codexHookRuntimeReady:
          codexHookRuntimeReady ?? this.codexHookRuntimeReady,
      lanAddresses: lanAddresses ?? this.lanAddresses,
      publicHostUrl: publicHostUrl ?? this.publicHostUrl,
      publicHostEnabled: publicHostEnabled ?? this.publicHostEnabled,
      lastChecked: lastChecked ?? this.lastChecked,
      error: error,
    );
  }
}

class HostServiceManager extends ChangeNotifier {
  static String newRelayRoomId() => base64Url
      .encode(List<int>.generate(18, (_) => Random.secure().nextInt(256)))
      .replaceAll('=', '')
      .replaceAll('+', '-')
      .replaceAll('/', '_');

  HostServiceManager({
    this.port = 8910,
    this.relayPort = 8920,
    this.mode = HostRuntimeMode.host,
    bool monitor = true,
    http.Client? client,
    HostServiceSnapshot? initialSnapshot,
    bool restoreStartup = false,
  }) : _httpClient = client ?? http.Client(),
       _snapshot = initialSnapshot ?? const HostServiceSnapshot() {
    _restoreRelayHostCredentials();
    _workspaceAccessSettingsReady = _restoreWorkspaceAccessSettings();
    _betaAccessSettingsReady = _restoreBetaAccessSettings();
    _startupReady = restoreStartup ? _restoreStartup() : Future<void>.value();
    if (monitor) {
      unawaited(
        _startupReady.then((_) async {
          if (_disposed) return;
          await refresh();
          if (!_disposed && autoStartMode != null) await start();
          if (_disposed) return;
          _timer = Timer.periodic(const Duration(seconds: 3), (_) {
            unawaited(refresh());
          });
        }),
      );
    }
  }

  final int port;
  int relayPort;
  HostRuntimeMode mode;
  String relayUrl = '';
  String relayRoom = '';
  String relayClientToken = '';
  String relayHostToken = '';
  String _registeredRelayUrl = '';
  String _relayRegistrationCode = '';
  String publicHostUrl = '';
  String publicAllowedOrigin = '';
  bool publicHostEnabled = false;
  bool workspaceAccessRestricted = false;
  String workspaceAccessRoot = '';
  bool betaEnabled = false;
  String betaAccessToken = '';
  final http.Client _httpClient;
  final List<String> _logs = <String>[];
  Timer? _timer;
  Timer? _autoRestartTimer;
  Timer? _processStabilityTimer;
  Process? _process;
  StreamSubscription<String>? _stdoutSubscription;
  StreamSubscription<String>? _stderrSubscription;
  HostServiceSnapshot _snapshot;
  bool _busy = false;
  bool _agentRefreshing = false;
  ServiceState _serviceState = ServiceState.stopped;
  bool _refreshing = false;
  bool _disposed = false;
  int _lifecycle = 0;
  int _autoRestartAttempts = 0;
  late final Future<void> _workspaceAccessSettingsReady;
  late final Future<void> _betaAccessSettingsReady;
  late final Future<void> _startupReady;
  static const _startupKey = 'remoteaisync.desktop.startup.v1';
  static const _secureStorage = FlutterSecureStorage();
  final _runtimeSettings = <String, Map<String, dynamic>>{};
  final _connectionDrafts = <String, Map<String, dynamic>>{};
  Future<void> _settingsWrites = Future<void>.value();
  HostRuntimeMode? autoStartMode;
  bool startupLoaded = false;
  String? _installedProjectPath;

  Future<void> get connectionSettingsReady async {
    await _startupReady;
    await _betaAccessSettingsReady;
  }

  Future<void> _restoreStartup() async {
    try {
      final data =
          jsonDecode(await _secureStorage.read(key: _startupKey) ?? '{}')
              as Map;
      _installedProjectPath = data['project'] as String?;
      _restoreRelayHostCredentials();
      final drafts = data['connectionDrafts'];
      for (final role in HostRuntimeMode.values) {
        final settings = data[role.name];
        if (settings is Map<String, dynamic>) {
          _runtimeSettings[role.name] = settings;
        }
        if (drafts is Map && drafts[role.name] is Map<String, dynamic>) {
          _connectionDrafts.putIfAbsent(role.name, () => drafts[role.name]);
        }
      }
      autoStartMode = HostRuntimeMode.values
          .where((role) => role.name == data['autoStart'])
          .firstOrNull;
      final selected =
          autoStartMode ??
          HostRuntimeMode.values
              .where((role) => role.name == data['selected'])
              .firstOrNull;
      if (selected != null) mode = selected;
      _applySavedRole(mode);
    } catch (_) {
      autoStartMode = null;
    } finally {
      startupLoaded = true;
      if (!_disposed) notifyListeners();
    }
  }

  Map<String, dynamic> _captureRole() => {
    'relayPort': relayPort,
    'relayUrl': relayUrl,
    'relayRoom': relayRoom,
    'relayClientToken': relayClientToken,
    'relayHostToken': relayHostToken,
    'registeredRelayUrl': _registeredRelayUrl,
    'publicHostUrl': publicHostUrl,
    'publicAllowedOrigin': publicAllowedOrigin,
    'publicHostEnabled': publicHostEnabled,
  };

  void _applySavedRole(HostRuntimeMode role) {
    final data = _runtimeSettings[role.name];
    if (data == null) return;
    relayPort = data['relayPort'] as int? ?? 8920;
    relayUrl = data['relayUrl'] as String? ?? '';
    relayRoom = data['relayRoom'] as String? ?? '';
    relayClientToken = data['relayClientToken'] as String? ?? '';
    relayHostToken = data['relayHostToken'] as String? ?? '';
    _registeredRelayUrl =
        data['registeredRelayUrl'] as String? ??
        (relayRoom.isEmpty ? '' : relayUrl);
    if (role == HostRuntimeMode.host && relayRoom.isEmpty) {
      _relayRegistrationCode = relayHostToken;
      _restoreRelayHostCredentials(restoreAddress: false);
    }
    publicHostUrl = data['publicHostUrl'] as String? ?? '';
    publicAllowedOrigin = data['publicAllowedOrigin'] as String? ?? '';
    publicHostEnabled = data['publicHostEnabled'] == true;
  }

  Future<void> _persistStartup(HostRuntimeMode? autoStart) {
    final value = jsonEncode({
      ..._runtimeSettings,
      'connectionDrafts': _connectionDrafts,
      'project': _runtimeProject.path,
      'selected': mode.name,
      'autoStart': autoStart?.name,
    });
    final write = _settingsWrites.then(
      (_) => _secureStorage.write(key: _startupKey, value: value),
    );
    _settingsWrites = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<void> get settingsSaved => _settingsWrites;

  Map<String, dynamic> connectionDraft() =>
      Map.unmodifiable(_connectionDrafts[mode.name] ?? const {});

  Future<void> saveConnectionDraft(Map<String, dynamic> draft) async {
    _connectionDrafts[mode.name] = Map.of(draft);
    await _startupReady;
    if (!startupLoaded) return;
    try {
      await _persistStartup(autoStartMode);
    } catch (_) {
      _addLog('无法保存连接设置。');
    }
  }

  bool hasRelayRegistrationFor(String address) {
    final uri = Uri.tryParse(address.trim());
    final registered = Uri.tryParse(_registeredRelayUrl);
    return uri != null &&
        registered != null &&
        uri.host.isNotEmpty &&
        uri.scheme == registered.scheme &&
        uri.host.toLowerCase() == registered.host.toLowerCase() &&
        (uri.hasPort
                ? uri.port
                : uri.scheme == 'wss'
                ? 443
                : 80) ==
            (registered.hasPort
                ? registered.port
                : registered.scheme == 'wss'
                ? 443
                : 80) &&
        relayRoom.isNotEmpty &&
        relayHostToken.length >= 32 &&
        relayClientToken.length >= 32;
  }

  String get pendingRelayRegistrationCode => _relayRegistrationCode;

  Future<void> setAutoStartMode(HostRuntimeMode? role) async {
    await _startupReady;
    await _workspaceAccessSettingsReady;
    await _betaAccessSettingsReady;
    if (role != null && !_runtimeSettings.containsKey(role.name)) {
      if (role == mode) {
        _validateRuntimeConfig();
        _runtimeSettings[role.name] = _captureRole();
      } else {
        throw StateError('请先切换到该角色并保存服务配置。');
      }
    }
    await _persistStartup(role);
    autoStartMode = role;
    if (!_disposed) notifyListeners();
  }

  Directory get _runtimeProject {
    final saved = _installedProjectPath;
    if (saved != null) return Directory(saved);
    final dev = _findProjectDirectory();
    if (dev != null) return dev;
    final here = Directory.current.absolute;
    if (Directory(
      '${here.path}${Platform.pathSeparator}.remoteaisync',
    ).existsSync()) {
      return here;
    }
    return File(Platform.resolvedExecutable).parent;
  }

  Future<File> _betaAccessSettingsFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}beta-access.json');
  }

  Future<void> _restoreBetaAccessSettings() async {
    try {
      final file = await _betaAccessSettingsFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      betaEnabled = decoded['enabled'] == true;
      betaAccessToken = decoded['accessKey']?.toString() ?? '';
      if (!_disposed) notifyListeners();
    } on Object {
      // Keep the host usable when settings cannot be restored.
    }
  }

  Future<void> _persistBetaAccessSettings() async {
    try {
      final file = await _betaAccessSettingsFile();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({'enabled': betaEnabled, 'accessKey': betaAccessToken}),
        flush: true,
      );
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } on Object {
      // Runtime configuration remains active for this process if persistence fails.
    }
  }

  Future<File> _workspaceAccessSettingsFile() async {
    final directory = await getApplicationSupportDirectory();
    return File(
      '${directory.path}${Platform.pathSeparator}workspace-access.json',
    );
  }

  Future<void> _restoreWorkspaceAccessSettings() async {
    try {
      final file = await _workspaceAccessSettingsFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final root = decoded['root']?.toString() ?? '';
      final directory = Directory(root);
      workspaceAccessRestricted = decoded['enabled'] == true;
      workspaceAccessRoot = root;
      if (root.isNotEmpty && await directory.exists()) {
        workspaceAccessRoot = await directory.resolveSymbolicLinks();
      }
      if (!_disposed) notifyListeners();
    } on Object {
      // Keep the host usable when settings cannot be restored.
    }
  }

  Future<void> _persistWorkspaceAccessSettings() async {
    try {
      final file = await _workspaceAccessSettingsFile();
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'enabled': workspaceAccessRestricted,
          'root': workspaceAccessRoot,
        }),
        flush: true,
      );
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } on Object {
      // Runtime configuration remains active for this process if persistence fails.
    }
  }

  Future<void> selectWorkspaceAccessRoot(String path) async {
    await _workspaceAccessSettingsReady;
    final directory = Directory(path);
    if (!await directory.exists()) {
      throw StateError('所选路径不是可访问的文件夹。');
    }
    workspaceAccessRoot = await directory.resolveSymbolicLinks();
    notifyListeners();
    await _persistWorkspaceAccessSettings();
  }

  Future<void> setWorkspaceAccessRestricted(bool enabled) async {
    await _workspaceAccessSettingsReady;
    if (enabled && workspaceAccessRoot.isEmpty) {
      throw StateError('请先选择允许客户端访问的根文件夹。');
    }
    workspaceAccessRestricted = enabled;
    notifyListeners();
    await _persistWorkspaceAccessSettings();
  }

  HostServiceSnapshot get snapshot => _snapshot;
  List<String> get logs => List.unmodifiable(_logs);
  bool get busy => _busy;
  bool get agentRefreshing => _agentRefreshing;
  ServiceState get serviceState => _serviceState;
  bool get ownsProcess => _process != null;
  bool get waitingForRestart => _autoRestartTimer != null;
  String get endpoint => 'http://127.0.0.1:$port';
  int get activePort => mode == HostRuntimeMode.relay ? relayPort : port;
  String get activeEndpoint => 'http://127.0.0.1:$activePort';

  Future<void> selectMode(HostRuntimeMode nextMode) async {
    await _startupReady;
    if (_disposed || mode == nextMode || _busy) return;
    if (_process != null) {
      await stop();
      if (_disposed || _process != null) return;
    }
    _cancelRecovery();
    _runtimeSettings[mode.name] = _captureRole();
    mode = nextMode;
    relayPort = 8920;
    relayUrl = relayRoom = relayClientToken = relayHostToken = '';
    _registeredRelayUrl = _relayRegistrationCode = '';
    publicHostUrl = publicAllowedOrigin = '';
    publicHostEnabled = false;
    if (nextMode == HostRuntimeMode.host) _restoreRelayHostCredentials();
    _applySavedRole(nextMode);
    _snapshot = HostServiceSnapshot(
      mode: nextMode,
      lanAddresses: _snapshot.lanAddresses,
      error: '已切换模式，请启动对应服务。',
    );
    notifyListeners();
    if (startupLoaded) {
      try {
        await _persistStartup(autoStartMode);
      } catch (_) {
        _addLog('无法保存当前服务模式。');
      }
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed || _refreshing) return;
    _refreshing = true;
    final lifecycle = _lifecycle;
    final process = _process;
    final endpoint = activeEndpoint;
    final checkedMode = mode;
    bool isCurrent() =>
        _isCurrent(lifecycle) &&
        identical(_process, process) &&
        mode == checkedMode &&
        activeEndpoint == endpoint;
    try {
      final health = await _httpClient
          .get(Uri.parse('$endpoint/health'))
          .timeout(const Duration(milliseconds: 900));
      if (!isCurrent()) return;
      if (health.statusCode != HttpStatus.ok) {
        _setOffline('主机返回 HTTP ${health.statusCode}');
        return;
      }
      Map<String, dynamic> healthData = const <String, dynamic>{};
      int? connectedClients;
      try {
        final decodedHealth = jsonDecode(health.body);
        if (decodedHealth is Map) {
          healthData = decodedHealth.cast<String, dynamic>();
          final value = healthData['connectedClients'];
          if (value is num && value >= 0) {
            connectedClients = value.toInt();
          }
        }
      } on FormatException {
        // Older hosts expose health without a client count.
      }

      if (checkedMode == HostRuntimeMode.relay) {
        var relayStatusData = healthData;
        try {
          final response = await _httpClient
              .get(Uri.parse('$endpoint/status'))
              .timeout(const Duration(milliseconds: 900));
          if (response.statusCode == HttpStatus.ok) {
            final decoded = jsonDecode(response.body);
            if (decoded is Map) {
              relayStatusData = decoded.cast<String, dynamic>();
            }
          }
        } catch (_) {
          // Older relay builds may expose aggregate health only.
        }
        if (!isCurrent()) return;
        _serviceState = ServiceState.running;
        _snapshot = HostServiceSnapshot(
          reachable: true,
          mode: mode,
          healthStatus: healthData['status']?.toString() ?? 'ok',
          relayRooms: (healthData['rooms'] as num?)?.toInt(),
          relayHosts: (healthData['hosts'] as num?)?.toInt(),
          relayClients: (healthData['clients'] as num?)?.toInt(),
          topology: _decodeTopology(relayStatusData['topology']),
          lastChecked: DateTime.now(),
        );
        if (!_disposed) notifyListeners();
        return;
      }

      Map<String, dynamic> statusData = healthData;
      try {
        final response = await _httpClient
            .get(Uri.parse('$endpoint/status'))
            .timeout(const Duration(milliseconds: 900));
        if (response.statusCode == HttpStatus.ok) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) {
            statusData = decoded.cast<String, dynamic>();
            final value = statusData['connectedClients'];
            if (value is num && value >= 0) connectedClients = value.toInt();
          }
        }
      } catch (_) {
        // Older hosts continue to expose only health and development config.
      }
      if (!isCurrent()) return;

      Map<String, dynamic> config = const <String, dynamic>{};
      try {
        final response = await _httpClient
            .get(
              Uri.parse('$endpoint/dev-config'),
              headers: const <String, String>{
                'origin': 'http://localhost:8888',
              },
            )
            .timeout(const Duration(milliseconds: 900));
        if (response.statusCode == HttpStatus.ok) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) {
            config = decoded.cast<String, dynamic>();
          }
        }
      } catch (_) {
        // A host started without --persist-token can still report healthy.
      }
      final relayData = config['relay'] is Map
          ? (config['relay'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final publicHostData =
          (statusData['publicHost'] ?? config['publicHost']) is Map
          ? ((statusData['publicHost'] ?? config['publicHost']) as Map)
                .cast<String, dynamic>()
          : const <String, dynamic>{};
      if (!isCurrent()) return;

      final reportedLanAddresses =
          statusData['lanAddresses'] ?? config['lanAddresses'];
      final lanAddresses = reportedLanAddresses is List
          ? reportedLanAddresses
                .map((value) => value.toString())
                .where((value) => value.isNotEmpty)
                .toList(growable: false)
          : await _discoverLanAddresses();
      if (!isCurrent()) return;
      final agents = _decodeAgentStatuses(statusData['agents']);
      final openCodeVersion =
          agents['opencode']?.version ??
          statusData['openCodeVersion']?.toString() ??
          config['openCodeVersion']?.toString();
      final codexVersion =
          agents['codex']?.version ??
          statusData['codexVersion']?.toString() ??
          config['codexVersion']?.toString();
      final savedInvite = _snapshot.pairingInvite;
      final savedInviteExpiresAt = _snapshot.pairingInviteExpiresAt;
      final inviteStillValid =
          savedInvite != null &&
          savedInvite.isNotEmpty &&
          savedInviteExpiresAt != null &&
          DateTime.tryParse(savedInviteExpiresAt)?.isAfter(DateTime.now()) ==
              true;

      _snapshot = HostServiceSnapshot(
        reachable: true,
        mode: mode,
        healthStatus: statusData['status']?.toString() ?? 'ok',
        connectedClients: connectedClients,
        relayRooms: (healthData['rooms'] as num?)?.toInt(),
        relayHosts: (healthData['hosts'] as num?)?.toInt(),
        relayClients: (healthData['clients'] as num?)?.toInt(),
        pairingToken: config['pairingToken']?.toString(),
        relayRoom: relayData['room']?.toString(),
        relayClientToken: relayData['clientToken']?.toString(),
        relayConnected: relayData['connected'] == true,
        publicHostUrl:
            publicHostData['url']?.toString() ??
            (publicHostUrl.isNotEmpty ? publicHostUrl : null),
        publicHostEnabled:
            publicHostData['enabled'] == true ||
            (publicHostEnabled && publicHostUrl.isNotEmpty),
        pairingInvite: inviteStillValid ? savedInvite : null,
        pairingInviteExpiresAt: inviteStillValid ? savedInviteExpiresAt : null,
        pendingPairings: _decodeNamedEntries(statusData['pendingPairings']),
        pairedDevices: _decodeNamedEntries(statusData['pairedDevices']),
        openCodeVersion: openCodeVersion,
        codexVersion: codexVersion,
        agentStatuses: agents,
        topology: _decodeTopology(
          statusData['topology'] ?? healthData['topology'],
        ),
        codexHookRuntimeReady:
            statusData['codexHookRuntimeReady'] == true ||
            config['codexHookRuntimeReady'] == true,
        lanAddresses: lanAddresses,
        lastChecked: DateTime.now(),
      );
      _serviceState = ServiceState.running;
      if (!_disposed) notifyListeners();
    } catch (error) {
      if (isCurrent()) {
        if (_serviceState == ServiceState.failed && !_snapshot.reachable) {
          return;
        }
        _setOffline(_process == null ? '等待服务启动' : '正在启动服务');
      }
    } finally {
      _refreshing = false;
    }
  }

  Future<void> refreshAgentStatuses() async {
    if (_disposed || _agentRefreshing || mode != HostRuntimeMode.host) return;
    _agentRefreshing = true;
    notifyListeners();
    try {
      await refresh();
      if (!_snapshot.reachable) {
        _addLog('主机服务离线，无法刷新 Agent 状态。');
        return;
      }
      final token = _snapshot.pairingToken;
      if (token == null || token.isEmpty) {
        _addLog('当前主机服务不支持远程刷新 Agent，请重启此控制台启动的服务。');
        return;
      }
      final response = await _httpClient
          .post(
            Uri.parse('$activeEndpoint/agents/refresh'),
            headers: <String, String>{'x-remoteaisync-token': token},
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != HttpStatus.ok) {
        throw StateError('主机返回 HTTP ${response.statusCode}');
      }
      await refresh();
      _addLog('Agent 状态已重新检测。');
    } catch (error) {
      _addLog('刷新 Agent 状态失败：$error');
    } finally {
      _agentRefreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Map<String, AgentRuntimeStatus> _decodeAgentStatuses(Object? value) {
    if (value is! List) return const {};
    return {
      for (final item in value.whereType<Map>())
        if (item['id']?.toString().isNotEmpty == true)
          item['id'].toString(): AgentRuntimeStatus.fromJson(item),
    };
  }

  TopologySnapshot _decodeTopology(Object? value) {
    return value is Map
        ? TopologySnapshot.fromJson(value)
        : TopologySnapshot.empty;
  }

  List<Map<String, String>> _decodeNamedEntries(Object? value) => [
    for (final item in value is List ? value.whereType<Map>() : const <Map>[])
      {
        'id': item['id']?.toString() ?? '',
        'name': item['name']?.toString() ?? '手机设备',
      },
  ];

  Future<void> createPairingInvite() async {
    final token = snapshot.pairingToken;
    if (token == null || token.isEmpty) {
      throw StateError('主机服务尚未开放本机配对管理。');
    }
    final response = await _httpClient.post(
      Uri.parse('$endpoint/pairing/invite'),
      headers: {'x-remoteaisync-token': token},
    );
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('生成手机配对邀请失败（HTTP ${response.statusCode}）。');
    }
    final data = (jsonDecode(response.body) as Map).cast<String, dynamic>();
    _snapshot = _snapshot.copyWith(
      pairingInvite: data['invite']?.toString(),
      pairingInviteExpiresAt: data['expiresAt']?.toString(),
    );
    notifyListeners();
  }

  Future<void> resolvePairing(String id, {required bool approve}) async {
    final token = snapshot.pairingToken;
    if (token == null) throw StateError('主机服务未连接。');
    final action = approve ? 'approve' : 'reject';
    final response = await _httpClient.post(
      Uri.parse('$endpoint/pairing/$action?id=${Uri.encodeQueryComponent(id)}'),
      headers: {'x-remoteaisync-token': token},
    );
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('处理配对请求失败（HTTP ${response.statusCode}）。');
    }
    await refresh();
  }

  Future<void> revokeDevice(String id) async {
    final token = snapshot.pairingToken;
    if (token == null) throw StateError('主机服务未连接。');
    final response = await _httpClient.delete(
      Uri.parse('$endpoint/pairing/device?id=${Uri.encodeQueryComponent(id)}'),
      headers: {'x-remoteaisync-token': token},
    );
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('撤销设备失败（HTTP ${response.statusCode}）。');
    }
    await refresh();
  }

  Future<List<String>> _discoverLanAddresses() async {
    try {
      final preferred = <String>[];
      final other = <String>[];
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        final name = interface.name.toLowerCase();
        final isPreferred =
            name.contains('wlan') ||
            name.contains('wi-fi') ||
            name.contains('wifi') ||
            name.contains('wireless') ||
            name.contains('ethernet') ||
            name.contains('以太网') ||
            name.contains('无线');
        for (final address in interface.addresses) {
          if (!_isPrivateIpv4(address)) continue;
          (isPreferred ? preferred : other).add(address.address);
        }
      }
      return {...preferred, ...other}.toList(growable: false);
    } on SocketException {
      return const [];
    }
  }

  bool _isPrivateIpv4(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4 || address.isLoopback) {
      return false;
    }
    final bytes = address.rawAddress;
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }

  Future<void> start() async {
    final lifecycle = _lifecycle;
    await _startupReady;
    await _workspaceAccessSettingsReady;
    await _betaAccessSettingsReady;
    if (!_isCurrent(lifecycle) || _busy) return;
    if (_process != null || snapshot.reachable) {
      await refresh();
      return;
    }
    _cancelRecovery();
    await _start(_lifecycle);
  }

  Future<void> _start(int lifecycle, {bool recovering = false}) async {
    _busy = true;
    _serviceState = ServiceState.starting;
    notifyListeners();
    try {
      final project = _runtimeProject;
      if (!await project.exists()) {
        throw StateError('保存的服务目录不可用：${project.path}');
      }
      final script = File(
        '${project.path}${Platform.pathSeparator}host${Platform.pathSeparator}'
        'bin${Platform.pathSeparator}remotaisync_host.dart',
      );
      final runtime = _findBundledRuntime(project);
      if (runtime == null && !script.existsSync()) {
        throw StateError('找不到服务端运行时。请安装发行包或从项目根目录启动开发版 GUI。');
      }
      _validateRuntimeConfig();
      if (mode == HostRuntimeMode.host &&
          workspaceAccessRestricted &&
          (workspaceAccessRoot.isEmpty ||
              !await Directory(workspaceAccessRoot).exists())) {
        throw StateError('文件访问根目录不可用，请重新选择。');
      }
      if (!_isCurrent(lifecycle)) return;
      if (mode == HostRuntimeMode.host &&
          relayUrl.isNotEmpty &&
          !hasRelayRegistrationFor(relayUrl)) {
        await _registerHostWithRelay(project);
      }
      if (!_isCurrent(lifecycle)) return;
      _runtimeSettings[mode.name] = _captureRole();
      if (startupLoaded) {
        try {
          await _persistStartup(autoStartMode);
        } catch (_) {
          _addLog('未能保存启动配置，本次服务继续启动。');
        }
      }
      if (!_isCurrent(lifecycle)) return;
      final arguments = <String>[
        if (runtime == null) ...['run', script.path],
        if (mode == HostRuntimeMode.relay) ...[
          '--mode',
          'relay',
          '--bind-address',
          '0.0.0.0',
          '--port',
          '$relayPort',
          '--relay-token',
          relayClientToken,
          '--relay-host-token',
          relayHostToken.isEmpty ? _createLocalSecret() : relayHostToken,
        ] else ...[
          '--project',
          project.path,
          '--port',
          '$port',
          '--persist-token',
          if (workspaceAccessRestricted) ...[
            '--workspace-access-root',
            workspaceAccessRoot,
          ],
          if (publicHostEnabled) ...[
            '--allow-public-host',
            '--public-host-url',
            publicHostUrl,
            if (publicAllowedOrigin.isNotEmpty) ...[
              '--allowed-origin',
              publicAllowedOrigin,
            ],
          ],
          if (relayUrl.isNotEmpty) ...[
            '--relay-url',
            relayUrl,
            '--relay-room',
            relayRoom,
            '--relay-host-token',
            relayHostToken,
          ],
        ],
      ];
      _addLog(
        '启动${mode == HostRuntimeMode.relay ? '中继服务器' : '电脑主机'}：${runtime?.path ?? script.path}',
      );
      final process = await Process.start(
        runtime?.path ?? 'dart',
        arguments,
        workingDirectory: project.path,
        environment: {
          'REMOTEAI_BETA_ENABLED': mode == HostRuntimeMode.host && betaEnabled
              ? 'true'
              : 'false',
          'REMOTEAI_BETA_ACCESS_KEY':
              mode == HostRuntimeMode.host && betaEnabled
              ? betaAccessToken
              : '',
        },
        runInShell: runtime == null,
      );
      if (!_isCurrent(lifecycle)) {
        process.kill();
        return;
      }
      unawaited(_stdoutSubscription?.cancel());
      unawaited(_stderrSubscription?.cancel());
      _process = process;
      _processStabilityTimer = Timer(const Duration(seconds: 15), () {
        if (_isCurrent(lifecycle) && identical(_process, process)) {
          _autoRestartAttempts = 0;
        }
      });
      _stdoutSubscription = process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(_addLog);
      _stderrSubscription = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => _addLog('错误：$line'));
      unawaited(_watchProcess(process, lifecycle));
    } catch (error) {
      if (_isCurrent(lifecycle)) {
        _serviceState = ServiceState.failed;
        _setOffline('启动失败，请查看下方日志');
        _addLog('启动失败：$error');
      }
    } finally {
      _busy = false;
      if (_isCurrent(lifecycle) && recovering && _process == null) {
        _scheduleAutoRestart(lifecycle);
      }
      if (!_disposed) notifyListeners();
    }
    if (_isCurrent(lifecycle)) await refresh();
  }

  Future<void> stop() async {
    if (_disposed || _serviceState == ServiceState.stopping) return;
    final process = _process;
    _cancelRecovery();
    if (process == null && !snapshot.reachable) {
      _serviceState = ServiceState.stopped;
      _setOffline('服务已停止');
      return;
    }
    if (mode == HostRuntimeMode.relay && process == null) {
      _addLog('中继由外部进程启动，请在该进程所在终端停止。');
      return;
    }
    final token = _snapshot.pairingToken;
    if (mode == HostRuntimeMode.host && (token == null || token.isEmpty)) {
      if (process == null) {
        _addLog('此服务未开放本机控制接口，无法通过 GUI 停止。');
        return;
      }
    }
    _busy = true;
    _serviceState = ServiceState.stopping;
    notifyListeners();
    _addLog('正在停止主机服务。');
    try {
      if (mode == HostRuntimeMode.relay) {
        process!.kill();
      } else {
        if (token == null || token.isEmpty) {
          process!.kill();
        } else {
          final response = await _httpClient
              .post(
                Uri.parse('$activeEndpoint/dev-shutdown'),
                headers: <String, String>{'x-remoteaisync-token': token},
              )
              .timeout(const Duration(seconds: 2));
          if (response.statusCode != HttpStatus.accepted) {
            _addLog('停止请求被拒绝（HTTP ${response.statusCode}）。');
            if (process != null) process.kill();
          }
        }
      }
      if (process != null) {
        try {
          await process.exitCode.timeout(const Duration(seconds: 2));
        } on TimeoutException {
          process.kill();
          await process.exitCode.timeout(const Duration(seconds: 2));
        }
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (process != null) {
        _serviceState = ServiceState.stopped;
        if (!_disposed) _setOffline('服务已停止');
      } else {
        await refresh();
        _serviceState = snapshot.reachable
            ? ServiceState.failed
            : ServiceState.stopped;
      }
    } catch (error) {
      _addLog('停止请求失败：$error');
      _serviceState = ServiceState.failed;
      if (process != null) process.kill();
    } finally {
      _busy = false;
      if (_serviceState == ServiceState.stopping) {
        _serviceState = ServiceState.stopped;
      }
      if (!_disposed) notifyListeners();
      unawaited(refresh());
    }
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  Future<void> configureAndStart({
    required HostRuntimeMode mode,
    required int relayPort,
    required String relayUrl,
    required String relayClientToken,
    required String relayRegistrationCode,
    String publicHostUrl = '',
    String publicAllowedOrigin = '',
    bool publicHostEnabled = false,
    bool workspaceAccessRestricted = false,
    String? workspaceAccessRoot,
    bool betaEnabled = false,
    String betaAccessToken = '',
  }) async {
    await _startupReady;
    await _workspaceAccessSettingsReady;
    await _betaAccessSettingsReady;
    if (_disposed) return;
    if (_busy) throw StateError('服务正在切换，请稍后再试。');
    if (mode == HostRuntimeMode.host &&
        betaEnabled &&
        betaAccessToken.trim().length < 32) {
      throw StateError('Beta 固定访问密钥至少需要 32 个字符。');
    }
    if (mode == HostRuntimeMode.host &&
        betaEnabled &&
        (!workspaceAccessRestricted ||
            workspaceAccessRoot == null ||
            workspaceAccessRoot.trim().isEmpty)) {
      throw StateError('启用公开 Beta 前，请先选择共享工作目录并启用文件访问范围。');
    }
    if (mode == HostRuntimeMode.host && betaEnabled) {
      final betaUri = Uri.tryParse(publicHostUrl.trim());
      final origin = Uri.tryParse(publicAllowedOrigin.trim());
      if (!publicHostEnabled ||
          betaUri == null ||
          betaUri.scheme != 'wss' ||
          betaUri.host.isEmpty ||
          (betaUri.path.isNotEmpty &&
              betaUri.path != '/' &&
              betaUri.path != '/ws') ||
          origin == null ||
          origin.scheme != 'https' ||
          origin.host.isEmpty) {
        throw StateError('公开 Beta 需要启用 WSS 主机地址，并配置 HTTPS 网页来源。');
      }
    }
    if (_process != null) {
      await stop();
      if (_disposed || _process != null) return;
    } else if (_snapshot.reachable) {
      throw StateError('当前服务由外部进程启动，请先在原窗口停止它。');
    }
    _cancelRecovery();
    final lifecycle = _lifecycle;
    this.mode = mode;
    this.relayPort = relayPort;
    this.relayUrl = relayUrl.trim();
    if (mode == HostRuntimeMode.relay) {
      this.relayClientToken = relayClientToken.trim();
    } else {
      _relayRegistrationCode = relayRegistrationCode.trim();
    }
    this.publicHostUrl = _normalizePublicHostUrl(publicHostUrl.trim());
    this.publicAllowedOrigin = publicAllowedOrigin.trim();
    this.publicHostEnabled = publicHostEnabled;
    this.workspaceAccessRestricted = workspaceAccessRestricted;
    if (workspaceAccessRoot != null && workspaceAccessRoot.trim().isNotEmpty) {
      await selectWorkspaceAccessRoot(workspaceAccessRoot.trim());
    } else {
      await _persistWorkspaceAccessSettings();
    }
    if (!_isCurrent(lifecycle)) return;
    if (mode == HostRuntimeMode.host) {
      this.betaEnabled = betaEnabled;
      this.betaAccessToken = betaAccessToken.trim();
      await _persistBetaAccessSettings();
    }
    if (_isCurrent(lifecycle)) await start();
  }

  void _validateRuntimeConfig() {
    if (mode == HostRuntimeMode.relay) {
      if (relayClientToken.length < 32) {
        throw StateError('中继服务器需要至少 32 位的中继管理密钥。');
      }
      return;
    }
    if (relayUrl.isNotEmpty) {
      final uri = Uri.tryParse(relayUrl);
      if (uri == null ||
          !{'ws', 'wss'}.contains(uri.scheme) ||
          uri.host.isEmpty) {
        throw StateError('中继地址必须是 ws:// 或 wss:// 地址。');
      }
      if (uri.scheme == 'ws' && !_isPrivateOrLoopbackHost(uri.host)) {
        throw StateError('公网中继必须使用 wss:// 加密连接。');
      }
      if (!hasRelayRegistrationFor(relayUrl) &&
          _relayRegistrationCode.length < 32) {
        throw StateError('请输入中继管理员签发的一次性主机注册码。');
      }
    }
    if (publicHostEnabled) {
      final publicUri = Uri.tryParse(publicHostUrl);
      if (publicUri == null ||
          publicUri.scheme != 'wss' ||
          publicUri.host.isEmpty ||
          (publicUri.path.isNotEmpty && publicUri.path != '/ws')) {
        throw StateError('公网主机地址必须是 wss://host.example.com/ws。');
      }
      if (publicAllowedOrigin.isNotEmpty) {
        final origin = Uri.tryParse(publicAllowedOrigin);
        if (origin == null ||
            !{'http', 'https'}.contains(origin.scheme) ||
            origin.host.isEmpty) {
          throw StateError('浏览器 Origin 必须是 http(s):// 地址。');
        }
      }
    }
    if (betaEnabled && betaAccessToken.trim().length < 32) {
      throw StateError('Beta 固定访问密钥至少需要 32 个字符。');
    }
    if (mode == HostRuntimeMode.host && betaEnabled) {
      final origin = Uri.tryParse(publicAllowedOrigin.trim());
      if (!publicHostEnabled ||
          !publicHostUrl.startsWith('wss://') ||
          origin == null ||
          origin.scheme != 'https' ||
          origin.host.isEmpty) {
        throw StateError('公开 Beta 需要启用 WSS 主机地址，并配置 HTTPS 网页来源。');
      }
      if (!workspaceAccessRestricted || workspaceAccessRoot.isEmpty) {
        throw StateError('启用公开 Beta 前，请先选择共享工作目录并启用文件访问范围。');
      }
    }
    if (mode == HostRuntimeMode.host &&
        betaEnabled &&
        (!workspaceAccessRestricted || workspaceAccessRoot.isEmpty)) {
      throw StateError('启用公开 Beta 前，请先选择共享工作目录并启用文件访问范围。');
    }
  }

  bool _isPrivateOrLoopbackHost(String host) {
    final normalized = host.toLowerCase();
    if (const {'localhost', '127.0.0.1', '::1'}.contains(normalized)) {
      return true;
    }
    final octets = normalized.split('.').map(int.tryParse).toList();
    if (octets.length != 4 || octets.any((part) => part == null)) return false;
    return octets[0] == 10 ||
        (octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31) ||
        (octets[0] == 192 && octets[1] == 168);
  }

  String _createLocalSecret() => base64Url
      .encode(List<int>.generate(32, (_) => Random.secure().nextInt(256)))
      .replaceAll('=', '');

  Future<Map<String, String>> issueRelayRegistrationCode() async {
    if (mode != HostRuntimeMode.relay) {
      throw StateError('请先切换到中继服务器模式。');
    }
    final response = await _httpClient
        .post(
          Uri.parse('http://127.0.0.1:$relayPort/admin/registration-code'),
          headers: {'x-remoteaisync-admin-token': relayClientToken},
        )
        .timeout(const Duration(seconds: 3));
    if (response.statusCode != HttpStatus.created) {
      throw StateError('创建主机注册码失败（HTTP ${response.statusCode}）。');
    }
    final decoded = (jsonDecode(response.body) as Map).cast<String, dynamic>();
    return {
      'id': decoded['id']?.toString() ?? '',
      'code': decoded['code']?.toString() ?? '',
      'expiresAt': decoded['expiresAt']?.toString() ?? '',
    };
  }

  Future<void> revokeRelayRegistrationCode(String id) async {
    final response = await _httpClient
        .delete(
          Uri.parse(
            'http://127.0.0.1:$relayPort/admin/registration-code?id=${Uri.encodeQueryComponent(id)}',
          ),
          headers: {'x-remoteaisync-admin-token': relayClientToken},
        )
        .timeout(const Duration(seconds: 3));
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('撤销主机注册码失败（HTTP ${response.statusCode}）。');
    }
  }

  Future<void> _registerHostWithRelay(Directory project) async {
    final code = _relayRegistrationCode;
    final relayUri = Uri.parse(relayUrl);
    final registrationUri = relayUri.replace(
      scheme: relayUri.scheme == 'wss' ? 'https' : 'http',
      path: '/register-host',
      query: null,
    );
    final response = await _httpClient
        .post(
          registrationUri,
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'registrationCode': code}),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != HttpStatus.created) {
      final detail = response.body.isEmpty ? '' : ': ${response.body}';
      throw StateError('主机向中继注册失败（HTTP ${response.statusCode}）$detail');
    }
    final data = (jsonDecode(response.body) as Map).cast<String, dynamic>();
    final room = data['room']?.toString() ?? '';
    final hostToken = data['hostToken']?.toString() ?? '';
    final clientToken = data['clientToken']?.toString() ?? '';
    if (room.isEmpty || hostToken.length < 32 || clientToken.length < 32) {
      throw StateError('中继返回的主机凭据不完整。');
    }
    _registeredRelayUrl = relayUrl;
    relayRoom = room;
    relayHostToken = hostToken;
    relayClientToken = clientToken;
    _relayRegistrationCode = '';
    _connectionDrafts[HostRuntimeMode.host.name]?.remove('registrationCode');
    final file = File(
      '${project.path}${Platform.pathSeparator}.remoteaisync'
      '${Platform.pathSeparator}relay-host-credentials.json',
    );
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'url': relayUrl,
        'room': relayRoom,
        'hostToken': relayHostToken,
        'clientToken': relayClientToken,
      }),
      flush: true,
    );
    _addLog('中继已分配专属房间与设备凭据。');
  }

  void _restoreRelayHostCredentials({bool restoreAddress = true}) {
    final projectPath = _runtimeProject.path;
    final file = File(
      '$projectPath${Platform.pathSeparator}.remoteaisync'
      '${Platform.pathSeparator}relay-host-credentials.json',
    );
    if (!file.existsSync()) return;
    try {
      final data = (jsonDecode(file.readAsStringSync()) as Map)
          .cast<String, dynamic>();
      _registeredRelayUrl = data['url']?.toString() ?? '';
      if (restoreAddress) relayUrl = _registeredRelayUrl;
      relayRoom = data['room']?.toString() ?? '';
      relayHostToken = data['hostToken']?.toString() ?? '';
      relayClientToken = data['clientToken']?.toString() ?? '';
    } catch (_) {
      // The user can register this host again if its local credential file is damaged.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRecovery();
    _timer?.cancel();
    unawaited(_stdoutSubscription?.cancel());
    unawaited(_stderrSubscription?.cancel());
    _httpClient.close();
    super.dispose();
  }

  bool _isCurrent(int lifecycle) => !_disposed && _lifecycle == lifecycle;

  void _cancelRecovery() {
    _lifecycle++;
    _autoRestartTimer?.cancel();
    _autoRestartTimer = null;
    _processStabilityTimer?.cancel();
    _processStabilityTimer = null;
    _autoRestartAttempts = 0;
  }

  Future<void> _watchProcess(Process process, int lifecycle) async {
    final exitCode = await process.exitCode;
    if (!identical(_process, process)) return;
    _process = null;
    _processStabilityTimer?.cancel();
    _processStabilityTimer = null;
    _addLog('服务进程已退出（代码 $exitCode）。');
    if (!_isCurrent(lifecycle)) return;
    _serviceState = ServiceState.failed;
    _setOffline('服务意外退出，请查看日志');
    _scheduleAutoRestart(lifecycle);
  }

  void _scheduleAutoRestart(int lifecycle) {
    if (!_isCurrent(lifecycle) || _autoRestartTimer != null) return;
    const maxAttempts = 8;
    if (_autoRestartAttempts >= maxAttempts) {
      _setOffline('连续恢复失败，已暂停自动重启');
      _addLog('服务连续恢复失败，已暂停自动重启，请检查错误日志。');
      return;
    }
    _autoRestartAttempts++;
    final delaySeconds = min(30, 2 * _autoRestartAttempts);
    _autoRestartTimer = Timer(Duration(seconds: delaySeconds), () async {
      _autoRestartTimer = null;
      if (!_isCurrent(lifecycle) || _busy || _process != null) return;
      if (snapshot.reachable) return;
      await _start(lifecycle, recovering: true);
    });
    _addLog('将在 $delaySeconds 秒后自动重启（$_autoRestartAttempts/$maxAttempts）。');
  }

  Directory? _findProjectDirectory() {
    final candidates = <Directory>[
      Directory.current,
      Directory(File(Platform.resolvedExecutable).parent.path),
      Directory('${Directory.current.path}${Platform.pathSeparator}..'),
    ];
    for (final candidate in candidates) {
      final root = candidate.absolute;
      final script = File(
        '${root.path}${Platform.pathSeparator}host${Platform.pathSeparator}'
        'bin${Platform.pathSeparator}remotaisync_host.dart',
      );
      if (script.existsSync()) return root;
    }
    return null;
  }

  File? _findBundledRuntime(Directory project) {
    if (!Platform.isWindows) return null;
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      File(
        '$executableDirectory${Platform.pathSeparator}runtime'
        '${Platform.pathSeparator}remotaisync_host.exe',
      ),
      File('$executableDirectory${Platform.pathSeparator}remotaisync_host.exe'),
      File(
        '${project.path}${Platform.pathSeparator}runtime'
        '${Platform.pathSeparator}remotaisync_host.exe',
      ),
    ];
    for (final candidate in candidates) {
      if (candidate.existsSync()) return candidate;
    }
    return null;
  }

  void _setOffline(String message) {
    if (_serviceState != ServiceState.starting &&
        _serviceState != ServiceState.stopping &&
        _serviceState != ServiceState.failed) {
      _serviceState = ServiceState.stopped;
    }
    _snapshot = HostServiceSnapshot(
      reachable: false,
      mode: mode,
      lastChecked: DateTime.now(),
      error: message,
    );
    notifyListeners();
  }

  void _addLog(String message) {
    if (_disposed) return;
    final stamp = DateTime.now().toLocal().toString().substring(11, 19);
    _logs.insert(0, '[$stamp] $message');
    if (_logs.length > 80) _logs.removeLast();
    notifyListeners();
  }
}

String _normalizePublicHostUrl(String value) {
  if (value.isEmpty) return '';
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'wss' || uri.host.isEmpty) return value;
  if (uri.path.isEmpty || uri.path == '/') {
    return uri.replace(path: '/ws').toString();
  }
  return value;
}
