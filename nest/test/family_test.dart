import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nest/main.dart' show NestApp;
import 'package:nest/store.dart';

void main() {
  testWidgets('Register, create a family and save the first calendar event', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(720, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    var signedIn = false;
    Json? home;

    Future<String> transport(String operation, String raw) async {
      calls.add(operation);
      final body = jsonDecode(raw) as Json;
      switch (operation) {
        case 'init':
          return jsonEncode({'ok': true, 'signedIn': signedIn});
        case 'signup':
          signedIn = true;
          return '{"ok":true}';
        case 'state':
          return jsonEncode({'ok': true, 'household': home});
        case 'household' when signedIn && body['action'] == 'create':
          final profile = body['plan']['people'].single;
          home = {
            'householdId': '00000000-0000-4000-8000-000000000001',
            'actorKey': 'a' * 64,
            'profileId': profile['id'],
            'boundProfileIds': [profile['id']],
            'memberCount': 1,
            'owner': true,
            'name': body['name'],
            'version': 1,
            'plan': body['plan'],
          };
          return jsonEncode({'ok': true, 'household': home});
        case 'save' when signedIn && home != null:
          if (body['householdId'] != home!['householdId'] ||
              body['version'] != home!['version']) {
            return '{"ok":false,"error":"conflict"}';
          }
          home!['plan'] = body['plan'];
          home!['version']++;
          return jsonEncode({'ok': true, 'household': home});
        default:
          return '{"ok":false,"error":"invalid"}';
      }
    }

    final store = NestStore(transport: transport);
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    try {
      await store.open();
      await tester.pumpWidget(NestApp(store: store));
      await tap('Create an account');
      expect(calls, ['init', 'signup']);

      // Simulate returning from Cloudgate with an authenticated session.
      await store.open();
      await tester.pumpAndSettle();
      expect(store.phase, Phase.setup);
      await tester.enterText(find.byKey(const ValueKey('family')), 'Test Nest');
      await tester.enterText(find.byKey(const ValueKey('name')), 'Alex');
      await tap('Create planner');
      expect(store.phase, Phase.planner);
      expect(store.demo, isFalse);
      expect(store.owner, isTrue);
      expect(store.householdName, 'Test Nest');
      expect(store.plan['people'].single['name'], 'Alex');
      expect(store.linkedProfileId, store.plan['people'].single['id']);
      expect(store.plan['events'], isEmpty);

      await tap('Add an event');
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Title',
      );
      await tester.enterText(title, 'Test picnic');
      await tap('Add to calendar');
      expect(calls, ['init', 'signup', 'init', 'state', 'household', 'save']);
      expect(store.version, 2);
      expect(home!['plan']['events'].single['title'], 'Test picnic');
      expect(find.text('Test picnic'), findsWidgets);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });
}
