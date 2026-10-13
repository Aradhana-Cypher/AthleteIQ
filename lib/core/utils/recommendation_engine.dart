import '../../models/sport_recommendation.dart';

class RecommendationEngine {
  // Sports requirement weight matrix
  static final Map<String, Map<String, double>> _sportWeights = {
    'Football': {
      'Speed': 0.30,
      'Agility': 0.30,
      'Reaction': 0.20,
      'Endurance': 0.20,
    },
    'Basketball': {
      'Agility': 0.35,
      'Reaction': 0.25,
      'Speed': 0.25,
      'Balance': 0.15,
    },
    'Cricket': {
      'Reaction': 0.35,
      'Agility': 0.25,
      'Balance': 0.20,
      'Speed': 0.20,
    },
    'Volleyball': {
      'Reaction': 0.35,
      'Agility': 0.30,
      'Balance': 0.20,
      'Speed': 0.15,
    },
    'Badminton': {
      'Agility': 0.35,
      'Reaction': 0.30,
      'Speed': 0.20,
      'Balance': 0.15,
    },
    'Tennis': {
      'Agility': 0.30,
      'Reaction': 0.25,
      'Endurance': 0.25,
      'Speed': 0.20,
    },
    'Athletics': {
      'Speed': 0.40,
      'Endurance': 0.35,
      'Agility': 0.15,
      'Balance': 0.10,
    },
    'Hockey': {
      'Speed': 0.30,
      'Agility': 0.30,
      'Endurance': 0.25,
      'Reaction': 0.15,
    },
    'Boxing': {
      'Reaction': 0.40,
      'Agility': 0.25,
      'Endurance': 0.25,
      'Balance': 0.10,
    },
    'Swimming': {
      'Endurance': 0.40,
      'Speed': 0.30,
      'Balance': 0.20,
      'Agility': 0.10,
    },
  };

  static List<SportRecommendation> getSportRecommendations(
      Map<String, double> attributeScores) {
    final List<SportRecommendation> recommendations = [];

    _sportWeights.forEach((sport, weights) {
      double matchScore = 0.0;
      double totalWeight = 0.0;
      List<String> strongMatchingAttributes = [];

      weights.forEach((attribute, weight) {
        final athleteScore = attributeScores[attribute] ?? 50.0;
        matchScore += athleteScore * weight;
        totalWeight += weight;

        if (athleteScore >= 70.0) {
          strongMatchingAttributes.add(attribute);
        }
      });

      final finalPercentage = (matchScore / (totalWeight == 0 ? 1 : totalWeight))
          .clamp(0.0, 100.0)
          .round();

      String category = 'Potential Match';
      if (finalPercentage >= 85) {
        category = 'Top Recommended Match';
      } else if (finalPercentage >= 72) {
        category = 'Strong Match';
      }

      String why;
      if (strongMatchingAttributes.isNotEmpty) {
        why =
            'Your strong ${strongMatchingAttributes.join(', ')} scores strongly align with the primary demands of $sport.';
      } else {
        why =
            'Your balanced physical attributes provide a solid foundational baseline for $sport.';
      }

      recommendations.add(
        SportRecommendation(
          sportName: sport,
          suitabilityPercentage: finalPercentage,
          whyExplanation: why,
          matchingAttributes: strongMatchingAttributes.isEmpty
              ? weights.keys.take(2).toList()
              : strongMatchingAttributes,
          category: category,
        ),
      );
    });

    recommendations.sort(
        (a, b) => b.suitabilityPercentage.compareTo(a.suitabilityPercentage));

    return recommendations;
  }
}
