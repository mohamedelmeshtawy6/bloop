import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/chat_repository.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import '../view_models/chat_cubit.dart';
import 'widgets/centered_message.dart';
import 'widgets/chat_widgets.dart';
import 'widgets/user_widgets.dart';

/// A conversation with one person: messages and a box to write new ones.
class ChatView extends StatefulWidget {
  const ChatView({super.key});

  /// Opens the chat between [me] and [other] with its own [ChatCubit].
  static Route<void> route({
    required UserProfile me,
    required UserProfile other,
  }) => MaterialPageRoute(
    builder: (context) => BlocProvider(
      create: (context) =>
          ChatCubit(context.read<ChatRepository>(), me: me, other: other),
      child: const ChatView(),
    ),
  );

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text;
    if (text.trim().isEmpty) return;
    // Not awaited: the message appears right away as "sending".
    context.read<ChatCubit>().send(text);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ChatCubit, ChatState>(
      listenWhen: (previous, current) =>
          previous.sendErrorCount != current.sendErrorCount,
      listener: (context, state) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Message not sent. ${state.sendError}'),
            behavior: SnackBarBehavior.floating,
          ),
        ),
      child: Scaffold(
        appBar: AppBar(titleSpacing: 0, title: const _ChatTitle()),
        body: Column(
          children: [
            const Expanded(child: _MessageList()),
            _Composer(controller: _text, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _ChatTitle extends StatelessWidget {
  const _ChatTitle();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChatCubit>();
    // Rebuild when the chat loads, in case the person changed their name.
    final other = context.select((ChatCubit c) => c.otherProfile);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showUserProfileSheet(context, other),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            UserAvatar(name: other.name, seed: cubit.other.id, radius: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    other.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    other.handle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChatCubit>();

    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        switch (state.status) {
          case ChatStatus.loading:
            return const Center(child: CircularProgressIndicator());
          case ChatStatus.failure:
            return CenteredMessage(
              icon: Icons.cloud_off_rounded,
              title: 'Couldn\'t load messages',
              body: state.errorMessage ?? '',
              action: FilledButton.tonal(
                onPressed: cubit.retry,
                style: FilledButton.styleFrom(minimumSize: const Size(140, 48)),
                child: const Text('Try again'),
              ),
            );
          case ChatStatus.ready when state.messages.isEmpty:
            final other = cubit.otherProfile;
            return CenteredMessage(
              avatar: UserAvatar(name: other.name, seed: other.id, radius: 40),
              title: 'Say hi to ${other.name} 👋',
              body:
                  'This is the start of your conversation with '
                  '${other.handle}.',
            );
          case ChatStatus.ready:
            final messages = state.messages;
            return ListView.builder(
              // Newest at the bottom, and the list starts scrolled there.
              reverse: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              itemCount: messages.length + (state.hasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == messages.length) {
                  // Only built when scrolled near the top.
                  return _LoadOlder(onShown: cubit.loadMore);
                }
                return _MessageRow(
                  message: messages[index],
                  newer: index > 0 ? messages[index - 1] : null,
                  older: index + 1 < messages.length
                      ? messages[index + 1]
                      : null,
                  isFirstLoaded: index == messages.length - 1 && !state.hasMore,
                  myId: cubit.me.id,
                );
              },
            );
        }
      },
    );
  }
}

/// A message, with a day heading above it when it starts a new day.
class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.newer,
    required this.older,
    required this.isFirstLoaded,
    required this.myId,
  });

  final Message message;
  final Message? newer;
  final Message? older;

  /// The oldest message in the chat, which always gets a day heading.
  final bool isFirstLoaded;
  final String myId;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final time = message.sentAt ?? now;
    final olderTime = older == null ? null : (older!.sentAt ?? now);
    final startsDay =
        (olderTime == null && isFirstLoaded) ||
        (olderTime != null && !isSameDay(olderTime, time));
    final newerTime = newer == null ? null : (newer!.sentAt ?? now);

    // Messages in a row from the same person on the same day sit closer
    // together, and only the last one gets a tail.
    final endsRun =
        newer == null ||
        newer!.senderId != message.senderId ||
        !isSameDay(newerTime!, time);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (startsDay) DayDivider(day: time),
        Padding(
          padding: EdgeInsets.only(bottom: endsRun ? 10 : 3),
          child: MessageBubble(
            message: message,
            isMine: message.senderId == myId,
            tail: endsRun,
          ),
        ),
      ],
    );
  }
}

/// A spinner at the top of the list that asks for older messages as soon
/// as it scrolls into view.
class _LoadOlder extends StatefulWidget {
  const _LoadOlder({required this.onShown});

  final VoidCallback onShown;

  @override
  State<_LoadOlder> createState() => _LoadOlderState();
}

class _LoadOlderState extends State<_LoadOlder> {
  @override
  void initState() {
    super.initState();
    // Not during build: loading more changes the state being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onShown());
  }

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(16),
    child: Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      ),
    ),
  );
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.onSend});

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ChatCubit>();
    final canSend = context.select((ChatCubit c) => c.state.canSend);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(cubit.maxMessageLength),
                ],
                decoration: InputDecoration(
                  hintText: 'Message',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // The send button lights up once there is something to send.
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => IconButton.filled(
                tooltip: 'Send',
                iconSize: 22,
                style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: canSend && controller.text.trim().isNotEmpty
                    ? onSend
                    : null,
                icon: const Icon(Icons.send_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
