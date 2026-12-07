import 'package:bloop/data/authentication_repository.dart';
import 'package:bloop/data/chat_repository.dart';
import 'package:bloop/data/user_repository.dart';
import 'package:bloop/models/app_user.dart';
import 'package:bloop/models/user_profile.dart';
import 'package:bloop/theme.dart';
import 'package:bloop/view_models/session_cubit.dart';
import 'package:bloop/views/chat_view.dart';
import 'package:bloop/views/home_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes.dart';

const user = AppUser(id: 'me', email: 'mona@x.io', displayName: 'Mona');

const mona = UserProfile(id: 'me', username: 'mona', displayName: 'Mona');
const sara = UserProfile(id: 'u1', username: 'sara', displayName: 'Sara Ali');
const sami = UserProfile(id: 'u2', username: 'sami', displayName: 'Sami');

Future<FakeUserRepository> pumpHome(
  WidgetTester tester, {
  bool hasUsername = true,
  FakeChatRepository? chats,
}) async {
  final users = FakeUserRepository([if (hasUsername) mona, sara, sami]);
  final authentication = FakeAuthenticationRepository(signedIn: user);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthenticationRepository>.value(
          value: authentication,
        ),
        RepositoryProvider<UserRepository>.value(value: users),
        RepositoryProvider<ChatRepository>.value(
          value: chats ?? FakeChatRepository(),
        ),
      ],
      child: BlocProvider(
        create: (_) => SessionCubit(authentication),
        child: MaterialApp(theme: AppTheme.light(), home: HomeView.page(user)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return users;
}

void main() {
  testWidgets('shows the empty chats state with a greeting', (tester) async {
    await pumpHome(tester);
    expect(find.text('Hi, Mona 👋'), findsOneWidget);
    expect(find.text('Search by username'), findsOneWidget);
    expect(
      find.text('Choose a username so friends can find you.'),
      findsNothing,
    );
  });

  testWidgets('typing a username shows matching people', (tester) async {
    await pumpHome(tester);
    await tester.enterText(find.byType(TextField), 'sa');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Sara Ali'), findsOneWidget);
    expect(find.text('Sami'), findsOneWidget);
    expect(find.text('Mona'), findsNothing);

    // Tapping a person opens their profile.
    await tester.tap(find.text('Sara Ali'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Sara Ali')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('@sara')),
      findsOneWidget,
    );
  });

  testWidgets('no matches explains it, clearing returns to chats', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.enterText(find.byType(TextField), 'zed');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('No one found'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Hi, Mona 👋'), findsOneWidget);
  });

  testWidgets('users without a username can choose one', (tester) async {
    final users = await pumpHome(tester, hasUsername: false);
    expect(
      find.text('Choose a username so friends can find you.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'sara',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already taken'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Mona.K',
    );
    // Editing clears the "already taken" error (it fades out).
    await tester.pumpAndSettle();
    expect(find.textContaining('already taken'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.text('Choose a username so friends can find you.'),
      findsNothing,
    );
    expect(users.profileOf('me')?.username, 'mona.k');
  });

  testWidgets('lists chats with a preview and an unread dot', (tester) async {
    final semantics = tester.ensureSemantics();
    final chats = FakeChatRepository(start: DateTime.now())
      ..receive(from: sami, to: mona, text: 'See you soon')
      ..receive(from: sara, to: mona, text: 'Are we still on\nfor tonight?');
    await pumpHome(tester, chats: chats);

    expect(find.text('Hi, Mona 👋'), findsNothing);
    final tiles = find.byType(ListTile);
    expect(tiles, findsNWidgets(2));
    // The most recent chat is on top.
    expect(
      find.descendant(of: tiles.first, matching: find.text('Sara Ali')),
      findsOneWidget,
    );
    expect(find.text('Are we still on for tonight?'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Unread')), findsNWidgets(2));

    // Opening a chat shows its messages and marks it read.
    await tester.tap(find.text('Sara Ali'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatView), findsOneWidget);
    expect(find.text('Are we still on\nfor tonight?'), findsOneWidget);
    expect(chats.reads, ['me_u1:me']);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Unread')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('message someone from search and send the first message', (
    tester,
  ) async {
    final chats = FakeChatRepository(start: DateTime.now());
    await pumpHome(tester, chats: chats);

    await tester.enterText(find.byType(TextField), 'sami');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sami'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatView), findsOneWidget);
    expect(find.text('Say hi to Sami 👋'), findsOneWidget);

    // Send is disabled until there is text.
    final send = find.widgetWithIcon(IconButton, Icons.send_rounded);
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.enterText(
      find.descendant(
        of: find.byType(ChatView),
        matching: find.byType(TextField),
      ),
      'Hello Sami!',
    );
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(find.text('Hello Sami!'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(chats.sends.single.newChat, isTrue);
    expect(chats.messagesIn('me_u2').single.text, 'Hello Sami!');

    // Back home, the new chat is listed.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('You: Hello Sami!'), findsOneWidget);
  });

  testWidgets('a failed send says so', (tester) async {
    final chats = FakeChatRepository(start: DateTime.now())
      ..receive(from: sara, to: mona, text: 'Hi')
      ..sendFailure = const ChatRepositoryException('No internet.');
    await pumpHome(tester, chats: chats);
    await tester.tap(find.text('Sara Ali'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(ChatView),
        matching: find.byType(TextField),
      ),
      'Hello?',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Message not sent. No internet.'), findsOneWidget);
  });

  testWidgets('without a username, messaging asks for one first', (
    tester,
  ) async {
    await pumpHome(tester, hasUsername: false);
    await tester.enterText(find.byType(TextField).first, 'sara');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sara Ali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatView), findsNothing);
    expect(find.textContaining('Choose a username first'), findsOneWidget);
  });
}
