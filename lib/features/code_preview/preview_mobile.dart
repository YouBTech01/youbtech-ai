import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'preview_document.dart';

/// Runs project code in a WebView with no application bridge beyond the
/// console channel, no network (CSP) and no navigation.
class CodePreview extends StatefulWidget {
  const CodePreview({super.key, required this.files, required this.run, required this.onConsole});
  final Map<String, String> files;

  /// Changing this reloads the preview.
  final int run;
  final ValueChanged<String> onConsole;

  @override
  State<CodePreview> createState() => _CodePreviewState();
}

class _CodePreviewState extends State<CodePreview> {
  WebViewController? _controller;

  bool get _supported =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    var initial = true;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('YbtConsole', onMessageReceived: (m) => widget.onConsole(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final local = request.url.startsWith('about:') || request.url.startsWith('data:');
          return initial || local ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onPageFinished: (_) => initial = false,
      ));
    _load();
  }

  void _load() => _controller?.loadHtmlString(buildPreviewDocument(widget.files, mobileBridge));

  @override
  void didUpdateWidget(CodePreview old) {
    super.didUpdateWidget(old);
    if (old.run != widget.run) _load();
  }

  @override
  Widget build(BuildContext context) => _controller == null
      ? const Center(child: Text('Live preview is available on Android, iOS and the web.'))
      : WebViewWidget(controller: _controller!);
}
