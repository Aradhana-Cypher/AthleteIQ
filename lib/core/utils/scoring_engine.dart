import '../../models/performance_score.dart';

class MetricValidationResult {
  final bool isValid;
  final String? errorMessage;

  const MetricValidationResult.valid() : isValid = true, errorMessage = null;
  const MetricValidationResult.invalid(this.errorMessage) : isValid = false;
}

enum ReactionTrialClassification {
  anticipatory,
  valid,
  timeout,
}

class ScoringEngine {
  /// Classifies a reaction trial latency (in milliseconds) into canonical categories:
  /// - [ReactionTrialClassification.anticipatory]: < 120 ms
  /// - [ReactionTrialClassification.valid]: 120 <= latencyMs < 2500 ms
  /// - [ReactionTrialClassification.timeout]: >= 2500 ms
  static ReactionTrialClassification classifyReactionLatency(int latencyMs) {
    if (latencyMs < 120) {
      return ReactionTrialClassification.anticipatory;
    }
    if (latencyMs >= 2500) {
      return ReactionTrialClassification.timeout;
    }
    return ReactionTrialClassification.valid;
  }
  /// Validates raw test metrics against provisional application sanity checks.
  /// These bounds are designed to reject physically impossible, premature,
  /// or incomplete inputs rather than acting as universally validated athletic standards.
  static MetricValidationResult validateRawMetric(
    String testType,
    double rawMetric, {
    String? protocol,
  }) {
    if (rawMetric <= 0) {
      return const MetricValidationResult.invalid(
        'Measurement must be greater than zero.',
      );
    }

    switch (testType.toLowerCase()) {
      case 'reaction':
        // Reaction response latency in ms.
        // Under 120ms is physiologically considered anticipatory / premature.
        // Over 3000ms represents an abandoned trial or severe distraction.
        if (rawMetric < 120) {
          return const MetricValidationResult.invalid(
            'Response latency (<120 ms) is anticipatory. Please respond to the visual stimulus and retry.',
          );
        }
        if (rawMetric > 3000) {
          return const MetricValidationResult.invalid(
            'Trial latency exceeds 3000 ms. Please maintain focus on the target.',
          );
        }
        return const MetricValidationResult.valid();

      case 'speed':
        if (protocol == '400m') {
          // 400m track sprint duration in seconds.
          // World-class 400m times are ~43-44s. Times < 42.0s are physically unfeasible.
          // Times > 180.0s (3 minutes) represent an interrupted trial or walk.
          if (rawMetric < 42.0) {
            return const MetricValidationResult.invalid(
              '400m sprint time (<42.0 s) is physically unfeasible. Please rerun the test.',
            );
          }
          if (rawMetric > 180.0) {
            return const MetricValidationResult.invalid(
              '400m sprint time exceeds 3 minutes (180.0 s). Ensure an uninterrupted trial and retry.',
            );
          }
          return const MetricValidationResult.valid();
        }

        // 30m sprint time in seconds.
        // Provisional sanity bounds:
        // World-class 30m splits are ~3.6-3.8s. Times < 2.80s are accidental or premature stops.
        // Times > 15.00s represent an interrupted trial or walk.
        if (rawMetric < 2.80) {
          return const MetricValidationResult.invalid(
            'Sprint time (<2.80 s) is physically unfeasible for a 30m sprint. Please rerun the test.',
          );
        }
        if (rawMetric > 15.00) {
          return const MetricValidationResult.invalid(
            'Sprint time exceeds 15.00 s. Ensure an uninterrupted 30m sprint and retry.',
          );
        }
        return const MetricValidationResult.valid();

      case 'agility':
        // 5-10-5 Pro Agility Shuttle time in seconds.
        // Provisional sanity bounds:
        // Combine records are ~3.81s. Times < 3.50s indicate an incomplete course or premature stop.
        // Times > 16.00s indicate an interrupted trial.
        if (rawMetric < 3.50) {
          return const MetricValidationResult.invalid(
            'Shuttle time (<3.50 s) is physically unfeasible for a 5-10-5 shuttle. Please rerun the test.',
          );
        }
        if (rawMetric > 16.00) {
          return const MetricValidationResult.invalid(
            'Shuttle time exceeds 16.00 s. Ensure all 3 cones are touched in sequence.',
          );
        }
        return const MetricValidationResult.valid();

      case 'endurance':
        if (protocol == 'cooper') {
          // 12-Minute Cooper Aerobic Run/Walk distance in meters.
          // Provisional sanity bounds:
          // Distance < 400.0m is considered an incomplete trial.
          // Distance > 5000.0m exceeds world-class 12-minute pace (~12.5 laps).
          if (rawMetric < 400.0) {
            return const MetricValidationResult.invalid(
              'Distance (<400 m) is insufficient for a scored Cooper endurance test. Incomplete trials cannot be scored. Rest and retry.',
            );
          }
          if (rawMetric > 5000.0) {
            return const MetricValidationResult.invalid(
              'Distance exceeds 5000 m (faster than world record 12-minute pace). Please verify distance measurement.',
            );
          }
          return const MetricValidationResult.valid();
        }

        // Default: Forearm Plank Hold duration in seconds.
        // Provisional sanity bounds:
        // Holds < 15.0s are considered incomplete attempts.
        // Holds > 600.0s (10 minutes) act as a provisional upper sanity limit.
        if (rawMetric < 15.0) {
          return const MetricValidationResult.invalid(
            'Plank hold was under 15 seconds. Incomplete trials cannot be scored. Rest and retry.',
          );
        }
        if (rawMetric > 600.0) {
          return const MetricValidationResult.invalid(
            'Hold duration exceeds 10 minutes. Please verify timing accuracy.',
          );
        }
        return const MetricValidationResult.valid();

      case 'balance':
        // Single-leg stance balance hold duration in seconds.
        // Provisional sanity bounds:
        // Holds < 3.0s represent immediate loss of balance.
        // Holds > 180.0s act as a provisional upper sanity limit.
        if (rawMetric < 3.0) {
          return const MetricValidationResult.invalid(
            'Balance hold was under 3 seconds. Incomplete attempts cannot be scored. Steady yourself and retry.',
          );
        }
        if (rawMetric > 180.0) {
          return const MetricValidationResult.invalid(
            'Balance duration exceeds 3 minutes. Please verify timing accuracy.',
          );
        }
        return const MetricValidationResult.valid();

      default:
        return const MetricValidationResult.valid();
    }
  }

