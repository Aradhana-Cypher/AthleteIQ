import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../core/utils/scoring_engine.dart';

/// Interactive and accessible 5-attribute athletic radar chart
class RadarChartWidget extends StatelessWidget {
  final Map<String, double?> attributeScores;
  final Map<String, String>? attributeProtocols;
  final bool showLegend;
  final bool showAccessibleSummary;
  final bool showScaleNotice;

  const RadarChartWidget({
    super.key,
    required this.attributeScores,
    this.attributeProtocols,
    this.showLegend = true,
    this.showAccessibleSummary = true,
    this.showScaleNotice = true,
  });

  static const List<_AttributeMeta> _dimensions = [
    _AttributeMeta(
      key: 'Speed',
      label: 'Speed',
      icon: Icons.bolt_rounded,
      color: AppColors.primary,
      defaultProtocol: '30m Sprint Protocol',
    ),
    _AttributeMeta(
      key: 'Agility',
      label: 'Agility',
      icon: Icons.loop_rounded,
      color: AppColors.secondary,
      defaultProtocol: '5-10-5 Shuttle Protocol',
    ),
    _AttributeMeta(
      key: 'Reaction',
      label: 'Reaction',
      icon: Icons.timer_rounded,
      color: AppColors.accentGold,
      defaultProtocol: 'Visual Stimulus Latency',
    ),
    _AttributeMeta(
      key: 'Endurance',
      label: 'Endurance',
      icon: Icons.favorite_rounded,
      color: AppColors.danger,
      defaultProtocol: 'Forearm Plank / Cooper Run',
    ),
    _AttributeMeta(
      key: 'Balance',
      label: 'Balance',
      icon: Icons.balance_rounded,
      color: AppColors.indigo,
      defaultProtocol: 'Single-Leg Stance Balance',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Count how many attributes have valid positive scores
    final validEntries = _dimensions.where((d) {
      final s = attributeScores[d.key];
      return s != null && s > 0;
    }).toList();

    final isProfilePartial = validEntries.length < 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isProfilePartial)
          _buildPartialProfileView(context, validEntries.length)
        else
          _buildPolygonRadarChart(context),

        if (showAccessibleSummary) ...[
          const SizedBox(height: 20),
          _buildAccessibleAttributeSummary(context),
        ],

        if (showScaleNotice) ...[
          const SizedBox(height: 16),
          _buildScaleExplanationCard(context),
        ],
      ],
    );
  }

  Widget _buildPartialProfileView(BuildContext context, int validCount) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.pie_chart_outline_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Athletic Pentagon Profile',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$validCount of 5 Physical Attributes Assessed',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$validCount / 5',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceLight.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.surfaceLight),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.accentGold,
                  size: 20,
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Complete at least 3 physical tests to render the full 5-attribute radar polygon. Incomplete attributes are displayed below.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPolygonRadarChart(BuildContext context) {
    final speed = attributeScores['Speed'] ?? 0.0;
    final agility = attributeScores['Agility'] ?? 0.0;
    final reaction = attributeScores['Reaction'] ?? 0.0;
    final endurance = attributeScores['Endurance'] ?? 0.0;
    final balance = attributeScores['Balance'] ?? 0.0;

    return AspectRatio(
      aspectRatio: 1.25,
      child: RadarChart(
        RadarChartData(
          radarShape: RadarShape.polygon,
          radarBorderData: const BorderSide(
            color: AppColors.surfaceLight,
            width: 1.5,
          ),
          gridBorderData: const BorderSide(
            color: AppColors.surfaceLight,
            width: 1.0,
          ),
          titlePositionPercentageOffset: 0.22,
          tickCount: 4,
          ticksTextStyle: const TextStyle(
            color: Colors.transparent, // Clean visual without tick clutter
            fontSize: 0,
          ),
          getTitle: (index, angle) {
            switch (index) {
              case 0:
                final label = speed > 0 ? '${speed.round()}' : '--';
                return RadarChartTitle(
                  text: '⚡ Speed\n$label',
                  angle: angle,
                );
              case 1:
                final label = agility > 0 ? '${agility.round()}' : '--';
                return RadarChartTitle(
                  text: '🔄 Agility\n$label',
                  angle: angle,
                );
              case 2:
                final label = reaction > 0 ? '${reaction.round()}' : '--';
                return RadarChartTitle(
                  text: '⏱️ Reaction\n$label',
                  angle: angle,
                );
              case 3:
                final label = endurance > 0 ? '${endurance.round()}' : '--';
                return RadarChartTitle(
                  text: '❤️ Endurance\n$label',
                  angle: angle,
                );
              case 4:
                final label = balance > 0 ? '${balance.round()}' : '--';
                return RadarChartTitle(
                  text: '⚖️ Balance\n$label',
                  angle: angle,
                );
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

  Widget _buildAccessibleAttributeSummary(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(
              Icons.format_list_bulleted_rounded,
              color: AppColors.textMuted,
              size: 18,
            ),
            SizedBox(width: 8),
            Text(
              'ATTRIBUTE READINESS BREAKDOWN',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _dimensions.length,
          separatorBuilder: (_, i) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final dim = _dimensions[index];
            final rawScore = attributeScores[dim.key];
            final isAssessed = rawScore != null && rawScore > 0;
            final protocolNote =
                attributeProtocols?[dim.key] ?? dim.defaultProtocol;

            final rating = isAssessed
                ? ScoringEngine.getPerformanceRating(rawScore)
                : 'Pending Assessment';

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isAssessed
                      ? dim.color.withValues(alpha: 0.3)
                      : AppColors.surfaceLight,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    dim.icon,
                    color: isAssessed ? dim.color : AppColors.textMuted,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              dim.label,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: isAssessed
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary,
                              ),
                            ),
                            if (dim.key == 'Endurance' &&
                                attributeProtocols?['Endurance'] != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.danger.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  attributeProtocols!['Endurance']!,
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isAssessed
                              ? '$rating • $protocolNote'
                              : 'Not yet assessed • $protocolNote',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    isAssessed ? '${rawScore.round()}' : '--',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: isAssessed ? dim.color : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildScaleExplanationCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.25),
        ),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.privacy_tip_outlined,
            size: 16,
            color: AppColors.primary,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Scoring Scale: All physical attributes are normalized to an operational 0–100 benchmark curve (55 = Average, 78+ = Excellent). Note on Endurance: Forearm Plank (core isometric endurance) and 12-Minute Cooper Run (aerobic cardiovascular capacity) test distinct physiological systems; their scores reflect protocol-specific rankings and are not interchangeable.',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttributeMeta {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final String defaultProtocol;

  const _AttributeMeta({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.defaultProtocol,
  });
}
