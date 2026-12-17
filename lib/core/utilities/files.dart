import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../storage/json_store.dart';
import 'documents.dart';

Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));

/// Returns false when the user cancels the save picker.
Future<bool> saveBytes(String name, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(fileName: name, bytes: bytes);
  // Browsers download directly and report no location.
  return uri != null || const bool.fromEnvironment('dart.library.js_interop');
}

Future<bool> saveText(String name, String text) => saveBytes(name, utf8.encode(text));

/// Opens the system share sheet, or copies to the clipboard where there is none.
Future<bool> shareText(String text, {String? subject}) async {
  try {
    final result = await SharePlus.instance.share(ShareParams(text: text, subject: subject));
    if (result.status != ShareResultStatus.unavailable) return true;
  } catch (_) {
    // No share target on this platform.
  }
  await copyText(text);
  return false;
}

Future<(String, Uint8List)?> pickOneFile(List<String> extensions) async {
  final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
  return file == null ? null : (file.name, await file.readAsBytes());
}

String safeFileName(String title) {
  final clean = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '').trim();
  if (clean.isEmpty) return 'youbtech';
  return clean.length > 60 ? clean.substring(0, 60) : clean;
}

/// Every local document as a ZIP. Credentials live in secure storage and are
/// never included.
Future<Uint8List> createBackup(JsonStore store) async => zipFiles({
      for (final key in await store.keys()) '$key.json': jsonEncode(await store.read(key)),
    });

final _backupEntry = RegExp(
    r'^(settings|profile|memories|folders|models|providers|chat_index|(chat|att|project|catalog)_[A-Za-z0-9_-]+)\.json$');

/// Restores a backup. The whole file is validated before anything is written.
Future<int> restoreBackup(JsonStore store, Uint8List bytes) async {
  final entries = unzipTextFiles(bytes, maxFiles: 20000, maxTotal: 500 * 1024 * 1024);
  final decoded = <String, Object?>{
    for (final e in entries.entries)
      if (_backupEntry.hasMatch(e.key)) e.key.substring(0, e.key.length - 5): jsonDecode(e.value),
  };
  if (!decoded.containsKey('settings') && !decoded.containsKey('chat_index')) {
    throw const FormatException('This is not a You B Tech AI backup.');
  }
  // Provider endpoints decide where API keys are sent, so a backup file may not
  // change them.
  decoded.remove('providers');
  final index = <String, Map>{
    for (final m in [
      ...(await store.read('chat_index') as List? ?? const []),
      ...(decoded['chat_index'] as List? ?? const []),
    ])
      '${(m as Map)['id']}': m,
  };
  decoded['chat_index'] = index.values.toList();
  for (final e in decoded.entries) {
    await store.write(e.key, e.value);
  }
  return decoded.length;
}
