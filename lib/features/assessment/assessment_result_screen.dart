import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../core/utils/scoring_engine.dart';
import '../../models/assessment_result.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import '../../shared/widgets/score_ring.dart';
import '../dashboard/dashboard_screen.dart';

class AssessmentResultScreen extends StatelessWidget {
  final AssessmentResult result;

  const AssessmentResultScreen({
    super.key,
    required this.result,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Assessment Complete'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            children: [
              // Result Score Card
              CustomCard(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    Text(
                      '${result.type.toUpperCase()} SCORE',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ScoreRing(
                      score: result.normalizedScore,
                      size: 160,
                      label: result.performanceRating.toUpperCase(),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceLight,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Raw Performance Metric: ${result.rawMetric} ${result.metricUnit}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Protocol Transparency & Verification Card
              CustomCard(
                child: Row(
                  children: [
                    Icon(
                      result.timingMethod != null
                          ? Icons.verified_outlined
                          : Icons.history_rounded,
                      color: result.timingMethod != null
                          ? AppColors.secondary
                          : AppColors.textMuted,
                      size: 26,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            result.timingMethod != null
                                ? (result.protocolNotes ??
                                    'Standardized Assessment')
                                : 'Legacy / Unverified Timing',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            result.timingMethod != null
                                ? 'Method: ${result.timingMethod} • Timer-assisted protocol'
                                : 'Recorded prior to protocol standardization. Timing method unverified.',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Reaction Trial Breakdown Card (when available)
              if (result.type == 'Reaction' &&
                  result.trialLatenciesMs != null &&
                  result.trialLatenciesMs!.isNotEmpty) ...[
                CustomCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.flash_on_rounded,
                            color: AppColors.accentGold,
                            size: 20,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'REACTION TRIAL BREAKDOWN',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Summary Statistics Grid
                      Row(
                        children: [
                          Expanded(
                            child: _buildMetricTile(
                              label: 'MEDIAN',
                              value:
                                  '${ScoringEngine.calculateMedian(result.trialLatenciesMs!).toStringAsFixed(1)} ms',
                              isHighlight: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildMetricTile(
                              label: 'MEAN',
                              value:
                                  '${ScoringEngine.calculateMean(result.trialLatenciesMs!).toStringAsFixed(1)} ms',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildMetricTile(
                              label: 'BEST',
                              value:
                                  '${result.trialLatenciesMs!.reduce((a, b) => a < b ? a : b)} ms',
                            ),
                          ),
                        ],
                      ),
                      if (result.prematureTaps != null &&
                          result.prematureTaps! > 0) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.accentGold,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'False Starts (Retried): ${result.prematureTaps}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      const Text(
                        'Individual Latency per Target:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (int i = 0;
                              i < result.trialLatenciesMs!.length;
                              i++)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceLight,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color:
                                      AppColors.primary.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                'T${i + 1}: ${result.trialLatenciesMs![i]} ms',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Balance Stability & Motion Card (when available)
              if (result.type == 'Balance') ...[
                if (result.timingMethod == 'camera_verified_balance' ||
                    result.timingMethod == 'interrupted_camera_balance') ...[
                  CustomCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.videocam_rounded,
                              color: AppColors.secondary,
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'AI CAMERA-VERIFIED BALANCE METRICS',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.2,
                                  color: AppColors.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildMetricTile(
                                label: 'SWAY INTENSITY',
                                value:
                                    '${(result.balanceSwayIntensity ?? 0.0).toStringAsFixed(1)}°',
                                isHighlight: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildMetricTile(
                                label: 'TORSO LEAN',
                                value:
                                    '${(result.balanceTorsoInclination ?? 0.0).toStringAsFixed(1)}°',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildMetricTile(
                                label: 'PELVIC TILT',
                                value:
                                    '${(result.balancePelvicTilt ?? 0.0).toStringAsFixed(1)}°',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                result.sensorDataQuality == 'cameraPoseVerified'
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.info_outline_rounded,
                                color: result.sensorDataQuality ==
                                        'cameraPoseVerified'
                                    ? AppColors.secondary
                                    : AppColors.accentGold,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Signal Quality: ${_formatQuality(result.sensorDataQuality)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.secondary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.secondary.withValues(alpha: 0.25),
                            ),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.privacy_tip_outlined,
                                size: 14,
                                color: AppColors.secondary,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Vision-based pose estimation tracks full-body torso inclination, pelvic tilt, and sway intensity during single-leg stance. Camera metrics are for athletic performance feedback and are not medically validated.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  CustomCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              result.accelRmsVariation != null
                                  ? Icons.sensors_rounded
                                  : Icons.timer_outlined,
                              color: AppColors.indigo,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'POSTURAL STABILITY & SENSOR METRICS',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.2,
                                  color: AppColors.textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (result.accelRmsVariation != null) ...[
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SWAY RMS',
                                  value:
                                      '${result.accelRmsVariation!.toStringAsFixed(2)} m/s²',
                                  isHighlight: true,
                                ),
                              ),
                              if (result.gyroRmsVelocity != null) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildMetricTile(
                                    label: 'ROTATION RMS',
                                    value:
                                        '${result.gyroRmsVelocity!.toStringAsFixed(2)} rad/s',
                                  ),
                                ),
                              ],
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SAMPLES',
                                  value: '${result.sensorSampleCount ?? 0}',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: AppColors.secondary,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Signal Quality: ${_formatQuality(result.sensorDataQuality)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  color: AppColors.textMuted,
                                  size: 16,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Manual Stance Timing: Real-time IMU motion streams were not available or had insufficient samples for this session.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.indigo.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.indigo.withValues(alpha: 0.25),
                            ),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.privacy_tip_outlined,
                                size: 14,
                                color: AppColors.indigo,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'IMU measurements record device acceleration variation and rotational motion as supplementary stability indicators. Phone sensors cannot detect foot ground-contact or correct body posture.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
              ],

              // Speed GPS Trajectory & Movement Card (when available)
              if (result.type == 'Speed' &&
                  (result.gpsDistanceMeters != null ||
                      result.timingMethod == 'gps_assisted_runner_30m')) ...[
                CustomCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            result.gpsDistanceMeters != null
                                ? Icons.location_on_rounded
                                : Icons.location_off_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'GPS TRAJECTORY & MOVEMENT METRICS',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                color: AppColors.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (result.gpsDistanceMeters != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _buildMetricTile(
                                label: 'DISPLACEMENT',
                                value:
                                    '${result.gpsDistanceMeters!.toStringAsFixed(1)} m',
                                isHighlight: true,
                              ),
                            ),
                            if (result.gpsAverageSpeedMs != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'AVG SPEED',
                                  value:
                                      '${result.gpsAverageSpeedMs!.toStringAsFixed(1)} m/s',
                                ),
                              ),
                            ],
                            if (result.gpsMeanAccuracyM != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'ACCURACY',
                                  value:
                                      '±${result.gpsMeanAccuracyM!.toStringAsFixed(1)} m',
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                color: AppColors.secondary,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Signal Quality: ${_formatGpsQuality(result.gpsDataQuality)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.textMuted,
                                size: 16,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Manual Solo Timing: GPS location data was unavailable or had insufficient accuracy for this sprint.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.privacy_tip_outlined,
                              size: 14,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'GPS tracking provides an experimental movement indicator. Consumer smartphone GPS (1 Hz, ±5–10m accuracy) cannot serve as an authoritative finish line gate. Official sprint scoring relies on the timer-assisted manual protocol.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Agility Change-of-Direction & Motion Card (when available)
              if (result.type == 'Agility') ...[
                CustomCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            result.agilityPeakTurnVelocity != null
                                ? Icons.sync_rounded
                                : Icons.timer_outlined,
                            color: AppColors.secondary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'CHANGE-OF-DIRECTION & MOVEMENT METRICS',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                color: AppColors.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (result.agilityPeakTurnVelocity != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _buildMetricTile(
                                label: 'PEAK TURN',
                                value:
                                    '${result.agilityPeakTurnVelocity!.toStringAsFixed(1)} rad/s',
                                isHighlight: true,
                              ),
                            ),
                            if (result.agilityPeakDynamicAccel != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'PLANT ACCEL',
                                  value:
                                      '${result.agilityPeakDynamicAccel!.toStringAsFixed(1)} m/s²',
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            Expanded(
                              child: _buildMetricTile(
                                label: 'SAMPLES',
                                value: '${result.sensorSampleCount ?? 0}',
                              ),
                            ),
                          ],
                        ),
                        if (result.checkpointSplits != null &&
                            result.checkpointSplits!.length >= 3) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Shuttle Checkpoint Splits:',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 1 (5 YD)',
                                  value: '${result.checkpointSplits![0]} s',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 2 (10 YD)',
                                  value: '${result.checkpointSplits![1]} s',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 3 (5 YD)',
                                  value: '${result.checkpointSplits![2]} s',
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                color: AppColors.secondary,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Signal Quality: ${_formatAgilityQuality(result.sensorDataQuality)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.textMuted,
                                size: 16,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Manual Shuttle Timing: Real-time IMU movement streams were not available or had insufficient samples for this session.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (result.checkpointSplits != null &&
                            result.checkpointSplits!.length >= 3) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 1 (5 YD)',
                                  value: '${result.checkpointSplits![0]} s',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 2 (10 YD)',
                                  value: '${result.checkpointSplits![1]} s',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'SPLIT 3 (5 YD)',
                                  value: '${result.checkpointSplits![2]} s',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.secondary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.privacy_tip_outlined,
                              size: 14,
                              color: AppColors.secondary,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'IMU measurements record rotational velocity and dynamic acceleration as supplementary movement indicators. Phone sensors cannot detect cone ground-touches or verify physical turn boundary lines.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Aerobic Endurance & Cooper Protocol Metrics Card (when available)
              if (result.type == 'Endurance' &&
                  (result.enduranceProtocol == 'cooper' ||
                      result.enduranceDistanceMeters != null)) ...[
                CustomCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.directions_run_rounded,
                            color: AppColors.danger,
                            size: 20,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'AEROBIC ENDURANCE & COOPER METRICS',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                color: AppColors.textMuted,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _buildMetricTile(
                              label: 'EST. VO2 MAX',
                              value: result.enduranceEstimatedVo2Max != null
                                  ? result.enduranceEstimatedVo2Max!
                                      .toStringAsFixed(1)
                                  : '--',
                              isHighlight: true,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildMetricTile(
                              label: 'DISTANCE',
                              value:
                                  '${result.enduranceDistanceMeters?.toStringAsFixed(0) ?? result.rawMetric.toStringAsFixed(0)} m',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildMetricTile(
                              label: 'AVG PACE',
                              value: ScoringEngine.formatPace(
                                  result.endurancePaceMinKm ?? 0.0),
                            ),
                          ),
                        ],
                      ),
                      if (result.enduranceLapCount != null &&
                          result.enduranceLapCount! > 0) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _buildMetricTile(
                                label: 'TRACK LAPS (400M)',
                                value: '${result.enduranceLapCount} laps',
                              ),
                            ),
                            if (result.sensorSampleCount != null &&
                                result.sensorSampleCount! > 0) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildMetricTile(
                                  label: 'GPS FIXES',
                                  value: '${result.sensorSampleCount}',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_outline_rounded,
                              color: AppColors.danger,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Tracking Method: ${_formatEnduranceQuality(result.sensorDataQuality)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.danger.withValues(alpha: 0.25),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.privacy_tip_outlined,
                              size: 14,
                              color: AppColors.danger,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Estimated VO2 Max is derived via the standard Cooper formula (1968) as an aerobic screening index. This is an indirect mathematical proxy and not a substitute for clinical cardiopulmonary exercise testing (CPET). GPS distance is subject to satellite geometry and atmospheric multipath variations.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
              CustomCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.check_circle_outline,
                            color: AppColors.secondary, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Your Key Strength',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              Text(
                                result.strengthHighlight,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(color: AppColors.surfaceLight, height: 24),
                    Row(
                      children: [
                        const Icon(Icons.center_focus_strong_rounded,
                            color: AppColors.accentGold, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Primary Focus Area',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              Text(
                                result.focusArea,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              CustomButton(
                text: 'VIEW DASHBOARD & ANALYSIS',
                icon: Icons.dashboard_rounded,
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => const DashboardScreen()),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    bool isHighlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: isHighlight
            ? AppColors.primary.withValues(alpha: 0.15)
            : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(10),
        border: isHighlight
            ? Border.all(color: AppColors.primary.withValues(alpha: 0.5))
            : null,
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: isHighlight ? AppColors.primary : AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: isHighlight ? AppColors.primary : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  String _formatQuality(String? quality) {
    switch (quality) {
      case 'cameraPoseVerified':
        return 'Camera Vision Pose Verified';
      case 'insufficientDuration':
        return 'Insufficient Duration (<3.0s)';
      case 'interrupted':
        return 'Camera Interrupted';
      case 'verified':
        return 'Verified (Accelerometer + Gyroscope)';
      case 'accelerometerOnly':
        return 'Accelerometer Only';
      case 'insufficientSamples':
        return 'Insufficient Samples (<20)';
      case 'unavailable':
        return 'Sensors Unavailable';
      default:
        return 'Manual Timing';
    }
  }

  String _formatGpsQuality(String? quality) {
    switch (quality) {
      case 'plausibleTrajectory':
        return 'Plausible Trajectory (Outdoor GPS Verified)';
      case 'unreliableSignal':
        return 'Unreliable Signal (Poor Horizontal Accuracy)';
      case 'insufficientSamples':
        return 'Insufficient Fixes (<3 samples at 1Hz)';
      case 'implausibleDisplacement':
        return 'Implausible Displacement (<10m or >60m)';
      case 'permissionDenied':
        return 'Location Permission Denied';
      case 'serviceDisabled':
        return 'GPS Location Service Disabled';
      default:
        return 'Manual Timing Fallback';
    }
  }

  String _formatAgilityQuality(String? quality) {
    switch (quality) {
      case 'verified':
        return 'Verified (Accelerometer + Gyroscope)';
      case 'accelerometerOnly':
        return 'Accelerometer Only';
      case 'insufficientSamples':
        return 'Insufficient Samples (<20)';
      case 'unavailable':
        return 'Sensors Unavailable';
      default:
        return 'Manual Timing Fallback';
    }
  }

  String _formatEnduranceQuality(String? quality) {
    switch (quality) {
      case 'gpsVerified':
        return 'GPS Trajectory Verified (Outdoor Satellite)';
      case 'manualTrackLaps':
        return 'Manual 400m Track Lap Counter';
      case 'unreliableGps':
        return 'Unreliable GPS (Poor Accuracy / Sparse Fixes)';
      case 'permissionDenied':
        return 'Location Permission Denied (Manual Fallback)';
      case 'manualTimer':
        return 'Standard Timer-Assisted';
      default:
        return 'Standard Assessment';
    }
  }
}
