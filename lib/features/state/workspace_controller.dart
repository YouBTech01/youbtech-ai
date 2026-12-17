import 'package:flutter/foundation.dart';

import '../../core/storage/json_store.dart';
import '../../core/utilities/documents.dart';
import '../../models/chat.dart' show newId;

class Project {
  Project({String? id, required this.name, required this.files, Map<String, String>? original, DateTime? updatedAt})
      : id = id ?? newId(),
        original = original ?? Map.of(files),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String name;
  final Map<String, String> files;

  /// Snapshot used by "Reset".
  final Map<String, String> original;
  DateTime updatedAt;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'files': files, 'original': original, 'updated': updatedAt.toIso8601String()};

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        name: j['name'] as String,
        files: Map<String, String>.from(j['files'] as Map),
        original: Map<String, String>.from(j['original'] as Map? ?? j['files'] as Map),
        updatedAt: DateTime.tryParse(j['updated'] as String? ?? ''),
      );

  static Project starter(String name) => Project(name: name, files: {
        'index.html': '<!DOCTYPE html>\n<html>\n<head>\n  <link rel="stylesheet" href="style.css">\n</head>\n'
            '<body>\n  <h1>Hello, Developer!</h1>\n  <button id="go">Click me</button>\n'
            '  <script src="script.js"></script>\n</body>\n</html>\n',
        'style.css': 'body {\n  font-family: system-ui, sans-serif;\n  padding: 24px;\n}\n',
        'script.js': "document.getElementById('go').addEventListener('click', () => {\n"
            "  console.log('Clicked!');\n});\n",
      });

  /// Builds a project from the code blocks of a message. HTML, CSS and
  /// JavaScript blocks become index.html, style.css and script.js.
  static Project fromBlocks(List<CodeFence> blocks) {
    final files = <String, String>{};
    for (final block in blocks) {
      var name = fileNameFor(block.language);
      for (var i = 2; files.containsKey(name); i++) {
        name = fileNameFor(block.language, i);
      }
      files[name] = block.code;
    }
    return Project(name: 'Code from chat', files: files);
  }
}

class WorkspaceController extends ChangeNotifier {
  WorkspaceController(this.store);
  final JsonStore store;
  final List<Project> projects = [];

  /// The project shown in the chat screen's workspace panel, if any.
  Project? open;
  bool fullScreen = false;

  Future<void> load() async {
    projects.clear();
    for (final key in await store.keys()) {
      if (!key.startsWith('project_')) continue;
      final raw = await store.read(key);
      if (raw is Map) projects.add(Project.fromJson(Map<String, dynamic>.from(raw)));
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    open = null;
    notifyListeners();
  }

  bool isSaved(Project p) => projects.contains(p);

  void show(Project? p) {
    open = p;
    if (p == null) fullScreen = false;
    notifyListeners();
  }

  void toggleFullScreen() {
    fullScreen = !fullScreen;
    notifyListeners();
  }

  Future<void> save(Project p) async {
    p.updatedAt = DateTime.now();
    if (!projects.contains(p)) projects.insert(0, p);
    notifyListeners();
    await store.write('project_${p.id}', p.toJson());
  }

  Future<void> delete(Project p) async {
    projects.remove(p);
    if (open == p) open = null;
    notifyListeners();
    await store.delete('project_${p.id}');
  }
}
