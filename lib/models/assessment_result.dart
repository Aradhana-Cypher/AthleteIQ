class AssessmentResult {
  final String id;
  final String userId;
  final String type; // Speed, Agility, Reaction, Endurance, Balance
  final double rawMetric; // e.g. seconds, reps, ms
  final String metricUnit; // 's', 'ms', 'reps'
  final double normalizedScore; // 0-100
  final String performanceRating; // Excellent, Good, Average, Needs Work
  final String strengthHighlight;
  final String focusArea;
  final DateTime timestamp;
  final bool isDemoMode;

  AssessmentResult({
    required this.id,
    required this.userId,
    required this.type,
    required this.rawMetric,
    required this.metricUnit,
    required this.normalizedScore,
    required this.performanceRating,
    required this.strengthHighlight,
    required this.focusArea,
    required this.timestamp,
    this.isDemoMode = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'type': type,
      'rawMetric': rawMetric,
      'metricUnit': metricUnit,
      'normalizedScore': normalizedScore,
      'performanceRating': performanceRating,
      'strengthHighlight': strengthHighlight,
      'focusArea': focusArea,
      'timestamp': timestamp.toIso8601String(),
      'isDemoMode': isDemoMode,
    };
  }

  factory AssessmentResult.fromMap(Map<String, dynamic> map, String id) {
    return AssessmentResult(
      id: id,
      userId: map['userId'] ?? '',
      type: map['type'] ?? 'Speed',
      rawMetric: (map['rawMetric'] as num?)?.toDouble() ?? 0.0,
      metricUnit: map['metricUnit'] ?? '',
      normalizedScore: (map['normalizedScore'] as num?)?.toDouble() ?? 0.0,
      performanceRating: map['performanceRating'] ?? 'Average',
      strengthHighlight: map['strengthHighlight'] ?? 'Consistent execution',
      focusArea: map['focusArea'] ?? 'Form and rhythm',
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      isDemoMode: map['isDemoMode'] ?? false,
    );
  }
}
