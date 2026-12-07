import 'package:flutter/foundation.dart';

/// One chat message.
@immutable
class Message {
  const Message({
    required this.id,
    required this.senderId,
    required this.text,
    this.sentAt,
    this.pending = false,
  });

  final String id;
  final String senderId;
  final String text;

  /// When the server received it. Null for a message that was just sent and
  /// isn't confirmed yet; treat that as "now".
  final DateTime? sentAt;

  /// True until the server has saved it (e.g. while offline).
  final bool pending;

  @override
  bool operator ==(Object other) =>
      other is Message &&
      other.id == id &&
      other.senderId == senderId &&
      other.text == text &&
      other.sentAt == sentAt &&
      other.pending == pending;

  @override
  int get hashCode => Object.hash(id, senderId, text, sentAt, pending);
}
