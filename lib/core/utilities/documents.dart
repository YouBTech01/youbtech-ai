import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../models/chat.dart';

const maxAttachmentBytes = 15 * 1024 * 1024;
const maxTextChars = 200000;

const _textExtensions = {
  'txt', 'md', 'csv', 'tsv', 'log', 'json', 'xml', 'yaml', 'yml', 'toml', 'ini', 'html', 'htm', 'css', 'scss',
  'js', 'mjs', 'ts', 'tsx', 'jsx', 'dart', 'py', 'java', 'kt', 'kts', 'php', 'sql', 'c', 'h', 'cpp', 'cs', 'go',
  'rs', 'rb', 'swift', 'sh', 'bat', 'ps1', 'gradle', 'properties', 'svg',
};

const _mimes = {
  'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'gif': 'image/gif', 'webp': 'image/webp',
  'pdf': 'application/pdf', 'wav': 'audio/wav', 'mp3': 'audio/mpeg', 'm4a': 'audio/mp4', 'ogg': 'audio/ogg',
  'flac': 'audio/flac', 'aac': 'audio/aac', 'mp4': 'video/mp4', 'mov': 'video/quicktime', 'webm': 'video/webm',
  'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
};

String extensionOf(String name) => name.contains('.') ? name.split('.').last.toLowerCase() : '';

/// Turns a picked file into an attachment. Text-like formats (and DOCX) are
/// read locally; images, PDF, audio and video stay binary.
Attachment attachmentFromBytes(String name, List<int> data) {
  if (data.length > maxAttachmentBytes) {
    throw FormatException('"$name" is larger than ${maxAttachmentBytes ~/ (1024 * 1024)} MB.');
  }
  final ext = extensionOf(name);
  final mime = _mimes[ext] ?? (_textExtensions.contains(ext) ? 'text/plain' : 'application/octet-stream');
  final bytes = data is Uint8List ? data : Uint8List.fromList(data);
  String? text;
  AttachmentKind kind;
  if (mime.startsWith('image/')) {
    kind = AttachmentKind.image;
  } else if (ext == 'pdf') {
    kind = AttachmentKind.pdf;
  } else if (mime.startsWith('audio/')) {
    kind = AttachmentKind.audio;
  } else if (mime.startsWith('video/')) {
    kind = AttachmentKind.video;
  } else if (ext == 'docx') {
    kind = AttachmentKind.text;
    text = docxText(bytes);
  } else {
    try {
      text = utf8.decode(bytes);
      if (text.contains('\u0000')) throw const FormatException();
      kind = AttachmentKind.text;
    } on FormatException {
      throw FormatException('"$name" is not a supported file type.');
    }
  }
  if (text != null && text.length > maxTextChars) text = '${text.substring(0, maxTextChars)}\n[truncated]';
  return Attachment(
      name: name, mime: mime, size: bytes.length, kind: kind, text: text, bytes: text == null ? bytes : null);
}

