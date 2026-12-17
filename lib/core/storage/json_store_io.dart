import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'json_store.dart';

Future<JsonStore> openStore() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/youbtech_ai');
  await dir.create(recursive: true);
  return FileStore(dir);
}

class FileStore implements JsonStore {
  FileStore(this.dir);
  final Directory dir;

  /// Serialises writes per key so two saves never share a temp file.
  final _pending = <String, Future<void>>{};

  File _file(String key) => File('${dir.path}/$key.json');

  Future<void> _queue(String key, Future<void> Function() task) {
    final next = (_pending[key] ?? Future<void>.value()).catchError((_) {}).then((_) => task());
    _pending[key] = next;
    return next;
  }

  @override
  Future<dynamic> read(String key) async {
    await _pending[key]?.catchError((_) {});
    final file = _file(key);
    if (!await file.exists()) return null;
    try {
      return jsonDecode(await file.readAsString());
    } on FormatException {
      // Keep the damaged file for manual recovery instead of overwriting it.
      await file.rename('${file.path}.corrupt');
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value) {
    final text = jsonEncode(value);
    return _queue(key, () async {
      final tmp = File('${_file(key).path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(_file(key).path);
    });
  }

  @override
  Future<void> delete(String key) => _queue(key, () async {
        if (await _file(key).exists()) await _file(key).delete();
      });

  @override
  Future<List<String>> keys() async => [
        await for (final e in dir.list())
          if (e is File && e.path.endsWith('.json'))
            e.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), ''),
      ];

  @override
  Future<int> sizeOf(String key) async => await _file(key).exists() ? await _file(key).length() : 0;
}
