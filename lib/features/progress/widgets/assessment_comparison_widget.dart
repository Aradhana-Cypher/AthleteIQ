import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../app/theme/app_colors.dart';
import '../../../models/assessment_result.dart';
import '../../../shared/widgets/custom_card.dart';

class AssessmentComparisonWidget extends StatelessWidget {
  final List<AssessmentResult> history;

  const AssessmentComparisonWidget({
    super.key,
    required this.history,
  });

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) {
      return _buildEmptyState();
    }

    // Filter to only eligible assessments for official comparison and sort chronologically (oldest to newest)
    final eligibleHistory = List<AssessmentResult>.from(
      history.where((item) => item.isEligibleForOfficialAnalytics),
    )..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (eligibleHistory.isEmpty) {
      return _buildEmptyState();
    }

    if (eligibleHistory.length < 2) {
      return _buildSingleAssessmentState(eligibleHistory.first);
    }

    // Process metric comparisons for all 5 dimensions
    final dimensions = ['Speed', 'Agility', 'Reaction', 'Endurance', 'Balance'];
    final comparisonData = <_DimensionComparison>[];

    int improvedCount = 0;
    int declinedCount = 0;
    int unchangedCount = 0;

    for (final dim in dimensions) {
      final dimHistory = eligibleHistory
          .where((item) => item.type.toLowerCase() == dim.toLowerCase())
          .toList();

      if (dim.toLowerCase() == 'endurance' && dimHistory.isNotEmpty) {
        // Enforce like-for-like protocol matching for Endurance (Plank vs Cooper)
        final latest = dimHistory.last;
        final latestProtocol = latest.enduranceProtocol ?? 'plank';

        // Find the previous assessment with the identical protocol
        final matchingPrevious = dimHistory.reversed
            .skip(1)
            .where((item) => (item.enduranceProtocol ?? 'plank') == latestProtocol)
            .firstOrNull;

        final protocolLabel = latestProtocol == 'cooper'
            ? '12-Min Cooper Run (Aerobic)'
            : 'Forearm Plank Hold (Core)';

        if (matchingPrevious != null) {
          final diff = latest.normalizedScore - matchingPrevious.normalizedScore;
          final pct = matchingPrevious.normalizedScore > 0
              ? (diff / matchingPrevious.normalizedScore) * 100
              : 0.0;

          if (diff > 0) {
            improvedCount++;
          } else if (diff < 0) {
            declinedCount++;
          } else {
            unchangedCount++;
          }

          comparisonData.add(
            _DimensionComparison(
              dimension: dim,
              previous: matchingPrevious,
              latest: latest,
              scoreDiff: diff,
              percentChange: pct,
              hasComparison: true,
              protocolNote: protocolLabel,
            ),
          );
        } else {
          // Check if an earlier test exists under a different protocol
          final otherProtocolTest = dimHistory.reversed.skip(1).firstOrNull;
          final otherLabel = otherProtocolTest != null
              ? (otherProtocolTest.enduranceProtocol == 'cooper'
                  ? 'Cooper Run'
                  : 'Plank Hold')
              : null;

          comparisonData.add(
            _DimensionComparison(
              dimension: dim,
              previous: null,
              latest: latest,
              scoreDiff: 0,
              percentChange: 0,
              hasComparison: false,
              protocolNote: protocolLabel,
              crossProtocolNotice: otherLabel != null
                  ? 'Previous test used a different endurance protocol ($otherLabel). Like-for-like comparison requires two assessments of the same protocol.'
                  : null,
            ),
          );
        }
      } else if (dimHistory.length >= 2) {
        final latest = dimHistory.last;
        final previous = dimHistory[dimHistory.length - 2];

        final diff = latest.normalizedScore - previous.normalizedScore;
        final pct = previous.normalizedScore > 0
            ? (diff / previous.normalizedScore) * 100
            : 0.0;

        if (diff > 0) {
          improvedCount++;
        } else if (diff < 0) {
          declinedCount++;
        } else {
          unchangedCount++;
        }

        comparisonData.add(
          _DimensionComparison(
            dimension: dim,
            previous: previous,
            latest: latest,
            scoreDiff: diff,
            percentChange: pct,
            hasComparison: true,
          ),
        );
      } else if (dimHistory.length == 1) {
        comparisonData.add(
          _DimensionComparison(
            dimension: dim,
            previous: null,
            latest: dimHistory.first,
            scoreDiff: 0,
            percentChange: 0,
            hasComparison: false,
          ),
        );
      } else {
        comparisonData.add(
          _DimensionComparison(
            dimension: dim,
            previous: null,
            latest: null,
            scoreDiff: 0,
            percentChange: 0,
            hasComparison: false,
          ),
        );
      }
    }

    // Determine overall N and N+1 dates from eligible history
    final latestOverallDate = eligibleHistory.last.timestamp;
    final previousOverallDate =
        eligibleHistory[eligibleHistory.length - 2].timestamp;

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Title
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.secondary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.compare_arrows_rounded,
                  color: AppColors.secondary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assessment N vs N+1 Analytics',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Direct Comparative Performance Matrix',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Date Session Banner
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.surfaceLight),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Assessment N (Previous)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.textMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Assessment N (Previous)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('MMM d, yyyy').format(previousOverallDate),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),

                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary,
                  size: 18,
                ),
                const SizedBox(width: 12),

                // Assessment N+1 (Latest)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Text(
                            'Assessment N+1 (Latest)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('MMM d, yyyy').format(latestOverallDate),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Summary Progression Badge Row
          Row(
            children: [
              _buildSummaryChip(
                label: 'Improved',
                count: improvedCount,
                color: AppColors.primary,
                icon: Icons.trending_up_rounded,
              ),
              const SizedBox(width: 8),
              _buildSummaryChip(
                label: 'Declined',
                count: declinedCount,
                color: AppColors.danger,
                icon: Icons.trending_down_rounded,
              ),
              const SizedBox(width: 8),
              _buildSummaryChip(
                label: 'Unchanged',
                count: unchangedCount,
                color: AppColors.textMuted,
                icon: Icons.remove_rounded,
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Dimension Cards List
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: comparisonData.length,
            separatorBuilder: (_, i) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              return _buildDimensionComparisonCard(comparisonData[index]);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryChip({
    required String label,
    required int count,
    required Color color,
    required IconData icon,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Text(
              '$count $label',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDimensionComparisonCard(_DimensionComparison data) {
    final color = _getColorForDimension(data.dimension);
    final icon = _getIconForDimension(data.dimension);

    if (!data.hasComparison) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceLight.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.surfaceLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.textMuted, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.dimension,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (data.protocolNote != null)
                        Text(
                          data.protocolNote!,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  data.latest != null
                      ? 'Baseline Recorded (${data.latest!.normalizedScore.round()})'
                      : 'No Tests Recorded',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            if (data.crossProtocolNotice != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.accentGold.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppColors.accentGold.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.accentGold,
                      size: 14,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        data.crossProtocolNotice!,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    final prev = data.previous!;
    final latest = data.latest!;
    final diff = data.scoreDiff;
    final pct = data.percentChange;

    final isImprovement = diff > 0;
    final isDecline = diff < 0;

    final badgeColor = isImprovement
        ? AppColors.primary
        : isDecline
            ? AppColors.danger
            : AppColors.textMuted;

    final badgeIcon = isImprovement
        ? Icons.trending_up_rounded
        : isDecline
            ? Icons.trending_down_rounded
            : Icons.remove_rounded;

    final diffSign = diff > 0 ? '+' : '';
    final pctSign = pct > 0 ? '+' : '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isImprovement
              ? AppColors.primary.withValues(alpha: 0.3)
              : isDecline
                  ? AppColors.danger.withValues(alpha: 0.3)
                  : AppColors.surfaceLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dimension Header & Rating Badge
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${data.dimension} Performance',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (data.protocolNote != null)
                      Text(
                        data.protocolNote!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // Score Change Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badgeIcon, color: badgeColor, size: 14),
                    const SizedBox(width: 4),
                    Text(
                      '$diffSign${diff.round()} pts ($pctSign${pct.toStringAsFixed(1)}%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Score & Raw Metric Comparison Bars
          Row(
            children: [
              // Assessment N (Previous)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'N (Previous)',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            '${prev.normalizedScore.round()}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '(${prev.rawMetric} ${prev.metricUnit})',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8.0),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.textMuted,
                  size: 16,
                ),
              ),

              // Assessment N+1 (Latest)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'N+1 (Latest)',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            '${latest.normalizedScore.round()}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: color,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '(${latest.rawMetric} ${latest.metricUnit})',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Visual Normalized Score Bar Comparison
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 6,
              child: Stack(
                children: [
                  Container(
                    width: double.infinity,
                    color: AppColors.surface,
                  ),
                  FractionallySizedBox(
                    widthFactor: (latest.normalizedScore / 100.0).clamp(0.0, 1.0),
                    child: Container(
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return CustomCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Column(
          children: const [
            Icon(Icons.analytics_outlined, color: AppColors.textMuted, size: 36),
            SizedBox(height: 10),
            Text(
              'No Assessments Available for Comparison',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Complete physical assessments to compare performance between test sessions.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSingleAssessmentState(AssessmentResult result) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.compare_arrows_rounded,
                color: AppColors.secondary,
                size: 22,
              ),
              const SizedBox(width: 10),
              const Text(
                'Assessment N vs N+1 Analytics',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.secondary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: AppColors.secondary, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '1 Assessment Recorded (Baseline)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Recorded ${DateFormat('MMM d, yyyy').format(result.timestamp)}. Complete a second assessment test to unlock N vs N+1 comparative analytics.',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _getColorForDimension(String dim) {
    switch (dim.toLowerCase()) {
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

  IconData _getIconForDimension(String dim) {
    switch (dim.toLowerCase()) {
      case 'speed':
        return Icons.bolt_rounded;
      case 'agility':
        return Icons.loop_rounded;
      case 'reaction':
        return Icons.timer_rounded;
      case 'endurance':
        return Icons.favorite_rounded;
      case 'balance':
        return Icons.balance_rounded;
      default:
        return Icons.fitness_center_rounded;
    }
  }
}

class _DimensionComparison {
  final String dimension;
  final AssessmentResult? previous;
  final AssessmentResult? latest;
  final double scoreDiff;
  final double percentChange;
  final bool hasComparison;
  final String? protocolNote;
  final String? crossProtocolNotice;

  _DimensionComparison({
    required this.dimension,
    required this.previous,
    required this.latest,
    required this.scoreDiff,
    required this.percentChange,
    required this.hasComparison,
    this.protocolNote,
    this.crossProtocolNotice,
  });
}
