class AthleteProfile {
  final String id;
  final String email;
  final String name;
  final int age;
  final String gender;
  final double height; // cm
  final double weight; // kg
  final String preferredSport;
  final String fitnessLevel; // Beginner, Intermediate, Advanced
  final String athleticGoal;
  final DateTime createdAt;
  final double overallScore;
  final Map<String, double> attributeScores; // Speed, Agility, Reaction, Endurance, Balance (0-100)

  AthleteProfile({
    required this.id,
    required this.email,
    required this.name,
    required this.age,
    required this.gender,
    required this.height,
    required this.weight,
    required this.preferredSport,
    required this.fitnessLevel,
    required this.athleticGoal,
    required this.createdAt,
    this.overallScore = 0.0,
    Map<String, double>? attributeScores,
  }) : attributeScores = attributeScores ?? {
          'Speed': 0.0,
          'Agility': 0.0,
          'Reaction': 0.0,
          'Endurance': 0.0,
          'Balance': 0.0,
        };

  bool get hasCompletedAssessment => overallScore > 0;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'email': email,
      'name': name,
      'age': age,
      'gender': gender,
      'height': height,
      'weight': weight,
      'preferredSport': preferredSport,
      'fitnessLevel': fitnessLevel,
      'athleticGoal': athleticGoal,
      'createdAt': createdAt.toIso8601String(),
      'overallScore': overallScore,
      'attributeScores': attributeScores,
    };
  }

  factory AthleteProfile.fromMap(Map<String, dynamic> map, String id) {
    final rawScores = map['attributeScores'] as Map<String, dynamic>?;
    final Map<String, double> parsedScores = {};
    if (rawScores != null) {
      rawScores.forEach((key, value) {
        parsedScores[key] = (value as num).toDouble();
      });
    }

    return AthleteProfile(
      id: id,
      email: map['email'] ?? '',
      name: map['name'] ?? 'Athlete',
      age: (map['age'] as num?)?.toInt() ?? 20,
      gender: map['gender'] ?? 'Other',
      height: (map['height'] as num?)?.toDouble() ?? 175.0,
      weight: (map['weight'] as num?)?.toDouble() ?? 70.0,
      preferredSport: map['preferredSport'] ?? 'General Sports',
      fitnessLevel: map['fitnessLevel'] ?? 'Intermediate',
      athleticGoal: map['athleticGoal'] ?? 'General athletic development',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      overallScore: (map['overallScore'] as num?)?.toDouble() ?? 0.0,
      attributeScores: parsedScores,
    );
  }

  AthleteProfile copyWith({
    String? id,
    String? email,
    String? name,
    int? age,
    String? gender,
    double? height,
    double? weight,
    String? preferredSport,
    String? fitnessLevel,
    String? athleticGoal,
    DateTime? createdAt,
    double? overallScore,
    Map<String, double>? attributeScores,
  }) {
    return AthleteProfile(
      id: id ?? this.id,
      email: email ?? this.email,
      name: name ?? this.name,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      height: height ?? this.height,
      weight: weight ?? this.weight,
      preferredSport: preferredSport ?? this.preferredSport,
      fitnessLevel: fitnessLevel ?? this.fitnessLevel,
      athleticGoal: athleticGoal ?? this.athleticGoal,
      createdAt: createdAt ?? this.createdAt,
      overallScore: overallScore ?? this.overallScore,
      attributeScores: attributeScores ?? Map.from(this.attributeScores),
    );
  }
}
