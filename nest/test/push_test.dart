import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nest/main.dart' show NestApp;
import 'package:nest/store.dart';

// Run browser settings on the Flutter test VM without a browser or network.
class _BrowserStore extends NestStore {
  _BrowserStore(Transport push)
    : super(
        transport: (op, body) async {
          if (op == 'init') return '{"ok":true,"signedIn":true}';
          if (op == 'logout') return '{"ok":true}';
          if (op == 'state') {
            return jsonEncode({
              'ok': true,
              'household': {
                'householdId': '00000000-0000-4000-8000-000000000001',
                'actorKey': 'a' * 64,
                'memberCount': 1,
                'owner': true,
                'name': 'Test Nest',
                'version': 1,
                'plan': initialPlan('Alex'),
              },
            });
          }
          return push(op, body);
        },
      );

  @override
  bool get canManagePush => !demo;
}

void main() {
  testWidgets('login offers a direct tap or Not now, without an extra status request', (tester) async {
    final calls = <String>[];
    final store = _BrowserStore((op, body) async {
      calls.add('$op $body');
      return jsonEncode({
        'ok': true, 'offer': true, 'configured': true, 'supported': true,
        'enabled': false, 'subscribed': false, 'permission': 'default',
      });
    });
    addTearDown(store.dispose);
    await store.open();
    await tester.pumpWidget(NestApp(store: store));
    await tester.pumpAndSettle();
    expect(find.text('Turn on notifications'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Not now'), findsNothing);
    expect(calls, ['pushOffer {}']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('a bridge rejection never shows calendar validation copy', () async {
    final store = _BrowserStore((op, body) async {
      expect(op, 'pushStatus');
      expect(body, '{}');
      return '{"ok":false,"error":"invalid"}';
    });
    addTearDown(store.dispose);
    await store.open();
    await expectLater(store.browserPush(), throwsA(isA<FormatException>()
      .having((e) => e.message, 'message', contains('Reload Nest'))));
  });

  testWidgets('Browser push checks first and only changes on a tap', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(720, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    var configured = true, subscribed = false, cancelled = true;
    final store = _BrowserStore((op, body) async {
      if (op == 'pushOffer') return '{"ok":true,"offer":false}';
      calls.add('$op $body');
      if (op == 'pushEnable') {
        if (cancelled) return '{"ok":false,"error":"push_cancelled"}';
        subscribed = true;
      }
      if (op == 'pushDisable') subscribed = false;
      return jsonEncode({
        'ok': true,
        'supported': true,
        'configured': configured,
        'permission': subscribed ? 'granted' : 'default',
        'enabled': configured && subscribed,
        'subscribed': subscribed,
      });
    });
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    try {
      await store.open();
      await tester.pumpWidget(NestApp(store: store));
      await tap('Family');
      expect(calls, isEmpty);
      await tap('Browser notifications');
      expect(calls, ['pushStatus {}']);
      await tap('Turn on notifications');
      expect(find.textContaining('permission was dismissed'), findsOneWidget);
      cancelled = false;
      await tap('Check again');
      expect(subscribed, isFalse);
      await tap('Turn on notifications');
      expect(find.textContaining('On for your account'), findsOneWidget);
      configured = false;
      await tap('Check again');
      expect(find.text('Turn on notifications'), findsNothing);
      await tap('Turn off notifications');
      expect(subscribed, isFalse);
      expect(find.text('Turn off notifications'), findsNothing);
      expect(calls, [
        'pushStatus {}',
        'pushEnable {}',
        'pushStatus {}',
        'pushEnable {}',
        'pushStatus {}',
        'pushDisable {}',
      ]);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  test(
    'A late reply cannot expire a new session, and demo cannot opt in',
    () async {
      final reply = Completer<String>();
      final calls = <String>[];
      final store = _BrowserStore((op, _) {
        calls.add(op);
        return reply.future;
      });
      addTearDown(store.dispose);
      await store.open();
      final pending = store.browserPush(true);
      expect(calls, ['pushEnable']);
      await store.signOut();
      await store.open();
      reply.complete('{"ok":false,"error":"session"}');
      await expectLater(pending, throwsFormatException);
      expect(store.phase, Phase.planner);
      store.explore();
      await expectLater(store.browserPush(true), throwsFormatException);
      expect(calls, ['pushEnable']);
    },
  );
}
