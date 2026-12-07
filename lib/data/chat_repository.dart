import '../models/chat.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import 'app_exception.dart';

/// Thrown by a [ChatRepository] with a message that is safe to show the user.
class ChatRepositoryException extends AppException {
  const ChatRepositoryException(super.message);
}

/// Conversations and their messages. View models depend on this interface,
/// so they can be tested with a fake.
abstract interface class ChatRepository {
  /// The chats [uid] is in, most recent first.
  Stream<List<Chat>> watchChats(String uid);

  /// The chat with [chatId], or null while nobody has sent a message yet.
  Stream<Chat?> watchChat(String chatId);

  /// The latest [limit] messages in [chatId], newest first.
  Stream<List<Message>> watchMessages(String chatId, {required int limit});

  /// Sends [text] from [sender]. Pass [newChatWith] (the other person) when
  /// the chat doesn't exist yet, so it is created with this first message.
  Future<void> sendMessage({
    required String chatId,
    required UserProfile sender,
    required String text,
    UserProfile? newChatWith,
  });

  /// Records that [uid] has seen everything in [chatId] up to now.
  Future<void> markRead({required String chatId, required String uid});
}
