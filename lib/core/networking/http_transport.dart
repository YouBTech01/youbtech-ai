import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.status});
  final String message;
  final int? status;

  bool get retryable => status == null || status == 408 || status == 429 || status! >= 500;

  @override
  String toString() => status == null ? message : 'HTTP $status: $message';
}

/// Pulls a readable message out of the error shapes used by the providers.
String errorMessage(String body) {
  try {
    var json = jsonDecode(body);
    if (json is List && json.isNotEmpty) json = json.first;
    if (json is Map) {
      final error = json['error'];
      if (error is Map && error['message'] != null) return '${error['message']}';
      if (error is String) return error;
      if (json['message'] != null) return '${json['message']}';
      if (json['detail'] != null) return '${json['detail']}';
    }
  } on FormatException {
    // plain text body
  }
  final text = body.trim();
  if (text.isEmpty) return 'Request failed';
  return text.length > 300 ? '${text.substring(0, 300)}…' : text;
}

Future<dynamic> getJson(
  Uri url,
  Map<String, String> headers, {
  Duration timeout = const Duration(seconds: 30),
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final res = await c.get(url, headers: headers).timeout(timeout);
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode >= 400) throw ApiException(errorMessage(body), status: res.statusCode);
    return jsonDecode(body);
  } on TimeoutException {
    throw ApiException('Request timed out');
  } on http.ClientException catch (e) {
    throw ApiException('Network error: ${e.message}');
  } on FormatException {
    throw ApiException('The server did not return JSON. Check the base URL.', status: 400);
  } finally {
    if (client == null) c.close();
  }
}

/// Parses a server-sent-event byte stream into the payload of each event.
Stream<String> sseData(Stream<List<int>> bytes) async* {
  final data = <String>[];
  await for (final line in bytes.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (data.isNotEmpty) {
        yield data.join('\n');
        data.clear();
      }
    } else if (line.startsWith('data:')) {
      data.add(line.substring(line.startsWith('data: ') ? 6 : 5));
    }
  }
  if (data.isNotEmpty) yield data.join('\n');
}

/// POSTs [body] and yields decoded JSON events. With [stream] false the whole
/// response is yielded as a single event.
Stream<Map<String, dynamic>> postEvents(
  Uri url, {
  required Map<String, String> headers,
  required Object body,
  required bool stream,
  required Future<void> abort,
  required Duration requestTimeout,
  required Duration streamTimeout,
  http.Client? client,
}) async* {
  final c = client ?? http.Client();
  try {
    final request = http.AbortableRequest('POST', url, abortTrigger: abort)
      ..headers.addAll({'Content-Type': 'application/json', ...headers})
      ..body = jsonEncode(body);
    final res = await c.send(request).timeout(requestTimeout);
    if (res.statusCode >= 400) {
      throw ApiException(errorMessage(await res.stream.bytesToString()), status: res.statusCode);
    }
    final isSse = (res.headers['content-type'] ?? '').contains('text/event-stream');
    if (!stream || !isSse) {
      final text = await res.stream.bytesToString().timeout(streamTimeout);
      final json = jsonDecode(text);
      yield json is List ? {'list': json} : json as Map<String, dynamic>;
      return;
    }
    await for (final data in sseData(res.stream.timeout(streamTimeout))) {
      if (data == '[DONE]') return;
      Object? json;
      try {
        json = jsonDecode(data);
      } on FormatException {
        continue; // keep-alive or non-JSON comment
      }
      if (json is Map<String, dynamic>) {
        if (json['error'] != null) throw ApiException(errorMessage(data), status: 400);
        yield json;
      }
    }
  } on http.RequestAbortedException {
    return;
  } on TimeoutException {
    throw ApiException('The provider stopped responding (timeout).');
  } on http.ClientException catch (e) {
    throw ApiException('Network error: ${e.message}');
  } on FormatException {
    throw ApiException('The provider returned an unreadable response.', status: 400);
  } finally {
    if (client == null) c.close();
  }
}
