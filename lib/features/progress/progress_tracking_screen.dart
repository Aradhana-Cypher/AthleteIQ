import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../models/assessment_result.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../../shared/widgets/radar_chart_widget.dart';
import '../assessment/assessment_result_screen.dart';
import '../assessment/assessment_selection_screen.dart';
import 'widgets/assessment_comparison_widget.dart';
import 'widgets/progress_line_chart.dart';

class ProgressTrackingScreen extends StatefulWidget {
  const ProgressTrackingScreen({super.key});

  @override
  State<ProgressTrackingScreen> createState() => _ProgressTrackingScreenState();
}

class _ProgressTrackingScreenState extends State<ProgressTrackingScreen> {
  int _selectedTab = 0; // 0 = History & Trends, 1 = 5-Attribute Radar
  String _historyFilter = 'All';

  final List<String> _filterCategories = [
    'All',
    'Speed',
    'Agility',
    'Reaction',
    'Endurance',
    'Balance',
  ];

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);

    final effectiveUid = authService.effectiveUserId;
    final isLive = authService.isConfigured &&
        authService.firebaseUser != null &&
        !authService.isDemoMode;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Performance Progress & History'),
      ),
      body: SafeArea(
        child: StreamBuilder<List<AssessmentResult>>(
          key: ValueKey('progress_stream_${effectiveUid ?? "none"}'),
          stream: isLive && effectiveUid != null
              ? FirestoreService().getAssessmentHistory(effectiveUid)
              : (authService.isDemoMode
                  ? Stream.value(authService.demoAssessmentHistory)
                  : Stream.value(<AssessmentResult>[])),
          builder: (context, snapshot) {
            // Handle loading connection state
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: AppColors.primary),
                    SizedBox(height: 16),
                    Text(
                      'Loading assessment history...',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              );
            }

            // Handle stream errors
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.danger,
                        size: 48,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Unable to Load History',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: () => setState(() {}),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final history = snapshot.data ?? [];

            // If user has zero assessments across all history
            if (history.isEmpty) {
              return _buildEmptyHistoryState(context);
            }

            // Calculate latest valid score and protocol for each attribute
            final Map<String, double?> latestScores = {};
            final Map<String, String> latestProtocols = {};

            // Sort history newest first to guarantee latest eligible result
            final chronologicalHistory = List<AssessmentResult>.from(history)
              ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

            for (final item in chronologicalHistory) {
              final type = item.type;
              if (!latestScores.containsKey(type) &&
                  item.isEligibleForOfficialAnalytics) {
                latestScores[type] = item.normalizedScore;
                latestProtocols[type] = _getProtocolLabel(item);
              }
            }

            return Column(
              children: [
                // Top Segmented Control (History & Trends vs. 5-Attribute Radar Profile)
                Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.surfaceLight),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildSegmentButton(
                          title: 'History & Trends',
                          icon: Icons.trending_up_rounded,
                          isSelected: _selectedTab == 0,
                          onTap: () => setState(() => _selectedTab = 0),
                        ),
                      ),
                      Expanded(
                        child: _buildSegmentButton(
                          title: 'Attribute Radar',
                          icon: Icons.pie_chart_outline_rounded,
                          isSelected: _selectedTab == 1,
                          onTap: () => setState(() => _selectedTab = 1),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Tab Body
                Expanded(
                  child: _selectedTab == 0
                      ? _buildHistoryAndTrendsView(context, history)
                      : _buildRadarProfileView(
                          context, history, latestScores, latestProtocols),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSegmentButton({
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.black : AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.black : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryAndTrendsView(
      BuildContext context, List<AssessmentResult> history) {
    // Filter history based on selected chip
    final filteredHistory = _historyFilter == 'All'
        ? history
        : history
            .where((item) =>
                item.type.toLowerCase() == _historyFilter.toLowerCase())
            .toList();

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
      children: [
        // Header Summary Card
        CustomCard(
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.history_edu_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Assessment History Log',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Builder(
                      builder: (_) {
                        final completedCount =
                            history.where((item) => item.isCompleted).length;
                        final incompleteCount =
                            history.where((item) => item.isIncomplete).length;
                        final label = incompleteCount > 0
                            ? '$completedCount Completed ($incompleteCount Incomplete • ${history.length} Total Attempts)'
                            : '$completedCount Completed Assessments Logged';
                        return Text(
                          label,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Interactive Progress Line Chart
        ProgressLineChartWidget(history: history),

        const SizedBox(height: 16),

        // Assessment N vs N+1 Comparative Analytics
        AssessmentComparisonWidget(history: history),

        const SizedBox(height: 20),

        // Category Filter Chips
        Row(
          children: [
            const Icon(
              Icons.filter_list_rounded,
              color: AppColors.textMuted,
              size: 18,
            ),
            const SizedBox(width: 8),
            const Text(
              'Filter Assessment Logs',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const Spacer(),
            Text(
              '${filteredHistory.length} of ${history.length}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _filterCategories.map((cat) {
              final isSelected = _historyFilter == cat;
              final color = _getColorForType(cat);

              return Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: FilterChip(
                  key: ValueKey('history_filter_chip_$cat'),
                  label: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.black : AppColors.textPrimary,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: color,
                  backgroundColor: AppColors.surface,
                  checkmarkColor: Colors.black,
                  showCheckmark: false,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  onSelected: (selected) {
                    if (selected) {
                      setState(() => _historyFilter = cat);
                    }
                  },
                ),
              );
            }).toList(),
          ),
        ),

        const SizedBox(height: 16),

        // Historical Records List
        if (filteredHistory.isEmpty)
          _buildFilteredEmptyState(_historyFilter)
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filteredHistory.length,
            separatorBuilder: (_, i) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = filteredHistory[index];
              return _buildHistoryItemCard(context, item);
            },
          ),

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildHistoryItemCard(BuildContext context, AssessmentResult item) {
    final color = _getColorForType(item.type);
    final protocol = _getProtocolLabel(item);

    return CustomCard(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AssessmentResultScreen(result: item),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _getIconForType(item.type),
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${item.type} Assessment',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        if (item.isIncomplete)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.danger.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppColors.danger.withValues(alpha: 0.4),
                              ),
                            ),
                            child: const Text(
                              'INCOMPLETE',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.danger,
                              ),
                            ),
                          )
                        else
                          Text(
                            '${item.normalizedScore.round()}',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: color,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat('MMM d, yyyy • h:mm a').format(item.timestamp),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceLight,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    item.isIncomplete
                        ? 'Result: Incomplete (${item.timeoutCount ?? 0} timeouts) • Not counted in official stats'
                        : 'Result: ${item.rawMetric} ${item.metricUnit} • ${item.performanceRating}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    protocol,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: color,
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

  Widget _buildRadarProfileView(
    BuildContext context,
    List<AssessmentResult> history,
    Map<String, double?> latestScores,
    Map<String, String> latestProtocols,
  ) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
      children: [
        CustomCard(
          padding: const EdgeInsets.all(16),
          child: RadarChartWidget(
            attributeScores: latestScores,
            attributeProtocols: latestProtocols,
            showLegend: true,
            showAccessibleSummary: true,
            showScaleNotice: true,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildFilteredEmptyState(String filter) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            color: AppColors.textMuted,
            size: 36,
          ),
          const SizedBox(height: 12),
          Text(
            'No $filter assessments found',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'You haven\'t completed a $filter test yet. Tap below to start your first $filter assessment.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const AssessmentSelectionScreen(),
                ),
              );
            },
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: Text('Start $filter Assessment'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _getColorForType(filter),
              foregroundColor: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHistoryState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.analytics_rounded,
            size: 64,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          const Text(
            'No Historical Assessments Yet',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Complete your initial physical assessments across Speed, Agility, Reaction, Endurance, and Balance to build your athletic talent radar profile.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          CustomButton(
            text: 'START FIRST ASSESSMENT',
            icon: Icons.play_arrow_rounded,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const AssessmentSelectionScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _getProtocolLabel(AssessmentResult item) {
    if (item.isIncomplete) {
      return 'Incomplete Attempt';
    }
    if (item.isLegacyUnknown) {
      return 'Legacy / Unverified';
    }
    if (item.type == 'Endurance') {
      return item.enduranceProtocol == 'cooper'
          ? '12-Min Cooper Run (Aerobic)'
          : 'Forearm Plank (Core)';
    }
    if (item.type == 'Speed') {
      if (item.timingMethod?.contains('gps') == true) {
        return '30m Sprint (GPS-Assisted)';
      }
      if (item.timingMethod?.contains('coach') == true) {
        return '30m Sprint (Coach-Timed)';
      }
      return '30m Sprint Protocol';
    }
    if (item.type == 'Agility') {
      return item.timingMethod?.contains('sensor') == true
          ? '5-10-5 Shuttle (Sensor)'
          : '5-10-5 Shuttle Protocol';
    }
    if (item.type == 'Balance') {
      return item.timingMethod?.contains('sensor') == true
          ? 'Single-Leg Stance (Sensor)'
          : 'Single-Leg Stance Protocol';
    }
    if (item.type == 'Reaction') {
      return '10-Trial Visual Latency';
    }
    return item.protocolNotes ?? 'Standard Protocol';
  }

  Color _getColorForType(String type) {
    switch (type.toLowerCase()) {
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

  IconData _getIconForType(String type) {
    switch (type.toLowerCase()) {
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
