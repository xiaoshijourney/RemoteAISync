import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_ai_sync/src/application/client_update_checker.dart';

void main() {
  test('checks immediately and again when returning after a day', () async {
    var now = DateTime.utc(2026, 11, 30);
    var latestChecks = 0;
    final checker = ClientUpdateChecker(
      product: 'client',
      target: 'android',
      version: '1.0.0',
      build: 1,
      now: () => now,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/latest')) {
          latestChecks++;
          return http.Response(
            '{"version":"1.1.0","build":$latestChecks,"notes":"new notes"}',
            200,
          );
        }
        expect(request.url.queryParameters, {'version': '1.0.0', 'build': '1'});
        return http.Response(
          '{"version":"1.0.0","build":1,"notes":"installed notes"}',
          200,
        );
      }),
    );
    addTearDown(checker.dispose);
    await checker.checkIfDue();
    expect(checker.installedNotes, 'installed notes');
    expect(checker.release?.notes, 'new notes');
    checker.dismiss();
    await checker.checkIfDue();
    expect(latestChecks, 1);
    expect(checker.visible, isFalse);
    now = now.add(const Duration(days: 1));
    await checker.checkIfDue();
    expect(latestChecks, 2);
    expect(checker.visible, isTrue);
    expect(checker.installedNotes, 'installed notes');
  });

  group('ClientUpdateChecker.isNewer', () {
    test('compares semantic version components', () {
      expect(ClientUpdateChecker.isNewer('1.2.0', 1, '1.1.9', 9), isTrue);
      expect(ClientUpdateChecker.isNewer('1.2.0', 1, '1.2', 99), isFalse);
    });

    test('uses build number when versions match', () {
      expect(ClientUpdateChecker.isNewer('1.2.0', 3, '1.2.0', 2), isTrue);
      expect(ClientUpdateChecker.isNewer('1.2.0', 2, '1.2.0', 2), isFalse);
    });
  });
}