  /// Normalizes a valid raw test metric to a 0-100 score based on provisional
  /// application benchmark curves. These are operational thresholds and not claimed
  /// to be universally validated athletic norms.
  static double normalizeScore(
    String testType,
    double rawMetric, {
    String? protocol,
  }) {
    if (rawMetric <= 0) return 0.0;

    switch (testType.toLowerCase()) {
      case 'speed':
        if (protocol == '400m') {
          // 400m is an experimental motion assessment without an approved standardized scoring formula.
          // Return 0.0 unranked to protect official 30m athletic baseline profiles from corruption.
          return 0.0;
        }
        // Provisional metric: 30m sprint time in seconds (lower is better)
        if (rawMetric <= 3.6) return 100.0;
        if (rawMetric >= 7.5) return 35.0;
        // Linear interpolation between 3.6s (100) and 7.5s (35)
        final score = 100.0 - ((rawMetric - 3.6) / (7.5 - 3.6) * 65.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'agility':
        // Provisional metric: 5-10-5 shuttle time in seconds (lower is better)
        if (rawMetric <= 4.0) return 100.0;
        if (rawMetric >= 8.0) return 35.0;
        final score = 100.0 - ((rawMetric - 4.0) / (8.0 - 4.0) * 65.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'reaction':
        // Provisional metric: reaction response time in milliseconds (lower is better)
        if (rawMetric <= 160) return 100.0;
        if (rawMetric >= 2500) return 0.0;
        if (rawMetric <= 500) {
          // Linear interpolation between 160ms (100) and 500ms (35)
          final score = 100.0 - ((rawMetric - 160) / (500 - 160) * 65.0);
          return score.clamp(0.0, 100.0).roundToDouble();
        }
        // Smooth monotonic decay across the extended valid latency window between 500ms (35) and 2500ms (0)
        final score = 35.0 - ((rawMetric - 500) / (2500 - 500) * 35.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'endurance':
        if (protocol == 'cooper') {
          // Cooper 12-minute run: distance in meters (higher is better)
          // 3200m+ (~8 laps) corresponds to 100. 1500m or less corresponds to 30.
          if (rawMetric >= 3200) return 100.0;
          if (rawMetric <= 1500) return 30.0;
          final score = 30.0 + ((rawMetric - 1500) / (3200 - 1500) * 70.0);
          return score.clamp(0.0, 100.0).roundToDouble();
        }

        // Forearm plank hold duration in seconds (higher is better)
        if (rawMetric >= 360) return 100.0;
        if (rawMetric <= 30) return 30.0;
        final score = 30.0 + ((rawMetric - 30) / (360 - 30) * 70.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      case 'balance':
        // Provisional metric: single leg balance stability in seconds (higher is better)
        if (rawMetric >= 60) return 100.0;
        if (rawMetric <= 5) return 30.0;
        final score = 30.0 + ((rawMetric - 5) / (60 - 5) * 70.0);
        return score.clamp(0.0, 100.0).roundToDouble();

      default:
        return rawMetric.clamp(0.0, 100.0).roundToDouble();
    }
  }

  /// Estimates VO2 Max in ml/kg/min using the standard Cooper (1968) formula:
  /// \hat{VO}_2\text{max} = \frac{d_{\text{meters}} - 504.9}{44.73}
  /// Note: This is an indirect screening estimate, not a clinical diagnostic test.
  static double calculateCooperVo2Max(double distanceMeters) {
    if (distanceMeters < 504.9) return 0.0;
    final vo2 = (distanceMeters - 504.9) / 44.73;
    return double.parse(vo2.toStringAsFixed(1));
  }

  /// Calculates average running pace in minutes per kilometer (min/km).
  static double calculatePaceMinKm(
      double distanceMeters, double durationSeconds) {
    if (distanceMeters <= 0 || durationSeconds <= 0) return 0.0;
    final km = distanceMeters / 1000.0;
    final minutes = durationSeconds / 60.0;
    return double.parse((minutes / km).toStringAsFixed(2));
  }

  /// Formats min/km pace into a readable "M:SS /km" string.
  static String formatPace(double paceMinKm) {
    if (paceMinKm <= 0 || paceMinKm.isInfinite || paceMinKm.isNaN) {
      return '--:-- /km';
    }
    final minutes = paceMinKm.floor();
    final seconds = ((paceMinKm - minutes) * 60).round();
    final paddedSec = seconds.toString().padLeft(2, '0');
    return '$minutes:$paddedSec /km';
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

  /// Calculates arithmetic mean of a list of integer latencies in milliseconds
  static double calculateMean(List<int> values) {
    if (values.isEmpty) return 0.0;
    final sum = values.reduce((a, b) => a + b);
    return sum / values.length;
  }

  /// Calculates statistical median of a list of integer latencies in milliseconds
  static double calculateMedian(List<int> values) {
    if (values.isEmpty) return 0.0;
    final sorted = List<int>.from(values)..sort();
    final middle = sorted.length ~/ 2;
    if (sorted.length % 2 == 1) {
      return sorted[middle].toDouble();
    } else {
      return (sorted[middle - 1] + sorted[middle]) / 2.0;
    }
  }
}
