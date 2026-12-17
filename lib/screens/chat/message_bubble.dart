import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart' show SelectionArea;

import '../../core/theme/app_theme.dart';
import '../../core/utilities/files.dart';
import '../../features/state/app_providers.dart';
import '../../models/chat.dart';
import '../../widgets/brand.dart';
import '../../widgets/common.dart';
import '../../widgets/markdown_view.dart';
import 'chat_actions.dart';
import 'image_actions.dart';
import 'message_actions_sheet.dart';

class MessageBubble extends ConsumerStatefulWidget {
  const MessageBubble({super.key, required this.message, required this.streaming});
  final ChatMessage message;
  final bool streaming;
  @override
  ConsumerState<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends ConsumerState<MessageBubble> {
  bool _selecting = false;
  bool _showReasoning = false;
  String _selection = '';
  late final bool _fresh = DateTime.now().difference(widget.message.createdAt).inSeconds < 2;

  Future<void> _actions() async {
    if (_selecting) return;
    final select = await showMessageActions(context, widget.message);
    if (select && mounted) setState(() => _selecting = true);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final s = ref.watch(settingsProvider);
    final voice = ref.watch(voiceProvider);
    final chat = ref.read(chatProvider);
    final theme = context.theme;
    final app = resolveColors(s, theme.colors.brightness);
    final compact = s.flag('compact');
    final radius = Radius.circular(s.num_('radius'));
    final right = m.isUser && s.str('messageAlign') == 'Split';
    final model = m.modelId;

    Widget body;
    if (m.isUser) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (m.attachments.isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [for (final a in m.attachments) _AttachmentChip(a)]),
        if (m.attachments.isNotEmpty && m.content.isNotEmpty) const SizedBox(height: 8),
        if (m.content.isNotEmpty)
          Text(m.content, style: messageStyle(context, ref).copyWith(color: onColor(app.userBubble))),
      ]);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (m.reasoning.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: SmallButton(_showReasoning ? 'Hide reasoning' : 'Show reasoning',
                () => setState(() => _showReasoning = !_showReasoning),
                variant: FButtonVariant.ghost),
          ),
          if (_showReasoning) Padding(padding: const EdgeInsets.only(bottom: 8), child: Muted(m.reasoning)),
        ],
        if (widget.streaming && m.content.isEmpty && m.attachments.isEmpty) ...[
          Align(alignment: Alignment.centerLeft, child: TypingIndicator(animate: s.animate('animTyping'))),
          if (ref.read(providersProvider).model('${m.providerId}::${m.modelId}')?.generatesImages ?? false)
            const Muted('Creating image. This can take a few minutes.'),
        ] else if (m.content.isNotEmpty)
          MarkdownView(
            widget.streaming ? '${m.content} ▍' : m.content,
            onRegenerate: widget.streaming ? null : () => regenerateAfterConfirm(context, m),
          ),
        for (final a in m.attachments)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(alignment: Alignment.centerLeft, child: _GeneratedImage(m, a, key: ValueKey(a.id))),
          ),
        if (m.error != null)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10), border: Border.all(color: theme.colors.destructive)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              Text(m.error!, style: theme.typography.body.sm.copyWith(color: theme.colors.destructive)),
              SmallButton('Retry', () => regenerateAfterConfirm(context, m), icon: FLucideIcons.refreshCw),
            ]),
          ),
        if (m.finishReason == 'stopped') const Muted('Stopped'),
      ]);
    }

    if (_selecting) {
      body = SelectionArea(onSelectionChanged: (v) => _selection = v?.plainText ?? '', child: body);
    }

    final decorated = m.isUser
        ? Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 7 : 10),
            decoration: BoxDecoration(
                color: app.userBubble,
                borderRadius: BorderRadius.all(radius).copyWith(bottomRight: right ? const Radius.circular(4) : null)),
            child: body,
          )
        : s.str('assistantStyle') == 'Card'
            ? Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: theme.colors.card,
                    borderRadius: BorderRadius.all(radius),
                    border: Border.all(color: theme.colors.border)),
                child: body,
              )
            : body;

    final meta = [
      if (!m.isUser && s.flag('modelLabel') && model != null) model,
      if (s.flag('timestamps')) formatTime(m.createdAt),
      if (!m.isUser && s.flag('showTokens') && m.completionTokens != null)
        '${m.promptTokens ?? '?'} in / ${m.completionTokens} out tokens',
      if (!m.isUser && s.flag('showCost') && m.cost != null) '~\$${m.cost!.toStringAsFixed(5)}',
      if (!m.isUser && s.flag('showMeta') && m.providerId != null) 'provider ${m.providerId}',
      if (!m.isUser && s.flag('showMeta') && m.finishReason != null) 'finish: ${m.finishReason}',
      if (m.favorite) 'Saved',
      if (m.reported) 'Reported',
    ].join(' · ');

    Widget column = Column(
      crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: _selecting ? null : _actions,
          onSecondaryTap: _selecting ? null : _actions,
          child: m.isUser
              ? FractionallySizedBox(
                  widthFactor: .86,
                  child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: decorated),
                )
              : SizedBox(width: double.infinity, child: decorated),
        ),
        if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Muted(meta)),
        if (_selecting)
          Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            SmallButton('Copy selected', () {
              if (_selection.isEmpty) return toast(context, 'Highlight some text first');
              copyText(_selection);
              toast(context, 'Copied');
            }, icon: FLucideIcons.copy),
            SmallButton('Done', () => setState(() => _selecting = false)),
          ])
        else if (!m.isUser && !widget.streaming)
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (m.content.isNotEmpty)
              IconBtn(FLucideIcons.copy, 'Copy response', () {
                copyText(m.content);
                toast(context, 'Copied');
              }),
            IconBtn(FLucideIcons.refreshCw, 'Regenerate', () => regenerateAfterConfirm(context, m)),
            if (m.content.isNotEmpty)
              IconBtn(
                voice.speakingId == m.id ? FLucideIcons.volumeX : FLucideIcons.volume2,
                voice.speakingId == m.id ? 'Stop reading' : 'Read aloud',
                () => voice.speakingId == m.id ? voice.stopSpeaking() : voice.speak(m.id, m.content),
              ),
            if (chat.current.messages.lastOrNull == m && m.content.isNotEmpty && m.attachments.isEmpty && const {'length', 'max_tokens', 'MAX_TOKENS', 'stopped'}.contains(m.finishReason))
              SmallButton('Continue', () => chat.continueReply(m)),
            IconBtn(FLucideIcons.ellipsis, 'Message actions', _actions),
          ])
        else if (m.isUser)
          IconBtn(FLucideIcons.ellipsis, 'Message actions', _actions),
      ],
    );

    if (!m.isUser && s.flag('avatars')) {
      column = Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: BrandMark(size: 26)),
        Expanded(child: column),
      ]);
    }

    Widget result = Container(
      padding: EdgeInsets.symmetric(vertical: s.num_('spacing') * (compact ? .25 : .5)),
      decoration: s.flag('separators') ? BoxDecoration(border: Border(bottom: BorderSide(color: theme.colors.border))) : null,
      child: column,
    );
    if (_fresh) {
      result = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: s.motion('animMessage', 260),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: child)),
        child: result,
      );
    }
    return result;
  }
}

