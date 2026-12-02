import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/core/api/gawago_api.dart';
import 'package:gawago_mobile/src/core/storage/session_storage.dart';
import 'package:gawago_mobile/src/features/chat/data/chat_models.dart';
import 'package:gawago_mobile/src/features/chat/presentation/chat_dock.dart';
import 'package:gawago_mobile/src/shared/utils/display_formatters.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _message(int id, String content, {bool mine = false}) => {
  'id': id,
  'conversation_id': 7,
  'sender_id': mine ? 2 : 1,
  'sender_name': mine ? 'Wes Tester' : 'Hana Tester',
  'is_mine': mine,
  'content': content,
  'created_at': '2026-09-23T08:00:00Z',
  'is_read': mine,
};

Map<String, dynamic> _hire(
  int id,
  String job, {
  Object? last,
  int unread = 0,
  bool readOnly = false,
  String status = 'In progress',
}) => {
  'id': id,
  'job_title': job,
  'status_label': status,
  'other_party': {'name': 'Hana Tester', 'role': 'household', 'photo_url': ''},
  'last_message': last,
  'unread_count': unread,
  'read_only': readOnly,
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// The dock alone on a phone-sized screen, as a worker.
Future<void> _pumpDock(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: GawaGoChatDock(role: 'worker')),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openDock(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('chat-fab')));
  await tester.pumpAndSettle();
}

