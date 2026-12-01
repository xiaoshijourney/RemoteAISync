import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

class AgentExecutableNotFoundException implements Exception {
  const AgentExecutableNotFoundException(this.executable);

  final String executable;

  @override
  String toString() => '未找到可执行文件：$executable';
}

Future<List<String>>? _cachedSearchDirectories;

/// Refreshes the executable search paths after the user installs an agent or
/// changes PATH while RemoteAISync is still running.
void refreshAgentExecutableSearchPaths() {
  _cachedSearchDirectories = null;
}

Future<String?> resolveAgentExecutable(
  String executable, {
  Iterable<String>? searchDirectories,
}) async {
  final requested = File(executable);
  if (_isPathLike(executable)) {
    return await requested.exists()
        ? p.normalize(p.absolute(executable))
        : null;
  }

  final directories =
      searchDirectories ??
      await (_cachedSearchDirectories ??= _readSearchDirectories());
  for (final directory in directories) {
    for (final candidateName in _candidateNames(executable)) {
      final candidate = File(p.join(directory, candidateName));
      if (await candidate.exists()) {
        return p.normalize(p.absolute(candidate.path));
      }
    }
  }

  for (final candidate in await _knownInstallLocations(executable)) {
    if (await File(candidate).exists()) {
      return p.normalize(p.absolute(candidate));
    }
  }
  return null;
}

bool _isPathLike(String value) =>
    p.isAbsolute(value) || value.contains('/') || value.contains(r'\');

bool agentExecutableRequiresWindowsShell(String executable) =>
    Platform.isWindows &&
    const {'.cmd', '.bat'}.contains(p.extension(executable).toLowerCase());

Future<List<String>> _readSearchDirectories() async {
  final directories = <String>[];
  final path = Platform.environment['PATH'] ?? '';
  for (final directory in path.split(Platform.isWindows ? ';' : ':')) {
    final trimmed = directory.trim();
    if (trimmed.isNotEmpty) directories.add(trimmed);
  }

  if (Platform.isWindows) {
    directories.addAll(await _windowsRegistryPathDirectories());
  }

  return directories.toSet().toList(growable: false);
}

Future<List<String>> _windowsRegistryPathDirectories() async {
  const powershell =
      r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';
  try {
    final result = await Process.run(powershell, const [
      '-NoLogo',
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r"$paths = @([Environment]::GetEnvironmentVariable('Path', 'Machine'), "
          r"[Environment]::GetEnvironmentVariable('Path', 'User')) | "
          r"Where-Object { $_ }; "
          r"[Console]::Out.Write([Environment]::ExpandEnvironmentVariables("
          r"($paths -join ';'))) ",
    ]).timeout(const Duration(seconds: 3));
    if (result.exitCode != 0) return const [];
    return result.stdout
        .toString()
        .split(';')
        .map((directory) => directory.trim().replaceAll('"', ''))
        .where((directory) => directory.isNotEmpty)
        .toList(growable: false);
  } on ProcessException {
    return const [];
  } on TimeoutException {
    return const [];
  }
}

Iterable<String> _candidateNames(String executable) sync* {
  final lower = executable.toLowerCase();
  if (p.extension(executable).isNotEmpty) {
    yield executable;
    return;
  }
  if (Platform.isWindows) {
    if (!lower.endsWith('.exe')) yield '$executable.exe';
    if (!lower.endsWith('.cmd')) yield '$executable.cmd';
    if (!lower.endsWith('.bat')) yield '$executable.bat';
  }
  yield executable;
}

Future<List<String>> _knownInstallLocations(String executable) async {
  final candidates = <String>[];
  final normalized = p.basenameWithoutExtension(executable).toLowerCase();
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    candidates.addAll(
      _filesInDirectory(p.join(home, '.local', 'bin'), executable),
    );
  }

  final localAppData =
      Platform.environment['LOCALAPPDATA'] ??
      (home == null ? null : p.join(home, 'AppData', 'Local'));
  if (!Platform.isWindows) return candidates;

  final appData = Platform.environment['APPDATA'];
  final commonDirectories = <String?>[
    if (appData != null) p.join(appData, 'npm'),
    if (localAppData != null) p.join(localAppData, 'pnpm'),
    if (localAppData != null)
      p.join(localAppData, 'Microsoft', 'WinGet', 'Links'),
    if (home != null) p.join(home, '.bun', 'bin'),
    if (home != null) p.join(home, 'scoop', 'shims'),
  ];
  for (final directory in commonDirectories.whereType<String>()) {
    candidates.addAll(_filesInDirectory(directory, executable));
  }

  if (localAppData == null || localAppData.isEmpty) return candidates;

  final localPrograms = p.join(localAppData, 'Programs');
  final programFiles = Platform.environment['ProgramFiles'];
  final programFilesX86 = Platform.environment['ProgramFiles(x86)'];
  final aliases = switch (normalized) {
    'codex' => const ['codex'],
    'claude' => const ['claude', 'claude-code'],
    'opencode' => const ['opencode', 'open-code'],
    _ => [normalized],
  };
  for (final alias in aliases) {
    for (final directory in [
      p.join(home ?? '', 'scoop', 'apps', alias, 'current'),
      p.join(home ?? '', 'scoop', 'apps', alias, 'current', 'bin'),
      p.join(localPrograms, _titleCase(alias)),
      p.join(localPrograms, _titleCase(alias), 'bin'),
      if (programFiles != null) p.join(programFiles, _titleCase(alias)),
      if (programFiles != null) p.join(programFiles, _titleCase(alias), 'bin'),
      if (programFilesX86 != null) p.join(programFilesX86, _titleCase(alias)),
    ]) {
      candidates.addAll(_filesInDirectory(directory, executable));
    }
  }

  if (normalized == 'codex') {
    candidates.addAll(
      _filesInDirectory(
        p.join(localPrograms, 'OpenAI', 'Codex', 'bin'),
        executable,
      ),
    );
    candidates.addAll(
      _filesInDirectory(
        p.join(localPrograms, 'OpenAI Codex', 'bin'),
        executable,
      ),
    );
    candidates.addAll(
      _filesInDirectory(
        p.join(localAppData, 'OpenAI', 'Codex', 'bin'),
        executable,
      ),
    );
  }

  if (normalized != 'codex') return candidates;
  final versionedBin = Directory(
    p.join(localAppData, 'OpenAI', 'Codex', 'bin'),
  );
  try {
    if (!await versionedBin.exists()) return candidates;
    final children = await versionedBin
        .list(followLinks: false)
        .where((entity) => entity is Directory)
        .toList();
    children.sort((a, b) => b.path.compareTo(a.path));
    for (final child in children) {
      candidates.addAll(_filesInDirectory(child.path, executable));
    }
  } on FileSystemException {
    return candidates;
  }
  return candidates;
}

Iterable<String> _filesInDirectory(String directory, String executable) sync* {
  for (final candidateName in _candidateNames(executable)) {
    yield p.join(directory, candidateName);
  }
}

String _titleCase(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
