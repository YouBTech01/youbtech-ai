import 'chat.dart' show newId;

class Memory {
  Memory({String? id, required this.text, this.enabled = true, this.always = false, DateTime? createdAt})
      : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now();

  final String id;
  String text;
  bool enabled;

  /// Sent with every personalised request instead of only when relevant.
  bool always;
  final DateTime createdAt;

  Map<String, dynamic> toJson() =>
      {'id': id, 'text': text, 'enabled': enabled, 'always': always, 'created': createdAt.toIso8601String()};

  factory Memory.fromJson(Map<String, dynamic> j) => Memory(
        id: j['id'] as String?,
        text: j['text'] as String,
        enabled: j['enabled'] as bool? ?? true,
        always: j['always'] as bool? ?? false,
        createdAt: DateTime.tryParse(j['created'] as String? ?? ''),
      );
}

/// Field key -> label. Every field is optional.
const profileFields = <String, String>{
  'name': 'Name',
  'preferredName': 'Preferred name',
  'profession': 'Profession',
  'jobTitle': 'Job title',
  'skills': 'Skills',
  'experience': 'Experience',
  'education': 'Education',
  'interests': 'Interests',
  'language': 'Preferred language',
  'country': 'Country',
  'timeZone': 'Time zone',
  'expertise': 'Technical expertise',
  'communication': 'Communication preference',
  'additional': 'Additional information',
};

const rolePresets = [
  'Senior Software Engineer',
  'Flutter Developer',
  'AI Researcher',
  'Business Consultant',
  'YouTube Growth Strategist',
  'Technical Teacher',
  'Content Writer',
  'Personal Assistant',
];
