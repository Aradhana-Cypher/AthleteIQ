import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/theme/app_colors.dart';
import '../../shared/widgets/custom_button.dart';
import '../../shared/widgets/custom_card.dart';
import 'live_assessment_screen.dart';

class AssessmentInstructionsScreen extends StatefulWidget {
  final Map<String, dynamic> testData;

  const AssessmentInstructionsScreen({super.key, required this.testData});

  @override
  State<AssessmentInstructionsScreen> createState() =>
      _AssessmentInstructionsScreenState();
}

class _AssessmentInstructionsScreenState
    extends State<AssessmentInstructionsScreen> {
  String _speedTimingMode = 'coach'; // 'coach' or 'runner'
  String _speedDistance = '30m'; // '30m' or '400m'
  String _balanceLeg = 'dominant'; // 'dominant' or 'non_dominant'
  String _balanceMode = 'manual'; // 'manual' or 'cameraVerified'
  String _enduranceProtocol = 'plank'; // 'plank' or 'cooper'
  String _plankMode = 'manualStopwatch'; // 'manualStopwatch' or 'cameraVerified'

  @override
  void initState() {
    super.initState();
    final protocol = widget.testData['enduranceProtocol'] as String?;
    if (protocol != null && protocol.isNotEmpty) {
      _enduranceProtocol = protocol;
    }
    final speedDist = widget.testData['speedDistance'] as String?;
    if (speedDist != null && speedDist.isNotEmpty) {
      _speedDistance = speedDist;
    }
    final plankMode = widget.testData['plankMode'] as String?;
    if (plankMode != null && plankMode.isNotEmpty && !kIsWeb) {
      _plankMode = plankMode;
    }
    final balanceMode = widget.testData['balanceMode'] as String?;
    if (balanceMode != null && balanceMode.isNotEmpty && !kIsWeb) {
      _balanceMode = balanceMode;
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.testData['type'] as String;
    final color = widget.testData['color'] as Color;

    final String title;
    final String duration;
    final IconData icon;
    if (type == 'Endurance') {
      if (_enduranceProtocol == 'cooper') {
        title = '🏃 12-Min Cooper Aerobic Run';
        duration = '12 mins';
        icon = Icons.directions_run_rounded;
      } else {
        title = '❤️ Forearm Plank Hold';
        duration = '2 - 5 mins';
        icon = Icons.favorite_rounded;
      }
    } else if (type == 'Speed' && _speedTimingMode == 'gps' && _speedDistance == '400m') {
      title = '🏃 400m GPS Track Sprint';
      duration = '1 - 3 mins';
      icon = Icons.directions_run_rounded;
    } else {
      title = widget.testData['title'] as String;
      duration = widget.testData['duration'] as String;
      icon = widget.testData['icon'] as IconData;
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('$type Test Instructions')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Badge
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      color: color,
                      size: 32,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'Estimated Duration: $duration',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Protocol Transparency Banner
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: color, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          type == 'Reaction'
                              ? Icons.touch_app_rounded
                              : Icons.timer_outlined,
                          size: 24,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          type == 'Reaction'
                              ? 'TOUCHSCREEN LATENCY TEST'
                              : 'TIMER-ASSISTED MANUAL PROTOCOL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.1,
                            color: color,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'NO CAMERA TRACKING',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _protocolSummary(type),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),

              // Optional Mode Selector for Speed
              if (type == 'Speed') ...[
                const SizedBox(height: 20),
                const Text(
                  'Timing Method Role',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Coach / Spotter',
                        subtitle: 'Recommended (at finish line)',
                        isSelected: _speedTimingMode == 'coach',
                        onTap: () => setState(() => _speedTimingMode = 'coach'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Runner Solo',
                        subtitle: 'Carry phone & stop on cross',
                        isSelected: _speedTimingMode == 'runner',
                        onTap: () => setState(() => _speedTimingMode = 'runner'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _RoleChoiceCard(
                  title: 'Runner Solo (GPS Experimental)',
                  subtitle:
                      'Outdoor GPS displacement verification alongside stopwatch. Not an official gate.',
                  isSelected: _speedTimingMode == 'gps',
                  onTap: () => setState(() => _speedTimingMode = 'gps'),
                ),
                if (_speedTimingMode == 'gps') ...[
                  const SizedBox(height: 12),
                  const Text(
                    'GPS Sprint Course Target',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _RoleChoiceCard(
                          title: '30m Straight',
                          subtitle: 'Straight-line displacement',
                          isSelected: _speedDistance == '30m',
                          onTap: () => setState(() => _speedDistance = '30m'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _RoleChoiceCard(
                          title: '400m Track',
                          subtitle: 'Oval path distance (Lap)',
                          isSelected: _speedDistance == '400m',
                          onTap: () => setState(() => _speedDistance = '400m'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],

              // Optional Leg Selector for Balance
              if (type == 'Balance') ...[
                const SizedBox(height: 20),
                const Text(
                  'Stance Leg to Test',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Dominant Leg',
                        subtitle: 'Primary stance foot',
                        isSelected: _balanceLeg == 'dominant',
                        onTap: () => setState(() => _balanceLeg = 'dominant'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Non-Dominant',
                        subtitle: 'Support stance foot',
                        isSelected: _balanceLeg == 'non_dominant',
                        onTap: () =>
                            setState(() => _balanceLeg = 'non_dominant'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Balance Assessment Mode',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Manual Balance',
                        subtitle: 'Stopwatch with phone IMU motion tracking',
                        isSelected: _balanceMode == 'manual',
                        onTap: () => setState(() => _balanceMode = 'manual'),
                      ),
                    ),
                    if (!kIsWeb) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: _RoleChoiceCard(
                          title: 'AI Camera-Verified',
                          subtitle: 'Vision pose tracking detects sway & balance loss',
                          isSelected: _balanceMode == 'cameraVerified',
                          onTap: () =>
                              setState(() => _balanceMode = 'cameraVerified'),
                        ),
                      ),
                    ],
                  ],
                ),
                if (_balanceMode == 'cameraVerified' && !kIsWeb) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.secondary.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.videocam_rounded,
                            color: AppColors.secondary, size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Camera Setup Guidelines',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '• Place phone on a stable surface or tripod 2.0–2.5 metres away in portrait mode.\n'
                                '• Stand with head and both feet fully visible in the frame.\n'
                                '• Keep the lifted foot clearly raised (10–15 cm) throughout the hold.\n'
                                '• Assessment stops automatically upon confirmed loss of balance or manual tap.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],

              // Optional Protocol Selector for Endurance
              if (type == 'Endurance') ...[
                const SizedBox(height: 20),
                const Text(
                  'Endurance Assessment Protocol',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _RoleChoiceCard(
                        title: 'Forearm Plank',
                        subtitle: 'Core isometric hold to failure',
                        isSelected: _enduranceProtocol == 'plank',
                        onTap: () =>
                            setState(() => _enduranceProtocol = 'plank'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _RoleChoiceCard(
                        title: '12-Min Cooper Run',
                        subtitle: 'Aerobic distance & VO2 max proxy',
                        isSelected: _enduranceProtocol == 'cooper',
                        onTap: () =>
                            setState(() => _enduranceProtocol = 'cooper'),
                      ),
                    ),
                  ],
                ),
                if (_enduranceProtocol == 'plank') ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Plank Timing & Posture Verification Mode',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _RoleChoiceCard(
                          title: 'Manual Stopwatch',
                          subtitle: 'Self-timed hold with manual STOP tap',
                          isSelected: _plankMode == 'manualStopwatch',
                          onTap: () =>
                              setState(() => _plankMode = 'manualStopwatch'),
                        ),
                      ),
                      if (!kIsWeb) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: _RoleChoiceCard(
                            title: 'AI Camera-Verified',
                            subtitle: 'Pose tracking pauses timer on form fault',
                            isSelected: _plankMode == 'cameraVerified',
                            onTap: () =>
                                setState(() => _plankMode = 'cameraVerified'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],

              // Optional Placement Guidance for Agility
              if (type == 'Agility') ...[
                const SizedBox(height: 20),
                const Text(
                  'Phone Placement & Movement Tracking',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.secondary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.sensors_rounded,
                          color: AppColors.secondary, size: 24),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Secure phone in a running waistband or pocket for hands-free movement. Smartphone IMU sensors record plant-cut acceleration and rotational turn rate.',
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

              const SizedBox(height: 24),

              const Text(
                'Protocol Procedure & Rules',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),

              const SizedBox(height: 12),

              CustomCard(
                child: Column(
                  children: _buildProtocolSteps(type),
                ),
              ),

              const SizedBox(height: 28),

              CustomButton(
                text: 'START ASSESSMENT NOW',
                icon: Icons.play_arrow_rounded,
                onPressed: () {
                  final enrichedTestData =
                      Map<String, dynamic>.from(widget.testData)
                        ..['speedTimingMode'] = _speedTimingMode
                        ..['speedDistance'] = _speedDistance
                        ..['balanceLeg'] = _balanceLeg
                        ..['enduranceProtocol'] = _enduranceProtocol;

                  if (type == 'Speed' && _speedTimingMode == 'gps' && _speedDistance == '400m') {
                    enrichedTestData['title'] = '🏃 400m GPS Track Sprint';
                    enrichedTestData['duration'] = '1 - 3 mins';
                    enrichedTestData['target'] = '400m Track Sprint';
                    enrichedTestData['icon'] = Icons.directions_run_rounded;
                  }

                  if (type == 'Balance') {
                    enrichedTestData['balanceLeg'] = _balanceLeg;
                    enrichedTestData['balanceMode'] =
                        kIsWeb ? 'manual' : _balanceMode;
                  }

                  if (type == 'Endurance') {
                    if (_enduranceProtocol == 'cooper') {
                      enrichedTestData['metricUnit'] = 'm';
                      enrichedTestData['title'] = '🏃 12-Min Cooper Aerobic Run';
                      enrichedTestData['duration'] = '12 mins';
                      enrichedTestData['icon'] = Icons.directions_run_rounded;
                    } else {
                      enrichedTestData['metricUnit'] = 'seconds';
                      enrichedTestData['title'] = '❤️ Forearm Plank Hold';
                      enrichedTestData['duration'] = '2 - 5 mins';
                      enrichedTestData['icon'] = Icons.favorite_rounded;
                      enrichedTestData['plankMode'] =
                          kIsWeb ? 'manualStopwatch' : _plankMode;
                    }
                  }

                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) =>
                          LiveAssessmentScreen(testData: enrichedTestData),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _protocolSummary(String type) {
    if (type == 'Endurance') {
      if (_enduranceProtocol == 'cooper') {
        return '12-Minute Cooper Aerobic Run/Walk Protocol. Cover maximum distance across 12 continuous minutes on track or flat ground. Cumulative distance tracked via GPS with manual +400m LAP button fallback. Incomplete trials under 3 min or 400m are rejected.';
      }
      return (_plankMode == 'cameraVerified' && !kIsWeb)
          ? 'AI Camera-Verified Forearm Plank hold. Place phone sideways with full body (shoulders, hips, ankles) in view. Camera automatically pauses timer on hip sag, pike, or athlete leaving frame.'
          : 'Standardized Forearm Plank hold. Maintain a rigid straight body from head to heels. Tap STOP the instant posture breaks or hips sag. Camera posture tracking is not used; self-report with honesty.';
    }

    return switch (type) {
      'Speed' => _speedTimingMode == 'gps' && _speedDistance == '400m'
          ? '400m Track Sprint Protocol. Cover 1 standard 400m lap on an outdoor running track. Cumulative distance is tracked via GPS with waypoint noise filtering. Tap STOP upon crossing the 400m line. Times <42.0s or >180.0s are rejected.'
          : 'Sprint timing begins at the audible "GO!" signal and terminates when you tap STOP upon crossing the marked 30-meter line. Movement is not automatically sensed by camera. Times <2.80s are rejected as invalid.',
      'Agility' =>
        'Follow the 3-cone 5-10-5 shuttle sequence: Center Start -> Cut Right (5 yds) -> Cut Left (10 yds) -> Center Finish (5 yds). Tap cone checkpoints or finish line. Direction cuts are self-verified. Times <3.50s are rejected as invalid.',
      'Reaction' =>
        'Ten stimulus targets will appear at randomized screen locations after variable delays (1.2–3.0s). Taps prior to appearance count as false starts. Responses over 2.5s are logged as timeouts.',
      'Balance' => (_balanceMode == 'cameraVerified' && !kIsWeb)
          ? 'AI Camera-Verified Single-Leg Stance. Stand 2.0–2.5m away with full body visible. Vision tracking monitors torso sway, pelvic tilt, and automatically freezes timer upon confirmed loss of balance.'
          : 'Single-Leg Stance hold. Stand on one leg with hands on hips. Tap STOP immediately when the non-stance foot touches down, hands leave hips, or the foot hops. Camera sway tracking is not used.',
      _ =>
        'Standardized timer-assisted assessment. Follow the instructions carefully.',
    };
  }

  List<Widget> _buildProtocolSteps(String type) {
    if (type == 'Endurance' && _enduranceProtocol == 'cooper') {
      return const [
        _StepItem(
          number: '1',
          title: 'Mark 400m Track or Open Flat Course',
          subtitle:
              'Choose a standard 400m outdoor running track or flat open path with clear sky visibility for GPS.',
        ),
        _StepItem(
          number: '2',
          title: 'Continuous 12-Minute Effort',
          subtitle:
              'Timing runs continuously for 12:00 minutes. Pace yourself to maximize total distance covered running or walking.',
        ),
        _StepItem(
          number: '3',
          title: 'GPS Tracking & +400m Lap Fallback',
          subtitle:
              'GPS accumulates distance automatically. If running on a track or indoors, tap "+400m LAP" at each completed lap.',
        ),
        _StepItem(
          number: '4',
          title: 'Honest Completion & Thresholds',
          subtitle:
              'Stop upon timer completion or exhaustion. Trials under 3 minutes or under 400m are rejected as incomplete.',
        ),
      ];
    }

    if (type == 'Speed' && _speedTimingMode == 'gps' && _speedDistance == '400m') {
      return const [
        _StepItem(
          number: '1',
          title: 'Mark 400m Track or Open Circuit',
          subtitle:
              'Use a standard 400m outdoor running track or flat open loop with clear sky visibility for GPS.',
        ),
        _StepItem(
          number: '2',
          title: 'Timing Starts on "GO!" Signal',
          subtitle:
              'Get into starting position. Timing begins only when the 3-2-1 countdown ends and audio "GO!" sounds.',
        ),
        _StepItem(
          number: '3',
          title: 'Continuous Lap & Finish Tap',
          subtitle:
              'Sprint 1 full 400m lap. Runner taps STOP immediately upon crossing the finish line.',
        ),
        _StepItem(
          number: '4',
          title: 'Provisional Sanity Bounds',
          subtitle:
              'Trials under 42.0s or over 180.0s are rejected as invalid measurements.',
        ),
      ];
    }

    final steps = switch (type) {
      'Speed' => [
          const _StepItem(
            number: '1',
            title: 'Mark 30m Straight Course',
            subtitle:
                'Measure 30 meters on track or flat turf with clear start and finish markers.',
          ),
          const _StepItem(
            number: '2',
            title: 'Timing Starts on "GO!" Signal',
            subtitle:
                'Get into starting position. Timing begins only when the 3-2-1 countdown ends and audio "GO!" sounds.',
          ),
          const _StepItem(
            number: '3',
            title: 'Sprint Finish Procedure',
            subtitle:
                'Sprint at max effort. Coach or runner taps STOP the instant chest crosses the 30m line.',
          ),
          const _StepItem(
            number: '4',
            title: 'Provisional Sanity Bounds',
            subtitle:
                'Trials under 2.80s or over 15.00s are rejected as invalid measurements and will not be scored.',
          ),
        ],
      'Agility' => [
          const _StepItem(
            number: '1',
            title: 'Set Up 3 Cones (10 yds Total)',
            subtitle:
                'Place 3 cones in a line 5 yards apart: Cone 2 (Left), Cone 1 (Center Start), Cone 3 (Right).',
          ),
          const _StepItem(
            number: '2',
            title: 'Start at Center Cone',
            subtitle:
                'Straddle the center line in a 3-point athletic stance facing the sideline.',
          ),
          const _StepItem(
            number: '3',
            title: 'Execute Sequence on "GO!"',
            subtitle:
                'Sprint 5 yds right to Cone 3 (touch line), cut 10 yds left to Cone 2 (touch line), cut 5 yds through center.',
          ),
          const _StepItem(
            number: '4',
            title: 'Checkpoints & Sanity Bounds',
            subtitle:
                'Tap cone checkpoints or finish line. Trials under 3.50s or over 16.00s are rejected as invalid.',
          ),
        ],
      'Endurance' => [
          const _StepItem(
            number: '1',
            title: 'Forearm Plank Setup',
            subtitle:
                'Forearms flat on floor, elbows aligned directly under shoulders, legs extended straight.',
          ),
          const _StepItem(
            number: '2',
            title: 'Straight Spine & Neutral Pelvis',
            subtitle:
                'Engage core and glutes to form a continuous straight line from crown of head to heels.',
          ),
          const _StepItem(
            number: '3',
            title: 'Explicit Failure Stop Rule',
            subtitle:
                'Tap STOP immediately when hips sag, hips pike, or knees touch ground. Inaction falsifies the result.',
          ),
          const _StepItem(
            number: '4',
            title: 'Safety & Incomplete Threshold',
            subtitle:
                'Stop if lower back pain occurs. Holds under 15s are incomplete and will not be scored.',
          ),
        ],
      'Balance' => (_balanceMode == 'cameraVerified' && !kIsWeb)
          ? [
              const _StepItem(
                number: '1',
                title: 'Camera Placement & Stance',
                subtitle:
                    'Place phone on stable surface or tripod 2.0–2.5m away in portrait mode. Ensure head and feet are visible.',
              ),
              const _StepItem(
                number: '2',
                title: 'Elevate Non-Stance Leg on "GO!"',
                subtitle:
                    'Lift free foot 10–15 cm off floor without touching stance leg. Keep hands placed firmly on hips.',
              ),
              const _StepItem(
                number: '3',
                title: 'Automatic & Manual Stop',
                subtitle:
                    'Vision pose tracking automatically detects balance loss and stops test. You can also tap STOP at any time.',
              ),
              const _StepItem(
                number: '4',
                title: 'Incomplete Threshold',
                subtitle:
                    'Holds under 3.0s are incomplete and will not be scored. Official scores reflect verified stable duration.',
              ),
            ]
          : [
              const _StepItem(
                number: '1',
                title: 'Barefoot Single-Leg Setup',
                subtitle:
                    'Stand on flat floor near a wall for safety. Hands placed firmly on hips.',
              ),
              const _StepItem(
                number: '2',
                title: 'Elevate Non-Stance Leg on "GO!"',
                subtitle:
                    'Lift free foot 10–15 cm off floor without touching or wrapping around stance leg. Gaze forward.',
              ),
              const _StepItem(
                number: '3',
                title: 'Explicit Failure Stop Rule',
                subtitle:
                    'Tap STOP the instant free foot touches down, hands leave hips, or stance foot hops/pivots.',
              ),
              const _StepItem(
                number: '4',
                title: 'Incomplete Threshold',
                subtitle:
                    'Holds under 3s are considered false starts and will not be scored. Steady yourself and retry.',
              ),
            ],
      'Reaction' => [
          const _StepItem(
            number: '1',
            title: 'Ready Position',
            subtitle:
                'Hold device securely with thumb or index finger hovering over the screen area.',
          ),
          const _StepItem(
            number: '2',
            title: 'Ten Randomized Target Trials',
            subtitle:
                'Target circles will appear at random positions after variable delays (1.2–3.0s). Tap immediately.',
          ),
          const _StepItem(
            number: '3',
            title: 'False Start & Timeout Policy',
            subtitle:
                'Tapping before stimulus appears triggers a false-start retry. Responses after 2.5s log a timeout.',
          ),
          const _StepItem(
            number: '4',
            title: 'Median Latency Scoring',
            subtitle:
                'Score is computed from the statistical median of 10 valid trials to eliminate single-trial outlier skew.',
          ),
        ],
      _ => [
          const _StepItem(
            number: '1',
            title: 'Warm Up Properly',
            subtitle: 'Perform 3 minutes of dynamic movement.',
          ),
        ],
    };

    final items = <Widget>[];
    for (int i = 0; i < steps.length; i++) {
      items.add(steps[i]);
      if (i < steps.length - 1) {
        items.add(const Divider(color: AppColors.surfaceLight, height: 20));
      }
    }
    return items;
  }
}

class _RoleChoiceCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _RoleChoiceCard({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withValues(alpha: 0.15)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.surfaceLight,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isSelected ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepItem extends StatelessWidget {
  final String number;
  final String title;
  final String subtitle;

  const _StepItem({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: AppColors.primary,
          child: Text(
            number,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
