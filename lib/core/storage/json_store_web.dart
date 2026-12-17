import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import 'json_store.dart';

Future<JsonStore> openStore() async => WebStore(await SharedPreferences.getInstance(), await _openFiles());

const _table = 'files';

Future<T> _done<T>(web.IDBRequest request, T Function(JSAny? result) read) {
  final result = Completer<T>();
  request.onsuccess = ((web.Event _) => result.complete(read(request.result))).toJS;
  request.onerror = ((web.Event _) => result.completeError(StateError('Browser storage failed.'))).toJS;
  return result.future;
}

/// Null when the browser does not offer IndexedDB, as in some private windows.
Future<web.IDBDatabase?> _openFiles() async {
  try {
    final request = web.window.indexedDB.open('youbtech', 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore(_table);
    }).toJS;
    return await _done(request, (r) => r as web.IDBDatabase).timeout(const Duration(seconds: 5));
  } catch (_) {
    return null;
  }
}

/// Documents live in local storage. Attachments and generated images (`att_`
/// keys) live in IndexedDB, which has far more room.
class WebStore implements JsonStore {
  WebStore(this.prefs, this.files);
  final SharedPreferences prefs;
  final web.IDBDatabase? files;
  static const _p = 'ybt.';
  final _sizes = <String, int>{};

  bool _isFile(String key) => files != null && key.startsWith('att_');

  web.IDBObjectStore _objects([String mode = 'readonly']) => files!.transaction(_table.toJS, mode).objectStore(_table);

  Future<String?> _text(String key) async {
    if (_isFile(key)) {
      final found = await _done(_objects().get(key.toJS), (r) => (r as JSString?)?.toDart);
      if (found != null) return found;
    }
    // Also finds attachments saved by earlier versions.
    return prefs.getString('$_p$key');
  }

  /// Completes once the change is committed, so a full disk is reported.
  Future<void> _change(void Function(web.IDBObjectStore) change) {
    final done = Completer<void>();
    final transaction = files!.transaction(_table.toJS, 'readwrite');
    void fail(web.Event _) {
      if (!done.isCompleted) done.completeError(StateError('Browser storage is full.'));
    }

    transaction.oncomplete = ((web.Event _) => done.complete()).toJS;
    transaction.onerror = fail.toJS;
    transaction.onabort = fail.toJS;
    change(transaction.objectStore(_table));
    return done.future;
  }

  @override
  Future<dynamic> read(String key) async {
    final text = await _text(key);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value) async {
    final text = jsonEncode(value);
    if (_isFile(key)) {
      await _change((s) => s.put(text.toJS, key.toJS));
      _sizes[key] = text.length;
      return;
    }
    final ok = await prefs.setString('$_p$key', text);
    if (!ok) throw StateError('Browser storage is full.');
  }

  @override
  Future<void> delete(String key) async {
    if (_isFile(key)) {
      await _change((s) => s.delete(key.toJS));
      _sizes.remove(key);
    }
    await prefs.remove('$_p$key');
  }

  @override
  Future<List<String>> keys() async => {
        for (final k in prefs.getKeys())
          if (k.startsWith(_p)) k.substring(_p.length),
        if (files != null)
          ...await _done(_objects().getAllKeys(),
              (r) => [for (final k in (r as JSArray).toDart) (k as JSString).toDart]),
      }.toList();

  @override
  Future<int> sizeOf(String key) async => _sizes[key] ?? (await _text(key))?.length ?? 0;
}
