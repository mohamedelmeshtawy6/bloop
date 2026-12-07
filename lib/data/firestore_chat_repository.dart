import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/chat.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import 'chat_repository.dart';

/// [ChatRepository] backed by Cloud Firestore.
///
/// Layout (see firestore.rules for who may write what):
/// * `chats/{uidA_uidB}`: `{members, profiles, lastMessage, updatedAt,
///   readAt}`. The id is both user ids, sorted (see [Chat.idFor]).
/// * `chats/{chatId}/messages/{id}`: `{senderId, text, sentAt}`.
///
/// A message and the chat's `lastMessage` are always written together in
/// one batch, so the chat list preview never disagrees with the messages.
class FirestoreChatRepository implements ChatRepository {
  FirestoreChatRepository({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _chats =>
      _db.collection('chats');

  CollectionReference<Map<String, dynamic>> _messages(String chatId) =>
      _chats.doc(chatId).collection('messages');

  @override
  Stream<List<Chat>> watchChats(String uid) => _guardStream(
    _chats
        .where('members', arrayContains: uid)
        .orderBy('updatedAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_toChat).toList()),
  );

  @override
  Stream<Chat?> watchChat(String chatId) => _guardStream(
    _chats
        .doc(chatId)
        .snapshots()
        .map((doc) => doc.exists ? _toChat(doc) : null),
  );

  @override
  Stream<List<Message>> watchMessages(String chatId, {required int limit}) =>
      _guardStream(
        _messages(chatId)
            .orderBy('sentAt', descending: true)
            .limit(limit)
            // Metadata changes tell us when a pending message is saved.
            .snapshots(includeMetadataChanges: true)
            .map(
              (snapshot) => [
                for (final doc in snapshot.docs)
                  _toMessage(
                    doc.id,
                    doc.data(),
                    pending: doc.metadata.hasPendingWrites,
                  ),
              ],
            ),
      );

  @override
  Future<void> sendMessage({
    required String chatId,
    required UserProfile sender,
    required String text,
    UserProfile? newChatWith,
  }) => _guard(() {
    final now = FieldValue.serverTimestamp();
    final messageRef = _messages(chatId).doc();
    final chatRef = _chats.doc(chatId);
    final lastMessage = {
      'id': messageRef.id,
      'senderId': sender.id,
      'text': text,
      'sentAt': now,
    };

    final batch = _db.batch()
      ..set(messageRef, {'senderId': sender.id, 'text': text, 'sentAt': now});

    if (newChatWith == null) {
      // Dotted paths change only the sender's own entries in the maps.
      batch.update(chatRef, {
        'lastMessage': lastMessage,
        'updatedAt': now,
        'profiles.${sender.id}': _profileCopy(sender),
        'readAt.${sender.id}': now,
      });
    } else {
      // Merge, so this also works if the other person created the chat a
      // moment ago.
      batch.set(chatRef, {
        'members': [sender.id, newChatWith.id]..sort(),
        'profiles': {
          sender.id: _profileCopy(sender),
          newChatWith.id: _profileCopy(newChatWith),
        },
        'lastMessage': lastMessage,
        'updatedAt': now,
        'readAt': {sender.id: now},
      }, SetOptions(merge: true));
    }
    return batch.commit();
  });

  @override
  Future<void> markRead({required String chatId, required String uid}) =>
      _guard(
        () => _chats.doc(chatId).update({
          'readAt.$uid': FieldValue.serverTimestamp(),
        }),
      );

  /// Exactly the profile's stored fields: the rules compare them with
  /// `users/{uid}`, so the chat can't show a made-up name.
  static Map<String, String> _profileCopy(UserProfile profile) => {
    'username': profile.username,
    'displayName': profile.displayName ?? '',
  };

  static Chat _toChat(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    final profiles = <String, UserProfile>{};
    for (final MapEntry(:key, :value) in _map(data['profiles']).entries) {
      final profile = _map(value);
      profiles[key] = UserProfile(
        id: key,
        username: profile['username'] as String? ?? '',
        displayName: profile['displayName'] as String?,
      );
    }
    final last = data['lastMessage'];
    return Chat(
      id: doc.id,
      members: [...(data['members'] as List? ?? const []).whereType<String>()],
      profiles: profiles,
      lastMessage: last is Map
          ? _toMessage(last['id'] as String? ?? '', _map(last))
          : null,
      updatedAt: _date(data['updatedAt']),
      readAt: {
        for (final MapEntry(:key, :value) in _map(data['readAt']).entries)
          key: ?_date(value),
      },
    );
  }

  static Message _toMessage(
    String id,
    Map<String, dynamic> data, {
    bool pending = false,
  }) => Message(
    id: id,
    senderId: data['senderId'] as String? ?? '',
    text: data['text'] as String? ?? '',
    sentAt: _date(data['sentAt']),
    pending: pending,
  );

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : const {};

  /// Pending server timestamps read as null.
  static DateTime? _date(Object? value) =>
      value is Timestamp ? value.toDate() : null;

  /// Runs [action] and turns Firestore errors into [ChatRepositoryException]s.
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FirebaseException catch (e) {
      throw _wrap(e);
    }
  }

  /// Turns Firestore errors in [stream] into [ChatRepositoryException]s.
  Stream<T> _guardStream<T>(Stream<T> stream) =>
      stream.handleError((Object error, StackTrace stackTrace) {
        if (error is FirebaseException) throw _wrap(error);
        Error.throwWithStackTrace(error, stackTrace);
      });

  static ChatRepositoryException _wrap(FirebaseException e) {
    debugPrint('Firestore error: ${e.code} ${e.message}');
    return ChatRepositoryException(switch (e.code) {
      'unavailable' =>
        'No internet connection. Check your connection and try again.',
      'permission-denied' => 'You don\'t have permission to do that.',
      'deadline-exceeded' => 'That took too long. Please try again.',
      _ => 'Something went wrong. Please try again.',
    });
  }
}
