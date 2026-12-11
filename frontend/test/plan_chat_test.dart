import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/plan.dart';
import 'package:planitvibe_frontend/presence/plan_presence.dart';
import 'package:planitvibe_frontend/screens/chat_screen.dart';

void main() {
  test('a chat payload keeps the sender, text, and time', () {
    final message = parsePlanChatMessage({
      'id': 'msg-1',
      'planId': 'plan-1',
      'userId': 'alice',
      'name': 'Ada',
      'text': 'Meet at the station',
      'createdAt': '2026-01-01T15:30:00.000Z',
    });
    expect(message, isNotNull);
    expect(message!.name, 'Ada');
    expect(message.text, 'Meet at the station');
    expect(message.createdAt, DateTime.utc(2026, 1, 1, 15, 30));

    expect(parsePlanChatMessage({'text': 'missing ids'}), isNull);
    expect(
      parsePlanChatHistory({
        'planId': 'plan-1',
        'messages': [
          {
            'id': 'msg-1',
            'planId': 'plan-1',
            'userId': 'alice',
            'name': 'Ada',
            'text': 'Hello',
            'createdAt': '2026-01-01T15:30:00.000Z',
          },
          {'text': 'skip'},
        ],
      })!
          .map((row) => row.text),
      ['Hello'],
    );
    expect(parsePlanChatHistory({'planId': 'plan-1'}), isNull);
    expect(parsePlanChatHistory({'messages': []}), isEmpty);
  });

  testWidgets('a guest sees the chat without a composer', (tester) async {
    final connection = PlanPresenceConnection(onUsers: (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          planId: 'plan-1',
          canSend: false,
          guest: true,
          connection: connection,
        ),
      ),
    );

    expect(find.text('No messages yet.'), findsOneWidget);
    expect(find.text('Guests can read this chat.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Send'), findsNothing);
  });

  testWidgets('an owner or collaborator can type a message', (tester) async {
    final connection = PlanPresenceConnection(onUsers: (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          planId: 'plan-1',
          canSend: true,
          connection: connection,
          currentUserId: 'alice',
        ),
      ),
    );

    expect(find.text('Guests can read this chat.'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send')).onPressed, isNotNull);

    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(find.text('Could not send that message.'), findsOneWidget);
  });

  test('guest chat mode decides who can send and who can see chat', () {
    expect(guestChatModeOf(null), guestChatReadOnly);
    expect(guestChatModeOf('nope'), guestChatReadOnly);
    expect(guestChatAllowsSend('Guest', guestChatInteract), isTrue);
    expect(guestChatAllowsSend('Wanderer', guestChatInteract), isTrue);
    expect(guestChatAllowsSend('Guest', guestChatReadOnly), isFalse);
    expect(guestChatAllowsSend('Guest', null), isFalse);
    expect(guestChatAllowsSend('Owner', guestChatNone), isTrue);
    expect(guestChatAllowsSend('Collaborator', guestChatNone), isTrue);
    expect(guestChatUnavailable('Guest', guestChatNone), isTrue);
    expect(guestChatUnavailable('Wanderer', guestChatNone), isTrue);
    expect(guestChatUnavailable('Guest', guestChatReadOnly), isFalse);
    expect(guestChatUnavailable('Guest', guestChatInteract), isFalse);
    expect(guestChatUnavailable('Owner', guestChatNone), isFalse);
  });

  testWidgets('a guest in interact mode can type a message', (tester) async {
    final connection = PlanPresenceConnection(onUsers: (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          planId: 'plan-1',
          canSend: true,
          guest: true,
          connection: connection,
        ),
      ),
    );

    expect(find.text('Guests can read this chat.'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
  });

  testWidgets('a guest with no chat access sees that chat is unavailable', (
    tester,
  ) async {
    final connection = PlanPresenceConnection(onUsers: (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          planId: 'plan-1',
          canSend: false,
          guest: true,
          unavailable: true,
          connection: connection,
        ),
      ),
    );

    expect(find.text('Chat is not available.'), findsOneWidget);
    expect(find.text('No messages yet.'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Guests can read this chat.'), findsNothing);
  });
}
