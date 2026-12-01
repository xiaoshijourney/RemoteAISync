import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'demo_controller.dart';
import 'beta_build_config.dart';

class SavedConnectionProfile {
  const SavedConnectionProfile({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.lanAddresses,
    required this.directUrl,
    required this.relayUrl,
    required this.relayRoom,
    required this.relayToken,
    required this.forceRelay,
    required this.hasDeviceIdentity,
    required this.lastUsedAt,
  });

  static const _storage = FlutterSecureStorage();
  static String get _namespace => isBetaClient ? 'beta.' : '';
  static String get _profilesKey => 'remoteaisync.${_namespace}profiles.v1';
  static String get _activeProfileKey =>
      'remoteaisync.${_namespace}profiles.active';
  static String get _legacyMigratedKey =>
      'remoteaisync.${_namespace}profiles.legacyMigrated';
  static Future<void>? _migration;

  final String id;
  final String name;
  final String host;
  final int port;
  final List<String> lanAddresses;
  final String? directUrl;
  final String? relayUrl;
  final String? relayRoom;
  final String? relayToken;
  final bool forceRelay;
  final bool hasDeviceIdentity;
  final DateTime? lastUsedAt;

  static Future<List<SavedConnectionProfile>> loadAll() async {
    await (_migration ??= _migrateLegacyProfile()).whenComplete(
      () => _migration = null,
    );
    final raw = await _storage.read(key: _profilesKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final profiles = <SavedConnectionProfile>[];
    for (final entry in decoded.whereType<Map>()) {
      final map = Map<String, dynamic>.from(entry);
      final id = map['id']?.toString();
      final host = map['host']?.toString();
      final port = int.tryParse(map['port']?.toString() ?? '');
      if (id == null ||
          id.isEmpty ||
          host == null ||
          port == null ||
          port < 1 ||
          port > 65535 ||
          (host.isEmpty &&
              _nonEmpty(map['directUrl']) == null &&
              _nonEmpty(map['relayUrl']) == null)) {
        continue;
      }
      final lastUsedAt = DateTime.tryParse(map['lastUsedAt']?.toString() ?? '');
      final identity = await Future.wait([
        _storage.read(key: _deviceIdKey(id)),
        _storage.read(key: _deviceTokenKey(id)),
      ]);
      profiles.add(
        SavedConnectionProfile(
          id: id,
          name: map['name']?.toString().trim().isNotEmpty == true
              ? map['name'].toString()
              : host,
          host: host,
          port: port,
          lanAddresses: (map['lanAddresses'] as List? ?? const [])
              .map((value) => value.toString())
              .toList(growable: false),
          directUrl: _nonEmpty(map['directUrl']),
          relayUrl: _nonEmpty(map['relayUrl']),
          relayRoom: _nonEmpty(map['relayRoom']),
          relayToken: await _storage.read(key: _relayTokenKey(id)),
          forceRelay: map['forceRelay'] == true,
          hasDeviceIdentity:
              identity[0]?.isNotEmpty == true &&
              identity[1]?.isNotEmpty == true,
          lastUsedAt: lastUsedAt,
        ),
      );
    }
    profiles.sort((a, b) {
      final aTime = a.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return profiles;
  }

  static Future<SavedConnectionProfile?> restore(
    DemoController controller,
  ) async {
    try {
      final profiles = await loadAll();
      if (profiles.isEmpty) return null;
      final activeId = await _storage.read(key: _activeProfileKey);
      final profile =
          profiles.where((item) => item.id == activeId).firstOrNull ??
          profiles.first;
      if (profile.hasDeviceIdentity && !controller.isLive) {
        unawaited(connectTo(controller, profile));
      }
      return profile;
    } catch (_) {
      return null;
    }
  }

  static Future<SavedConnectionProfile> save({
    String? id,
    String? name,
    required String host,
    required int port,
    required List<String> lanAddresses,
    String? directUrl,
    String? relayUrl,
    String? relayRoom,
    String? relayToken,
    required bool forceRelay,
  }) async {
    final profiles = await loadAll();
    final selectedId =
        id ??
        _matchingProfile(profiles, host, port, directUrl, relayRoom)?.id ??
        _newId();
    final now = DateTime.now();
    final profile = SavedConnectionProfile(
      id: selectedId,
      name: (name ?? '').trim().isNotEmpty
          ? name!.trim()
          : _defaultName(host, directUrl ?? relayUrl),
      host: host.trim(),
      port: port,
      lanAddresses: List.unmodifiable(lanAddresses),
      directUrl: _nonEmpty(directUrl),
      relayUrl: _nonEmpty(relayUrl),
      relayRoom: _nonEmpty(relayRoom),
      relayToken: _nonEmpty(relayToken),
      forceRelay: forceRelay,
      hasDeviceIdentity: true,
      lastUsedAt: now,
    );
    final next = [profile, ...profiles.where((item) => item.id != selectedId)];
    await _writeProfiles(next);
    if (profile.relayToken == null) {
      await _storage.delete(key: _relayTokenKey(selectedId));
    } else {
      await _storage.write(
        key: _relayTokenKey(selectedId),
        value: profile.relayToken,
      );
    }
    await _storage.write(key: _activeProfileKey, value: selectedId);
    return profile;
  }

  static Future<String> resolveId({
    String? preferredId,
    required String host,
    required int port,
    String? directUrl,
    String? relayRoom,
  }) async {
    if (preferredId != null && preferredId.isNotEmpty) return preferredId;
    final profiles = await loadAll();
    return _matchingProfile(profiles, host, port, directUrl, relayRoom)?.id ??
        _newId();
  }

  static Future<void> connectTo(
    DemoController controller,
    SavedConnectionProfile profile,
  ) async {
    await controller.disconnect();
    await controller.connect(
      address: profile.host,
      port: profile.port,
      pairingToken: '',
      directUrl: profile.directUrl,
      relayUrl: profile.relayUrl,
      relayRoom: profile.relayRoom,
      relayToken: profile.relayToken,
      lanAddresses: profile.lanAddresses,
      forceRelay: profile.forceRelay,
      profileId: profile.id,
      betaAccessToken: isBetaClient ? betaAccessKey : null,
    );
    await _storage.write(key: _activeProfileKey, value: profile.id);
    await _touch(profile.id);
  }

  static Future<void> rename(String id, String name) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('主机名称不能为空。');
    final profiles = await loadAll();
    final updated = profiles.map((profile) {
      if (profile.id != id) return profile;
      return SavedConnectionProfile(
        id: profile.id,
        name: cleanName,
        host: profile.host,
        port: profile.port,
        lanAddresses: profile.lanAddresses,
        directUrl: profile.directUrl,
        relayUrl: profile.relayUrl,
        relayRoom: profile.relayRoom,
        relayToken: profile.relayToken,
        forceRelay: profile.forceRelay,
        hasDeviceIdentity: profile.hasDeviceIdentity,
        lastUsedAt: profile.lastUsedAt,
      );
    }).toList();
    await _writeProfiles(updated);
  }

  static Future<void> remove(String id) async {
    final profiles = await loadAll();
    await _writeProfiles(
      profiles.where((profile) => profile.id != id).toList(),
    );
    for (final key in [
      _deviceIdKey(id),
      _deviceTokenKey(id),
      _relayTokenKey(id),
    ]) {
      await _storage.delete(key: key);
    }
    if (await _storage.read(key: _activeProfileKey) == id) {
      final remaining = profiles.where((profile) => profile.id != id).toList();
      if (remaining.isEmpty) {
        await _storage.delete(key: _activeProfileKey);
      } else {
        await _storage.write(key: _activeProfileKey, value: remaining.first.id);
      }
    }
  }

  static String deviceIdKey(String profileId) => _deviceIdKey(profileId);
  static String deviceTokenKey(String profileId) => _deviceTokenKey(profileId);

  static String _deviceIdKey(String id) =>
      'remoteaisync.${_namespace}profile.$id.deviceId';
  static String _deviceTokenKey(String id) =>
      'remoteaisync.${_namespace}profile.$id.deviceToken';
  static String _relayTokenKey(String id) =>
      'remoteaisync.${_namespace}profile.$id.relayToken';

  static Future<void> _touch(String id) async {
    final profiles = await loadAll();
    final current = profiles.where((profile) => profile.id == id).firstOrNull;
    if (current == null) return;
    await save(
      id: id,
      name: current.name,
      host: current.host,
      port: current.port,
      lanAddresses: current.lanAddresses,
      directUrl: current.directUrl,
      relayUrl: current.relayUrl,
      relayRoom: current.relayRoom,
      relayToken: current.relayToken,
      forceRelay: current.forceRelay,
    );
  }

  static Future<void> _migrateLegacyProfile() async {
    if (await _storage.read(key: _legacyMigratedKey) == 'true') return;
    if (_namespace == 'beta.') {
      await _storage.write(key: _legacyMigratedKey, value: 'true');
      return;
    }
    final values = await Future.wait([
      _storage.read(key: _profilesKey),
      _storage.read(key: 'remoteaisync.route.host'),
      _storage.read(key: 'remoteaisync.route.port'),
      _storage.read(key: 'remoteaisync.route.lan'),
      _storage.read(key: 'remoteaisync.route.directUrl'),
      _storage.read(key: 'remoteaisync.route.relayUrl'),
      _storage.read(key: 'remoteaisync.route.relayRoom'),
      _storage.read(key: 'remoteaisync.route.relayToken'),
      _storage.read(key: 'remoteaisync.route.forceRelay'),
      _storage.read(key: 'remoteaisync.deviceId'),
      _storage.read(key: 'remoteaisync.deviceToken'),
    ]);
    if (values[0] == null || values[0]!.isEmpty) {
      final host = values[1];
      final port = int.tryParse(values[2] ?? '');
      if (host != null && port != null && port > 0 && port <= 65535) {
        List<String> lan = const [];
        try {
          final decoded = jsonDecode(values[3] ?? '[]');
          if (decoded is List) lan = decoded.map((e) => e.toString()).toList();
        } catch (_) {}
        final id = _newId();
        if (values[9] != null) {
          await _storage.write(key: _deviceIdKey(id), value: values[9]);
        }
        if (values[10] != null) {
          await _storage.write(key: _deviceTokenKey(id), value: values[10]);
        }
        if (_nonEmpty(values[7]) case final relayToken?) {
          await _storage.write(key: _relayTokenKey(id), value: relayToken);
        }
        await _writeProfiles([
          SavedConnectionProfile(
            id: id,
            name: _defaultName(host, values[4]),
            host: host,
            port: port,
            lanAddresses: lan,
            directUrl: _nonEmpty(values[4]),
            relayUrl: _nonEmpty(values[5]),
            relayRoom: _nonEmpty(values[6]),
            relayToken: _nonEmpty(values[7]),
            forceRelay: values[8] == 'true',
            hasDeviceIdentity:
                values[9]?.isNotEmpty == true && values[10]?.isNotEmpty == true,
            lastUsedAt: DateTime.now(),
          ),
        ]);
        await _storage.write(key: _activeProfileKey, value: id);
      }
    }
    await _storage.write(key: _legacyMigratedKey, value: 'true');
  }

  static Future<void> _writeProfiles(
    List<SavedConnectionProfile> profiles,
  ) async {
    await _storage.write(
      key: _profilesKey,
      value: jsonEncode(
        profiles
            .map(
              (profile) => {
                'id': profile.id,
                'name': profile.name,
                'host': profile.host,
                'port': profile.port,
                'lanAddresses': profile.lanAddresses,
                'directUrl': profile.directUrl,
                'relayUrl': profile.relayUrl,
                'relayRoom': profile.relayRoom,
                'forceRelay': profile.forceRelay,
                'lastUsedAt': profile.lastUsedAt?.toIso8601String(),
              },
            )
            .toList(),
      ),
    );
  }

  static SavedConnectionProfile? _matchingProfile(
    List<SavedConnectionProfile> profiles,
    String host,
    int port,
    String? directUrl,
    String? relayRoom,
  ) {
    return profiles.where((profile) {
      if (relayRoom?.trim().isNotEmpty == true &&
          profile.relayRoom == relayRoom) {
        return true;
      }
      if (directUrl?.trim().isNotEmpty == true &&
          profile.directUrl == directUrl) {
        return true;
      }
      return host.trim().isNotEmpty &&
          profile.host == host.trim() &&
          profile.port == port;
    }).firstOrNull;
  }

  static String _defaultName(String host, String? directUrl) {
    final uri = Uri.tryParse(directUrl ?? '');
    if (uri?.host.isNotEmpty == true) return uri!.host;
    return host.trim().isEmpty ? 'RemoteAISync 主机' : host.trim();
  }

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static String _newId() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(18, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }
}
