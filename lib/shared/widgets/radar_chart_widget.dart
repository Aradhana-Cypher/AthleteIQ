import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';

class RadarChartWidget extends StatelessWidget {
  final Map<String, double> attributeScores; // Speed, Agility, Reaction, Endurance, Balance

  const RadarChartWidget({
    super.key,
    required this.attributeScores,
  });

  @override
  Widget build(BuildContext context) {
    final speed = attributeScores['Speed'] ?? 50.0;
    final agility = attributeScores['Agility'] ?? 50.0;
    final reaction = attributeScores['Reaction'] ?? 50.0;
    final endurance = attributeScores['Endurance'] ?? 50.0;
    final balance = attributeScores['Balance'] ?? 50.0;

    return AspectRatio(
      aspectRatio: 1.3,
      child: RadarChart(
        RadarChartData(
          radarShape: RadarShape.polygon,
          radarBorderData: const BorderSide(color: AppColors.surfaceLight, width: 1.5),
          gridBorderData: const BorderSide(color: AppColors.surfaceLight, width: 1.0),
          titlePositionPercentageOffset: 0.2,
          getTitle: (index, angle) {
            switch (index) {
              case 0:
                return RadarChartTitle(text: '⚡ Speed\n${speed.round()}', angle: angle);
              case 1:
                return RadarChartTitle(text: '🔄 Agility\n${agility.round()}', angle: angle);
              case 2:
                return RadarChartTitle(text: '⏱️ Reaction\n${reaction.round()}', angle: angle);
              case 3:
                return RadarChartTitle(text: '❤️ Endurance\n${endurance.round()}', angle: angle);
              case 4:
                return RadarChartTitle(text: '⚖️ Balance\n${balance.round()}', angle: angle);
              default:
                return const RadarChartTitle(text: '');
            }
          },
          dataSets: [
            RadarDataSet(
              fillColor: AppColors.primary.withValues(alpha: 0.35),
              borderColor: AppColors.primary,
              entryRadius: 4,
              borderWidth: 2.5,
              dataEntries: [
                RadarEntry(value: speed),
                RadarEntry(value: agility),
                RadarEntry(value: reaction),
                RadarEntry(value: endurance),
                RadarEntry(value: balance),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
