class PerformanceScore {
  final double speed;
  final double agility;
  final double reaction;
  final double endurance;
  final double balance;
  final double overallScore;
  final List<String> topStrengths;
  final List<String> primaryWeaknesses;

  PerformanceScore({
    required this.speed,
    required this.agility,
    required this.reaction,
    required this.endurance,
    required this.balance,
    required this.overallScore,
    required this.topStrengths,
    required this.primaryWeaknesses,
  });

  Map<String, double> toMap() {
    return {
      'Speed': speed,
      'Agility': agility,
      'Reaction': reaction,
      'Endurance': endurance,
      'Balance': balance,
    };
  }

  factory PerformanceScore.fromMap(Map<String, double> map) {
    final speed = map['Speed'] ?? 0.0;
    final agility = map['Agility'] ?? 0.0;
    final reaction = map['Reaction'] ?? 0.0;
    final endurance = map['Endurance'] ?? 0.0;
    final balance = map['Balance'] ?? 0.0;

    final overall = (speed * 0.22) +
        (agility * 0.22) +
        (reaction * 0.20) +
        (endurance * 0.18) +
        (balance * 0.18);

    final entries = [
      MapEntry('Speed', speed),
      MapEntry('Agility', agility),
      MapEntry('Reaction', reaction),
      MapEntry('Endurance', endurance),
      MapEntry('Balance', balance),
    ]..sort((a, b) => b.value.compareTo(a.value));

    final strengths = entries.take(2).map((e) => e.key).toList();
    final weaknesses = entries.reversed.take(2).map((e) => e.key).toList();

    return PerformanceScore(
      speed: speed,
      agility: agility,
      reaction: reaction,
      endurance: endurance,
      balance: balance,
      overallScore: overall.roundToDouble(),
      topStrengths: strengths,
      primaryWeaknesses: weaknesses,
    );
  }
}