String _unescapeXml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _escapeXml(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String docxText(Uint8List bytes) {
  final entry = ZipDecoder().decodeBytes(bytes).findFile('word/document.xml');
  if (entry == null) throw const FormatException('This DOCX file has no readable text.');
  final xml = utf8.decode(entry.content as List<int>);
  final out = StringBuffer();
  for (final m in RegExp(r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>|</w:p>|<w:tab/>|<w:br/>').allMatches(xml)) {
    if (m[1] != null) {
      out.write(_unescapeXml(m[1]!));
    } else {
      out.write(m[0] == '<w:tab/>' ? '\t' : '\n');
    }
  }
  return out.toString().trim();
}

Uint8List buildDocx(String text) {
  final body = [
    for (final line in const LineSplitter().convert(text))
      '<w:p><w:r><w:t xml:space="preserve">${_escapeXml(line)}</w:t></w:r></w:p>',
  ].join();
  return zipFiles({
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
    'word/document.xml': '<?xml version="1.0" encoding="UTF-8"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>$body</w:body></w:document>',
  });
}

Uint8List zipFiles(Map<String, String> files) {
  final archive = Archive();
  for (final e in files.entries) {
    final data = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, data.length, data));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Reads the text files of a ZIP. Unsafe paths and binary files are skipped,
/// and the unpacked size is capped to guard against archive bombs.
Map<String, String> unzipTextFiles(Uint8List bytes, {int maxFiles = 500, int maxTotal = 40 * 1024 * 1024}) {
  final files = <String, String>{};
  var total = 0;
  for (final f in ZipDecoder().decodeBytes(bytes)) {
    if (!f.isFile) continue;
    final name = f.name.replaceAll('\\', '/');
    if (name.startsWith('/') || name.split('/').contains('..') || name.startsWith('__MACOSX/')) continue;
    total += f.size;
    if (total > maxTotal || files.length >= maxFiles) throw const FormatException('The ZIP file is too large.');
    try {
      files[name] = utf8.decode(f.content as List<int>);
    } on FormatException {
      continue;
    }
  }
  // Drop a single wrapping folder.
  if (files.isNotEmpty) {
    final first = files.keys.first.split('/').first;
    if (files.keys.every((k) => k.startsWith('$first/'))) {
      return {for (final e in files.entries) e.key.substring(first.length + 1): e.value};
    }
  }
  return files;
}

class CodeFence {
  CodeFence(this.language, this.code);
  final String language;
  final String code;
}

/// A markdown message split into prose and fenced code blocks. A block that is
/// still streaming (no closing fence) is returned as code too.
List<Object> splitMarkdown(String text) {
  final parts = <Object>[];
  final prose = <String>[];
  final code = <String>[];
  String? fence;
  var language = '';
  void flushProse() {
    if (prose.join('\n').trim().isNotEmpty) parts.add(prose.join('\n'));
    prose.clear();
  }

  for (final line in text.split('\n')) {
    final trimmed = line.trimLeft();
    if (fence == null) {
      final open = RegExp(r'^(`{3,}|~{3,})\s*([\w+#.-]*)').firstMatch(trimmed);
      if (open == null) {
        prose.add(line);
      } else {
        flushProse();
        fence = open[1];
        language = open[2]!.toLowerCase();
      }
    } else if (trimmed.startsWith(fence) && trimmed.replaceAll(fence[0], '').trim().isEmpty) {
      parts.add(CodeFence(language, code.join('\n')));
      code.clear();
      fence = null;
    } else {
      code.add(line);
    }
  }
  if (fence != null) parts.add(CodeFence(language, code.join('\n')));
  flushProse();
  return parts;
}

List<CodeFence> codeBlocks(String text) => splitMarkdown(text).whereType<CodeFence>().toList();

const languageExtensions = {
  'html': 'html', 'css': 'css', 'javascript': 'js', 'js': 'js', 'typescript': 'ts', 'ts': 'ts', 'dart': 'dart',
  'python': 'py', 'py': 'py', 'java': 'java', 'kotlin': 'kt', 'php': 'php', 'json': 'json', 'xml': 'xml',
  'sql': 'sql', 'bash': 'sh', 'sh': 'sh', 'yaml': 'yaml', 'markdown': 'md',
};

String fileNameFor(String language, [int index = 0]) {
  final n = index == 0 ? '' : '$index';
  return switch (languageExtensions[language] ?? 'txt') {
    'html' => 'index$n.html',
    'css' => 'style$n.css',
    'js' => 'script$n.js',
    final ext => 'snippet$n.$ext',
  };
}

String chatToMarkdown(Chat chat) => [
      '# ${chat.meta.title}',
      for (final m in chat.messages)
        '## ${m.isUser ? 'You' : 'Assistant${m.modelId == null ? '' : ' (${m.modelId})'}'}\n\n'
            '${m.content}${m.attachments.isEmpty ? '' : '\n\nAttachments: ${m.attachments.map((a) => a.name).join(', ')}'}',
    ].join('\n\n');
