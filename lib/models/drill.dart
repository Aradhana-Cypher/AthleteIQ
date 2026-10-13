class Drill {
  final String id;
  final String title;
  final String categoryAttribute; // Speed, Agility, Reaction, Endurance, Balance
  final String difficulty; // Beginner, Intermediate, Advanced
  final String description;
  final List<String> steps;
  final List<String> coachingTips;
  final String equipment;
  final String targetMetric;
  final String recommendedSetsReps;

  const Drill({
    required this.id,
    required this.title,
    required this.categoryAttribute,
    required this.difficulty,
    required this.description,
    required this.steps,
    required this.coachingTips,
    required this.equipment,
    required this.targetMetric,
    required this.recommendedSetsReps,
  });

  factory Drill.fromMap(Map<String, dynamic> map, String id) {
    return Drill(
      id: id,
      title: map['title'] ?? '',
      categoryAttribute: map['categoryAttribute'] ?? 'Speed',
      difficulty: map['difficulty'] ?? 'Beginner',
      description: map['description'] ?? '',
      steps: List<String>.from(map['steps'] ?? []),
      coachingTips: List<String>.from(map['coachingTips'] ?? []),
      equipment: map['equipment'] ?? 'None',
      targetMetric: map['targetMetric'] ?? '',
      recommendedSetsReps: map['recommendedSetsReps'] ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'categoryAttribute': categoryAttribute,
      'difficulty': difficulty,
      'description': description,
      'steps': steps,
      'coachingTips': coachingTips,
      'equipment': equipment,
      'targetMetric': targetMetric,
      'recommendedSetsReps': recommendedSetsReps,
    };
  }
}
