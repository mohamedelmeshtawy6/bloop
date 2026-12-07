import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/app_exception.dart';
import '../data/chat_repository.dart';
import '../models/chat.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import 'validators.dart';

enum ChatStatus { loading, ready, failure }

@immutable
class ChatState {
  const ChatState({
    this.status = ChatStatus.loading,
    this.chat,
    this.chatLoaded = false,
    this.messages = const [],
    this.hasMore = false,
    this.errorMessage,
    this.sendError,
    this.sendErrorCount = 0,
  });

  /// Whether the messages have loaded.
  final ChatStatus status;

  /// Null until someone sends the first message.
  final Chat? chat;

  /// Whether we know if [chat] exists yet. Sending waits for this, because
  /// the first message also creates the chat.
  final bool chatLoaded;

  /// Newest first.
  final List<Message> messages;

  /// Whether older messages can be loaded.
  final bool hasMore;

  /// Why loading messages failed.
  final String? errorMessage;

  /// Why the latest send failed. [sendErrorCount] goes up with each
  /// failure, so the same message twice still shows twice.
  final String? sendError;
  final int sendErrorCount;

  bool get canSend => chatLoaded;

  ChatState copyWith({
    ChatStatus? status,
    Chat? chat,
    bool? chatLoaded,
    List<Message>? messages,
    bool? hasMore,
    String? errorMessage,
    String? sendError,
    int? sendErrorCount,
  }) => ChatState(
    status: status ?? this.status,
    chat: chat ?? this.chat,
    chatLoaded: chatLoaded ?? this.chatLoaded,
    messages: messages ?? this.messages,
    hasMore: hasMore ?? this.hasMore,
    errorMessage: errorMessage ?? this.errorMessage,
    sendError: sendError ?? this.sendError,
    sendErrorCount: sendErrorCount ?? this.sendErrorCount,
  );
}

/// One conversation between [me] and [other]: its messages, sending, and
/// marking it as read while it's open.
class ChatCubit extends Cubit<ChatState> {
  ChatCubit(
    this._chats, {
    required this.me,
    required this.other,
    this.pageSize = 30,
  }) : chatId = Chat.idFor(me.id, other.id),
       _limit = pageSize,
       super(const ChatState()) {
    _chatSubscription = _chats
        .watchChat(chatId)
        .listen(
          _onChat,
          onError: (Object e) => debugPrint('Could not load chat: $e'),
        );
    _listenToMessages();
  }

  final ChatRepository _chats;
  final UserProfile me;
  final UserProfile other;
  final String chatId;

  /// How many messages each "load older" adds.
  final int pageSize;

  int get maxMessageLength => Validators.maxMessageLength;

  int _limit;
  late final StreamSubscription<Chat?> _chatSubscription;
  StreamSubscription<List<Message>>? _messageSubscription;

  /// The last message we marked as read, so each one is marked only once.
  String? _markedReadId;

  /// The other person as they appear in the chat (their latest name), or
  /// as passed in before the chat exists.
  UserProfile get otherProfile => state.chat?.profiles[other.id] ?? other;

  /// Sends [text]. Returns at once; the message shows as pending until the
  /// server confirms it, and a failure is reported through the state.
  Future<void> send(String text) async {
    final body = text.trim();
    if (body.isEmpty || !state.canSend) return;
    try {
      await _chats.sendMessage(
        chatId: chatId,
        sender: me,
        text: body.length > maxMessageLength
            ? body.substring(0, maxMessageLength)
            : body,
        newChatWith: state.chat == null ? other : null,
      );
    } on AppException catch (e) {
      _sendFailed(e.message);
    } catch (e) {
      debugPrint('Unexpected error sending message: $e');
      _sendFailed('Something went wrong. Please try again.');
    }
  }

  /// Loads older messages, if there are any.
  void loadMore() {
    if (!state.hasMore || state.status != ChatStatus.ready) return;
    _limit += pageSize;
    // Stop further calls until the bigger page arrives.
    emit(state.copyWith(hasMore: false));
    _listenToMessages();
  }

  void retry() {
    emit(ChatState(chat: state.chat, chatLoaded: state.chatLoaded));
    _listenToMessages();
  }

  void _listenToMessages() {
    _messageSubscription?.cancel();
    _messageSubscription = _chats
        .watchMessages(chatId, limit: _limit)
        .listen(
          (messages) => emit(
            state.copyWith(
              status: ChatStatus.ready,
              messages: messages,
              hasMore: messages.length >= _limit,
            ),
          ),
          onError: (Object e) {
            debugPrint('Could not load messages: $e');
            emit(
              state.copyWith(
                status: ChatStatus.failure,
                errorMessage: e is AppException
                    ? e.message
                    : 'Something went wrong. Please try again.',
              ),
            );
          },
        );
  }

  void _onChat(Chat? chat) {
    // copyWith can't set chat back to null, but a chat is never deleted.
    emit(state.copyWith(chat: chat, chatLoaded: true));
    if (chat == null || !chat.isUnreadFor(me.id)) return;
    final lastId = chat.lastMessage!.id;
    if (lastId == _markedReadId) return;
    _markedReadId = lastId;
    _chats
        .markRead(chatId: chatId, uid: me.id)
        .catchError((Object e) => debugPrint('Could not mark read: $e'));
  }

  void _sendFailed(String message) {
    if (isClosed) return;
    emit(
      state.copyWith(
        sendError: message,
        sendErrorCount: state.sendErrorCount + 1,
      ),
    );
  }

  @override
  Future<void> close() {
    _chatSubscription.cancel();
    _messageSubscription?.cancel();
    return super.close();
  }
}
