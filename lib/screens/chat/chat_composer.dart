import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../../core/theme/app_theme.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/common.dart';
import 'attachment_sheet.dart';
import 'image_actions.dart';

class ChatComposer extends ConsumerStatefulWidget {
  const ChatComposer({super.key});
  @override
  ConsumerState<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends ConsumerState<ChatComposer> {
  final _text = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _onKey);
  String? _chatId;
  Timer? _draftTimer;

  @override
  void dispose() {
    _draftTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final enter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    // Touch keyboards keep Enter as a newline; Shift+Enter always does.
    if (!enter ||
        event is! KeyDownEvent ||
        isTouchPlatform ||
        HardwareKeyboard.instance.isShiftPressed ||
        !_text.value.composing.isCollapsed ||
        !ref.read(settingsProvider).flag('enterToSend')) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  void _changed(String value) {
    final chat = ref.read(chatProvider);
    if (chat.current.meta.draft == value) return;
    chat.setDraft(value);
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(seconds: 1), chat.saveDraft);
    setState(() {});
  }

  Future<void> _send() async {
    final chat = ref.read(chatProvider);
    final voice = ref.read(voiceProvider);
    if (voice.listening) await voice.stopListening();
    final text = _text.text;
    if (text.trim().isEmpty && chat.pending.isEmpty) return;
    if (chat.busy || ref.read(providersProvider).selected == null) {
      await chat.send(text); // shows the reason
      return;
    }
    _text.clear();
    await chat.send(text);
  }

  Future<void> _dictate() async {
    final voice = ref.read(voiceProvider);
    if (voice.listening) return voice.stopListening();
    final prefix = _text.text.isEmpty ? '' : '${_text.text.trimRight()} ';
    try {
      final error = await voice.startListening((words) => _text.text = '$prefix$words');
      if (error != null) ref.read(chatProvider).setNotice(error);
    } catch (e) {
      ref.read(chatProvider).setNotice('Voice input failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final settings = ref.watch(settingsProvider);
    final voice = ref.watch(voiceProvider);
    final model = ref.watch(providersProvider).selected;
    final images = model?.generatesImages ?? false;
    final theme = context.theme;
    if (_chatId != chat.current.id) {
      _chatId = chat.current.id;
      final draft = settings.flag('rememberDraft') ? chat.current.meta.draft : '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _text.text = draft;
      });
    }
    final canSend = _text.text.trim().isNotEmpty || chat.pending.isNotEmpty;
    final lines = settings.num_('composerLines').round();

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: settings.num_('chatWidth') + 28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (chat.memorySuggestion != null)
              _Card(children: [
                const Icon(FLucideIcons.brain, size: 16),
                Expanded(child: Text('Remember "${chat.memorySuggestion}"?', style: theme.typography.body.sm)),
                SmallButton('Save', () => chat.resolveSuggestion(true), variant: FButtonVariant.primary),
                SmallButton('Dismiss', () => chat.resolveSuggestion(false)),
              ]),
            if (chat.notice != null)
              _Card(children: [
                const Icon(FLucideIcons.info, size: 16),
                Expanded(child: Text(chat.notice!, style: theme.typography.body.sm)),
                IconBtn(FLucideIcons.x, 'Dismiss', () => chat.setNotice(null)),
              ]),
            if (chat.pending.isNotEmpty)
              SizedBox(
                height: 64,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final a in chat.pending)
                    _Pending(a, preview: settings.flag('attachmentPreviews'), onRemove: () => chat.removeAttachment(a)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4, left: 4),
              child: Row(children: [
                Flexible(child: Muted(model?.name ?? 'No model selected')),
                if (images) ...[
                  const SizedBox(width: 8),
                  SmallButton('Shape: ${settings.str('imageShape')}', () => showImageShapeSheet(context),
                      icon: FLucideIcons.crop),
                ] else if (chat.tool != null) ...[
                  const SizedBox(width: 8),
                  SmallButton(chat.tool!.$1, () => chat.setTool(null), icon: FLucideIcons.x),
                ],
              ]),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.end, spacing: 4, children: [
              IconBtn(FLucideIcons.plus, 'Add attachment', () => showAttachmentSheet(context),
                  variant: FButtonVariant.outline),
              Expanded(
                child: FTextField(
                  control: .managed(controller: _text, onChange: (v) => _changed(v.text)),
                  focusNode: _focus,
                  hint: voice.listening
                      ? 'Listening…'
                      : (images ? 'Describe an image' : 'Message You B Tech AI'),
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 1,
                  maxLines: lines,
                ),
              ),
              if (settings.flag('voiceInput'))
                IconBtn(voice.listening ? FLucideIcons.micOff : FLucideIcons.mic,
                    voice.listening ? 'Stop voice input' : 'Voice input', _dictate,
                    variant: voice.listening ? FButtonVariant.secondary : FButtonVariant.ghost),
              AnimatedSwitcher(
                duration: settings.motion('animMessage', 180),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: chat.generatingHere
                    ? IconBtn(FLucideIcons.square, 'Stop generating', chat.stop,
                        key: const ValueKey('stop'), variant: FButtonVariant.primary)
                    : IconBtn(FLucideIcons.arrowUp, 'Send message', canSend && !chat.busy ? _send : null,
                        key: const ValueKey('send'), variant: FButtonVariant.primary),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
            color: context.theme.colors.muted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.theme.colors.border)),
        child: Row(spacing: 8, children: children),
      );
}

class _Pending extends StatelessWidget {
  const _Pending(this.attachment, {required this.preview, required this.onRemove});
  final Attachment attachment;
  final bool preview;
  final VoidCallback onRemove;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 8, bottom: 6),
        padding: const EdgeInsets.only(left: 6),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10), border: Border.all(color: context.theme.colors.border)),
        child: Row(spacing: 6, children: [
          if (preview && attachment.kind == AttachmentKind.image && attachment.bytes != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.memory(attachment.bytes!,
                  width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(FLucideIcons.image)),
            )
          else
            const Icon(FLucideIcons.paperclip, size: 18),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(attachment.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.theme.typography.body.sm),
          ),
          IconBtn(FLucideIcons.x, 'Remove attachment', onRemove),
        ]),
      );
}
