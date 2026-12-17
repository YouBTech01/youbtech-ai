import 'package:flutter/widgets.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';

import '../core/theme/app_theme.dart';
import '../core/utilities/documents.dart';
import '../core/utilities/files.dart';
import '../features/code_preview/highlighting.dart';
import '../features/state/app_providers.dart';
import '../features/state/workspace_controller.dart';
import 'common.dart';

TextStyle messageStyle(BuildContext context, WidgetRef ref) {
  final s = ref.watch(settingsProvider);
  return context.theme.typography.body.md.copyWith(
    color: context.theme.colors.foreground,
    fontSize: 15,
    height: s.num_('lineHeight'),
    fontWeight: messageWeight(s),
  );
}

class MarkdownView extends ConsumerWidget {
  const MarkdownView(this.text, {super.key, this.onRegenerate});
  final String text;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final base = messageStyle(context, ref);
    if (!s.flag('markdown')) return Text(text, style: base);
    final colors = context.theme.colors;
    final accent = resolveColors(s, colors.brightness).secondaryAccent;
    TextStyle heading(double size) =>
        base.copyWith(fontSize: 15 + (size - 15) * s.num_('headingScale'), fontWeight: FontWeight.w700, height: 1.3);
    final sheet = MarkdownStyleSheet(
      p: base,
      a: base.copyWith(color: accent, decoration: TextDecoration.underline),
      h1: heading(24),
      h2: heading(21),
      h3: heading(18),
      h4: heading(16),
      h5: heading(15),
      h6: heading(15),
      strong: const TextStyle(fontWeight: FontWeight.w700),
      em: const TextStyle(fontStyle: FontStyle.italic),
      del: const TextStyle(decoration: TextDecoration.lineThrough),
      listBullet: base,
      checkbox: base,
      code: base.copyWith(fontFamily: s.str('codeFont'), fontSize: s.num_('codeSize'), backgroundColor: colors.muted),
      blockquote: base.copyWith(color: colors.mutedForeground),
      blockquotePadding: const EdgeInsets.only(left: 12),
      blockquoteDecoration: BoxDecoration(border: Border(left: BorderSide(color: colors.border, width: 3))),
      tableHead: base.copyWith(fontWeight: FontWeight.w700),
      tableBody: base,
      tableBorder: TableBorder.all(color: colors.border),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: colors.border))),
      blockSpacing: 10,
    );
    final parts = splitMarkdown(text);
    final blocks = parts.whereType<CodeFence>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final part in parts)
          if (part is CodeFence)
            CodeBlock(part, siblings: blocks, onRegenerate: onRegenerate)
          else
            // Remote images are shown as their description, never fetched.
            MarkdownBody(
              data: part as String,
              styleSheet: sheet,
              imageBuilder: (uri, title, alt) => Text('[image: ${alt ?? uri.host}]', style: base),
              onTapLink: (label, href, title) {
                if (href == null) return;
                copyText(href);
                toast(context, 'Link copied: $href');
              },
            ),
      ],
    );
  }
}

class CodeBlock extends ConsumerWidget {
  const CodeBlock(this.block, {super.key, this.siblings = const [], this.onRegenerate});
  final CodeFence block;
  final List<CodeFence> siblings;
  final VoidCallback? onRegenerate;

  static const _web = {'html', 'css', 'javascript', 'js'};

  void _openWorkspace(WidgetRef ref) {
    // HTML, CSS and JavaScript from the same answer form one project.
    final blocks = _web.contains(block.language)
        ? [block, ...siblings.where((b) => !identical(b, block) && _web.contains(b.language) && b.language != block.language)]
        : [block];
    ref.read(workspaceProvider).show(Project.fromBlocks(blocks));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final colors = context.theme.colors;
    final dark = colors.brightness == Brightness.dark;
    final style = TextStyle(
        fontFamily: s.str('codeFont'), fontSize: s.num_('codeSize'), height: 1.45, color: colors.foreground);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
          color: colors.muted, borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
          child: Row(children: [
            Expanded(child: Muted(block.language.isEmpty ? 'code' : block.language)),
            IconBtn(FLucideIcons.copy, 'Copy code', () {
              copyText(block.code);
              toast(context, 'Code copied');
            }),
            IconBtn(FLucideIcons.download, 'Download file',
                () => saveText(fileNameFor(block.language), block.code)),
            if (onRegenerate != null) IconBtn(FLucideIcons.refreshCw, 'Regenerate code', onRegenerate),
            IconBtn(_web.contains(block.language) ? FLucideIcons.play : FLucideIcons.squarePen,
                _web.contains(block.language) ? 'Edit and run' : 'Edit code', () => _openWorkspace(ref)),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Text.rich(s.flag('highlight')
              ? highlightSpan(block.code, block.language, style, dark: dark)
              : TextSpan(text: block.code, style: style)),
        ),
      ]),
    );
  }
}
