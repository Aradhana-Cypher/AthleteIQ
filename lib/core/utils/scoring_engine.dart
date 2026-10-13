import '../../models/performance_score.dart';

class ScoringEngine {
  /// Normalizes raw test metric to a 0-100 score based on physical sports-science benchmarks
  static double normalizeScore(String testType, double rawMetric) {
    if (rawMetric <= 0) return 0.0;

    switch (testType.toLowerCase()) {
      case 'speed':
        // Raw metric: 30m sprint time in seconds (lower is better)
        if (rawMetric <= 3.6) return 100.0;
        if (rawMetric >= 7.5) return 35.0;
        // Linear interpolation between 3.6s (100) and 7.5s (35)
        final score = 100.0 - ((rawMetric - 3.6) / (7.5 - 3.6) * 65.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'agility':
        // Raw metric: 5-10-5 shuttle time in seconds (lower is better)
        if (rawMetric <= 4.0) return 100.0;
        if (rawMetric >= 8.0) return 35.0;
        final score = 100.0 - ((rawMetric - 4.0) / (8.0 - 4.0) * 65.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'reaction':
        // Raw metric: reaction response time in milliseconds (lower is better)
        if (rawMetric <= 160) return 100.0;
        if (rawMetric >= 500) return 35.0;
        final score = 100.0 - ((rawMetric - 160) / (500 - 160) * 65.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'endurance':
        // Raw metric: sustained performance duration in seconds (higher is better)
        if (rawMetric >= 360) return 100.0;
        if (rawMetric <= 30) return 30.0;
        final score = 30.0 + ((rawMetric - 30) / (360 - 30) * 70.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'balance':
        // Raw metric: single leg balance stability in seconds (higher is better)
        if (rawMetric >= 60) return 100.0;
        if (rawMetric <= 5) return 30.0;
        final score = 30.0 + ((rawMetric - 5) / (60 - 5) * 70.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      default:
        return rawMetric.clamp(0.0, 100.0).roundToDouble();
    }
  }

  /// Calculates overall weighted athletic score from individual attribute scores
  static double calculateOverallScore(Map<String, double> attributeScores) {
    final speed = attributeScores['Speed'] ?? 0.0;
    final agility = attributeScores['Agility'] ?? 0.0;
    final reaction = attributeScores['Reaction'] ?? 0.0;
    final endurance = attributeScores['Endurance'] ?? 0.0;
    final balance = attributeScores['Balance'] ?? 0.0;

    final weighted = (speed * 0.22) +
        (agility * 0.22) +
        (reaction * 0.20) +
        (endurance * 0.18) +
        (balance * 0.18);

    return weighted.roundToDouble();
  }

  /// Categorizes score into human-readable performance rating
  static String getPerformanceRating(double score) {
    if (score >= 88) return 'Elite Performance';
    if (score >= 78) return 'Excellent';
    if (score >= 68) return 'Good';
    if (score >= 55) return 'Average';
    return 'Developing / Needs Focus';
  }

  /// Evaluates strengths and focus areas
  static Map<String, List<String>> evaluateStrengthsAndWeaknesses(
      Map<String, double> attributeScores) {
    final entries = attributeScores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final strengths = entries.take(2).map((e) => e.key).toList();
    final weaknesses = entries.reversed.take(2).map((e) => e.key).toList();

    return {
      'strengths': strengths,
      'weaknesses': weaknesses,
    };
  }

  static PerformanceScore createPerformanceProfile(
      Map<String, double> scores) {
    return PerformanceScore.fromMap(scores);
  }
}
