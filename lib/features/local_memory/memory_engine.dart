import '../../models/chat.dart';
import '../../models/memory.dart';
import '../state/settings_controller.dart';

const _stopWords = {
  'the', 'and', 'for', 'with', 'that', 'this', 'you', 'are', 'was', 'have', 'has', 'can', 'how', 'what',
  'when', 'where', 'why', 'who', 'from', 'but', 'not', 'all', 'any', 'use', 'using', 'please', 'about',
  'into', 'your', 'mine', 'give', 'make', 'want', 'need', 'hai', 'mera', 'meri', 'kya', 'kaise',
};

Set<String> keywords(String text) => {
      for (final m in RegExp(r'[\p{L}\p{M}\p{N}+#]{2,}', unicode: true).allMatches(text.toLowerCase()))
        if (!_stopWords.contains(m[0])) m[0]!,
    };

/// Picks memories for one request: "always" entries first, then the ones that
/// share words with the query, until the character budget is used.
List<Memory> selectMemories(List<Memory> memories, String query, int budgetChars) {
  final words = keywords(query);
  final scored = <(Memory, int)>[
    for (final m in memories)
      if (m.enabled) (m, m.always ? 1000 : keywords(m.text).intersection(words).length),
  ]..sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : b.$1.createdAt.compareTo(a.$1.createdAt);
    });
  final chosen = <Memory>[];
  var used = 0;
  for (final (memory, score) in scored) {
    if (score == 0 || used + memory.text.length > budgetChars) continue;
    used += memory.text.length;
    chosen.add(memory);
  }
  return chosen;
}

/// Builds the system instructions. Temporary chats and chats with
/// personalisation switched off only get the global system instructions.
String buildSystemPrompt(SettingsController s, ChatMeta chat, String query) {
  final out = <String>[];
  if (s.str('systemPrompt').trim().isNotEmpty) out.add(s.str('systemPrompt').trim());
  if (chat.temporary || chat.personalizationOff) return out.join('\n\n');

  if (s.str('aiRole').trim().isNotEmpty) out.add('Act as: ${s.str('aiRole').trim()}.');
  final profile = [
    for (final e in profileFields.entries)
      if ((s.profile[e.key] ?? '').trim().isNotEmpty) '- ${e.value}: ${s.profile[e.key]!.trim()}',
  ];
  if (profile.isNotEmpty) out.add('About the user:\n${profile.join('\n')}');
  if (s.str('aboutUser').trim().isNotEmpty) out.add('What the user wants you to know:\n${s.str('aboutUser').trim()}');
  if (s.str('responseStyle').trim().isNotEmpty) out.add('How to respond:\n${s.str('responseStyle').trim()}');

  final style = [
    if (s.str('length') != 'Default') 'Preferred response length: ${s.str('length')}.',
    if (s.str('depth') != 'Default') 'Technical depth: ${s.str('depth')}.',
    if (s.str('tone') != 'Default') 'Tone: ${s.str('tone')}.',
    if (s.str('responseLanguage').trim().isNotEmpty) 'Reply in ${s.str('responseLanguage').trim()}.',
    if (s.flag('withExamples')) 'Explain with examples.',
    if (s.flag('includeCode')) 'Include code where useful.',
    if (s.flag('concise')) 'Avoid unnecessary explanations.',
    if (s.str('codingLanguages').trim().isNotEmpty) 'Preferred coding languages: ${s.str('codingLanguages').trim()}.',
    if (s.str('designPreferences').trim().isNotEmpty) 'UI design preferences: ${s.str('designPreferences').trim()}.',
  ];
  if (style.isNotEmpty) out.add(style.join('\n'));

  if (s.flag('memoryEnabled') && s.flag('memoryUse') && !chat.excludeFromMemory) {
    final picked = selectMemories(s.memories, query, s.num_('memoryBudget').round());
    if (picked.isNotEmpty) out.add('Saved memories:\n${picked.map((m) => '- ${m.text}').join('\n')}');
  }
  return out.join('\n\n');
}

final _sensitive = RegExp(r'password|passcode|api[ _-]?key|secret|token|otp|\bpin\b|card number|\bsk-|\d{12,}',
    caseSensitive: false);

final _suggestions = [
  RegExp(r'\bremember(?: that)?[,:]?\s+([^.!?\n]{4,160})', caseSensitive: false),
  RegExp(r'\b(my name is [^.!?,\n]{2,60})', caseSensitive: false),
  RegExp(r"\b(i(?: am|'m) an? [^.!?\n]{3,100})", caseSensitive: false),
  RegExp(r'\b(i (?:prefer|work (?:as|at|with)|mostly use|always use) [^.!?\n]{2,120})', caseSensitive: false),
  RegExp(r'\b(my favou?rite [^.!?\n]{3,100})', caseSensitive: false),
  RegExp(r'\b(mera naam [^.!?\n]{2,60})', caseSensitive: false),
  RegExp(r'\byaad rakh(?:na|o)(?: ki)?\s+([^.!?\n]{4,160})', caseSensitive: false),
];

/// Local, pattern-based suggestion. Nothing is sent anywhere for this, and
/// text that looks like a credential is never suggested.
String? suggestMemory(String message, List<Memory> existing) {
  if (_sensitive.hasMatch(message)) return null;
  for (final pattern in _suggestions) {
    final found = pattern.firstMatch(message)?.group(1)?.trim();
    if (found == null) continue;
    final lower = found.toLowerCase();
    if (existing.any((m) => m.text.toLowerCase() == lower)) return null;
    return found[0].toUpperCase() + found.substring(1);
  }
  return null;
}

/// Keeps the newest messages that fit in the context budget (about four
/// characters per token). The latest message is always kept.
List<ChatMessage> trimContext(List<ChatMessage> messages, int budgetTokens, {int reservedChars = 0}) {
  var remaining = budgetTokens * 4 - reservedChars;
  final kept = <ChatMessage>[];
  for (final m in messages.reversed) {
    final size = m.content.length + m.attachments.fold<int>(0, (n, a) => n + (a.text?.length ?? 4000));
    if (kept.isNotEmpty && size > remaining) break;
    remaining -= size;
    kept.add(m);
  }
  final result = kept.reversed.toList();
  while (result.length > 1 && !result.first.isUser) {
    result.removeAt(0);
  }
  return result;
}
