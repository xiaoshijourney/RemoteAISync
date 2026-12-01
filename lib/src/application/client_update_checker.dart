import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/build_info.dart';

class ClientUpdateRelease {
  const ClientUpdateRelease({
    required this.version,
    required this.build,
    required this.notes,
    this.downloadUrl,
    this.sha256 = '',
    this.size = 0,
  });

  final String version;
  final int build;
  final String notes;
  final Uri? downloadUrl;
  final String sha256;
  final int size;
  String get label => '$version+$build';
}

class ClientUpdateChecker extends ChangeNotifier {
  ClientUpdateChecker({
    required this.product,
    required this.target,
    this.version = currentVersion,
    this.build = currentBuild,
    http.Client? client,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  static final instance = ClientUpdateChecker(
    product: 'client',
    target: kIsWeb
        ? 'web'
        : defaultTargetPlatform == TargetPlatform.android
        ? 'android'
        : '',
  );
  static const currentVersion = RasBuildInfo.version;
  static const currentBuild = RasBuildInfo.build;
  static final baseUri = Uri.https('ras.xiaoshijourney.com');
  static const interval = Duration(days: 1);
  final String product;
  final String target;
  final String version;
  final int build;
  final http.Client _client;
  final DateTime Function() _now;

  DateTime? _lastCheck;
  bool _checking = false;
  ClientUpdateRelease? _release;
  String? _error;
  String? _installedNotes;
  String? _dismissedRelease;
  Timer? _timer;
  bool _running = false;
  bool _disposed = false;

  bool get didCheck => _lastCheck != null;
  bool get checking => _checking;
  String? get error => _error;
  ClientUpdateRelease? get release => _release;
  String get installedNotes =>
      _installedNotes ??
      (version == currentVersion && build == currentBuild
          ? RasBuildInfo.releaseNotes
          : '');
  bool get hasUpdate =>
      _release != null &&
      isNewer(_release!.version, _release!.build, version, build);
  bool get visible => hasUpdate && _release!.label != _dismissedRelease;

  void start() {
    if (target.isEmpty || _running || _disposed) return;
    _running = true;
    unawaited(checkIfDue());
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> checkIfDue() async {
    final last = _lastCheck;
    if (last == null || _now().difference(last) >= interval) {
      await check();
    } else {
      _scheduleNext();
    }
  }

  void _scheduleNext() {
    if (!_running || _disposed || _lastCheck == null) return;
    _timer?.cancel();
    final elapsed = _now().difference(_lastCheck!);
    final delay = elapsed.isNegative ? interval : interval - elapsed;
    _timer = Timer(delay, () => unawaited(check()));
  }

  Future<void> check() async {
    if (_disposed || _checking || target.isEmpty) return;
    _checking = true;
    _lastCheck = _now();
    _error = null;
    notifyListeners();
    try {
      _release = await _fetch('latest');
      if (_disposed) return;
      final release = _release;
      if (release?.version == version && release?.build == build) {
        if (release!.notes.isNotEmpty) _installedNotes = release.notes;
      } else if (_installedNotes == null) {
        // Older update servers may not have the version lookup yet.
        try {
          final installed = await _fetch(
            'release',
            query: {'version': version, 'build': '$build'},
          );
          if (installed?.version == version &&
              installed?.build == build &&
              installed!.notes.isNotEmpty) {
            _installedNotes = installed.notes;
          }
        } catch (_) {}
      }
    } catch (_) {
      _error = '更新检查暂不可用';
    } finally {
      _checking = false;
      _scheduleNext();
      if (!_disposed) notifyListeners();
    }
  }

  Future<ClientUpdateRelease?> _fetch(
    String action, {
    Map<String, String>? query,
  }) async {
    final uri = baseUri.replace(
      path: '/api/v1/updates/$product/$target/$action',
      queryParameters: query,
    );
    final response = await _client.get(uri).timeout(const Duration(seconds: 5));
    if (response.statusCode == 204 ||
        (action == 'release' && response.statusCode == 404)) {
      return null;
    }
    if (response.statusCode != 200) {
      throw StateError('Update service returned ${response.statusCode}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final path = data['downloadUrl'];
    final url = path is String ? baseUri.resolve(path) : null;
    return ClientUpdateRelease(
      version: data['version'] as String,
      build: int.parse('${data['build']}'),
      notes: data['notes']?.toString().trim() ?? '',
      downloadUrl:
          url != null &&
              url.origin == baseUri.origin &&
              RegExp(r'^/api/v1/artifacts/[A-Za-z0-9_-]+$').hasMatch(url.path)
          ? url
          : null,
      sha256: data['sha256']?.toString() ?? '',
      size: int.tryParse('${data['size']}') ?? 0,
    );
  }

  void dismiss() {
    _dismissedRelease = _release?.label;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    _client.close();
    super.dispose();
  }

  static bool isNewer(
    String candidateVersion,
    int candidateBuild,
    String installedVersion,
    int installedBuild,
  ) {
    final versionOrder = _compareVersions(candidateVersion, installedVersion);
    return versionOrder > 0 ||
        (versionOrder == 0 && candidateBuild > installedBuild);
  }

  static int _compareVersions(String left, String right) {
    List<int> parse(String value) => value
        .split(RegExp(r'[+-]'))
        .first
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
    final a = parse(left);
    final b = parse(right);
    for (
      var index = 0;
      index < (a.length > b.length ? a.length : b.length);
      index++
    ) {
      final diff =
          (index < a.length ? a[index] : 0) - (index < b.length ? b[index] : 0);
      if (diff != 0) return diff;
    }
    return 0;
  }
}
