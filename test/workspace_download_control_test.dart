import 'package:flutter_test/flutter_test.dart';
import 'package:remote_ai_sync/src/domain/models.dart';

void main() {
  test('download control pauses until resumed', () async {
    final control = WorkspaceDownloadControl()..pause();
    var continued = false;
    final waiting = control.waitUntilResumed().then((_) => continued = true);

    await Future<void>.delayed(Duration.zero);
    expect(control.isPaused, isTrue);
    expect(continued, isFalse);

    control.resume();
    await waiting;
    expect(continued, isTrue);
    expect(control.isPaused, isFalse);
  });

  test(
    'cancelling a paused download releases it with a distinct result',
    () async {
      final control = WorkspaceDownloadControl()..pause();
      control.cancel();

      expect(control.isCancelled, isTrue);
      await expectLater(
        control.waitUntilResumed(),
        throwsA(isA<WorkspaceDownloadCancelled>()),
      );
    },
  );
}
