import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nest/main.dart' show NestApp;
import 'package:nest/store.dart';

void main() {
  const url = String.fromEnvironment('NEST_MCP_URL');
  testWidgets('ChatGPT and Claude setup, clipboard and manual fallback', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final store = NestStore()..explore();
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    try {
      await tester.pumpWidget(NestApp(store: store));
      await tap('Family');
      await tap('Assistant prompts');
      if (url.isEmpty) {
        expect(find.text('Copy prompt'), findsOneWidget);
        await tap('Connect via MCP');
        expect(find.text('No MCP server configured'), findsOneWidget);
        expect(find.text('Copy server URL'), findsNothing);
        expect(find.text('Copy setup and prompt'), findsNothing);
        expect(find.textContaining('Add custom MCP server'), findsOneWidget);
        await tap('Claude');
        expect(find.textContaining('Add custom connector'), findsOneWidget);
      } else {
        await tap('Copy server URL');
        expect(copied, url);
        for (final provider in ['ChatGPT', 'Claude']) {
          await tap(provider);
          await tap('Check calendar');
          await tap('Copy setup and prompt');
          expect(copied, contains(url));
          expect(
            copied,
            contains(
              provider == 'ChatGPT'
                  ? 'Add custom MCP server'
                  : 'Add custom connector',
            ),
          );
          expect(copied, contains('OAuth'));
          expect(copied, contains('nest_agenda'));
          expect(copied, isNot(contains('nest_suggest')));
          await tap('Suggest a date');
          await tap('Copy setup and prompt');
          expect(copied, contains('nest_suggest'));
          expect(copied, contains('explicit confirmation'));
          expect(copied, contains('approval in Nest'));
          expect(copied, isNot(contains('Sarah')));
        }
      }
      await tap('Manual import');
      await tap('Copy prompt');
      expect(copied, contains('strict JSON'));
      expect(copied, isNot(contains('.mcp.cloudgate.dev')));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });
}
