class SportRecommendation {
  final String sportName;
  final int suitabilityPercentage; // 0-100%
  final String whyExplanation;
  final List<String> matchingAttributes;
  final String category; // High Match, Moderate Match, Potential Match

  SportRecommendation({
    required this.sportName,
    required this.suitabilityPercentage,
    required this.whyExplanation,
    required this.matchingAttributes,
    required this.category,
  });

  Map<String, dynamic> toMap() {
    return {
      'sportName': sportName,
      'suitabilityPercentage': suitabilityPercentage,
      'whyExplanation': whyExplanation,
      'matchingAttributes': matchingAttributes,
      'category': category,
    };
  }

  factory SportRecommendation.fromMap(Map<String, dynamic> map) {
    return SportRecommendation(
      sportName: map['sportName'] ?? '',
      suitabilityPercentage: (map['suitabilityPercentage'] as num?)?.toInt() ?? 0,
      whyExplanation: map['whyExplanation'] ?? '',
      matchingAttributes: List<String>.from(map['matchingAttributes'] ?? []),
      category: map['category'] ?? 'Moderate Match',
    );
  }
}
