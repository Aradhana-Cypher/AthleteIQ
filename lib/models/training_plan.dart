class ExerciseItem {
  final String id;
  final String name;
  final String description;
  final int sets;
  final String repsOrDuration;
  final int restSeconds;
  final String difficulty;
  final String categoryAttribute; // Speed, Agility, Reaction, Endurance, Balance
  bool completed;

  ExerciseItem({
    required this.id,
    required this.name,
    required this.description,
    required this.sets,
    required this.repsOrDuration,
    required this.restSeconds,
    required this.difficulty,
    required this.categoryAttribute,
    this.completed = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'sets': sets,
      'repsOrDuration': repsOrDuration,
      'restSeconds': restSeconds,
      'difficulty': difficulty,
      'categoryAttribute': categoryAttribute,
      'completed': completed,
    };
  }

  factory ExerciseItem.fromMap(Map<String, dynamic> map) {
    return ExerciseItem(
      id: map['id'] ?? '',
      name: map['name'] ?? '',
      description: map['description'] ?? '',
      sets: (map['sets'] as num?)?.toInt() ?? 3,
      repsOrDuration: map['repsOrDuration'] ?? '10 reps',
      restSeconds: (map['restSeconds'] as num?)?.toInt() ?? 60,
      difficulty: map['difficulty'] ?? 'Intermediate',
      categoryAttribute: map['categoryAttribute'] ?? 'Speed',
      completed: map['completed'] ?? false,
    );
  }
}

class DailyWorkout {
  final String dayName; // Monday, Tuesday, etc.
  final String focusTitle; // e.g. Speed + Agility
  final List<ExerciseItem> exercises;
  DateTime? completedDate;

  DailyWorkout({
    required this.dayName,
    required this.focusTitle,
    required this.exercises,
    this.completedDate,
  });

  bool get isRestDay => exercises.isEmpty;
  int get completedCount => exercises.where((e) => e.completed).length;
  int get totalCount => exercises.length;
  double get progressPercentage =>
      totalCount == 0 ? 1.0 : completedCount / totalCount;

  DailyWorkout copyWith({
    String? dayName,
    String? focusTitle,
    List<ExerciseItem>? exercises,
    DateTime? completedDate,
  }) {
    return DailyWorkout(
      dayName: dayName ?? this.dayName,
      focusTitle: focusTitle ?? this.focusTitle,
      exercises: exercises ?? this.exercises,
      completedDate: completedDate ?? this.completedDate,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dayName': dayName,
      'focusTitle': focusTitle,
      'exercises': exercises.map((e) => e.toMap()).toList(),
      if (completedDate != null)
        'completedDate': completedDate!.toIso8601String(),
    };
  }

  factory DailyWorkout.fromMap(Map<String, dynamic> map) {
    final list = (map['exercises'] as List<dynamic>?)
            ?.map((e) => ExerciseItem.fromMap(Map<String, dynamic>.from(e)))
            .toList() ??
        [];
    return DailyWorkout(
      dayName: map['dayName'] ?? 'Monday',
      focusTitle: map['focusTitle'] ?? 'General Training',
      exercises: list,
      completedDate: map['completedDate'] != null
          ? DateTime.tryParse(map['completedDate'])
          : null,
    );
  }
}

class TrainingPlan {
  final String id;
  final String userId;
  final DateTime generatedDate;
  final List<String> primaryFocusAreas;
  final List<DailyWorkout> weeklySchedule;

  TrainingPlan({
    required this.id,
    required this.userId,
    required this.generatedDate,
    required this.primaryFocusAreas,
    required this.weeklySchedule,
  });

  TrainingPlan copyWith({
    String? id,
    String? userId,
    DateTime? generatedDate,
    List<String>? primaryFocusAreas,
    List<DailyWorkout>? weeklySchedule,
  }) {
    return TrainingPlan(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      generatedDate: generatedDate ?? this.generatedDate,
      primaryFocusAreas: primaryFocusAreas ?? this.primaryFocusAreas,
      weeklySchedule: weeklySchedule ?? this.weeklySchedule,
    );
  }

  double get overallWeeklyCompletion {
    int totalEx = 0;
    int completedEx = 0;
    for (final day in weeklySchedule) {
      totalEx += day.totalCount;
      completedEx += day.completedCount;
    }
    if (totalEx == 0) return 0.0;
    return (completedEx / totalEx * 100).roundToDouble();
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'generatedDate': generatedDate.toIso8601String(),
      'primaryFocusAreas': primaryFocusAreas,
      'weeklySchedule': weeklySchedule.map((w) => w.toMap()).toList(),
    };
  }

  factory TrainingPlan.fromMap(Map<String, dynamic> map, String id) {
    final scheduleList = (map['weeklySchedule'] as List<dynamic>?)
            ?.map((w) => DailyWorkout.fromMap(Map<String, dynamic>.from(w)))
            .toList() ??
        [];
    return TrainingPlan(
      id: id,
      userId: map['userId'] ?? '',
      generatedDate: map['generatedDate'] != null
          ? DateTime.parse(map['generatedDate'])
          : DateTime.now(),
      primaryFocusAreas: List<String>.from(map['primaryFocusAreas'] ?? []),
      weeklySchedule: scheduleList,
    );
  }
}
