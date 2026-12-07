import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/app_exception.dart';
import '../data/chat_repository.dart';
import '../models/chat.dart';

enum ChatListStatus { loading, ready, failure }

@immutable
class ChatListState {
  const ChatListState({
    this.status = ChatListStatus.loading,
    this.chats = const [],
    this.errorMessage,
  });

  final ChatListStatus status;

  /// Most recent first.
  final List<Chat> chats;
  final String? errorMessage;
}

/// The signed-in user's conversations, kept up to date live.
class ChatListCubit extends Cubit<ChatListState> {
  ChatListCubit(this._chats, {required this.currentUserId})
    : super(const ChatListState()) {
    _listen();
  }

  final ChatRepository _chats;
  final String currentUserId;
  StreamSubscription<List<Chat>>? _subscription;

  void retry() {
    emit(const ChatListState());
    _listen();
  }

  void _listen() {
    _subscription?.cancel();
    _subscription = _chats
        .watchChats(currentUserId)
        .listen(
          (chats) => emit(
            ChatListState(status: ChatListStatus.ready, chats: _sorted(chats)),
          ),
          onError: (Object e) {
            debugPrint('Could not load chats: $e');
            emit(
              ChatListState(
                status: ChatListStatus.failure,
                errorMessage: e is AppException
                    ? e.message
                    : 'Something went wrong. Please try again.',
              ),
            );
          },
        );
  }

  /// Newest first. A chat whose latest message is still sending has no
  /// time yet, and goes to the top.
  static List<Chat> _sorted(List<Chat> chats) => [...chats]
    ..sort((a, b) {
      final (timeA, timeB) = (a.lastActivity, b.lastActivity);
      if (timeA == null || timeB == null) {
        return (timeA == null ? 0 : 1) - (timeB == null ? 0 : 1);
      }
      return timeB.compareTo(timeA);
    });

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
