class ChatMessage {
  final String id;
  final String sender; // 'user' or 'ai'
  final String text;
  final DateTime timestamp;
  final List<String>? suggestedActions;
  final bool isMedicalSafetyWarning;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.text,
    required this.timestamp,
    this.suggestedActions,
    this.isMedicalSafetyWarning = false,
  });

  bool get isUser => sender == 'user';

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'sender': sender,
      'text': text,
      'timestamp': timestamp.toIso8601String(),
      'suggestedActions': suggestedActions,
      'isMedicalSafetyWarning': isMedicalSafetyWarning,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map, String id) {
    return ChatMessage(
      id: id,
      sender: map['sender'] ?? 'ai',
      text: map['text'] ?? '',
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      suggestedActions: map['suggestedActions'] != null
          ? List<String>.from(map['suggestedActions'])
          : null,
      isMedicalSafetyWarning: map['isMedicalSafetyWarning'] ?? false,
    );
  }
}
