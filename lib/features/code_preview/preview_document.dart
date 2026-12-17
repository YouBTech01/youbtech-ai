/// Content security policy for previews: inline code only, no network access.
const previewCsp = "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; "
    "img-src data: blob:; media-src data: blob:; font-src data:; form-action 'none'; base-uri 'none'";

const consolePrefix = '__ybt_console__';

String _bridge(String send) => '''
<script>
(function () {
  function post(level, args) {
    var text = Array.prototype.map.call(args, function (a) {
      try { return typeof a === 'string' ? a : JSON.stringify(a); } catch (e) { return String(a); }
    }).join(' ');
    $send
  }
  ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
    console[level] = function () { post(level, arguments); };
  });
  window.addEventListener('error', function (e) { post('error', [e.message + ' (line ' + e.lineno + ')']); });
  window.addEventListener('unhandledrejection', function (e) { post('error', ['Unhandled: ' + e.reason]); });
})();
</script>''';

final mobileBridge = _bridge("YbtConsole.postMessage(level + ': ' + text);");

/// [token] identifies the frame, so the app only accepts its own preview.
String webBridge(String token) => _bridge("parent.postMessage('$consolePrefix$token' + level + ': ' + text, '*');");

String? _find(Map<String, String> files, String reference) {
  final name = reference.replaceFirst(RegExp(r'^\./'), '');
  return files[name];
}

/// True when the project has something a browser can show.
bool isPreviewable(Map<String, String> files) => files.keys.any((f) => RegExp(r'\.(html?|css|js)$').hasMatch(f));

/// Combines a project into a single self-contained document. Local stylesheet
/// and script references are inlined; unreferenced CSS/JS files are appended.
String buildPreviewDocument(Map<String, String> files, String bridge) {
  final entry = files.containsKey('index.html')
      ? 'index.html'
      : files.keys.where((f) => f.endsWith('.html') || f.endsWith('.htm')).firstOrNull;
  var html = entry == null
      ? (files.keys.any((f) => f.endsWith('.js'))
          ? '<body><div id="app"></div></body>'
          : '<body><h1>Heading</h1><p>Paragraph with a <a href="#">link</a>.</p><button>Button</button></body>')
      : files[entry]!;
  final used = <String>{};
  html = html.replaceAllMapped(
      RegExp(r'''<link\b[^>]*href\s*=\s*["']([^"']+\.css)["'][^>]*>''', caseSensitive: false), (m) {
    final css = _find(files, m[1]!);
    if (css == null) return m[0]!;
    used.add(m[1]!.replaceFirst(RegExp(r'^\./'), ''));
    return '<style>\n${_safe(css, 'style')}\n</style>';
  });
  final deferred = <String>[];
  html = html.replaceAllMapped(
      RegExp(r'''<script\b([^>]*)\bsrc\s*=\s*["']([^"']+\.js)["']([^>]*)>\s*</script>''', caseSensitive: false), (m) {
    final js = _find(files, m[2]!);
    if (js == null) return m[0]!;
    used.add(m[2]!.replaceFirst(RegExp(r'^\./'), ''));
    final tag = '<script>\n${_safe(js, 'script')}\n</script>';
    if ('${m[1]}${m[3]}'.contains('defer')) {
      deferred.add(tag);
      return '';
    }
    return tag;
  });
  final styles = [
    for (final f in files.entries)
      if (f.key.endsWith('.css') && !used.contains(f.key)) '<style>\n${_safe(f.value, 'style')}\n</style>',
  ];
  final scripts = [
    ...deferred,
    for (final f in files.entries)
      if (f.key.endsWith('.js') && !used.contains(f.key)) '<script>\n${_safe(f.value, 'script')}\n</script>',
  ];
  return '<!DOCTYPE html>\n<meta charset="utf-8">\n'
      '<meta http-equiv="Content-Security-Policy" content="$previewCsp">\n'
      '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
      '<style>html{background:#fff;color:#000}</style>\n'
      '$bridge\n${styles.join('\n')}\n$html\n${scripts.join('\n')}';
}

String _safe(String source, String tag) =>
    source.replaceAll(RegExp('</$tag', caseSensitive: false), '<\\/$tag');
