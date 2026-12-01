import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ignore: avoid_relative_lib_imports
import '../host/lib/src/agent_executable_resolver.dart';

void main() {
  test(
    'resolves each supported agent from an explicit install directory',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'remoteaisync-agent-path-',
      );
      try {
        for (final executable in ['opencode', 'codex', 'claude']) {
          final fileName = Platform.isWindows ? '$executable.exe' : executable;
          final file = File(
            '${directory.path}${Platform.pathSeparator}$fileName',
          );
          await file.writeAsString('test');

          expect(
            await resolveAgentExecutable(
              executable,
              searchDirectories: [directory.path],
            ),
            file.path,
            reason: '$executable should be discoverable',
          );
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test('prefers a native executable over a Windows command shim', () async {
    if (!Platform.isWindows) return;
    final directory = await Directory.systemTemp.createTemp(
      'remoteaisync-agent-shims-',
    );
    try {
      final native = File(
        '${directory.path}${Platform.pathSeparator}codex.exe',
      );
      final shim = File('${directory.path}${Platform.pathSeparator}codex.cmd');
      await native.writeAsString('native');
      await shim.writeAsString('@echo off');

      expect(
        await resolveAgentExecutable(
          'codex',
          searchDirectories: [directory.path],
        ),
        native.path,
      );
      expect(agentExecutableRequiresWindowsShell(native.path), isFalse);
      expect(agentExecutableRequiresWindowsShell(shim.path), isTrue);
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
