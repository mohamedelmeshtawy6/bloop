import 'package:flutter/foundation.dart';

import 'message.dart';
import 'user_profile.dart';

/// A one-to-one conversation, as shown in the chat list.
@immutable
class Chat {
  const Chat({
    required this.id,
    required this.members,
    this.profiles = const {},
    this.lastMessage,
    this.updatedAt,
    this.readAt = const {},
  });

  /// The id of the chat between [a] and [b]: both user ids, sorted, joined
  /// by "_". The same two people always get the same chat, and the id alone
  /// tells the security rules who may read it.
  static String idFor(String a, String b) =>
      a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';

  final String id;

  /// The two user ids, sorted.
  final List<String> members;

  /// Each member's name and username when they last sent a message, so the
  /// chat list can show names without loading every profile.
  final Map<String, UserProfile> profiles;

  final Message? lastMessage;

  /// Null while the latest change is waiting for the server.
  final DateTime? updatedAt;

  /// When each member last opened the chat.
  final Map<String, DateTime> readAt;

  String otherMemberId(String me) =>
      members.firstWhere((id) => id != me, orElse: () => me);

  UserProfile profileOf(String uid) =>
      profiles[uid] ??
      UserProfile(id: uid, username: 'unknown', displayName: 'Unknown');

  /// When something last happened here. Null means "just now" (not yet
  /// confirmed by the server).
  DateTime? get lastActivity => lastMessage?.sentAt ?? updatedAt;

  /// Whether [uid] has a message from the other person they haven't seen.
  bool isUnreadFor(String uid) {
    final last = lastMessage;
    if (last == null || last.senderId == uid) return false;
    final read = readAt[uid];
    final sent = last.sentAt;
    if (read == null || sent == null) return true;
    return read.isBefore(sent);
  }
}
