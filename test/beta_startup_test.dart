import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_ai_sync/main.dart';
import 'package:remote_ai_sync/src/application/beta_build_config.dart';
import 'package:remote_ai_sync/src/application/demo_controller.dart';
import 'package:remote_ai_sync/src/presentation/screens/connection_screen.dart';
import 'package:remote_ai_sync/src/presentation/screens/session_screen.dart';

void main() {
  testWidgets(
    'a beta client opens sessions and connects without a click',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues({
        'remoteaisync.beta.clientInstallationId': 'beta-startup-test',
      });
      final controller = _RecordingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(RemoteAISyncApp(controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(SessionScreen), findsOneWidget);
      expect(find.byType(ConnectionScreen), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byTooltip('收起 Agent 和会话工具'), findsOneWidget);
      expect(controller.calls, [
        (
          directUrl: betaHostUrl,
          accessToken: betaAccessKey,
          profileId: 'beta-experience-host',
        ),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    skip: !isBetaClient || !isBetaClientConfigured,
  );
}

class _RecordingController extends DemoController {
  _RecordingController() : super(demo: false);

  final calls =
      <({String? directUrl, String? accessToken, String? profileId})>[];

  @override
  Future<void> connect({
    required String address,
    required String pairingToken,
    int port = 8910,
    String? directUrl,
    String? relayUrl,
    String? relayRoom,
    String? relayToken,
    List<String> lanAddresses = const [],
    bool forceRelay = false,
    String? profileId,
    String? betaAccessToken,
  }) async {
    calls.add((
      directUrl: directUrl,
      accessToken: betaAccessToken,
      profileId: profileId,
    ));
  }
}