class _AttachmentChip extends ConsumerStatefulWidget {
  const _AttachmentChip(this.attachment);
  final Attachment attachment;
  @override
  ConsumerState<_AttachmentChip> createState() => _AttachmentChipState();
}

class _AttachmentChipState extends ConsumerState<_AttachmentChip> {
  late final Future<void> _load = widget.attachment.kind == AttachmentKind.image
      ? ref.read(chatProvider).loadBytes(widget.attachment)
      : Future.value();

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    return FutureBuilder<void>(
      future: _load,
      builder: (context, _) => a.kind == AttachmentKind.image && a.bytes != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(a.bytes!,
                  width: 140, height: 140, fit: BoxFit.cover, errorBuilder: (_, _, _) => FBadge(child: Text(a.name))),
            )
          : FBadge(variant: .outline, child: Text(a.name, overflow: TextOverflow.ellipsis)),
    );
  }
}

/// An image in a reply, shown inline with its actions underneath.
class _GeneratedImage extends ConsumerStatefulWidget {
  const _GeneratedImage(this.message, this.attachment, {super.key});
  final ChatMessage message;
  final Attachment attachment;
  @override
  ConsumerState<_GeneratedImage> createState() => _GeneratedImageState();
}

class _GeneratedImageState extends ConsumerState<_GeneratedImage> {
  late final Future<void> _load = ref.read(chatProvider).loadBytes(widget.attachment);

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    return FutureBuilder<void>(
      future: _load,
      builder: (context, snapshot) {
        final bytes = a.bytes;
        if (bytes == null) {
          return snapshot.connectionState == ConnectionState.done
              ? Muted('${a.name} is no longer stored on this device.')
              : const FCircularProgress();
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (a.kind == AttachmentKind.image)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 512, maxHeight: 512),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    semanticLabel: 'Generated image',
                    errorBuilder: (_, _, _) => Muted('${a.name} cannot be displayed. You can still save it.')),
              ),
            )
          else
            Muted('${a.name} cannot be displayed here. You can still save it.'),
          Row(mainAxisSize: MainAxisSize.min, children: [
            IconBtn(FLucideIcons.download, 'Save image', () => saveImage(context, a)),
            IconBtn(FLucideIcons.share2, 'Share image', () => shareImage(context, a)),
            if (a.kind == AttachmentKind.image)
              IconBtn(FLucideIcons.imagePlus, 'Edit this image', () => reuseImage(context, a)),
            IconBtn(FLucideIcons.trash2, 'Delete image', () async {
              if (await confirmSheet(context, 'Delete image?', 'It will be removed from this device.', 'Delete')) {
                await ref.read(chatProvider).removeFromMessage(widget.message, a);
              }
            }),
          ]),
        ]);
      },
    );
  }
}

/// Three dots shown while waiting for the first streamed text.
class TypingIndicator extends StatefulWidget {
  const TypingIndicator({super.key, this.animate = true});
  final bool animate;
  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Waiting for the response',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
              for (var i = 0; i < 3; i++)
                Opacity(
                  opacity: widget.animate ? .25 + .75 * (1 - (((_controller.value - i * .18) % 1) * 2 - 1).abs()) : .6,
                  child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: context.theme.colors.foreground, shape: BoxShape.circle)),
                ),
            ]),
          ),
        ),
      );
}
