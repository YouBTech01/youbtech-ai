import 'dart:js_interop';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'preview_document.dart';

/// Runs project code in a sandboxed iframe. Without `allow-same-origin` the
/// frame has an opaque origin and cannot reach the app's storage or keys.
class CodePreview extends StatefulWidget {
  const CodePreview({super.key, required this.files, required this.run, required this.onConsole});
  final Map<String, String> files;
  final int run;
  final ValueChanged<String> onConsole;

  @override
  State<CodePreview> createState() => _CodePreviewState();
}

class _CodePreviewState extends State<CodePreview> {
  web.HTMLIFrameElement? _frame;
  JSFunction? _listener;

  // The sandboxed frame is cross-origin, so its window object must not be
  // inspected. Messages are matched by an unguessable prefix instead.
  final _token = '${Random.secure().nextInt(1 << 30)}.${Random.secure().nextInt(1 << 30)}:';

  @override
  void initState() {
    super.initState();
    _listener = ((web.MessageEvent event) {
      final data = event.data.dartify();
      final prefix = '$consolePrefix$_token';
      if (data is String && data.startsWith(prefix)) widget.onConsole(data.substring(prefix.length));
    }).toJS;
    web.window.addEventListener('message', _listener);
  }

  void _load() => _frame?.srcdoc = buildPreviewDocument(widget.files, webBridge(_token)).toJS;

  @override
  void didUpdateWidget(CodePreview old) {
    super.didUpdateWidget(old);
    if (old.run != widget.run) _load();
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'iframe',
        onElementCreated: (element) {
          _frame = element as web.HTMLIFrameElement;
          _frame!
            ..setAttribute('sandbox', 'allow-scripts')
            ..setAttribute('referrerpolicy', 'no-referrer')
            ..style.border = 'none'
            ..style.width = '100%'
            ..style.height = '100%';
          _load();
        },
      );
}
