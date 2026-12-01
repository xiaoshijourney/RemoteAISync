import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_ai_sync/src/presentation/components/chat_components.dart';

void main() {
  testWidgets('scrolling to the top requests an older message page', (
    tester,
  ) async {
    var messages = List.generate(24, (index) => 'message-$index');
    var hasMore = true;
    var loadCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AgentMessageScroller(
              sessionKey: 'history-test',
              messageCount: messages.length,
              hasOlderMessages: hasMore,
              onLoadOlderMessages: () async {
                setState(() {
                  loadCount++;
                  messages = [
                    ...List.generate(8, (index) => 'older-$index'),
                    ...messages,
                  ];
                  hasMore = false;
                });
              },
              children: [
                for (final message in messages)
                  SizedBox(
                    key: ValueKey(message),
                    height: 88,
                    child: Text(message),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, 10000));
    await tester.pumpAndSettle();

    expect(loadCount, 1);
    expect(find.text('message-0'), findsOneWidget);
  });
}
