import 'package:bloop/data/chat_repository.dart';
import 'package:bloop/models/chat.dart';
import 'package:bloop/models/message.dart';
import 'package:bloop/models/user_profile.dart';
import 'package:bloop/view_models/chat_cubit.dart';
import 'package:bloop/view_models/chat_list_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes.dart';

const mona = UserProfile(id: 'a1', username: 'mona', displayName: 'Mona');
const sara = UserProfile(id: 'b2', username: 'sara', displayName: 'Sara');
const sami = UserProfile(id: 'c3', username: 'sami', displayName: 'Sami');

void main() {
  late FakeChatRepository chats;

  setUp(() => chats = FakeChatRepository());

  group('Chat', () {
    test('the id is the same whoever starts the chat', () {
      expect(Chat.idFor('a1', 'b2'), 'a1_b2');
      expect(Chat.idFor('b2', 'a1'), 'a1_b2');
    });

    test('unread only for the receiver, until they read it', () {
      final sent = DateTime(2026, 1, 1, 10);
      Chat chat({DateTime? readAt}) => Chat(
        id: 'a1_b2',
        members: const ['a1', 'b2'],
        lastMessage: Message(id: 'm', senderId: 'b2', text: 'hi', sentAt: sent),
        readAt: {'a1': ?readAt},
      );
      expect(chat().isUnreadFor('a1'), isTrue);
      expect(chat().isUnreadFor('b2'), isFalse);
      expect(
        chat(readAt: sent.subtract(const Duration(seconds: 1)))
            .isUnreadFor('a1'),
        isTrue,
      );
      expect(chat(readAt: sent).isUnreadFor('a1'), isFalse);
    });
  });

  group('ChatCubit', () {
    ChatCubit chatCubit({int pageSize = 30}) =>
        ChatCubit(chats, me: mona, other: sara, pageSize: pageSize);

    test('a new chat is empty and ready to send', () async {
      final cubit = chatCubit();
      await pumpEventQueue();
      expect(cubit.state.status, ChatStatus.ready);
      expect(cubit.state.messages, isEmpty);
      expect(cubit.state.chat, isNull);
      expect(cubit.state.canSend, isTrue);
    });

    test('the first message creates the chat; later ones don\'t', () async {
      final cubit = chatCubit();
      await pumpEventQueue();

      await cubit.send('  Hi Sara!  ');
      await pumpEventQueue();
      await cubit.send('How are you?');
      await pumpEventQueue();

      expect(chats.sends.map((s) => (s.text, s.newChat)), [
        ('Hi Sara!', true),
        ('How are you?', false),
      ]);
      expect(cubit.state.messages.map((m) => m.text), [
        'How are you?',
        'Hi Sara!',
      ]);
      final chat = cubit.state.chat!;
      expect(chat.members, ['a1', 'b2']);
      expect(chat.profiles.keys, unorderedEquals(['a1', 'b2']));
    });

    test('blank messages are not sent', () async {
      final cubit = chatCubit();
      await pumpEventQueue();
      await cubit.send('   \n ');
      expect(chats.sends, isEmpty);
    });

    test('a failed send is reported, each time', () async {
      final cubit = chatCubit();
      await pumpEventQueue();
      chats.sendFailure = const ChatRepositoryException('No internet.');
      await cubit.send('one');
      await cubit.send('two');
      expect(cubit.state.sendError, 'No internet.');
      expect(cubit.state.sendErrorCount, 2);
    });

    test('a new message from the other person is marked read once', () async {
      chats.receive(from: sara, to: mona, text: 'Hey!');
      final cubit = chatCubit();
      await pumpEventQueue();

      expect(chats.reads, ['a1_b2:a1']);
      expect(cubit.state.chat!.isUnreadFor('a1'), isFalse);

      chats.receive(from: sara, to: mona, text: 'You there?');
      await pumpEventQueue();
      expect(chats.reads, ['a1_b2:a1', 'a1_b2:a1']);
    });

    test('loads older messages a page at a time', () async {
      for (var i = 0; i < 5; i++) {
        chats.receive(from: sara, to: mona, text: 'message $i');
      }
      final cubit = chatCubit(pageSize: 3);
      await pumpEventQueue();
      expect(cubit.state.messages.map((m) => m.text), [
        'message 4',
        'message 3',
        'message 2',
      ]);
      expect(cubit.state.hasMore, isTrue);

      cubit.loadMore();
      await pumpEventQueue();
      expect(chats.messageLimits, [3, 6]);
      expect(cubit.state.messages, hasLength(5));
      expect(cubit.state.hasMore, isFalse);
    });

    test('a loading failure can be retried', () async {
      chats.watchFailure = const ChatRepositoryException('Offline.');
      final cubit = chatCubit();
      await pumpEventQueue();
      expect(cubit.state.status, ChatStatus.failure);
      expect(cubit.state.errorMessage, 'Offline.');

      chats.watchFailure = null;
      cubit.retry();
      await pumpEventQueue();
      expect(cubit.state.status, ChatStatus.ready);
    });
  });

  group('ChatListCubit', () {
    test('lists only my chats, most recent first', () async {
      chats
        ..receive(from: sara, to: mona, text: 'older')
        ..receive(from: sami, to: mona, text: 'newer')
        ..receive(from: sara, to: sami, text: 'not mine');
      final cubit = ChatListCubit(chats, currentUserId: mona.id);
      await pumpEventQueue();
      expect(cubit.state.status, ChatListStatus.ready);
      expect(cubit.state.chats.map((c) => c.lastMessage!.text), [
        'newer',
        'older',
      ]);

      // A new message moves its chat to the top.
      chats.receive(from: sara, to: mona, text: 'newest');
      await pumpEventQueue();
      expect(cubit.state.chats.first.lastMessage!.text, 'newest');
    });

    test('a failure can be retried', () async {
      chats.watchFailure = const ChatRepositoryException('Offline.');
      final cubit = ChatListCubit(chats, currentUserId: mona.id);
      await pumpEventQueue();
      expect(cubit.state.status, ChatListStatus.failure);

      chats.watchFailure = null;
      cubit.retry();
      await pumpEventQueue();
      expect(cubit.state.status, ChatListStatus.ready);
      expect(cubit.state.chats, isEmpty);
    });
  });
}
