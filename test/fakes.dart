import 'dart:async';

import 'package:bloop/data/authentication_repository.dart';
import 'package:bloop/data/chat_repository.dart';
import 'package:bloop/data/user_repository.dart';
import 'package:bloop/models/app_user.dart';
import 'package:bloop/models/chat.dart';
import 'package:bloop/models/message.dart';
import 'package:bloop/models/user_profile.dart';

/// In-memory stand-in for Firebase Authentication.
class FakeAuthenticationRepository implements AuthenticationRepository {
  FakeAuthenticationRepository({AppUser? signedIn}) : _user = signedIn;

  final _controller = StreamController<AppUser?>.broadcast();
  AppUser? _user;

  /// When set, calls throw this instead of succeeding.
  AuthenticationException? failWith;

  /// When set, calls wait for this before finishing (to observe loading).
  Completer<void>? gate;

  final calls = <String>[];

  Future<void> _maybeFail() async {
    if (gate != null) await gate!.future;
    final error = failWith;
    if (error != null) throw error;
  }

  void _setUser(AppUser? user) {
    _user = user;
    _controller.add(user);
  }

  @override
  Stream<AppUser?> get userChanges => _controller.stream;

  @override
  AppUser? get currentUser => _user;

  @override
  Future<void> signIn({required String email, required String password}) async {
    calls.add('signIn:$email');
    await _maybeFail();
    _setUser(AppUser(id: '1', email: email));
  }

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    calls.add('signUp:$name:$email');
    await _maybeFail();
    _setUser(AppUser(id: '1', email: email, displayName: name));
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    calls.add('reset:$email');
    await _maybeFail();
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    _setUser(null);
  }
}

/// In-memory stand-in for the Firestore profiles.
class FakeUserRepository implements UserRepository {
  FakeUserRepository([Iterable<UserProfile> profiles = const []]) {
    for (final profile in profiles) {
      _profiles[profile.id] = profile;
    }
  }

  final _profiles = <String, UserProfile>{};
  final _changes = StreamController<void>.broadcast();

  /// When set, searches throw this instead of returning results.
  UserRepositoryException? searchFailure;

  /// When set, createProfile throws this.
  Object? createFailure;

  /// Per-query gates, to finish searches in a chosen order.
  final searchGates = <String, Completer<void>>{};

  final searches = <String>[];

  @override
  Stream<UserProfile?> watchProfile(String uid) async* {
    yield _profiles[uid];
    await for (final _ in _changes.stream) {
      yield _profiles[uid];
    }
  }

  @override
  Future<bool> isUsernameAvailable(String username) async =>
      !_profiles.values.any((p) => p.username == username);

  @override
  Future<void> createProfile({
    required String uid,
    required String username,
    required String displayName,
  }) async {
    final failure = createFailure;
    if (failure != null) throw failure;
    if (!await isUsernameAvailable(username)) {
      throw UsernameTakenException(username);
    }
    _profiles[uid] = UserProfile(
      id: uid,
      username: username,
      displayName: displayName,
    );
    _changes.add(null);
  }

  @override
  Future<List<UserProfile>> searchByUsername(
    String prefix, {
    int limit = 20,
  }) async {
    searches.add(prefix);
    await searchGates[prefix]?.future;
    final failure = searchFailure;
    if (failure != null) throw failure;
    final matches =
        _profiles.values.where((p) => p.username.startsWith(prefix)).toList()
          ..sort((a, b) => a.username.compareTo(b.username));
    return matches.take(limit).toList();
  }

  UserProfile? profileOf(String uid) => _profiles[uid];
}

/// In-memory stand-in for the Firestore chats. Times come from [clock],
/// which moves one minute forward with every write.
class FakeChatRepository implements ChatRepository {
  FakeChatRepository({DateTime? start})
    : clock = start ?? DateTime(2026, 11, 20, 9);

  DateTime clock;
  final _chats = <String, Chat>{};

  /// Oldest first, per chat.
  final _messages = <String, List<Message>>{};
  final _changes = StreamController<void>.broadcast();
  int _nextId = 0;

  /// When set, sendMessage throws this.
  Object? sendFailure;

