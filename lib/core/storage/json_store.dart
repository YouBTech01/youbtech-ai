import 'json_store_io.dart' if (dart.library.js_interop) 'json_store_web.dart' as impl;

/// Local key -> JSON document storage. Native platforms use one file per key,
/// the web uses local storage and, for attachments, IndexedDB.
abstract class JsonStore {
  static Future<JsonStore> open() => impl.openStore();

  Future<dynamic> read(String key);
  Future<void> write(String key, Object? value);
  Future<void> delete(String key);
  Future<List<String>> keys();
  Future<int> sizeOf(String key);
}

/// In-memory store used by tests.
class MemoryStore implements JsonStore {
  final data = <String, Object?>{};
  @override
  Future<dynamic> read(String key) async => data[key];
  @override
  Future<void> write(String key, Object? value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<List<String>> keys() async => data.keys.toList();
  @override
  Future<int> sizeOf(String key) async => data[key]?.toString().length ?? 0;
}
