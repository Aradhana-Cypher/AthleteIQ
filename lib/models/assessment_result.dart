class AssessmentResult {
  final String id;
  final String userId;
  final String type; // Speed, Agility, Reaction, Endurance, Balance
  final double rawMetric; // e.g. seconds, reps, ms
  final String metricUnit; // 's', 'ms', 'reps'
  final double normalizedScore; // 0-100
  final String performanceRating; // Excellent, Good, Average, Needs Work
  final String strengthHighlight;
  final String focusArea;
  final DateTime timestamp;
  final bool isDemoMode;
  final List<int>? trialLatenciesMs;
  final int? prematureTaps;
  final String? timingMethod;
  final String? protocolNotes;
  final double? accelRmsVariation;
  final double? gyroRmsVelocity;
  final int? sensorSampleCount;
  final String? sensorDataQuality;
  final double? gpsDistanceMeters;
  final double? gpsMeanAccuracyM;
  final int? gpsSampleCount;
  final String? gpsDataQuality;
  final double? gpsAverageSpeedMs;
  final double? agilityPeakTurnVelocity;
  final double? agilityRmsTurnVelocity;
  final double? agilityPeakDynamicAccel;
  final double? agilityRmsDynamicAccel;
  final List<double>? checkpointSplits;
  final String? enduranceProtocol;
  final double? enduranceDistanceMeters;
  final int? enduranceLapCount;
  final double? enduranceEstimatedVo2Max;
  final double? endurancePaceMinKm;
  final double? enduranceDurationSeconds;
  final int? timeoutCount;
  final double? balanceSwayIntensity;
  final double? balanceTorsoInclination;
  final double? balancePelvicTilt;

  AssessmentResult({
    required this.id,
    required this.userId,
    required this.type,
    required this.rawMetric,
    required this.metricUnit,
    required this.normalizedScore,
    required this.performanceRating,
    required this.strengthHighlight,
    required this.focusArea,
    required this.timestamp,
    this.isDemoMode = false,
    this.trialLatenciesMs,
    this.prematureTaps,
    this.timingMethod,
    this.protocolNotes,
    this.accelRmsVariation,
    this.gyroRmsVelocity,
    this.sensorSampleCount,
    this.sensorDataQuality,
    this.gpsDistanceMeters,
    this.gpsMeanAccuracyM,
    this.gpsSampleCount,
    this.gpsDataQuality,
    this.gpsAverageSpeedMs,
    this.agilityPeakTurnVelocity,
    this.agilityRmsTurnVelocity,
    this.agilityPeakDynamicAccel,
    this.agilityRmsDynamicAccel,
    this.checkpointSplits,
    this.enduranceProtocol,
    this.enduranceDistanceMeters,
    this.enduranceLapCount,
    this.enduranceEstimatedVo2Max,
    this.endurancePaceMinKm,
    this.enduranceDurationSeconds,
    this.timeoutCount,
    this.balanceSwayIntensity,
    this.balanceTorsoInclination,
    this.balancePelvicTilt,
  });

  /// Explicitly identifies incomplete attempts across all assessment types.
  bool get isIncomplete {
    if (performanceRating.toLowerCase() == 'incomplete') return true;
    if (type.toLowerCase() == 'reaction') {
      if (timeoutCount != null && timeoutCount! >= 5) return true;
      if (normalizedScore <= 0.0) return true;
      if (trialLatenciesMs != null && trialLatenciesMs!.length < 10) return true;
    }
    return false;
  }

  /// Explicitly identifies legacy historical records without standard protocol/timing metadata.
  bool get isLegacyUnknown {
    return timingMethod == null || timingMethod!.trim().isEmpty;
  }

  /// Convenience getter for non-incomplete assessments with positive score.
  bool get isCompleted => !isIncomplete && normalizedScore > 0;

  /// Canonical protocol-aware eligibility gate for official analytics,
  /// comparative tracking, trend lines, AI Coach context, and training calibration.
  bool get isEligibleForOfficialAnalytics {
    // 1. Incomplete attempts must never enter official analytics
    if (isIncomplete) return false;

    // 2. Legacy / unknown timing records must not be promoted to verified status
    if (isLegacyUnknown) return false;

    // 3. Positive score and plausible metric are baseline prerequisites
    if (normalizedScore <= 0.0 || rawMetric <= 0.0) return false;

    final method = timingMethod!.trim().toLowerCase();

    // 4. Protocol-specific verification gates
    switch (type.toLowerCase()) {
      case 'reaction':
        // Must be touchscreen visual stimulus protocol
        if (!method.contains('touchscreen') && !method.contains('reaction')) {
          return false;
        }
        // At least 10 valid trials required
        if (trialLatenciesMs == null || trialLatenciesMs!.length < 10) {
          return false;
        }
        // Every trial must be strictly in the valid range [120, 2500)
        final hasInvalidLatency =
            trialLatenciesMs!.any((ms) => ms < 120 || ms >= 2500);
        if (hasInvalidLatency) return false;
        // Cannot exceed 4 timeouts (5 timeouts trigger incomplete)
        if (timeoutCount != null && timeoutCount! >= 5) return false;
        return true;

      case 'agility':
        // Unverified solo practice and unverified manual timing must be excluded
        if (method.contains('unverified') ||
            method.contains('solo') ||
            method == 'unverifiedsolopractice' ||
            method == 'unverifiedmanualtiming' ||
            method == 'timer_assisted_manual') {
          return false;
        }
        if (protocolNotes != null) {
          final notes = protocolNotes!.toLowerCase();
          if (notes.contains('unverified') || notes.contains('solo')) {
            return false;
          }
        }
        // Sensor-assisted shuttle requires usable sensor data
        if (method.contains('sensor')) {
          if (sensorDataQuality == 'insufficientSamples' ||
              sensorDataQuality == 'unavailable') {
            return false;
          }
          return true;
        }
        if (method.contains('coach') || method.contains('shuttle')) {
          return true;
        }
        // Unclassified timing method fails closed
        return false;

      case 'speed':
        // Unverified solo runner must be excluded
        if (method.contains('solo') ||
            method.contains('runner_self_timed') ||
            method.contains('unverified')) {
          return false;
        }
        if (protocolNotes != null &&
            protocolNotes!.toLowerCase().contains('solo')) {
          return false;
        }
        // Verified Coach stopwatch is official
        if (method.contains('coach')) return true;
        // GPS-assisted sprint is experimental solo, not official ranked
        if (method.contains('gps')) return false;
        return false;

      case 'endurance':
        if (method.contains('unverified') || method.contains('solo')) {
          return false;
        }
        if (enduranceProtocol == 'cooper') {
          return rawMetric >= 500.0 ||
              (enduranceDistanceMeters != null && enduranceDistanceMeters! > 0);
        }
        // Plank hold protocol requires minimum plausible duration
        return rawMetric >= 15.0;

      case 'balance':
        if (method.contains('unverified') || method.contains('solo')) {
          return false;
        }
        if (sensorDataQuality == 'insufficientSamples' ||
            sensorDataQuality == 'unavailable' ||
            sensorDataQuality == 'insufficientDuration' ||
            sensorDataQuality == 'interrupted') {
          return false;
        }
        return rawMetric >= 3.0;

      default:
        // Any unclassified protocol fails closed for official analytics
        return false;
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'type': type,
      'rawMetric': rawMetric,
      'metricUnit': metricUnit,
      'normalizedScore': normalizedScore,
      'performanceRating': performanceRating,
      'strengthHighlight': strengthHighlight,
      'focusArea': focusArea,
      'timestamp': timestamp.toIso8601String(),
      'isDemoMode': isDemoMode,
      if (trialLatenciesMs != null) 'trialLatenciesMs': trialLatenciesMs,
      if (prematureTaps != null) 'prematureTaps': prematureTaps,
      if (timingMethod != null) 'timingMethod': timingMethod,
      if (protocolNotes != null) 'protocolNotes': protocolNotes,
      if (accelRmsVariation != null) 'accelRmsVariation': accelRmsVariation,
      if (gyroRmsVelocity != null) 'gyroRmsVelocity': gyroRmsVelocity,
      if (sensorSampleCount != null) 'sensorSampleCount': sensorSampleCount,
      if (sensorDataQuality != null) 'sensorDataQuality': sensorDataQuality,
      if (gpsDistanceMeters != null) 'gpsDistanceMeters': gpsDistanceMeters,
      if (gpsMeanAccuracyM != null) 'gpsMeanAccuracyM': gpsMeanAccuracyM,
      if (gpsSampleCount != null) 'gpsSampleCount': gpsSampleCount,
      if (gpsDataQuality != null) 'gpsDataQuality': gpsDataQuality,
      if (gpsAverageSpeedMs != null) 'gpsAverageSpeedMs': gpsAverageSpeedMs,
      if (agilityPeakTurnVelocity != null)
        'agilityPeakTurnVelocity': agilityPeakTurnVelocity,
      if (agilityRmsTurnVelocity != null)
        'agilityRmsTurnVelocity': agilityRmsTurnVelocity,
      if (agilityPeakDynamicAccel != null)
        'agilityPeakDynamicAccel': agilityPeakDynamicAccel,
      if (agilityRmsDynamicAccel != null)
        'agilityRmsDynamicAccel': agilityRmsDynamicAccel,
      if (checkpointSplits != null) 'checkpointSplits': checkpointSplits,
      if (enduranceProtocol != null) 'enduranceProtocol': enduranceProtocol,
      if (enduranceDistanceMeters != null)
        'enduranceDistanceMeters': enduranceDistanceMeters,
      if (enduranceLapCount != null) 'enduranceLapCount': enduranceLapCount,
      if (enduranceEstimatedVo2Max != null)
        'enduranceEstimatedVo2Max': enduranceEstimatedVo2Max,
      if (endurancePaceMinKm != null) 'endurancePaceMinKm': endurancePaceMinKm,
      if (enduranceDurationSeconds != null)
        'enduranceDurationSeconds': enduranceDurationSeconds,
      if (timeoutCount != null) 'timeoutCount': timeoutCount,
      if (balanceSwayIntensity != null)
        'balanceSwayIntensity': balanceSwayIntensity,
      if (balanceTorsoInclination != null)
        'balanceTorsoInclination': balanceTorsoInclination,
      if (balancePelvicTilt != null) 'balancePelvicTilt': balancePelvicTilt,
    };
  }

  factory AssessmentResult.fromMap(Map<String, dynamic> map, String id) {
    return AssessmentResult(
      id: id,
      userId: map['userId'] ?? '',
      type: map['type'] ?? 'Speed',
      rawMetric: (map['rawMetric'] as num?)?.toDouble() ?? 0.0,
      metricUnit: map['metricUnit'] ?? '',
      normalizedScore: (map['normalizedScore'] as num?)?.toDouble() ?? 0.0,
      performanceRating: map['performanceRating'] ?? 'Average',
      strengthHighlight: map['strengthHighlight'] ?? 'Consistent execution',
      focusArea: map['focusArea'] ?? 'Form and rhythm',
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      isDemoMode: map['isDemoMode'] ?? false,
      trialLatenciesMs: (map['trialLatenciesMs'] as List<dynamic>?)
          ?.map((e) => (e as num).toInt())
          .toList(),
      prematureTaps: (map['prematureTaps'] as num?)?.toInt(),
      timingMethod: map['timingMethod'] as String?,
      protocolNotes: map['protocolNotes'] as String?,
      accelRmsVariation: (map['accelRmsVariation'] as num?)?.toDouble(),
      gyroRmsVelocity: (map['gyroRmsVelocity'] as num?)?.toDouble(),
      sensorSampleCount: (map['sensorSampleCount'] as num?)?.toInt(),
      sensorDataQuality: map['sensorDataQuality'] as String?,
      gpsDistanceMeters: (map['gpsDistanceMeters'] as num?)?.toDouble(),
      gpsMeanAccuracyM: (map['gpsMeanAccuracyM'] as num?)?.toDouble(),
      gpsSampleCount: (map['gpsSampleCount'] as num?)?.toInt(),
      gpsDataQuality: map['gpsDataQuality'] as String?,
      gpsAverageSpeedMs: (map['gpsAverageSpeedMs'] as num?)?.toDouble(),
      agilityPeakTurnVelocity:
          (map['agilityPeakTurnVelocity'] as num?)?.toDouble(),
      agilityRmsTurnVelocity:
          (map['agilityRmsTurnVelocity'] as num?)?.toDouble(),
      agilityPeakDynamicAccel:
          (map['agilityPeakDynamicAccel'] as num?)?.toDouble(),
      agilityRmsDynamicAccel:
          (map['agilityRmsDynamicAccel'] as num?)?.toDouble(),
      checkpointSplits: (map['checkpointSplits'] as List<dynamic>?)
          ?.map((e) => (e as num).toDouble())
          .toList(),
      enduranceProtocol: map['enduranceProtocol'] as String?,
      enduranceDistanceMeters:
          (map['enduranceDistanceMeters'] as num?)?.toDouble(),
      enduranceLapCount: (map['enduranceLapCount'] as num?)?.toInt(),
      enduranceEstimatedVo2Max:
          (map['enduranceEstimatedVo2Max'] as num?)?.toDouble(),
      endurancePaceMinKm: (map['endurancePaceMinKm'] as num?)?.toDouble(),
      enduranceDurationSeconds:
          (map['enduranceDurationSeconds'] as num?)?.toDouble(),
      timeoutCount: (map['timeoutCount'] as num?)?.toInt(),
      balanceSwayIntensity: (map['balanceSwayIntensity'] as num?)?.toDouble(),
      balanceTorsoInclination:
          (map['balanceTorsoInclination'] as num?)?.toDouble(),
      balancePelvicTilt: (map['balancePelvicTilt'] as num?)?.toDouble(),
    );
  }
}
