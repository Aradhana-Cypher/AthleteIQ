import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../app/theme/app_colors.dart';
import '../../../models/assessment_result.dart';
import '../../../shared/widgets/custom_card.dart';

class ProgressLineChartWidget extends StatefulWidget {
  final List<AssessmentResult> history;

  const ProgressLineChartWidget({
    super.key,
    required this.history,
  });

  @override
  State<ProgressLineChartWidget> createState() => _ProgressLineChartWidgetState();
}

class _ProgressLineChartWidgetState extends State<ProgressLineChartWidget> {
  String _selectedFilter = 'All';
  String _enduranceSubFilter = 'All';

  final List<String> _filterOptions = [
    'All',
    'Speed',
    'Agility',
    'Reaction',
    'Endurance',
    'Balance',
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.history.isEmpty) {
      return const SizedBox.shrink();
    }

    // Filter to only eligible assessments for official trend lines
    final eligibleHistory = widget.history
        .where((item) => item.isEligibleForOfficialAnalytics)
        .toList();

    // Filter items based on selected attribute and protocol
    List<AssessmentResult> filteredHistory;
    if (_selectedFilter == 'All') {
      filteredHistory = eligibleHistory;
    } else if (_selectedFilter == 'Endurance') {
      filteredHistory = eligibleHistory.where((item) {
        if (item.type.toLowerCase() != 'endurance') return false;
        if (_enduranceSubFilter == 'Plank (Core)') {
          return (item.enduranceProtocol ?? 'plank') == 'plank';
        }
        if (_enduranceSubFilter == 'Cooper (Aerobic)') {
          return item.enduranceProtocol == 'cooper';
        }
        return true;
      }).toList();
    } else {
      filteredHistory = eligibleHistory
          .where((item) =>
              item.type.toLowerCase() == _selectedFilter.toLowerCase())
          .toList();
    }

    // Sort chronologically (oldest first for left-to-right chart progression)
    final sortedHistory = List<AssessmentResult>.from(filteredHistory)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.show_chart_rounded,
                color: AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Text(
                'Performance Progression Trend',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Attribute Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _filterOptions.map((filter) {
                final isSelected = _selectedFilter == filter;
                final color = _getColorForFilter(filter);

                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: FilterChip(
                    label: Text(
                      filter,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? Colors.black : AppColors.textPrimary,
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: color,
                    backgroundColor: AppColors.surfaceLight,
                    checkmarkColor: Colors.black,
                    showCheckmark: false,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _selectedFilter = filter;
                        });
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          // Endurance Protocol Sub-Filter (when Endurance is selected)
          if (_selectedFilter == 'Endurance') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _buildSubFilterChip('All Endurance', 'All'),
                const SizedBox(width: 6),
                _buildSubFilterChip('Plank (Core)', 'Plank (Core)'),
                const SizedBox(width: 6),
                _buildSubFilterChip('Cooper (Aerobic)', 'Cooper (Aerobic)'),
              ],
            ),
          ],

          const SizedBox(height: 20),

          // Chart Display
          if (sortedHistory.isEmpty)
            _buildEmptyFilterState()
          else if (sortedHistory.length == 1)
            _buildSinglePointChart(sortedHistory.first)
          else
            _buildMultiPointLineChart(sortedHistory),
        ],
      ),
    );
  }

  Widget _buildSubFilterChip(String label, String value) {
    final isSelected = _enduranceSubFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _enduranceSubFilter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.danger.withValues(alpha: 0.2)
              : AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.danger : AppColors.surfaceLight,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? AppColors.danger : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFilterState() {
    return Container(
      height: 180,
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.textMuted, size: 32),
          const SizedBox(height: 8),
          Text(
            'No $_selectedFilter assessments recorded yet',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSinglePointChart(AssessmentResult singleItem) {
    final color = _getColorForFilter(singleItem.type);

    return Column(
      children: [
        Container(
          height: 180,
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: LineChart(
            LineChartData(
              minY: 0,
              maxY: 100,
              minX: 0,
              maxX: 2,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (value) => const FlLine(
                  color: AppColors.surfaceLight,
                  strokeWidth: 1,
                ),
              ),
              titlesData: FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    interval: 25,
                    getTitlesWidget: (val, meta) => Text(
                      '${val.toInt()}',
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    getTitlesWidget: (val, meta) {
                      if (val == 1.0) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 6.0),
                          child: Text(
                            DateFormat('MMM d').format(singleItem.timestamp),
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              ),
              borderData: FlBorderData(show: false),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    FlSpot(1.0, singleItem.normalizedScore),
                  ],
                  isCurved: false,
                  color: color,
                  barWidth: 3,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, barData, index) {
                      return FlDotCirclePainter(
                        radius: 7,
                        color: color,
                        strokeWidth: 3,
                        strokeColor: Colors.white,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.stars_rounded, color: color, size: 18),
              const SizedBox(width: 8),
              Text(
                'Baseline: ${singleItem.normalizedScore.round()} pts • ${singleItem.type}${singleItem.type == "Endurance" ? (singleItem.enduranceProtocol == "cooper" ? " (Cooper Run)" : " (Plank Hold)") : ""} (${singleItem.rawMetric} ${singleItem.metricUnit})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMultiPointLineChart(List<AssessmentResult> items) {
    final spots = <FlSpot>[];
    for (int i = 0; i < items.length; i++) {
      spots.add(FlSpot(i.toDouble(), items[i].normalizedScore));
    }

    final mainColor = _getColorForFilter(_selectedFilter);

    return SizedBox(
      height: 200,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 100,
          minX: 0,
          maxX: (items.length - 1).toDouble(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (val) => const FlLine(
              color: AppColors.surfaceLight,
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                interval: 25,
                getTitlesWidget: (val, meta) => Text(
                  '${val.toInt()}',
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: items.length > 5 ? (items.length / 4).ceilToDouble() : 1,
                getTitlesWidget: (val, meta) {
                  final index = val.toInt();
                  if (index >= 0 && index < items.length) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 6.0),
                      child: Text(
                        DateFormat('MMM d').format(items[index].timestamp),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => AppColors.surface,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  final item = items[spot.spotIndex];
                  final protocolTag = item.type == 'Endurance'
                      ? (item.enduranceProtocol == 'cooper'
                          ? ' (Cooper Run)'
                          : ' (Plank Hold)')
                      : '';

                  return LineTooltipItem(
                    '${item.type}$protocolTag: ${item.normalizedScore.round()} pts\n',
                    const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    children: [
                      TextSpan(
                        text:
                            '${item.rawMetric} ${item.metricUnit} • ${DateFormat('MMM d, h:mm a').format(item.timestamp)}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                    ],
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.35,
              color: mainColor,
              barWidth: 3.5,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) {
                  return FlDotCirclePainter(
                    radius: 5,
                    color: mainColor,
                    strokeWidth: 2,
                    strokeColor: Colors.white,
                  );
                },
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  colors: [
                    mainColor.withValues(alpha: 0.3),
                    mainColor.withValues(alpha: 0.0),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getColorForFilter(String filter) {
    switch (filter.toLowerCase()) {
      case 'speed':
        return AppColors.primary;
      case 'agility':
        return AppColors.secondary;
      case 'reaction':
        return AppColors.accentGold;
      case 'endurance':
        return AppColors.danger;
      case 'balance':
        return AppColors.indigo;
      default:
        return AppColors.primary;
    }
  }
}
