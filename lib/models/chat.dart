import 'dart:typed_data';

import 'package:uuid/uuid.dart';

String newId() => const Uuid().v4();

enum AttachmentKind { image, pdf, text, audio, video, location, other }

class Attachment {
  Attachment({
    String? id,
    required this.name,
    required this.mime,
    required this.size,
    required this.kind,
    this.text,
    this.bytes,
  }) : id = id ?? newId();

  final String id;
  final String name;
  final String mime;
  final int size;
  final AttachmentKind kind;

  /// Text extracted locally (documents, source code, location).
  String? text;

  /// Binary payload, stored separately and loaded on demand.
  Uint8List? bytes;

  /// Made by a model. The marker is part of the id, so storage can group them.
  bool get generated => id.startsWith(generatedPrefix);
  static const generatedPrefix = 'gen_';

  /// An independent copy with its own stored payload.
  Attachment copy() => Attachment(
      id: generated ? '$generatedPrefix${newId()}' : null,
      name: name,
      mime: mime,
      size: size,
      kind: kind,
      text: text,
      bytes: bytes);

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'mime': mime, 'size': size, 'kind': kind.name, 'text': text};

  factory Attachment.fromJson(Map<String, dynamic> j) => Attachment(
        id: j['id'] as String,
        name: j['name'] as String,
        mime: j['mime'] as String,
        size: j['size'] as int,
        kind: AttachmentKind.values.asNameMap()[j['kind']] ?? AttachmentKind.other,
        text: j['text'] as String?,
      );
}

class ChatMessage {
  ChatMessage({
    String? id,
    required this.role,
    this.content = '',
    DateTime? createdAt,
    List<Attachment>? attachments,
    this.providerId,
    this.modelId,
    this.reasoning = '',
    this.promptTokens,
    this.completionTokens,
    this.cost,
    this.error,
    this.favorite = false,
    this.reported = false,
    this.finishReason,
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now(),
        attachments = attachments ?? [];

  final String id;

  /// `user` or `assistant`.
  final String role;
  String content;
  final DateTime createdAt;
  final List<Attachment> attachments;
  String? providerId;
  String? modelId;
  String reasoning;
  int? promptTokens;
  int? completionTokens;
  double? cost;
  String? error;
  bool favorite;
  bool reported;
  String? finishReason;

  bool get isUser => role == 'user';

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'at': createdAt.toIso8601String(),
        'attachments': [for (final a in attachments) a.toJson()],
        'provider': providerId,
        'model': modelId,
        'reasoning': reasoning,
        'pt': promptTokens,
        'ct': completionTokens,
        'cost': cost,
        'error': error,
        'favorite': favorite,
        'reported': reported,
        'finish': finishReason,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        role: j['role'] as String,
        content: j['content'] as String? ?? '',
        createdAt: DateTime.tryParse(j['at'] as String? ?? ''),
        attachments: [
          for (final a in (j['attachments'] as List? ?? [])) Attachment.fromJson(Map<String, dynamic>.from(a as Map)),
        ],
        providerId: j['provider'] as String?,
        modelId: j['model'] as String?,
        reasoning: j['reasoning'] as String? ?? '',
        promptTokens: j['pt'] as int?,
        completionTokens: j['ct'] as int?,
        cost: (j['cost'] as num?)?.toDouble(),
        error: j['error'] as String?,
        favorite: j['favorite'] as bool? ?? false,
        reported: j['reported'] as bool? ?? false,
        finishReason: j['finish'] as String?,
      );
}

/// Conversation metadata, kept in the index so startup stays fast.
class ChatMeta {
  ChatMeta({
    String? id,
    this.title = 'New chat',
    DateTime? createdAt,
    DateTime? updatedAt,
    this.pinned = false,
    this.archived = false,
    this.folder,
    this.temporary = false,
    this.excludeFromMemory = false,
    this.personalizationOff = false,
    this.draft = '',
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  bool pinned;
  bool archived;
  String? folder;
  bool temporary;
  bool excludeFromMemory;
  bool personalizationOff;
  String draft;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'created': createdAt.toIso8601String(),
        'updated': updatedAt.toIso8601String(),
        'pinned': pinned,
        'archived': archived,
        'folder': folder,
        'noMemory': excludeFromMemory,
        'noPersona': personalizationOff,
        'draft': draft,
      };

  factory ChatMeta.fromJson(Map<String, dynamic> j) => ChatMeta(
        id: j['id'] as String,
        title: j['title'] as String? ?? 'Chat',
        createdAt: DateTime.tryParse(j['created'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updated'] as String? ?? ''),
        pinned: j['pinned'] as bool? ?? false,
        archived: j['archived'] as bool? ?? false,
        folder: j['folder'] as String?,
        excludeFromMemory: j['noMemory'] as bool? ?? false,
        personalizationOff: j['noPersona'] as bool? ?? false,
        draft: j['draft'] as String? ?? '',
      );
}

class Chat {
  Chat({required this.meta, List<ChatMessage>? messages}) : messages = messages ?? [];
  final ChatMeta meta;
  final List<ChatMessage> messages;
  String get id => meta.id;
}
