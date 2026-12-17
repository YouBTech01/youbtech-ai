import 'package:flutter/widgets.dart';
import 'package:highlight/highlight.dart' show highlight, Node;

const _aliases = {'html': 'xml', 'js': 'javascript', 'ts': 'typescript', 'py': 'python', 'sh': 'bash', 'kt': 'kotlin'};
const _supported = {
  'xml', 'css', 'javascript', 'typescript', 'dart', 'python', 'java', 'kotlin', 'php', 'json', 'sql', 'bash', 'yaml',
  'markdown',
};

const _light = {
  'keyword': Color(0xFF8250DF), 'built_in': Color(0xFF0550AE), 'string': Color(0xFF116329),
  'number': Color(0xFF953800), 'literal': Color(0xFF953800), 'comment': Color(0xFF6E7781),
  'title': Color(0xFF0550AE), 'tag': Color(0xFF116329), 'name': Color(0xFF116329), 'attr': Color(0xFF0550AE),
  'attribute': Color(0xFF0550AE), 'selector-tag': Color(0xFF116329), 'selector-class': Color(0xFF953800),
  'type': Color(0xFF953800), 'meta': Color(0xFF6E7781),
};

const _dark = {
  'keyword': Color(0xFFD2A8FF), 'built_in': Color(0xFF79C0FF), 'string': Color(0xFF7EE787),
  'number': Color(0xFFFFA657), 'literal': Color(0xFFFFA657), 'comment': Color(0xFF8B949E),
  'title': Color(0xFF79C0FF), 'tag': Color(0xFF7EE787), 'name': Color(0xFF7EE787), 'attr': Color(0xFF79C0FF),
  'attribute': Color(0xFF79C0FF), 'selector-tag': Color(0xFF7EE787), 'selector-class': Color(0xFFFFA657),
  'type': Color(0xFFFFA657), 'meta': Color(0xFF8B949E),
};

TextSpan highlightSpan(String code, String language, TextStyle base, {required bool dark}) {
  final id = _aliases[language] ?? language;
  // Very large files stay plain so typing remains responsive.
  if (!_supported.contains(id) || code.length > 20000) return TextSpan(text: code, style: base);
  final theme = dark ? _dark : _light;
  TextSpan walk(Node node) {
    final style = node.className == null ? null : TextStyle(color: theme[node.className]);
    return node.value != null
        ? TextSpan(text: node.value, style: style)
        : TextSpan(style: style, children: [for (final c in node.children ?? const <Node>[]) walk(c)]);
  }

  try {
    final nodes = highlight.parse(code, language: id).nodes ?? const <Node>[];
    final span = TextSpan(style: base, children: [for (final n in nodes) walk(n)]);
    // The editor requires the spans to cover the text exactly.
    return span.toPlainText() == code ? span : TextSpan(text: code, style: base);
  } catch (_) {
    return TextSpan(text: code, style: base);
  }
}

String languageOfFile(String name) {
  final ext = name.split('.').last.toLowerCase();
  return switch (ext) { 'htm' || 'html' => 'html', 'js' => 'javascript', _ => ext };
}

class CodeController extends TextEditingController {
  CodeController({super.text, this.language = ''});
  String language;
  bool dark = false;
  bool enabled = true;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) => enabled
      ? highlightSpan(text, language, style ?? const TextStyle(), dark: dark)
      : TextSpan(text: text, style: style);
}
