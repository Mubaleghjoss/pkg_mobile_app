import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../shared/widgets/message_bubble.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../auth/application/auth_controller.dart';
import '../data/chat_models.dart';

final chatContactsProvider = FutureProvider<List<ChatContact>>((ref) async {
  final session = ref.watch(authControllerProvider.select((a) => a.session));
  if (session == null || session.isExpired) return const [];
  final result = await ref.watch(chatRepositoryProvider).contacts();
  if (!result.ok || result.data == null) throw Exception(result.error ?? 'Gagal memuat kontak');
  return result.data!;
}, retry: (_, _) => null);

class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, this.thread});
  final String? thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(chatContactsProvider);
    final session = ref.watch(authControllerProvider.select((a) => a.session));
    if (contacts is AsyncData<List<ChatContact>> && thread != null) {
      for (final contact in contacts.value) {
        if ('${contact.type}:${contact.id}' == thread) {
          return ChatConversationScreen(key: ValueKey((session, thread)), contact: contact);
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: contacts.when(
        skipLoadingOnRefresh: false,
        loading: () => const PkgLoadingRows(label: 'Memuat kontak'),
        error: (_, _) => _ChatError(retry: () => ref.invalidate(chatContactsProvider)),
        data: (items) => PkgRefresh(
          onRefresh: () async {
            try {
              final pending = ref.refresh(chatContactsProvider.future);
              await pending;
            } catch (_) { /* _ChatError */ }
          },
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 760),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PkgHero(title: 'Pesan pribadi', subtitle: items.isEmpty ? 'Belum ada kontak.' : '${items.length} kontak • Pilih untuk mulai mengobrol'),
                  if (thread != null) _ChatError(retry: () => ref.invalidate(chatContactsProvider)),
                  const SizedBox(height: 12),
                ]);
              }
              final contact = items[index - 1];
              final id = ('contact', contact.type, contact.id);
              return PkgStagger(key: ValueKey(id), id: id, index: index - 1,
                child: PkgPress(child: Card(child: ListTile(
                leading: _avatar(contact),
                title: Text(contact.name),
                subtitle: Text(contact.subtitle ?? contact.type),
                trailing: const Icon(Icons.chat_bubble_outline),
                onTap: () => context.push(Uri(path: '/chat', queryParameters: {'thread': '${contact.type}:${contact.id}'}).toString()),
              ))));
            },
          ),
        ),
      ),
    );
  }
}

Widget _avatar(ChatContact contact) => PkgHeroLink(
  tag: ('contact', contact.type, contact.id),
  child: CircleAvatar(child: Text(contact.name.trim().isEmpty ? '?' : contact.name.trim().characters.first.toUpperCase())),
);

class _ChatError extends StatelessWidget {
  const _ChatError({required this.retry});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(children: [
      const Icon(Icons.chat_outlined, size: 40),
      const Text('Percakapan tidak tersedia. Periksa koneksi dan akses kontak.', textAlign: TextAlign.center),
      Wrap(children: [
        TextButton(onPressed: retry, child: const Text('Coba lagi')),
        TextButton(onPressed: () => context.push('/notifications'), child: const Text('Buka notifikasi')),
      ]),
    ]),
  );
}

class ChatConversationScreen extends ConsumerStatefulWidget {
  const ChatConversationScreen({super.key, required this.contact});
  final ChatContact contact;

  @override
  ConsumerState<ChatConversationScreen> createState() => _ChatConversationScreenState();
}

class _ChatConversationScreenState extends ConsumerState<ChatConversationScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController(keepScrollOffset: false);
  List<ChatMessage> _messages = const [];
  bool _loading = false, _sending = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _sending) return;
    final session = ref.read(authControllerProvider).session;
    setState(() => _loading = true);
    final repo = ref.read(chatRepositoryProvider);
    final contact = widget.contact;
    final result = await repo.messages(type: contact.type, targetId: contact.id);
    if (!mounted || !identical(session, ref.read(authControllerProvider).session)) return;
    setState(() {
      _loading = false;
      _failed = !result.ok || result.data == null;
      _messages = _failed ? const [] : result.data!;
    });
    if (!_failed && session != null && !session.isExpired && ModalRoute.of(context)?.isCurrent != false) {
      await repo.markRead(type: contact.type, targetId: contact.id);
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending || _loading || _failed) return;
    final session = ref.read(authControllerProvider).session;
    if (session == null || session.isExpired) return;
    setState(() => _sending = true);
    final result = await ref.read(chatRepositoryProvider).send(
      type: widget.contact.type, targetId: widget.contact.id, message: text,
    );
    if (!mounted || !identical(session, ref.read(authControllerProvider).session)) return;
    setState(() => _sending = false);
    if (result.ok && result.data != null) {
      PkgMotion.haptic(context, success: true);
      if (_controller.text.trim() == text) _controller.clear();
      setState(() => _messages = [..._messages, result.data!]);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error ?? 'Gagal mengirim pesan')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () {
          if (context.canPop()) { context.pop(); } else { context.go('/chat'); }
        }),
        title: Row(children: [
          _avatar(widget.contact), const SizedBox(width: 10),
          Expanded(child: Text(widget.contact.name, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [IconButton(tooltip: 'Muat ulang', onPressed: _loading || _sending ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(children: [
          Expanded(child: _loading ? const PkgLoadingRows(label: 'Memuat pesan')
            : _failed ? Center(child: _ChatError(retry: _load))
            : _messages.isEmpty ? const Center(child: Text('Belum ada pesan. Mulai percakapan.'))
            : ListView.builder(
                reverse: true, controller: _scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16), itemCount: _messages.length,
                itemBuilder: (_, index) {
                  final message = _messages[_messages.length - 1 - index];
                  final id = ('message', widget.contact.type, widget.contact.id, message.id);
                  return PkgStagger(key: ValueKey(id), index: index, id: id,
                    child: MessageBubble(mine: message.isMine, sender: message.senderName,
                      time: message.createdAt, text: message.message));
                },
              )),
          if (!_failed && !_loading) Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _controller, textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(), decoration: const InputDecoration(hintText: 'Tulis pesan'))),
              const SizedBox(width: 8),
              PkgPress(enabled: !_sending, child: IconButton.filled(
                tooltip: _sending ? 'Mengirim' : 'Kirim', onPressed: _sending ? null : _send,
                icon: PkgSwap(child: !_sending ? const Icon(Icons.send, key: ValueKey('send'))
                  : PkgMotion.enabled(context) ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.hourglass_top, key: ValueKey('busy'))),
              )),
            ]),
          ),
        ]),
      ))),
    );
  }
}