/// Removes the dock so its polling timers stop before the test ends.
Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await SessionStorage.clear();
    await SessionStorage.save(
      const AuthSession(accessToken: 'worker-token', role: 'worker'),
    );
  });

  tearDown(GawaGoApi.resetClient);

  testWidgets('a round chat button opens the panel; with no hires it says so', (
    tester,
  ) async {
    GawaGoApi.setClient(MockClient((request) async => _json([])));
    await _pumpDock(tester);

    expect(find.bySemanticsLabel('Open chat'), findsOneWidget);
    await _openDock(tester);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('No active hires'), findsOneWidget);
    expect(
      find.text('Chat becomes available once you get hired.'),
      findsOneWidget,
    );

    // Minimize goes back to the button.
    await tester.tap(find.byKey(const ValueKey('chat-minimize')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsOneWidget);
    await _done(tester);
  });

  testWidgets('the button counts unread messages; each hire is a card', (
    tester,
  ) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/conversations/')) {
          return _json([
            _hire(7, 'Deep clean', last: _message(3, 'hello')),
            _hire(8, 'Laundry', last: _message(4, 'see you'), unread: 2),
          ]);
        }
        if (request.url.path.endsWith('/read/')) return _json({});
        return _json([]);
      }),
    );
    await _pumpDock(tester);

    expect(find.text('2'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Open chat, 2 unread messages'),
      findsOneWidget,
    );
    await _openDock(tester);

    // The first hire is open; the other shows its count and last line.
    expect(find.text('Hana Tester'), findsNWidgets(3));
    expect(find.text('Deep clean • In progress'), findsOneWidget);
    expect(find.text('Laundry'), findsOneWidget);
    expect(find.text('see you'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('a thread loads, sends at once, polls with after and marks '
      'read; it stops polling when minimized', (tester) async {
    final requests = <String>[];
    final server = [_message(1, 'hello')];
    var conversationsServed = 0;
    GawaGoApi.setClient(
      MockClient((request) async {
        requests.add(
          '${request.method} ${request.url.path}?${request.url.query}',
        );
        if (request.url.path.endsWith('/conversations/')) {
          conversationsServed++;
          return _json([_hire(7, 'Deep clean')]);
        }
        if (request.url.path.endsWith('/read/')) {
          return _json({'marked_read': 1});
        }
        if (request.method == 'POST') {
          final content = jsonDecode(request.body)['content'] as String;
          final saved = _message(server.length + 1, content, mine: true);
          server.add(saved);
          return _json(saved, 201);
        }
        final after = int.tryParse(request.url.queryParameters['after'] ?? '');
        return _json(
          server
              .where((m) => after == null || (m['id'] as int) > after)
              .toList(),
        );
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);

    expect(find.text('hello'), findsOneWidget);
    expect(requests, contains('POST /api/conversations/7/read/?'));

    await tester.enterText(
      find.byKey(const ValueKey('chat-draft')),
      'on my way',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();
    expect(find.text('on my way'), findsOneWidget);

    server.add(_message(3, 'see you soon'));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('see you soon'), findsOneWidget);
    expect(requests, contains('GET /api/conversations/7/messages/?after=2'));

    await tester.tap(find.byKey(const ValueKey('chat-minimize')));
    await tester.pumpAndSettle();
    final messageGets = requests.where((r) => r.contains('/messages/')).length;
    await tester.pump(const Duration(seconds: 12));
    expect(
      requests.where((r) => r.contains('/messages/')).length,
      messageGets,
      reason: 'no message polling once minimized',
    );
    expect(conversationsServed, greaterThan(1));
    await _done(tester);
  });

  testWidgets('a failed message shows Not sent and Retry, and sends once', (
    tester,
  ) async {
    var failPosts = true;
    var posts = 0;
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/conversations/')) {
          return _json([_hire(7, 'Deep clean')]);
        }
        if (request.method == 'POST') {
          posts++;
          if (failPosts) throw http.ClientException('Connection closed');
          return _json(_message(5, 'are you close?', mine: true), 201);
        }
        return _json([]);
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);
    await tester.enterText(
      find.byKey(const ValueKey('chat-draft')),
      'are you close?',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat-send')));
    await tester.pumpAndSettle();

    expect(find.text('Not sent'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    failPosts = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('are you close?'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(posts, 2);
    await _done(tester);
  });

  testWidgets('a finished job reads only; an empty one names who and what', (
    tester,
  ) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/conversations/')) {
          return _json([
            _hire(7, 'Deep clean'),
            _hire(8, 'Laundry', readOnly: true, status: 'Completed'),
          ]);
        }
        if (request.url.path.contains('/8/messages/')) {
          return _json([_message(1, 'See you at 8')]);
        }
        if (request.url.path.endsWith('/read/')) return _json({});
        return _json([]);
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);
    expect(
      find.text(
        'No messages yet. Send Hana Tester a message about Deep clean.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-draft')), findsOneWidget);

    await tester.tap(find.text('Laundry'));
    await tester.pumpAndSettle();
    expect(find.text('See you at 8'), findsOneWidget);
    expect(
      find.text('This job is finished, so the chat is read only.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-draft')), findsNothing);
    expect(
      ChatConversation.fromJson({'id': 1, 'read_only': true}).readOnly,
      isTrue,
    );
    await _done(tester);
  });

  testWidgets('a day divider above the messages; bubbles show the time; '
      'your last line reads You:', (tester) async {
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/conversations/')) {
          return _json([
            _hire(7, 'Deep clean', last: _message(3, 'on my way', mine: true)),
          ]);
        }
        if (request.url.path.endsWith('/read/')) return _json({});
        return _json(
          request.url.queryParameters['after'] == null
              ? [_message(1, 'hello')]
              : [],
        );
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);
    final sent = DateTime.parse('2026-09-23T08:00:00Z').toLocal();
    expect(find.text('Sep ${sent.day}, 2026'), findsOneWidget);
    expect(find.text(formatClockTime(sent)), findsOneWidget);
    expect(find.text('You: on my way'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('no polling while the app is in the background', (tester) async {
    var gets = 0;
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.method == 'GET') gets++;
        if (request.url.path.endsWith('/conversations/')) {
          return _json([_hire(7, 'Deep clean')]);
        }
        return _json([]);
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    final before = gets;
    await tester.pump(const Duration(seconds: 35));
    expect(gets, before, reason: 'paused: no polls');

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(gets, greaterThan(before), reason: 'catches up on return');
    await _done(tester);
  });

  testWidgets('a hire that ended drops out of the list', (tester) async {
    var ended = false;
    GawaGoApi.setClient(
      MockClient((request) async {
        if (request.url.path.endsWith('/conversations/')) {
          return _json(ended ? [] : [_hire(7, 'Deep clean')]);
        }
        if (ended) {
          return _json({'detail': "You can't access this conversation."}, 403);
        }
        return _json([]);
      }),
    );
    await _pumpDock(tester);
    await _openDock(tester);
    expect(find.text('Deep clean • In progress'), findsOneWidget);

    ended = true;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('No active hires'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('the dock shows only while a household or worker home is open, '
      'and hides behind a dialog', (tester) async {
    GawaGoApi.setClient(MockClient((request) async => _json([])));
    final owner = Object();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [ChatDock.observer],
        builder: (context, child) => ChatDockHost(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(content: Text('A dialog')),
                ),
                child: const Text('open dialog'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsNothing);

    ChatDock.attach(owner, 'household');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsOneWidget);

    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsNothing);

    Navigator.of(tester.element(find.text('A dialog'))).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsOneWidget);

    ChatDock.detach(owner);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-fab')), findsNothing);
    await _done(tester);
  });
}
