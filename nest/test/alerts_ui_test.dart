import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nest/main.dart' show NestApp;
import 'package:nest/planner.dart' show PlannerScreen;
import 'package:nest/store.dart';

class _AlertsStore extends NestStore {
  _AlertsStore(Transport transport) : super(transport: transport);

  @override
  bool get canUseAlerts => !demo;
}

class _Inbox {
  final plan = initialPlan('Alex');
  final reads = <String>[];
  final pages = <int>[];
  bool failList = false, failRead = false, read = false;
  Completer<void>? readGate, countGate;
  int counts = 0;

  String id(int index) =>
      '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';

  Future<String> call(String op, String raw) async {
    final body = jsonDecode(raw) as Json;
    switch (op) {
      case 'init':
        return '{"ok":true,"signedIn":true}';
      case 'state':
        return jsonEncode({
          'ok': true,
          'household': {
            'householdId': id(30),
            'actorKey': 'a' * 64,
            'memberCount': 1,
            'owner': true,
            'name': 'Test Nest',
            'version': 1,
            'plan': plan,
          },
        });
      case 'logout':
        return '{"ok":true}';
      case 'alertCount':
        counts++;
        if (countGate != null) await countGate!.future;
        return jsonEncode({'ok': true, 'unreadCount': read ? 0 : 1});
      case 'alerts':
        final skip = body['skip'] as int;
        pages.add(skip);
        if (failList) return '{"ok":false,"error":"unavailable"}';
        return jsonEncode({
          'ok': true,
          'totalCount': 21,
          'items': [
            for (var i = skip; i < skip + 20 && i < 21; i++)
              {
                'id': id(i + 1),
                'title': 'Test alert ${i + 1}',
                'body': 'Private test ${i + 1} <a>plain text</a>',
                'style': 'info',
                'creationTime': '2027-01-02T04:30:00Z',
                'readAtUtc': i == 0 && !read ? null : '2027-01-02T05:00:00Z',
              },
          ],
        });
      case 'alertRead':
        reads.add(body['id'] as String);
        if (readGate != null) await readGate!.future;
        if (failRead) return '{"ok":false,"error":"unavailable"}';
        read = true;
        return '{"ok":true,"read":true}';
      default:
        return '{"ok":false,"error":"invalid"}';
    }
  }
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<_AlertsStore> _open(WidgetTester tester, _Inbox inbox) async {
  final store = _AlertsStore(inbox.call);
  addTearDown(store.dispose);
  await store.open();
  await tester.pumpWidget(NestApp(store: store));
  await tester.pumpAndSettle();
  final bell = find.byTooltip('Notifications · 1 unread Cloudgate alert');
  expect(find.descendant(of: bell, matching: find.text('1')), findsOneWidget);
  await tester.tap(bell);
  await tester.pumpAndSettle();
  expect(find.text('Your account · 1 unread'), findsOneWidget);
  await _tap(tester, 'Cloudgate alerts');
  return store;
}

void _phone(WidgetTester tester) {
  // Set the real logical viewport for both MediaQuery and layout constraints.
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 568);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets('large text badges stay clear of the account button', (
    tester,
  ) async {
    _phone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final inbox = _Inbox();
    final store = _AlertsStore((op, raw) async {
      if (op == 'alertCount') return '{"ok":true,"unreadCount":130}';
      return inbox.call(op, raw);
    });
    addTearDown(store.dispose);
    await store.open();
    await tester.pumpWidget(NestApp(store: store));
    await tester.pumpAndSettle();
    expect(
      find.byTooltip('Notifications · 130 unread Cloudgate alerts'),
      findsOneWidget,
    );
    expect(
      tester.getRect(find.text('99+')).right,
      lessThan(tester.getRect(find.byTooltip('Account')).left),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('bell refreshes on resume and keeps family updates independent', (
    tester,
  ) async {
    final inbox = _Inbox();
    inbox.plan['notes'].add({
      'id': inbox.id(99),
      'actorKey': 'a' * 64,
      'subject': 'Test family update',
      'at': '2027-01-02T06:10:00Z',
      'action': 'Update',
      'note': '',
    });
    final store = _AlertsStore(inbox.call);
    addTearDown(store.dispose);
    await store.open();
    // The planner schedules ticks at the next clock minute. Its clock must
    // advance with pump(), even when the actual wall clock stands still.
    final clock = tester.binding.clock;
    final start = clock.now();
    await tester.pumpWidget(
      MaterialApp(
        home: PlannerScreen(
          store: store,
          clock: () => DateTime(
            2027,
            1,
            2,
            12,
            0,
            20,
          ).add(clock.now().difference(start)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(inbox.counts, 1);
    expect(
      find.byTooltip(
        'Notifications · 1 unread Cloudgate alert · New family updates',
      ),
      findsOneWidget,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(minutes: 1));
    expect(inbox.counts, 1);
    inbox.read = true; // Another device marked its copy read.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(inbox.counts, 2);
    expect(
      find.byTooltip('Notifications · New family updates'),
      findsOneWidget,
    );
    expect(store.inboxUnread, isTrue);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(inbox.counts, 3);
    expect(inbox.pages, isEmpty);
    expect(inbox.reads, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('bell keeps account receipts separate and private on sign-out', (
    tester,
  ) async {
    _phone(tester);
    final inbox = _Inbox();
    final store = await _open(tester, inbox);
    expect(find.textContaining('Unread ·'), findsOneWidget);
    expect(find.textContaining('Read ·'), findsWidgets);
    expect(inbox.reads, isEmpty);
    await _tap(tester, 'Test alert 1');
    expect(find.text('Private test 1 <a>plain text</a>'), findsOneWidget);
    expect(inbox.reads, [inbox.id(1)]);
    expect(find.text('Mark as read'), findsNothing);
    expect(find.textContaining('Unread ·'), findsNothing);
    expect(store.unreadAlerts, 0);
    expect(store.plan, inbox.plan);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('Private test'), findsNothing);
    await _tap(tester, 'Load more');
    expect(inbox.pages.last, 20);
    expect(find.text('Test alert 21'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
    await _tap(tester, 'Test alert 21');
    expect(find.text('Mark as read'), findsNothing);
    expect(inbox.reads, hasLength(1));
    await store.signOut();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Private test', skipOffstage: false),
      findsNothing,
    );
    expect(store.accountAlerts, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('first detail frame sends one receipt and waits for the count', (
    tester,
  ) async {
    final inbox = _Inbox();
    final store = await _open(tester, inbox);
    final read = inbox.readGate = Completer<void>();
    final count = inbox.countGate = Completer<void>();
    await tester.tap(find.text('Test alert 1'));
    expect(inbox.reads, isEmpty);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Private test 1 <a>plain text</a>'), findsOneWidget);
    expect(find.text('Mark as read'), findsNothing);
    expect(inbox.reads, [inbox.id(1)]);
    expect(store.unreadAlerts, 1);
    final before = inbox.counts;
    read.complete();
    await tester.pumpAndSettle();
    expect(inbox.counts, before + 1);
    expect(store.unreadAlerts, 1);
    expect(find.textContaining('Unread ·'), findsNothing);
    count.complete();
    await tester.pumpAndSettle();
    expect(store.unreadAlerts, 0);
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(inbox.reads, [inbox.id(1)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('alert errors are retryable and do not acknowledge a message', (
    tester,
  ) async {
    final inbox = _Inbox()..failList = true;
    final store = await _open(tester, inbox);
    expect(find.text('No alerts yet.'), findsNothing);
    inbox.failList = false;
    await _tap(tester, 'Try again');
    expect(inbox.pages, [0, 0]);
    inbox.failRead = true;
    await _tap(tester, 'Test alert 1');
    expect(inbox.reads, [inbox.id(1)]);
    expect(store.unreadAlerts, 1);
    expect(find.textContaining('Unread ·'), findsWidgets);
    expect(store.alertsError, isNotNull);
    expect(find.text(store.alertsError!), findsWidgets);
    inbox.failRead = false;
    await _tap(tester, 'Mark as read');
    expect(inbox.reads, [inbox.id(1), inbox.id(1)]);
    expect(store.unreadAlerts, 0);
    expect(store.alertsError, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
