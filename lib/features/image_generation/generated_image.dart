import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/networking/http_transport.dart';

const maxImageBytes = 25 * 1024 * 1024;

/// Shapes offered for new images, mapped to what each API accepts.
const imageShapes = ['Auto', 'Square', 'Landscape', 'Portrait'];

String? aspectRatioFor(String shape) => const {'Square': '1:1', 'Landscape': '3:2', 'Portrait': '2:3'}[shape];

String? pixelSizeFor(String? aspect) =>
    const {'1:1': '1024x1024', '3:2': '1536x1024', '2:3': '1024x1536'}[aspect];

/// An image returned by a provider.
class AIImage {
  AIImage(this.bytes, [String? declared]) : mime = sniffImage(bytes) ?? declared ?? 'application/octet-stream';
  final Uint8List bytes;
  final String mime;

  bool get displayable => sniffImage(bytes) != null;

  String get extension => switch (mime) {
        'image/png' => 'png',
        'image/jpeg' => 'jpg',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        'image/svg+xml' => 'svg',
        _ => 'bin',
      };
}

/// The format of [b] by its signature, when it is one the app can draw.
String? sniffImage(Uint8List b) {
  bool at(int offset, List<int> magic) {
    if (b.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[offset + i] != magic[i]) return false;
    }
    return true;
  }

  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  return null;
}

AIImage decodeImage(String base64Data, [String? mime]) {
  try {
    return AIImage(base64Decode(base64.normalize(base64Data)), mime);
  } on FormatException {
    throw ApiException('The provider returned unreadable image data.', status: 400);
  }
}

/// Downloads a result link. No credentials are sent: the link may point to any
/// storage host.
Future<AIImage> downloadImage(String link, {String? mime, http.Client? client, Future<void>? abort}) async {
  if (link.startsWith('data:')) {
    final comma = link.indexOf(',');
    return decodeImage(link.substring(comma + 1), link.substring(5, comma).split(';').first);
  }
  final uri = Uri.tryParse(link);
  if (uri == null || uri.scheme != 'https') {
    throw ApiException('The provider returned an image link that is not HTTPS.', status: 400);
  }
  final c = client ?? http.Client();
  try {
    final res = await c.send(http.AbortableRequest('GET', uri, abortTrigger: abort)).timeout(const Duration(seconds: 60));
    if (res.statusCode >= 400) throw ApiException('The image link could not be downloaded.', status: res.statusCode);
    final data = BytesBuilder(copy: false);
    await for (final part in res.stream.timeout(const Duration(seconds: 60))) {
      data.add(part);
      if (data.length > maxImageBytes) throw ApiException('The generated image is too large.', status: 400);
    }
    return AIImage(data.takeBytes(), mime ?? res.headers['content-type']?.split(';').first);
  } on TimeoutException {
    throw ApiException('Downloading the image timed out.', status: 400);
  } on http.ClientException catch (e) {
    throw ApiException('Could not download the image: ${e.message}', status: 400);
  } finally {
    if (client == null) c.close();
  }
}
