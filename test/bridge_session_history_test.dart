import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// ignore: avoid_relative_lib_imports
import '../host/lib/src/bridge.dart';
// ignore: avoid_relative_lib_imports
import '../host/lib/src/claude_code_api.dart';
// ignore: avoid_relative_lib_imports
import '../host/lib/src/relay_connector.dart';
// ignore: avoid_relative_lib_imports
import '../host/lib/src/relay_server.dart';
import 'support/pairing_helper.dart';

void main() {
  test(
    'large history pages through a real relay and uploads survive restart',
    () async {
      final root = await Directory.systemTemp.createTemp('ras-session-test-');
      final workspace = await Directory(
        p.join(root.path, 'workspace'),
      ).create();
      final uploads = await Directory(
        p.join(workspace.path, 'selected'),
      ).create();
      final transcripts = await Directory(
        p.join(root.path, 'transcripts'),
      ).create();
      const id = 'aced9a13-9647-434a-b942-21019f39aca5';
      const sessionId = 'claude:$id';
      const legacyId = 'abcDEF0123abcDEF0123abcd';
      final legacyPhoto = File(
        p.join(root.path, '.remoteaisync', 'inbox', legacyId, 'legacy.png'),
      );
      await legacyPhoto.parent.create(recursive: true);
      await legacyPhoto.writeAsBytes([3, 4, 5]);
      final transcript = File(p.join(transcripts.path, '$id.jsonl'));
      String entry(String text, {bool user = false}) => jsonEncode({
        'type': user ? 'user' : 'assistant',
        'cwd': workspace.path,
        'message': {'content': text},
      });
      await transcript.writeAsString(
        [
          entry('First message', user: true),
          for (var i = 0; i < 23; i++) entry('$i: ${'"\\' * 15000}'),
          entry(
            'Legacy photo\n附件文件（已保存到当前工作区）：\n- legacy.png：${legacyPhoto.path}',
            user: true,
          ),
          entry('Latest reply'),
          '',
        ].join('\n'),
      );

      const adminToken = 'test-test-test-test-test-test-test-test';
      var counter = 0;
      Future<void> withBridge(
        Future<void> Function(
          Future<Map> Function(String, Map) command,
          Stream<Map<String, dynamic>> events,
        )
        run, {
        bool throughRelay = false,
      }) async {
        final reserved = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final port = reserved.port;
        await reserved.close(force: true);
        final bridge = await AgentBridge.start(
          projectDirectory: root.path,
          workspaceAccessRoot: root.path,
          websocketPort: port,
          pairingToken: adminToken,
          allowLocalDevConfig: true,
          executable: 'ras-test-opencode-not-installed',
          codexExecutable: 'ras-test-codex-not-installed',
          claudeApi: ClaudeCodeApi(
            executable: 'unused',
            projectsDirectory: transcripts,
            version: 'test',
          ),
        );
        final http = HttpClient();
        RelayServer? relay;
        RelayConnector? connector;
        Future<void>? relayLoop;
        WebSocket? socket;
        StreamSubscription<dynamic>? keepAlive;
        try {
          const room = 'room_session_history';
          const clientToken = 'history-relay-client-token-123456789';
          const hostToken = 'history-relay-host-token-987654321';
          final relayServer = throughRelay
              ? await RelayServer.bind(
                  port: 0,
                  clientToken: clientToken,
                  hostToken: hostToken,
                )
              : null;
          relay = relayServer;
          final uri = relayServer == null
              ? Uri.parse('ws://127.0.0.1:${bridge.websocketPort}/ws')
              : Uri.parse('ws://127.0.0.1:${relayServer.port}/relay');
          if (relayServer != null) {
            connector = RelayConnector(
              bridge: bridge,
              relayUri: uri,
              roomId: room,
              hostToken: hostToken,
            );
            relayLoop = connector.start();
            final until = DateTime.now().add(const Duration(seconds: 5));
            while (!bridge.relayConnected && DateTime.now().isBefore(until)) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
            expect(bridge.relayConnected, isTrue);
          }
          final clientSocket = await WebSocket.connect(uri.toString());
          socket = clientSocket;
          final wire = clientSocket
              .map(
                (raw) =>
                    (jsonDecode(raw as String) as Map).cast<String, dynamic>(),
              )
              .asBroadcastStream();
          keepAlive = wire.listen((_) {});
          if (relayServer != null) {
            final ready = wire.firstWhere(
              (frame) => frame['kind'] == 'relay.ready',
            );
            clientSocket.add(
              jsonEncode({
                'kind': 'relay.hello',
                'role': 'client',
                'room': room,
                'token': relayServer.clientTokenForRoom(room),
              }),
            );
            await ready.timeout(const Duration(seconds: 5));
          }
          final events = relayServer == null
              ? wire
              : wire
                    .where((frame) => frame['kind'] == 'relay.data')
                    .map(
                      (frame) => (jsonDecode(frame['data'] as String) as Map)
                          .cast<String, dynamic>(),
                    );
          void send(String frame) => clientSocket.add(
            relayServer == null
                ? frame
                : jsonEncode({'kind': 'relay.data', 'data': frame}),
          );
          Future<Map> command(String kind, Map payload) async {
            final id = 'test-${counter++}';
            final response = events.firstWhere(
              (event) => (event['payload'] as Map?)?['commandId'] == id,
            );
            send(
              jsonEncode({
                'schemaVersion': 1,
                'commandId': id,
                'kind': kind,
                'payload': payload,
              }),
            );
            final result =
                (await response.timeout(const Duration(seconds: 5)))['payload']
                    as Map;
            expect(result['ok'], isTrue, reason: result.toString());
            return result;
          }

          await pairTestDevice(
            http: http,
            port: bridge.websocketPort,
            adminToken: adminToken,
            socket: clientSocket,
            events: events,
            sendFrame: send,
          );
          await command('workspace.select', {
            'path': workspace.path,
            'sessionScope': 'current',
          });
          await run(command, events);
        } finally {
          await socket?.close();
          await keepAlive?.cancel();
          await connector?.close();
          await relay?.close();
          await relayLoop;
          http.close(force: true);
          await bridge.close();
        }
      }

      String? attachmentId;
      const bytes = [0, 12, 200, 2];
      try {
        await withBridge((command, events) async {
          final snapshot = events.firstWhere(
            (e) => e['kind'] == 'session.snapshot',
          );
          await command('session.select', {'sessionId': sessionId});
          final data = (await snapshot)['payload'] as Map;
          final messages = [...data['messages'] as List];
          var cursor = data['historyCursor'];
          expect(cursor, isNotNull);
          for (var i = 0; cursor != null && i < 12; i++) {
            final page = await command('session.history.load', {
              'sessionId': sessionId,
              'cursor': cursor,
            });
            messages.insertAll(0, page['messages'] as List);
            cursor = page['historyCursor'];
          }
          expect(cursor, isNull);
          expect(messages, hasLength(26));
          expect(messages.first['text'], 'First message');
          expect(messages.last['text'], 'Latest reply');
          final oldPhotoRow = messages.singleWhere(
            (row) => row['text'] == 'Legacy photo',
          );
          expect((oldPhotoRow['attachments'] as List).single['id'], legacyId);
          final legacyDownload = await command('attachment.download', {
            'sessionId': sessionId,
            'attachmentId': legacyId,
            'offset': 0,
            'length': 1024,
          });
          expect(base64Decode(legacyDownload['data'] as String), [3, 4, 5]);
          await command('workspace.select', {
            'path': uploads.path,
            'sessionScope': 'all',
          });
          await command('session.select', {'sessionId': sessionId});
          final upload = await command('attachment.begin', {
            'sessionId': sessionId,
            'name': 'photo.png',
            'sizeBytes': bytes.length,
          });
          await command('attachment.chunk', {
            'uploadId': upload['uploadId'],
            'offset': 0,
            'data': base64Encode(bytes),
          });
          final finished = await command('attachment.finish', {
            'uploadId': upload['uploadId'],
          });
          attachmentId = finished['attachmentId'] as String;
          final file = File(
            p.join(
              uploads.path,
              '.remoteaisync',
              'inbox',
              attachmentId!,
              'photo.png',
            ),
          );
          expect(await file.readAsBytes(), bytes);
          await transcript.writeAsString(
            '${entry('Picture\n\n附件文件（已保存到当前工作区）：\n- photo.png：${file.path}', user: true)}\n',
            mode: FileMode.append,
          );
        }, throughRelay: true);
        await withBridge((command, events) async {
          final snapshot = events.firstWhere(
            (e) => e['kind'] == 'session.snapshot',
          );
          await command('session.select', {'sessionId': sessionId});
          final data = (await snapshot)['payload'] as Map;
          final message = (data['messages'] as List).last as Map;
          expect(message['text'], 'Picture');
          expect((message['attachments'] as List).single['id'], attachmentId);
          final downloaded = await command('attachment.download', {
            'sessionId': sessionId,
            'attachmentId': attachmentId,
            'offset': 0,
            'length': 1024,
          });
          expect(base64Decode(downloaded['data'] as String), bytes);
        });
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
}