  /// When set, watchChats and watchMessages fail with this.
  Object? watchFailure;

  /// Each sendMessage call, with whether it asked to create the chat.
  final sends = <({String chatId, String text, bool newChat})>[];

  /// Each markRead call, as "chatId:uid".
  final reads = <String>[];

  /// The limit of each watchMessages call.
  final messageLimits = <int>[];

  DateTime _tick() => clock = clock.add(const Duration(minutes: 1));

  /// Emits [read] now and after every change. Listens for changes as soon
  /// as it is listened to, so a change made right after the first value
  /// isn't missed.
  Stream<T> _watch<T>(T Function() read) {
    StreamSubscription<void>? changes;
    late final StreamController<T> controller;
    controller = StreamController<T>(
      onListen: () {
        final failure = watchFailure;
        if (failure != null) {
          controller.addError(failure);
          return;
        }
        controller.add(read());
        changes = _changes.stream.listen((_) => controller.add(read()));
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Stream<List<Chat>> watchChats(String uid) => _watch(
    () => [
      for (final chat in _chats.values)
        if (chat.members.contains(uid)) chat,
    ],
  );

  @override
  Stream<Chat?> watchChat(String chatId) => _watch(() => _chats[chatId]);

  @override
  Stream<List<Message>> watchMessages(String chatId, {required int limit}) {
    messageLimits.add(limit);
    return _watch(
      () => (_messages[chatId] ?? const []).reversed.take(limit).toList(),
    );
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required UserProfile sender,
    required String text,
    UserProfile? newChatWith,
  }) async {
    sends.add((chatId: chatId, text: text, newChat: newChatWith != null));
    final failure = sendFailure;
    if (failure != null) throw failure;
    final existing = _chats[chatId];
    if (existing == null && newChatWith == null) {
      // Like Firestore, updating a chat that doesn't exist fails.
      throw const ChatRepositoryException('Chat not found');
    }
    _add(
      chatId,
      Message(id: 'm${_nextId++}', senderId: sender.id, text: text),
      sender: sender,
      other: newChatWith,
    );
  }

  @override
  Future<void> markRead({required String chatId, required String uid}) async {
    reads.add('$chatId:$uid');
    final chat = _chats[chatId]!;
    _chats[chatId] = _copy(chat, readAt: {...chat.readAt, uid: _tick()});
    _changes.add(null);
  }

  /// A message from [from] to [to] arriving, as if sent on another phone.
  void receive({
    required UserProfile from,
    required UserProfile to,
    required String text,
  }) => _add(
    Chat.idFor(from.id, to.id),
    Message(id: 'm${_nextId++}', senderId: from.id, text: text),
    sender: from,
    other: to,
  );

  List<Message> messagesIn(String chatId) => _messages[chatId] ?? const [];

  Chat? chat(String chatId) => _chats[chatId];

  void _add(
    String chatId,
    Message draft, {
    required UserProfile sender,
    UserProfile? other,
  }) {
    final time = _tick();
    final message = Message(
      id: draft.id,
      senderId: draft.senderId,
      text: draft.text,
      sentAt: time,
    );
    (_messages[chatId] ??= []).add(message);
    final chat =
        _chats[chatId] ??
        Chat(
          id: chatId,
          members: [sender.id, other!.id]..sort(),
          profiles: {other.id: other},
        );
    _chats[chatId] = _copy(
      chat,
      profiles: {...chat.profiles, sender.id: sender},
      lastMessage: message,
      updatedAt: time,
      readAt: {...chat.readAt, sender.id: time},
    );
    _changes.add(null);
  }

  static Chat _copy(
    Chat chat, {
    Map<String, UserProfile>? profiles,
    Message? lastMessage,
    DateTime? updatedAt,
    Map<String, DateTime>? readAt,
  }) => Chat(
    id: chat.id,
    members: chat.members,
    profiles: profiles ?? chat.profiles,
    lastMessage: lastMessage ?? chat.lastMessage,
    updatedAt: updatedAt ?? chat.updatedAt,
    readAt: readAt ?? chat.readAt,
  );
}
