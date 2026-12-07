import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/message.dart';

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Clock time in the user's format, e.g. "9:41 PM" or "21:41".
String formatClock(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Short time for the chat list: the clock time today, "Yesterday", or a
/// date for anything older.
String formatChatListTime(
  BuildContext context,
  DateTime time, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final localizations = MaterialLocalizations.of(context);
  if (isSameDay(time, today)) return formatClock(context, time);
  if (isSameDay(time, today.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  return time.year == today.year
      ? localizations.formatShortMonthDay(time)
      : localizations.formatShortDate(time);
}

/// Heading above each day's messages: "Today", "Yesterday" or a date.
String formatDayLabel(BuildContext context, DateTime day, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final localizations = MaterialLocalizations.of(context);
  if (isSameDay(day, today)) return 'Today';
  if (isSameDay(day, today.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  return day.year == today.year
      ? localizations.formatMediumDate(day)
      : localizations.formatFullDate(day);
}

/// One message. Mine sit on the right in the primary color; theirs on the
/// left. [tail] squares off the corner nearest the sender, for the last
/// message in a run from the same person.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    this.tail = true,
  });

  final Message message;
  final bool isMine;
  final bool tail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = isMine ? scheme.primary : scheme.surfaceContainerHighest;
    final foreground = isMine ? scheme.onPrimary : scheme.onSurface;
    const round = Radius.circular(20);
    const corner = Radius.circular(6);
    final time = formatClock(context, message.sentAt ?? DateTime.now());

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Material(
          color: background,
          borderRadius: BorderRadius.only(
            topLeft: round,
            topRight: round,
            bottomLeft: !isMine && tail ? corner : round,
            bottomRight: isMine && tail ? corner : round,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onLongPress: () => _copy(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 12, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: 1,
                    child: Text(
                      message.text,
                      style: TextStyle(color: foreground, fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        time,
                        style: TextStyle(
                          color: foreground.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                      ),
                      if (isMine) ...[
                        const SizedBox(width: 4),
                        Icon(
                          message.pending
                              ? Icons.schedule_rounded
                              : Icons.done_rounded,
                          size: 13,
                          color: foreground.withValues(alpha: 0.7),
                          semanticLabel: message.pending ? 'Sending' : 'Sent',
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: message.text));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Message copied'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

/// A small centered label that starts each day, e.g. "Today".
class DayDivider extends StatelessWidget {
  const DayDivider({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              formatDayLabel(context, day),
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}
