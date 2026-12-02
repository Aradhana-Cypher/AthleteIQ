import 'dart:async';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import '../../app/theme/app_colors.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/feedback_service.dart';
import '../../core/services/firestore_service.dart';
import '../../core/services/balance_sensor_service.dart';
import '../../core/services/balance_camera_pose_service.dart';
import '../../core/services/balance_geometry_engine.dart';
import '../../core/services/balance_stability_service.dart';
import '../../core/services/speed_location_service.dart';
import '../../core/services/agility_sensor_service.dart';
import '../../core/services/endurance_service.dart';
import '../../core/services/plank_camera_pose_service.dart';
import '../../core/services/plank_posture_state_machine.dart';
import '../../core/utils/scoring_engine.dart';
import '../../models/assessment_result.dart';
import '../../shared/widgets/custom_button.dart';
import 'assessment_result_screen.dart';

class LiveAssessmentScreen extends StatefulWidget {
  final Map<String, dynamic> testData;
  final CameraController? cameraController;
  final PlankCameraPoseService? plankPoseService;
  final BalanceCameraPoseService? balancePoseService;

  const LiveAssessmentScreen({
    super.key,
    required this.testData,
    this.cameraController,
    this.plankPoseService,
    this.balancePoseService,
  });

  @override
  State<LiveAssessmentScreen> createState() => _LiveAssessmentScreenState();
}

class _LiveAssessmentScreenState extends State<LiveAssessmentScreen>
    with WidgetsBindingObserver {
  int _countdown = 3;
  bool _isCountingDown = true;
  bool _isRunning = false;
  bool _isFinishing = false;
  bool _isExitDialogShowing = false;
  Timer? _countdownTimer;
  Timer? _liveTickerTimer;
  Timer? _stimulusTimer;
  Timer? _stimulusTimeoutTimer;
  Timer? _prematureNoticeTimer;

  // Monotonic Stopwatches
  final Stopwatch _overallStopwatch = Stopwatch();
  final Stopwatch _reactionStopwatch = Stopwatch();

  // Test metrics
  int _elapsedMilliseconds = 0;
  int _reactionTapsCount = 0;
  int _reactionValidTapsCount = 0;
  final List<int> _reactionTimesMs = [];
  bool _stimulusActive = false;
  int _prematureTapsCount = 0;
  int _timeoutsCount = 0;
  String? _prematureTapNotice;

  // Agility 3-Cone Sequence Stage: 1 (Sprint to Right), 2 (Cut to Left), 3 (Sprint through Center)
  int _agilityStage = 1;

  // Reaction target position (0.0 to 1.0)
  double _targetX = 0.5;
  double _targetY = 0.5;

  final Random _random = Random();

  // Balance sensor integration service and attempt summary
  final BalanceSensorService _balanceSensorService = BalanceSensorService();
  BalanceSensorSummary? _balanceSensorSummary;

  // Speed GPS integration service and attempt summary
  final SpeedLocationService _speedLocationService = SpeedLocationService();
  SpeedLocationSummary? _speedLocationSummary;

  // Agility sensor integration service, summary, and checkpoint timings
  final AgilitySensorService _agilitySensorService = AgilitySensorService();
  AgilitySensorSummary? _agilitySensorSummary;
  final List<double> _agilityCheckpointTimes = [];

  // Endurance protocol service and attempt summary
  final EnduranceService _enduranceService = EnduranceService();
  EnduranceSummary? _enduranceSummary;

  // Camera Plank integration service, controller, and subscription
  bool _isCameraPlank = false;
  CameraController? _cameraController;
  CameraDescription? _cameraDescription;
  PlankCameraPoseService? _plankPoseService;
  StreamSubscription<PlankSessionSnapshot>? _plankSnapshotSubscription;
  PlankSessionSnapshot? _latestPlankSnapshot;

  // Camera Balance integration service and subscription
  bool _isCameraBalance = false;
  BalanceCameraPoseService? _balancePoseService;
  StreamSubscription<BalanceSessionSnapshot>? _balanceSnapshotSubscription;
  BalanceSessionSnapshot? _latestBalanceSnapshot;

  bool _isCameraInitializing = false;
  String? _cameraFallbackMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final type = widget.testData['type'] as String?;
    final protocol = widget.testData['enduranceProtocol'] as String?;
    final plankMode = widget.testData['plankMode'] as String?;
    final balanceMode = widget.testData['balanceMode'] as String?;
    _isCameraPlank = !kIsWeb &&
        type == 'Endurance' &&
        protocol == 'plank' &&
        plankMode == 'cameraVerified';
    _isCameraBalance = !kIsWeb &&
        type == 'Balance' &&
        balanceMode == 'cameraVerified';

    if (_isCameraPlank) {
      _initCameraPlank();
    } else if (_isCameraBalance) {
      _initCameraBalance();
    }
    _startCountdown();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isCameraPlank && !_isCameraBalance) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isCameraPlank) {
        _plankPoseService?.notifyCameraInterrupted();
      } else if (_isCameraBalance) {
        _balancePoseService?.notifyCameraInterrupted();
      }
    } else if (state == AppLifecycleState.resumed &&
        _isRunning &&
        !_isFinishing) {
      _reconnectCameraStream();
    }
  }

  Future<void> _reconnectCameraStream() async {
    if (_isFinishing ||
        !mounted ||
        _cameraController == null) {
      return;
    }
    try {
      if (_cameraController!.value.isStreamingImages) return;
      if (_isCameraPlank && _plankPoseService != null) {
        await _plankPoseService!.restartStream(
          cameraController: _cameraController!,
          cameraDescription:
              _cameraDescription ?? _cameraController!.description,
        );
      } else if (_isCameraBalance && _balancePoseService != null) {
        await _balancePoseService!.restartStream(
          cameraController: _cameraController!,
          cameraDescription:
              _cameraDescription ?? _cameraController!.description,
        );
      }
    } catch (e) {
      debugPrint('[CameraStream] Reconnect error: $e');
      if (_isCameraPlank) {
        _plankPoseService?.notifyCameraInterrupted();
      } else if (_isCameraBalance) {
        _balancePoseService?.notifyCameraInterrupted();
      }
    }
  }

  Future<void> _initCameraPlank() async {
    if (kIsWeb) {
      _fallbackToManualMode(
        'Camera posture tracking is not supported on Web. Switched to manual stopwatch.',
      );
      return;
    }

    setState(() => _isCameraInitializing = true);

    try {
      if (widget.cameraController != null) {
        _cameraController = widget.cameraController;
        _cameraDescription = widget.cameraController!.description;
        if (!_cameraController!.value.isInitialized) {
          await _cameraController!.initialize();
        }
      } else {
        final cameras = await availableCameras();
        if (cameras.isEmpty) {
          _fallbackToManualMode(
            'No cameras available on this device. Switched to manual stopwatch.',
          );
          return;
        }
        final camera = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cameras.first,
        );
        _cameraDescription = camera;
        final controller = CameraController(
          camera,
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
              ? ImageFormatGroup.nv21
              : ImageFormatGroup.bgra8888,
        );
        await controller.initialize();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        _cameraController = controller;
      }

      _plankPoseService = widget.plankPoseService ?? PlankCameraPoseService();

      _plankSnapshotSubscription =
          _plankPoseService!.sessionStream.listen((snapshot) {
        if (!mounted) return;
        setState(() {
          _latestPlankSnapshot = snapshot;
          _elapsedMilliseconds = snapshot.committedHoldMs;
        });
      });

      if (mounted) {
        setState(() => _isCameraInitializing = false);
      }

      if (_isRunning &&
          !_isFinishing &&
          _cameraController != null &&
          _cameraController!.value.isInitialized) {
        await _plankPoseService!.startSession(
          cameraController: _cameraController!,
          cameraDescription:
              _cameraDescription ?? _cameraController!.description,
        );
      }
    } catch (e) {
      debugPrint('[CameraPlank] Init exception: $e');
      String msg =
          'Camera initialization failed. Switched to manual stopwatch.';
      if (e is CameraException) {
        if (e.code == 'CameraAccessDenied' ||
            e.code == 'CameraAccessDeniedWithoutPrompt') {
          msg = 'Camera permission denied. Switched to manual stopwatch.';
        } else if (e.code == 'CameraAccessRestricted') {
          msg = 'Camera access restricted. Switched to manual stopwatch.';
        }
      }
      _fallbackToManualMode(msg);
    }
  }

  Future<void> _initCameraBalance() async {
    if (kIsWeb) {
      _fallbackToManualMode(
        'Camera posture tracking is not supported on Web. Switched to manual balance.',
      );
      return;
    }

    setState(() => _isCameraInitializing = true);

    try {
      if (widget.cameraController != null) {
        _cameraController = widget.cameraController;
        _cameraDescription = widget.cameraController!.description;
        if (!_cameraController!.value.isInitialized) {
          await _cameraController!.initialize();
        }
      } else {
        final cameras = await availableCameras();
        if (cameras.isEmpty) {
          _fallbackToManualMode(
            'No cameras available on this device. Switched to manual balance.',
          );
          return;
        }
        final camera = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cameras.first,
        );
        _cameraDescription = camera;
        final controller = CameraController(
          camera,
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
              ? ImageFormatGroup.nv21
              : ImageFormatGroup.bgra8888,
        );
        await controller.initialize();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        _cameraController = controller;
      }

      final stanceLeg = BalanceStanceLeg.fromString(
        widget.testData['balanceLeg'] as String?,
      );

      _balancePoseService = widget.balancePoseService ??
          BalanceCameraPoseService(stanceLeg: stanceLeg);

      _balanceSnapshotSubscription =
          _balancePoseService!.sessionStream.listen((snapshot) {
        if (!mounted) return;
        setState(() {
          _latestBalanceSnapshot = snapshot;
          _elapsedMilliseconds = (snapshot.committedHoldSeconds * 1000).round();
        });
        if (snapshot.isBalanceLost && _isRunning && !_isFinishing) {
          _finishTest();
        }
      });

      if (mounted) {
        setState(() => _isCameraInitializing = false);
      }

      if (_isRunning &&
          !_isFinishing &&
          _cameraController != null &&
          _cameraController!.value.isInitialized) {
        await _balancePoseService!.startSession(
          cameraController: _cameraController!,
          cameraDescription:
              _cameraDescription ?? _cameraController!.description,
        );
      }
    } catch (e) {
      debugPrint('[CameraBalance] Init exception: $e');
      String msg =
          'Camera initialization failed. Switched to manual balance.';
      if (e is CameraException) {
        if (e.code == 'CameraAccessDenied' ||
            e.code == 'CameraAccessDeniedWithoutPrompt') {
          msg = 'Camera permission denied. Switched to manual balance.';
        } else if (e.code == 'CameraAccessRestricted') {
          msg = 'Camera access restricted. Switched to manual balance.';
        }
      }
      _fallbackToManualMode(msg);
    }
  }

  void _fallbackToManualMode(String message) {
    if (!mounted) return;
    setState(() {
      _isCameraPlank = false;
      _isCameraBalance = false;
      _cameraFallbackMessage = message;
      _isCameraInitializing = false;
    });
    _cleanupCameraPlank();
    _cleanupCameraBalance();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: AppColors.accentGold,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    });
  }

  Future<void> _cleanupCameraPlank() async {
    _plankSnapshotSubscription?.cancel();
    _plankSnapshotSubscription = null;
    if (_plankPoseService != null) {
      final service = _plankPoseService!;
      _plankPoseService = null;
      await service.dispose();
    }
    if (_cameraController != null && !_isCameraBalance) {
      final controller = _cameraController!;
      _cameraController = null;
      await controller.dispose();
    }
  }

  Future<void> _cleanupCameraBalance() async {
    _balanceSnapshotSubscription?.cancel();
    _balanceSnapshotSubscription = null;
    if (_balancePoseService != null) {
      final service = _balancePoseService!;
      _balancePoseService = null;
      await service.dispose();
    }
    if (_cameraController != null && !_isCameraPlank) {
      final controller = _cameraController!;
      _cameraController = null;
      await controller.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _liveTickerTimer?.cancel();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();
    _overallStopwatch.stop();
    _reactionStopwatch.stop();
    _balanceSensorService.dispose();
    _speedLocationService.dispose();
    _agilitySensorService.dispose();
    _enduranceService.dispose();
    _plankSnapshotSubscription?.cancel();
    _plankSnapshotSubscription = null;
    _plankPoseService?.dispose();
    _balanceSnapshotSubscription?.cancel();
    _balanceSnapshotSubscription = null;
    _balancePoseService?.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  void _resetAndRetryTest() {
    _countdownTimer?.cancel();
    _liveTickerTimer?.cancel();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();
    _overallStopwatch.reset();
    _reactionStopwatch.reset();
    _balanceSensorService.cancel();
    _balanceSensorSummary = null;
    _speedLocationService.cancel();
    _speedLocationSummary = null;
    _agilitySensorService.cancel();
    _agilitySensorSummary = null;
    _agilityCheckpointTimes.clear();
    _enduranceService.cancel();
    _enduranceSummary = null;
    _plankSnapshotSubscription?.cancel();
    _plankSnapshotSubscription = null;
    _plankPoseService?.dispose();
    _plankPoseService = null;
    _latestPlankSnapshot = null;
    _balanceSnapshotSubscription?.cancel();
    _balanceSnapshotSubscription = null;
    _balancePoseService?.dispose();
    _balancePoseService = null;
    _latestBalanceSnapshot = null;
    if (_isCameraPlank) {
      _initCameraPlank();
    } else if (_isCameraBalance) {
      _initCameraBalance();
    }

    setState(() {
      _countdown = 3;
      _isCountingDown = true;
      _isRunning = false;
      _isFinishing = false;
      _isExitDialogShowing = false;
      _elapsedMilliseconds = 0;
      _reactionTapsCount = 0;
      _reactionValidTapsCount = 0;
      _reactionTimesMs.clear();
      _stimulusActive = false;
      _prematureTapsCount = 0;
      _timeoutsCount = 0;
      _prematureTapNotice = null;
      _agilityStage = 1;
    });

    _startCountdown();
  }

  void _startCountdown() {
    FeedbackService.playCountdownBeep(_countdown);

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown > 1) {
        setState(() {
          _countdown--;
        });
        FeedbackService.playCountdownBeep(_countdown);
      } else {
        t.cancel();
        FeedbackService.playGoBeep();
        setState(() {
          _isCountingDown = false;
          _isRunning = true;
        });
        // Timing starts strictly upon the GO signal
        _overallStopwatch.reset();
        _overallStopwatch.start();
        _startLiveTicker();

        if (_isCameraPlank &&
            _cameraController != null &&
            _cameraController!.value.isInitialized &&
            _plankPoseService != null &&
            !_plankPoseService!.isSessionActive) {
          _plankPoseService!.startSession(
            cameraController: _cameraController!,
            cameraDescription:
                _cameraDescription ?? _cameraController!.description,
          );
        } else if (_isCameraBalance &&
            _cameraController != null &&
            _cameraController!.value.isInitialized &&
            _balancePoseService != null &&
            !_balancePoseService!.isSessionActive) {
          _balancePoseService!.startSession(
            cameraController: _cameraController!,
            cameraDescription:
                _cameraDescription ?? _cameraController!.description,
          );
        }
      }
    });
  }

  void _startLiveTicker() {
    final type = widget.testData['type'] as String;

    _liveTickerTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (_isRunning && mounted) {
        if (!_isCameraPlank && !_isCameraBalance) {
          setState(() {
            _elapsedMilliseconds = _overallStopwatch.elapsedMilliseconds;
          });
        }

        // Cooper 12-minute test reaches standard completion at 720 seconds
        if (type == 'Endurance' &&
            widget.testData['enduranceProtocol'] == 'cooper' &&
            _elapsedMilliseconds >= 720000 &&
            !_isFinishing) {
          _finishTest();
        }
      }
    });

    if (type == 'Reaction') {
      _triggerNextReactionStimulus();
    } else if (type == 'Balance') {
      _balanceSensorSummary = null;
      if (!_isCameraBalance) {
        _balanceSensorService.startCollection();
      }
    } else if (type == 'Speed' && widget.testData['speedTimingMode'] == 'gps') {
      _speedLocationSummary = null;
      _checkGpsPermissionAndStart();
    } else if (type == 'Agility') {
      _agilitySensorSummary = null;
      _agilityCheckpointTimes.clear();
      _agilitySensorService.startCollection();
    } else if (type == 'Endurance') {
      _enduranceSummary = null;
      if (widget.testData['enduranceProtocol'] == 'cooper') {
        _enduranceService.startCooper();
      } else {
        _enduranceService.startPlank();
      }
    }
  }

  /// Checks location permission and GPS service availability before starting
  /// GPS collection for the Speed assessment.
  ///
  /// Handles all four failure states separately:
  ///   • [LocationPermissionStatus.denied]          — user tapped Deny at runtime prompt
  ///   • [LocationPermissionStatus.deniedForever]   — permanently blocked; must open Settings
  ///   • [LocationPermissionStatus.serviceDisabled] — GPS radio switched off
  ///   • [LocationPermissionStatus.error]           — platform/hardware error
  ///
  /// On any failure the user is offered a choice between retrying (where applicable)
  /// and continuing with the existing manual stopwatch fallback. The scoring formula
  /// and raw metric (stopwatch time) are unchanged in the fallback path.
  Future<void> _checkGpsPermissionAndStart() async {
    final status = await SpeedLocationService.verifyPermissions();

    if (!mounted) return;

    if (status == LocationPermissionStatus.granted) {
      final speedDistance =
          widget.testData['speedDistance'] as String? ?? '30m';
      final is30mGps = widget.testData['type'] == 'Speed' &&
          widget.testData['speedTimingMode'] == 'gps' &&
          speedDistance == '30m';

      _speedLocationService.startCollection(
        enableAutoCompletion30m: is30mGps,
        onAutoCompleted: () {
          if (mounted && _isRunning && !_isFinishing) {
            _finishTest();
          }
        },
        elapsedSecondsProvider: () =>
            _overallStopwatch.elapsedMilliseconds / 1000.0,
      );
      return;
    }

    // GPS blocked — stop the stopwatch so elapsed time does not advance while
    // the dialog is open. The timer resumes only if the user chooses to retry.
    _overallStopwatch.stop();
    _liveTickerTimer?.cancel();

    _showGpsPermissionBlockedDialog(status);
  }

  /// Displays a non-dismissible alert explaining the GPS permission or service failure.
  ///
  /// Actions:
  ///   • RETRY  (denied / error)               — calls [_resetAndRetryTest] which re-runs the full
  ///                                             countdown, giving the OS permission dialog another
  ///                                             chance to appear before [_checkGpsPermissionAndStart]
  ///                                             is reached again.
  ///   • OPEN APP SETTINGS (deniedForever)     — launches Geolocator.openAppSettings() so the user
  ///                                             can grant AthleteIQ's app permission in Settings, then
  ///                                             navigates back to let them restart cleanly.
  ///   • OPEN LOCATION SETTINGS                — launches Geolocator.openLocationSettings() so the
  ///     (serviceDisabled)                       user can enable device GPS/Location services, then
  ///                                             navigates back to let them restart cleanly.
  ///   • CONTINUE WITHOUT GPS                  — dismisses the dialog and allows the assessment to
  ///                                             proceed using the manual stopwatch only. GPS summary
  ///                                             stays null; existing fallback path is preserved.
  void _showGpsPermissionBlockedDialog(LocationPermissionStatus status) {
    final bool canRetry =
        status == LocationPermissionStatus.denied ||
        status == LocationPermissionStatus.error;

    final String title;
    final String body;
    final String primaryLabel;

    switch (status) {
      case LocationPermissionStatus.denied:
        title = 'Location Permission Required';
        body =
            'GPS location access was denied. AthleteIQ needs precise location '
            'to record your sprint path as a supplemental movement indicator.\n\n'
            'Tap RETRY to allow location access, or continue using the manual '
            'stopwatch — your score is unaffected.';
        primaryLabel = 'RETRY';
      case LocationPermissionStatus.deniedForever:
        title = 'Location Permission Blocked';
        body =
            'Location access is permanently denied for AthleteIQ. Open App Settings '
            'and enable "Precise Location" permission to use GPS tracking.\n\n'
            'Your score is based on your stopwatch time — GPS is supplemental only.';
        primaryLabel = 'OPEN APP SETTINGS';
      case LocationPermissionStatus.serviceDisabled:
        title = 'Device Location Is Turned Off';
        body =
            'Your device\'s location service (GPS) is disabled.\n\n'
            'Tap OPEN LOCATION SETTINGS to enable Location on your device, or '
            'swipe down to toggle the Location quick settings tile, then return and restart.\n\n'
            'The assessment can also continue using the manual stopwatch — '
            'your score is unaffected.';
        primaryLabel = 'OPEN LOCATION SETTINGS';
      case LocationPermissionStatus.error:
        title = 'GPS Unavailable';
        body =
            'A platform error prevented location access. This may be temporary.\n\n'
            'Tap RETRY to try again, or continue with the manual stopwatch — '
            'your score is unaffected.';
        primaryLabel = 'RETRY';
      case LocationPermissionStatus.granted:
        // Should never reach here — handled before this method is called.
        return;
    }

    final bool isServiceDisabled =
        status == LocationPermissionStatus.serviceDisabled;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(
              isServiceDisabled
                  ? Icons.gps_off_rounded
                  : Icons.location_off_rounded,
              color: AppColors.accentGold,
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              body,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.accentGold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.accentGold.withValues(alpha: 0.35),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: AppColors.accentGold,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'GPS is supplemental only. Scores are always based on '
                      'your stopwatch time.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.accentGold,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              // Continue without GPS — stopwatch already running (not restarted
              // here because the assessment timer was paused before showing this
              // dialog). Resume the ticker and stopwatch in the fallback path.
              _overallStopwatch.start();
              _liveTickerTimer = Timer.periodic(
                const Duration(milliseconds: 50),
                (_) {
                  if (_isRunning && mounted) {
                    setState(() {
                      _elapsedMilliseconds =
                          _overallStopwatch.elapsedMilliseconds;
                    });
                  }
                },
              );
            },
            child: const Text(
              'CONTINUE WITHOUT GPS',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (canRetry) {
                _resetAndRetryTest();
              } else if (status == LocationPermissionStatus.deniedForever) {
                // Open application-specific settings so user can grant AthleteIQ permission
                await Geolocator.openAppSettings();
                if (mounted) Navigator.of(context).pop();
              } else if (status == LocationPermissionStatus.serviceDisabled) {
                // Open device-level location settings so user can turn on GPS/Location
                try {
                  final opened = await Geolocator.openLocationSettings();
                  if (!opened && mounted) {
                    _showValidationMessage(
                      'Could not open Location Settings. Please enable Location in your device settings.',
                    );
                  }
                } catch (_) {
                  if (mounted) {
                    _showValidationMessage(
                      'Could not open Location Settings. Please enable Location in your device settings.',
                    );
                  }
                }
                if (mounted) Navigator.of(context).pop();
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: canRetry ? AppColors.primary : AppColors.accentGold,
              foregroundColor: AppColors.background,
            ),
            child: Text(primaryLabel),
          ),
        ],
      ),
    );
  }

  void _triggerNextReactionStimulus() {
    if (!_isRunning || _isFinishing || !mounted) return;

    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _reactionStopwatch.reset();

    setState(() {
      _stimulusActive = false;
    });

    final delayMs = 1200 + _random.nextInt(1800);
    _stimulusTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || !_isRunning || _isFinishing) return;
      setState(() {
        _targetX = 0.2 + _random.nextDouble() * 0.6;
        _targetY = 0.3 + _random.nextDouble() * 0.4;
        _stimulusActive = true;
      });
      _reactionStopwatch.reset();
      _reactionStopwatch.start();

      // Transparent 2500ms timeout policy to prevent silent discard of slow responses
      _stimulusTimeoutTimer?.cancel();
      _stimulusTimeoutTimer = Timer(const Duration(milliseconds: 2500), () {
        if (!mounted || !_isRunning || _isFinishing || !_stimulusActive) return;
        _onReactionTimeout();
      });
    });
  }

  void _onReactionTap() {
    if (!_stimulusActive || !_reactionStopwatch.isRunning || _isFinishing) {
      return;
    }

    _reactionStopwatch.stop();
    _stimulusTimeoutTimer?.cancel();
    _stimulusTimer?.cancel();

    final reactionMs = _reactionStopwatch.elapsedMilliseconds;
    final classification = ScoringEngine.classifyReactionLatency(reactionMs);

    // Explicitly reject any tap where reactionMs >= 2500 as a timeout.
    // Ensures timeout is counted exactly once, even if tap and timer occur together.
    if (classification == ReactionTrialClassification.timeout) {
      _onReactionTimeout();
      return;
    }

    FeedbackService.playTapFeedback();

    // Anticipatory response: stimulus displayed but tap < 120ms — treat as
    // premature, do not count as a valid trial.
    if (classification == ReactionTrialClassification.anticipatory) {
      setState(() {
        _stimulusActive = false;
        _prematureTapsCount++;
        _prematureTapNotice =
            'Anticipatory tap (${reactionMs}ms < 120ms). Not counted. Retrying…';
      });

      _prematureNoticeTimer?.cancel();
      _prematureNoticeTimer = Timer(const Duration(milliseconds: 2200), () {
        if (mounted) setState(() => _prematureTapNotice = null);
      });

      _triggerNextReactionStimulus();
      return;
    }

    // Valid trial: 120 <= reactionMs < 2500 (timeout fires at 2500ms so this
    // branch can only be reached for genuinely fast responses).
    setState(() {
      _stimulusActive = false;
      _reactionTimesMs.add(reactionMs);
      _reactionTapsCount++;
      _reactionValidTapsCount++;
    });

    if (_reactionValidTapsCount >= 10) {
      _finishTest();
    } else {
      _triggerNextReactionStimulus();
    }
  }

  void _onReactionTimeout() {
    if (!_stimulusActive || _isFinishing) return;

    _reactionStopwatch.stop();
    _stimulusTimeoutTimer?.cancel();
    _stimulusTimer?.cancel();

    FeedbackService.playWarningFeedback();

    // Timeout: do NOT add to _reactionTimesMs — timeouts are never valid trials.
    setState(() {
      _stimulusActive = false;
      _timeoutsCount++;
      _prematureTapNotice =
          'Trial timed out (>2.5s). Timeout $_timeoutsCount recorded.';
    });

    _prematureNoticeTimer?.cancel();
    _prematureNoticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _prematureTapNotice = null);
    });

    if (_timeoutsCount >= 5) {
      _finishIncompleteReactionTest();
    } else {
      _triggerNextReactionStimulus();
    }
  }

  void _finishIncompleteReactionTest() async {
    if (_isFinishing) return;
    _isFinishing = true;

    _overallStopwatch.stop();
    _liveTickerTimer?.cancel();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();
    _reactionStopwatch.stop();
    FeedbackService.playWarningFeedback();

    setState(() {
      _isRunning = false;
    });

    final authService = Provider.of<AuthService>(context, listen: false);
    final profile = authService.currentProfile;
    if (profile == null) {
      _showValidationMessage(
        'Athlete profile unavailable. Please sign in again.',
      );
      return;
    }

    final result = AssessmentResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: authService.effectiveUserId ?? profile.id,
      type: 'Reaction',
      rawMetric: 0.0,
      metricUnit: 'ms',
      normalizedScore: 0.0,
      performanceRating: 'Incomplete',
      strengthHighlight: 'Reaction assessment incomplete (5 timeouts)',
      focusArea: 'Visual anticipation and repeatable reaction latency',
      timestamp: DateTime.now(),
      isDemoMode: authService.isDemoMode || !authService.isConfigured,
      trialLatenciesMs: List<int>.from(_reactionTimesMs),
      prematureTaps: _prematureTapsCount,
      timeoutCount: _timeoutsCount,
      timingMethod: 'touchscreen_visual_stimulus',
      protocolNotes:
          '10-Trial Touchscreen Reaction Latency Protocol (Incomplete — 5 Timeouts)',
    );

    try {
      if (authService.isDemoMode) {
        authService.recordDemoAssessment(result);
      } else if (authService.isConfigured && authService.firebaseUser != null) {
        await FirestoreService().saveAssessmentResult(result);
      } else {
        if (mounted) {
          _showValidationMessage(
            'Incomplete attempt not saved to assessment history. Visible for this session only.',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        _showValidationMessage(
          'Could not save assessment to cloud. Record displayed for review.',
        );
      }
    }

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(result: result),
        ),
      );
    }
  }

  /// Handles a Cooper run stopped manually before the 720-second (12-min) mark.
  ///
  /// The attempt is saved to assessment history for diagnostic review but is
  /// marked Incomplete (normalizedScore = 0.0, performanceRating = 'Incomplete')
  /// so it cannot influence official profile scores or analytics.
  /// Actual elapsed duration and measured distance are preserved in the result.
  Future<void> _finishIncompleteCooperTest({
    required double durationSec,
    required double distanceMeters,
    required String metricUnit,
  }) async {
    if (_isFinishing) return;
    _isFinishing = true;

    _overallStopwatch.stop();
    _liveTickerTimer?.cancel();
    FeedbackService.playWarningFeedback();

    setState(() {
      _isRunning = false;
    });

    final authService = Provider.of<AuthService>(context, listen: false);
    final profile = authService.currentProfile;
    if (profile == null) {
      _showValidationMessage(
        'Athlete profile unavailable. Please sign in again.',
      );
      return;
    }

    final timingMethod = _enduranceSummary?.timingMethod ??
        'incomplete_cooper_trial';

    final result = AssessmentResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: authService.effectiveUserId ?? profile.id,
      type: 'Endurance',
      // rawMetric preserves the actual measured distance for diagnostic review.
      rawMetric: distanceMeters,
      metricUnit: metricUnit,
      normalizedScore: 0.0,
      performanceRating: 'Incomplete',
      strengthHighlight:
          'Cooper run stopped early (${durationSec.toStringAsFixed(0)} s / 720 s)',
      focusArea: 'Complete the full 12-minute Cooper run for a scored result',
      timestamp: DateTime.now(),
      isDemoMode: authService.isDemoMode || !authService.isConfigured,
      timingMethod: timingMethod,
      protocolNotes:
          '12-Minute Cooper Aerobic Run/Walk Protocol (Incomplete — Stopped at ${durationSec.toStringAsFixed(0)} s)',
      enduranceProtocol: 'cooper',
      enduranceDistanceMeters: distanceMeters > 0 ? distanceMeters : null,
      enduranceLapCount: _enduranceSummary?.lapCount,
      enduranceDurationSeconds: durationSec,
      sensorSampleCount: _enduranceSummary?.sampleCount,
      sensorDataQuality: _enduranceSummary?.dataQuality.name,
    );

    try {
      if (authService.isDemoMode) {
        authService.recordDemoAssessment(result);
      } else if (authService.isConfigured && authService.firebaseUser != null) {
        await FirestoreService().saveAssessmentResult(result);
      } else {
        if (mounted) {
          _showValidationMessage(
            'Incomplete Cooper attempt not saved to assessment history. Visible for this session only.',
          );
        }
      }
    } catch (_) {
      if (mounted) {
        _showValidationMessage(
          'Could not save assessment to cloud. Record displayed for review.',
        );
      }
    }

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(result: result),
        ),
      );
    }
  }

  void _onPrematureTap() {
    final type = widget.testData['type'] as String;
    if (type != 'Reaction' ||
        !_isRunning ||
        _isCountingDown ||
        _stimulusActive ||
        _isFinishing) {
      return;
    }

    FeedbackService.playWarningFeedback();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();

    setState(() {
      _prematureTapsCount++;
      _prematureTapNotice =
          'False start! Tapped before target appeared. Retrying trial ${_reactionTapsCount + 1}...';
    });

    _prematureNoticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) {
        setState(() {
          _prematureTapNotice = null;
        });
      }
    });

    _triggerNextReactionStimulus();
  }

  void _advanceAgilityStage() {
    FeedbackService.playTapFeedback();
    final splitTime = double.parse(
      (_elapsedMilliseconds / 1000.0).toStringAsFixed(2),
    );
    _agilityCheckpointTimes.add(splitTime);
    if (_agilityStage < 3) {
      setState(() {
        _agilityStage++;
      });
    } else {
      _finishTest();
    }
  }

  void _finishTest() async {
    if (_isFinishing) return;
    _isFinishing = true;

    final type = widget.testData['type'] as String;

    if (type == 'Reaction' && _reactionTimesMs.length < 10) {
      _isFinishing = false;
      _showValidationMessage(
        'Complete all 10 valid reaction targets before finishing.',
      );
      return;
    }

    final metricUnit = widget.testData['metricUnit'] as String;
    final enduranceProtocol = widget.testData['enduranceProtocol'] as String?;
    double rawMetric = 0.0;

    if (type == 'Reaction') {
      final medianMs = ScoringEngine.calculateMedian(_reactionTimesMs);
      rawMetric = double.parse(medianMs.toStringAsFixed(1));
    } else if (type == 'Speed' || type == 'Agility') {
      rawMetric = double.parse(
        (_elapsedMilliseconds / 1000.0).toStringAsFixed(2),
      );
    } else if (type == 'Endurance' && enduranceProtocol == 'cooper') {
      final durationSec = double.parse(
        (_elapsedMilliseconds / 1000.0).toStringAsFixed(1),
      );
      _enduranceSummary = _enduranceService.stopCollection(
        durationSeconds: durationSec,
      );
      rawMetric =
          _enduranceSummary!.distanceMeters ??
          _enduranceService.currentDistanceMeters;

      // Cooper protocol requires exactly 12 minutes (720 s).
      // A manual STOP before 720 s produces an incomplete, unranked result.
      // The 720 s auto-completion path never hits this branch (live ticker
      // triggers _finishTest only when _elapsedMilliseconds >= 720000).
      if (_elapsedMilliseconds < 720000) {
        await _finishIncompleteCooperTest(
          durationSec: durationSec,
          distanceMeters: rawMetric,
          metricUnit: metricUnit,
        );
        return;
      }
    } else if (_isCameraPlank && _plankPoseService != null) {
      // Camera-Verified Plank: raw metric is official committed hold seconds
      rawMetric = double.parse(
        _plankPoseService!.committedHoldSeconds.toStringAsFixed(1),
      );
    } else if (_isCameraBalance && _balancePoseService != null) {
      // Camera-Verified Balance: raw metric is official committed hold seconds
      rawMetric = double.parse(
        _balancePoseService!.committedHoldSeconds.toStringAsFixed(1),
      );
    } else {
      // Endurance (Manual Plank), Balance
      rawMetric = double.parse(
        (_elapsedMilliseconds / 1000.0).toStringAsFixed(1),
      );
    }

    // Validate raw metric against provisional sanity bounds before scoring or saving
    // Camera plank and camera balance handle incomplete / insufficient duration via buildAssessmentResult()
    final speedDistance =
        widget.testData['speedDistance'] as String? ?? '30m';
    if (!_isCameraPlank && !_isCameraBalance) {
      final validation = ScoringEngine.validateRawMetric(
        type,
        rawMetric,
        protocol: type == 'Speed' ? speedDistance : enduranceProtocol,
      );
      if (!validation.isValid) {
        if (type == 'Balance') {
          _balanceSensorService.cancel();
        } else if (type == 'Speed') {
          _speedLocationService.cancel();
        } else if (type == 'Agility') {
          _agilitySensorService.cancel();
        } else if (type == 'Endurance') {
          _enduranceService.cancel();
        }
        _overallStopwatch.stop();
        _liveTickerTimer?.cancel();
        _stimulusTimer?.cancel();
        _stimulusTimeoutTimer?.cancel();

        setState(() {
          _isRunning = false;
        });

        _showInvalidMeasurementDialog(
          type: type,
          rawMetric: rawMetric,
          unit: metricUnit,
          reason:
              validation.errorMessage ??
              'Measurement rejected by provisional sanity checks.',
        );
        return;
      }
    }

    if (type == 'Balance') {
      if (!_isCameraBalance) {
        _balanceSensorSummary = _balanceSensorService.stopCollection();
      }
    } else if (type == 'Speed' && widget.testData['speedTimingMode'] == 'gps') {
      _speedLocationSummary = _speedLocationService.stopCollection(
        durationSeconds: rawMetric,
        targetDistance: speedDistance,
      );
    } else if (type == 'Agility') {
      _agilitySensorSummary = _agilitySensorService.stopCollection(
        durationSeconds: rawMetric,
      );
      if (_agilityCheckpointTimes.length < 3) {
        _agilityCheckpointTimes.add(rawMetric);
      }
    } else if (type == 'Endurance' && enduranceProtocol != 'cooper') {
      _enduranceSummary = _enduranceService.stopCollection(
        durationSeconds: rawMetric,
      );
    }

    final authService = Provider.of<AuthService>(context, listen: false);
    final profile = authService.currentProfile;
    if (profile == null) {
      _showValidationMessage(
        'Athlete profile unavailable. Please sign in again.',
      );
      return;
    }

    _isFinishing = true;
    _overallStopwatch.stop();
    _liveTickerTimer?.cancel();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();
    _reactionStopwatch.stop();
    FeedbackService.playCompletionFeedback();

    setState(() {
      _isRunning = false;
    });

    final normalized = ScoringEngine.normalizeScore(
      type,
      rawMetric,
      protocol: type == 'Speed' ? speedDistance : enduranceProtocol,
    );
    final rating = ScoringEngine.getPerformanceRating(normalized);

    final timingMethod = _resolveTimingMethod(type);
    final protocolNotes = _resolveProtocolNotes(type);

    List<double>? checkpointSplits;
    if (type == 'Agility' && _agilityCheckpointTimes.isNotEmpty) {
      checkpointSplits = [];
      double prev = 0.0;
      for (final t in _agilityCheckpointTimes) {
        checkpointSplits.add(double.parse((t - prev).toStringAsFixed(2)));
        prev = t;
      }
    }

    final AssessmentResult result;
    if (_isCameraPlank && _plankPoseService != null) {
      result = _plankPoseService!.buildAssessmentResult(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        userId: authService.effectiveUserId ?? profile.id,
        normalizedScore: normalized,
        performanceRating: rating,
        strengthHighlight: 'Camera-verified forearm plank hold',
        focusArea: 'Core pelvic alignment and posture consistency',
        isDemoMode: authService.isDemoMode || !authService.isConfigured,
        isCompletedVoluntarily: true,
      );
    } else if (_isCameraBalance && _balancePoseService != null) {
      result = _balancePoseService!.buildAssessmentResult(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        userId: authService.effectiveUserId ?? profile.id,
        normalizedScore: normalized,
        performanceRating: rating,
        strengthHighlight: 'Camera-verified single-leg balance hold',
        focusArea: 'Postural stability and pelvic alignment',
        isDemoMode: authService.isDemoMode || !authService.isConfigured,
        isCompletedVoluntarily: true,
      );
    } else {
      result = AssessmentResult(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        userId: authService.effectiveUserId ?? profile.id,
        type: type,
        rawMetric: rawMetric,
      metricUnit: metricUnit,
      normalizedScore: normalized,
      performanceRating: rating,
      strengthHighlight: _strengthHighlightFor(type),
      focusArea: _focusAreaFor(type),
      timestamp: DateTime.now(),
      isDemoMode: authService.isDemoMode || !authService.isConfigured,
      trialLatenciesMs: type == 'Reaction'
          ? List<int>.from(_reactionTimesMs)
          : null,
      prematureTaps: type == 'Reaction' ? _prematureTapsCount : null,
      timeoutCount: type == 'Reaction' ? _timeoutsCount : null,
      timingMethod: timingMethod,
      protocolNotes: protocolNotes,
      accelRmsVariation: type == 'Balance'
          ? _balanceSensorSummary?.accelRmsVariation
          : null,
      gyroRmsVelocity: type == 'Balance'
          ? _balanceSensorSummary?.gyroRmsVelocity
          : null,
      sensorSampleCount: type == 'Balance'
          ? _balanceSensorSummary?.sampleCount
          : (type == 'Agility'
                ? _agilitySensorSummary?.sampleCount
                : (type == 'Speed'
                      ? _speedLocationSummary?.sampleCount
                      : (type == 'Endurance'
                            ? _enduranceSummary?.sampleCount
                            : null))),
      sensorDataQuality: type == 'Balance'
          ? _balanceSensorSummary?.dataQuality.name
          : (type == 'Agility'
                ? _agilitySensorSummary?.dataQuality.name
                : (type == 'Speed'
                      ? _speedLocationSummary?.dataQuality.name
                      : (type == 'Endurance'
                            ? _enduranceSummary?.dataQuality.name
                            : null))),
      gpsDistanceMeters: type == 'Speed'
          ? (speedDistance == '400m'
                ? _speedLocationSummary?.pathDistanceMeters
                : _speedLocationSummary?.netDisplacementMeters)
          : (type == 'Endurance' ? _enduranceSummary?.distanceMeters : null),
      gpsMeanAccuracyM: type == 'Speed'
          ? _speedLocationSummary?.meanAccuracyMeters
          : (type == 'Endurance'
                ? _enduranceSummary?.meanAccuracyMeters
                : null),
      gpsSampleCount: type == 'Speed'
          ? _speedLocationSummary?.sampleCount
          : (type == 'Endurance' ? _enduranceSummary?.sampleCount : null),
      gpsDataQuality: type == 'Speed'
          ? _speedLocationSummary?.dataQuality.name
          : (type == 'Endurance' ? _enduranceSummary?.dataQuality.name : null),
      gpsAverageSpeedMs: type == 'Speed'
          ? _speedLocationSummary?.averageGpsSpeedMs
          : (type == 'Endurance' ? _enduranceSummary?.averageSpeedMs : null),
      agilityPeakTurnVelocity: type == 'Agility'
          ? _agilitySensorSummary?.peakTurnVelocity
          : null,
      agilityRmsTurnVelocity: type == 'Agility'
          ? _agilitySensorSummary?.rmsTurnVelocity
          : null,
      agilityPeakDynamicAccel: type == 'Agility'
          ? _agilitySensorSummary?.peakDynamicAccel
          : null,
      agilityRmsDynamicAccel: type == 'Agility'
          ? _agilitySensorSummary?.rmsDynamicAccel
          : null,
      checkpointSplits: checkpointSplits,
      enduranceProtocol: type == 'Endurance'
          ? (enduranceProtocol ?? 'plank')
          : null,
      enduranceDistanceMeters: type == 'Endurance'
          ? _enduranceSummary?.distanceMeters
          : null,
      enduranceLapCount: type == 'Endurance'
          ? _enduranceSummary?.lapCount
          : null,
      enduranceEstimatedVo2Max: type == 'Endurance'
          ? _enduranceSummary?.estimatedVo2Max
          : null,
      endurancePaceMinKm: type == 'Endurance'
          ? _enduranceSummary?.averagePaceMinKm
          : null,
      enduranceDurationSeconds:
          type == 'Endurance' && enduranceProtocol == 'cooper'
              ? _enduranceSummary?.durationSeconds
              : null,
      );
    }

    try {
      // Track whether a persistence path was actually executed.
      // Profile scores must only be updated after a successful save of an official, completed result.
      bool savedSuccessfully = false;

      if (authService.isDemoMode) {
        authService.recordDemoAssessment(result);
        savedSuccessfully = true;
      } else if (authService.isConfigured && authService.firebaseUser != null) {
        await FirestoreService().saveAssessmentResult(result);
        savedSuccessfully = true;
      }
      // Unconfigured / unauthenticated: no save attempted → no profile update.

      if (savedSuccessfully && result.performanceRating != 'Incomplete') {
        final scores = Map<String, double>.from(profile.attributeScores);
        scores[type] = normalized;
        final overall = ScoringEngine.calculateOverallScore(scores);

        await authService.updateProfile(
          profile.copyWith(overallScore: overall, attributeScores: scores),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isFinishing = false);
        _showValidationMessage(
          'Could not save assessment. Please check your connection and try again.',
        );
      }
      return;
    }

    await _cleanupCameraPlank();

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(result: result),
        ),
      );
    }
  }

  String _resolveTimingMethod(String type) {
    switch (type) {
      case 'Speed':
        final role = widget.testData['speedTimingMode'] ?? 'coach';
        final dist = widget.testData['speedDistance'] as String? ?? '30m';
        if (role == 'gps') {
          if (dist == '400m') {
            return _speedLocationSummary?.hasUsableGpsData == true
                ? 'gps_assisted_runner_400m'
                : 'runner_self_timed_400m';
          }
          return _speedLocationSummary?.hasUsableGpsData == true
              ? 'gps_assisted_runner_30m'
              : 'runner_self_timed_30m';
        }
        return role == 'coach'
            ? 'coach_stopwatch_30m'
            : 'runner_self_timed_30m';
      case 'Agility':
        return _agilitySensorSummary?.hasUsableSensorData == true
            ? 'sensor_assisted_5_10_5_shuttle'
            : 'timer_assisted_5_10_5_shuttle';
      case 'Reaction':
        return 'touchscreen_visual_stimulus';
      case 'Endurance':
        if (widget.testData['enduranceProtocol'] == 'cooper') {
          return _enduranceSummary?.timingMethod ??
              'timer_assisted_cooper_12min';
        }
        return 'timer_assisted_manual_plank';
      case 'Balance':
        return _balanceSensorSummary?.hasUsableSensorData == true
            ? 'sensor_assisted_balance'
            : 'timer_assisted_manual_balance';
      default:
        return 'timer_assisted_manual';
    }
  }

  String _resolveProtocolNotes(String type) {
    switch (type) {
      case 'Speed':
        final role = widget.testData['speedTimingMode'] ?? 'coach';
        final dist = widget.testData['speedDistance'] as String? ?? '30m';
        if (role == 'gps') {
          if (dist == '400m') {
            final isGps = _speedLocationSummary?.hasUsableGpsData == true;
            return isGps
                ? '400m Sprint Protocol (GPS-Assisted Experimental)'
                : '400m Sprint Protocol (Solo Runner • GPS Inconclusive)';
          }
          final isGps = _speedLocationSummary?.hasUsableGpsData == true;
          return isGps
              ? '30m Sprint Protocol (GPS-Assisted Experimental)'
              : '30m Sprint Protocol (Solo Runner • GPS Inconclusive)';
        }
        return role == 'coach'
            ? '30m Sprint Protocol (Coach-Timed)'
            : '30m Sprint Protocol (Solo Runner)';
      case 'Agility':
        final isSensor = _agilitySensorSummary?.hasUsableSensorData == true;
        return isSensor
            ? '5-10-5 Pro Agility Shuttle Protocol (Sensor-Assisted)'
            : '5-10-5 Pro Agility Shuttle Protocol (Manual Checkpoints)';
      case 'Reaction':
        return '10-Trial Touchscreen Reaction Latency Protocol';
      case 'Endurance':
        if (widget.testData['enduranceProtocol'] == 'cooper') {
          return _enduranceSummary?.statusDescription ??
              '12-Minute Cooper Aerobic Run/Walk Protocol';
        }
        return 'Standardized Forearm Plank Hold to loss of posture';
      case 'Balance':
        final leg = widget.testData['balanceLeg'] ?? 'dominant';
        final isSensor = _balanceSensorSummary?.hasUsableSensorData == true;
        return isSensor
            ? 'Single-Leg Stance Balance Test ($leg leg • Sensor-Assisted)'
            : 'Single-Leg Stance Balance Test ($leg leg • Manual)';
      default:
        return 'Standardized Physical Assessment Protocol';
    }
  }

  void _showInvalidMeasurementDialog({
    required String type,
    required double rawMetric,
    required String unit,
    required String reason,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.danger,
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Invalid $type Measurement',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Recorded: $rawMetric $unit',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.danger,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              reason,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'To protect measurement integrity, invalid or incomplete trials are never scored or saved.',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: const Text(
              'DISCARD & EXIT',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _resetAndRetryTest();
            },
            child: const Text('RETRY TEST'),
          ),
        ],
      ),
    );
  }

  void _showValidationMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _strengthHighlightFor(String type) {
    return switch (type) {
      'Speed' => 'Recorded 30m sprint effort',
      'Agility' => 'Completed 5-10-5 shuttle sequence',
      'Reaction' => 'Completed 10 valid visual stimulus trials',
      'Endurance' => 'Sustained forearm plank duration',
      'Balance' => 'Single-leg stance balance duration',
      _ => 'Assessment effort recorded',
    };
  }

  String _focusAreaFor(String type) {
    return switch (type) {
      'Speed' => 'Sprint drive phase and top-end mechanics',
      'Agility' => 'Low center of gravity and foot plant on cuts',
      'Reaction' => 'Visual anticipation and repeatable reaction latency',
      'Endurance' => 'Core pelvic alignment and breathing rhythm',
      'Balance' => 'Ankle stabilizer control and quiet posture',
      _ => 'Repeat the protocol consistently',
    };
  }

  /// Safely stops stopwatches and cancels all timers and active sensor
  /// subscriptions when discarding or exiting an assessment.
  void _stopAndDisposeActiveTest() {
    _countdownTimer?.cancel();
    _liveTickerTimer?.cancel();
    _stimulusTimer?.cancel();
    _stimulusTimeoutTimer?.cancel();
    _prematureNoticeTimer?.cancel();
    _overallStopwatch.stop();
    _reactionStopwatch.stop();
    _balanceSensorService.cancel();
    _speedLocationService.cancel();
    _agilitySensorService.cancel();
    _enduranceService.cancel();
    _cleanupCameraPlank();
  }

  /// Prompts for confirmation when the user taps the close button during an
  /// active test (either counting down or running).
  ///
  /// - If the user selects CANCEL / RESUME: the dialog is dismissed and the test
  ///   continues running without resetting or interrupting timers or sensors.
  /// - If the user selects DISCARD & EXIT: timers and sensor streams are stopped
  ///   and cancelled, and the screen pops back.
  /// - Duplicate dialogs and actions are prevented via [_isExitDialogShowing] and
  ///   [_isFinishing].
  Future<void> _handleExitAttempt() async {
    if (_isFinishing || _isExitDialogShowing || !mounted) return;

    if (!_isRunning && !_isCountingDown) {
      Navigator.of(context).pop();
      return;
    }

    _isExitDialogShowing = true;
    final type = widget.testData['type'] as String;

    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.accentGold,
              size: 26,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Exit $type Test?',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Your active $type assessment is currently in progress. Exiting will cancel this attempt and discard all current data.',
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text(
              'CANCEL / RESUME',
              style: TextStyle(
                color: AppColors.textMuted,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'DISCARD & EXIT',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (!mounted) return;
    _isExitDialogShowing = false;

    if (shouldExit == true) {
      _isFinishing = true;
      setState(() {
        _isRunning = false;
      });
      _stopAndDisposeActiveTest();
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.testData['type'] as String;
    final color = widget.testData['color'] as Color;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Stack(
          children: [
            // Main Live Content
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: type == 'Reaction' ? _onPrematureTap : null,
              child: Column(
                children: [
                  // Top Status Bar
                  Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: color),
                              ),
                              child: Text(
                                '$type TEST IN PROGRESS',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppColors.textMuted,
                          ),
                          onPressed: _handleExitAttempt,
                        ),
                      ],
                    ),
                  ),

                  // Notice Banner
                  if (_prematureTapNotice != null)
                    Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.danger),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AppColors.danger,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _prematureTapNotice!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (_cameraFallbackMessage != null)
                    Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentGold.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.accentGold),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: AppColors.accentGold,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _cameraFallbackMessage!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.accentGold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Main Display Area
                  Expanded(
                    child: _isCameraPlank
                        ? _buildCameraPlankArea()
                        : _isCameraBalance
                            ? _buildCameraBalanceArea()
                            : Center(
                            child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            (_elapsedMilliseconds / 1000.0).toStringAsFixed(2),
                            style: const TextStyle(
                              fontSize: 72,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textPrimary,
                              letterSpacing: -2,
                            ),
                          ),
                          const Text(
                            'ELAPSED SECONDS',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.5,
                              color: AppColors.textMuted,
                            ),
                          ),

                          const SizedBox(height: 16),

                          // Test-Specific Real-time Guidance
                          if (type == 'Reaction') ...[
                            Text(
                              'Valid Targets Completed: $_reactionValidTapsCount / 10',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.accentGold,
                              ),
                            ),
                            if (_prematureTapsCount > 0 || _timeoutsCount > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  'False Starts: $_prematureTapsCount | Timeouts: $_timeoutsCount',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                          ] else if (type == 'Speed') ...[
                            Text(
                              widget.testData['speedTimingMode'] == 'coach'
                                  ? 'Coach Timing: Tap STOP when runner crosses 30m line'
                                  : widget.testData['speedTimingMode'] == 'gps'
                                  ? (widget.testData['speedDistance'] == '400m'
                                      ? 'Solo Runner (GPS-Assisted): Tap STOP upon crossing 400m line'
                                      : 'GPS Auto-Finish: App stops at 30m automatically. Manual STOP is available as backup.')
                                  : 'Solo Runner: Tap STOP upon crossing 30m finish line',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.testData['speedTimingMode'] ==
                                'gps') ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.location_on_outlined,
                                      size: 13,
                                      color: AppColors.primary,
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      'GPS trajectory recording • Manual finish tap required',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ] else if (type == 'Agility') ...[
                            _buildAgilityConeDiagram(),
                          ] else if (type == 'Endurance') ...[
                            if (widget.testData['enduranceProtocol'] ==
                                'cooper') ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20.0,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '12-Minute Cooper Aerobic Run/Walk',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: color,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surface,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: color.withValues(
                                                alpha: 0.3,
                                              ),
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                '${_enduranceService.currentDistanceMeters.toStringAsFixed(0)} m',
                                                style: const TextStyle(
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              const Text(
                                                'DISTANCE',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.surface,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: color.withValues(
                                                alpha: 0.3,
                                              ),
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                '${_enduranceService.lapCount}',
                                                style: const TextStyle(
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              const Text(
                                                '400m LAPS',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    ElevatedButton.icon(
                                      onPressed: () {
                                        FeedbackService.playTapFeedback();
                                        setState(() {
                                          _enduranceService.recordLap();
                                        });
                                      },
                                      icon: const Icon(
                                        Icons.add_circle_outline_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('+ 400m TRACK LAP'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.surfaceLight,
                                        foregroundColor: AppColors.textPrimary,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 8,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 24.0),
                                child: Text(
                                  'Hold straight spine from head to heels.\nTap STOP the instant hips sag or knees touch ground.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ] else if (type == 'Balance') ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24.0,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'Testing: ${widget.testData['balanceLeg'] == 'non_dominant' ? 'Non-Dominant Leg' : 'Dominant Leg'}\nTap STOP the instant free foot touches down or hands leave hips.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppColors.indigo,
                                      fontWeight: FontWeight.w600,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.indigo.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: AppColors.indigo.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.sensors_rounded,
                                          size: 13,
                                          color: AppColors.indigo,
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'IMU stability sensors recording • Manual stop required',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppColors.indigo,
                                            fontWeight: FontWeight.w500,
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
                      ),
                    ),
                  ),

                  // Bottom Action Controls
                  Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: _buildBottomActionButton(type),
                  ),
                ],
              ),
            ),

            // Reaction Target Tap Stimulus (Overlay)
            if (type == 'Reaction' &&
                _stimulusActive &&
                !_isCountingDown &&
                !_isFinishing)
              Positioned(
                left: MediaQuery.of(context).size.width * _targetX - 45,
                top: MediaQuery.of(context).size.height * _targetY - 45,
                child: GestureDetector(
                  onTap: _onReactionTap,
                  child: Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.accentGold,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.accentGold.withValues(alpha: 0.6),
                          blurRadius: 24,
                          spreadRadius: 6,
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Text(
                        'TAP!',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // 3-2-1 Countdown Overlay (Timing is paused during countdown)
            if (_isCountingDown)
              Container(
                color: Colors.black.withValues(alpha: 0.88),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$_countdown',
                        style: TextStyle(
                          fontSize: 120,
                          fontWeight: FontWeight.w900,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'GET READY!',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2.0,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Timing begins on "GO!"',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraPlankArea() {
    if (_isCameraInitializing || _cameraController == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 16),
            const Text(
              'Initializing Camera Posture Tracking...',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Position phone on floor with side view of your full body',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    final snapshot = _latestPlankSnapshot;
    final sessionState =
        snapshot?.sessionState ?? PlankSessionState.initializing;
    final isTimerRunning = snapshot?.isTimerRunning ?? false;
    final holdSeconds = snapshot?.committedHoldSeconds ?? 0.0;
    final feedbackMessage = snapshot?.feedbackMessage ??
        'Position yourself in full side-profile plank to begin';
    final faultCount = snapshot?.faultHistory.length ?? 0;

    final Color statusColor;
    final IconData statusIcon;
    final String statusLabel;

    switch (sessionState) {
      case PlankSessionState.correctPosture:
        statusColor = const Color(0xFF22C55E); // Green
        statusIcon = Icons.check_circle_rounded;
        statusLabel = 'CORRECT POSTURE';
        break;
      case PlankSessionState.incorrectPosture:
        statusColor = AppColors.danger;
        statusIcon = Icons.error_rounded;
        statusLabel = 'POSTURE FAULT';
        break;
      case PlankSessionState.checkingPosture:
        statusColor = AppColors.accentGold;
        statusIcon = Icons.timelapse_rounded;
        statusLabel = 'VERIFYING FORM';
        break;
      case PlankSessionState.uncertainPosture:
        statusColor = AppColors.accentGold;
        statusIcon = Icons.warning_amber_rounded;
        statusLabel = 'ALIGNMENT UNCERTAIN';
        break;
      case PlankSessionState.notInFrame:
        statusColor = const Color(0xFFF97316); // Orange
        statusIcon = Icons.person_off_rounded;
        statusLabel = 'NOT IN FRAME';
        break;
      case PlankSessionState.cameraInterrupted:
        statusColor = AppColors.danger;
        statusIcon = Icons.videocam_off_rounded;
        statusLabel = 'CAMERA PAUSED';
        break;
      case PlankSessionState.initializing:
        statusColor = AppColors.primary;
        statusIcon = Icons.accessibility_new_rounded;
        statusLabel = 'READY / INITIALIZING';
        break;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Camera Viewfinder
                Center(
                  child: AspectRatio(
                    aspectRatio: _cameraController!.value.isInitialized &&
                            _cameraController!.value.aspectRatio > 0
                        ? 1.0 / _cameraController!.value.aspectRatio
                        : constraints.maxWidth / constraints.maxHeight,
                    child: CameraPreview(_cameraController!),
                  ),
                ),

                // Top Floating Timer & Status HUD
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      // Committed Hold Timer Card
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isTimerRunning
                                ? const Color(0xFF22C55E)
                                : AppColors.danger,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              holdSeconds.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: isTimerRunning
                                    ? Colors.white
                                    : AppColors.danger,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Text(
                              's',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isTimerRunning
                                    ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                                    : AppColors.danger.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isTimerRunning ? 'COUNTING' : 'PAUSED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: isTimerRunning
                                      ? const Color(0xFF22C55E)
                                      : AppColors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      // Faults Counter Badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: faultCount > 0
                                ? AppColors.accentGold
                                : AppColors.surfaceLight,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.history_rounded,
                              size: 14,
                              color: faultCount > 0
                                  ? AppColors.accentGold
                                  : AppColors.textMuted,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Faults: $faultCount',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: faultCount > 0
                                    ? AppColors.accentGold
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Center Warning Banner if Timer is Paused
                if (!isTimerRunning &&
                    sessionState != PlankSessionState.initializing)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: statusColor,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, color: statusColor, size: 36),
                          const SizedBox(height: 6),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: statusColor,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'OFFICIAL TIMER PAUSED',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Bottom Real-time Posture Guidance Banner
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.85),
                      borderRadius:
                          BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(statusIcon, color: statusColor, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            feedbackMessage,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCameraBalanceArea() {
    if (_isCameraInitializing || _cameraController == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 16),
            const Text(
              'Initializing Camera Balance Tracking...',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Position phone on a stable surface 2.0–2.5m away in portrait mode',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    final snapshot = _latestBalanceSnapshot;
    final stabilityState =
        snapshot?.stabilityState ?? BalanceStabilityState.initializing;
    final holdSeconds = snapshot?.committedHoldSeconds ?? 0.0;
    final isTimerRunning = stabilityState == BalanceStabilityState.stable ||
        stabilityState == BalanceStabilityState.swaying ||
        stabilityState == BalanceStabilityState.balanceLostCandidate;
    final feedbackMessage = snapshot?.feedbackMessage ??
        'Step back until your head and feet are visible';
    final torsoInc = snapshot?.torsoInclinationDegrees ?? 0.0;
    final pelvicTilt = snapshot?.pelvicTiltDegrees ?? 0.0;
    final sway = snapshot?.swayIntensity ?? 0.0;

    final Color statusColor;
    final IconData statusIcon;
    final String statusLabel;

    switch (stabilityState) {
      case BalanceStabilityState.stable:
        statusColor = const Color(0xFF22C55E); // Green
        statusIcon = Icons.check_circle_rounded;
        statusLabel = 'STABLE';
        break;
      case BalanceStabilityState.swaying:
        statusColor = AppColors.accentGold;
        statusIcon = Icons.warning_amber_rounded;
        statusLabel = 'SWAYING';
        break;
      case BalanceStabilityState.balanceLostCandidate:
        statusColor = AppColors.accentGold;
        statusIcon = Icons.timelapse_rounded;
        statusLabel = 'INSTABILITY DETECTED';
        break;
      case BalanceStabilityState.balanceLost:
        statusColor = AppColors.danger;
        statusIcon = Icons.error_rounded;
        statusLabel = 'BALANCE LOST';
        break;
      case BalanceStabilityState.notInFrame:
        statusColor = const Color(0xFFF97316); // Orange
        statusIcon = Icons.person_off_rounded;
        statusLabel = 'NOT IN FRAME';
        break;
      case BalanceStabilityState.cameraInterrupted:
        statusColor = AppColors.danger;
        statusIcon = Icons.videocam_off_rounded;
        statusLabel = 'CAMERA PAUSED';
        break;
      case BalanceStabilityState.initializing:
        statusColor = AppColors.primary;
        statusIcon = Icons.accessibility_new_rounded;
        statusLabel = 'READY / INITIALIZING';
        break;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Camera Viewfinder
                Center(
                  child: AspectRatio(
                    aspectRatio: _cameraController!.value.isInitialized &&
                            _cameraController!.value.aspectRatio > 0
                        ? 1.0 / _cameraController!.value.aspectRatio
                        : constraints.maxWidth / constraints.maxHeight,
                    child: CameraPreview(_cameraController!),
                  ),
                ),

                // Full-body upright standing guide silhouette
                Center(
                  child: Container(
                    width: constraints.maxWidth * 0.55,
                    height: constraints.maxHeight * 0.82,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.4),
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),

                // Top Floating Timer & Biomechanics HUD
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      // Committed Hold Timer Card
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isTimerRunning
                                ? const Color(0xFF22C55E)
                                : AppColors.danger,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              holdSeconds.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: isTimerRunning
                                    ? Colors.white
                                    : AppColors.danger,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Text(
                              's',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isTimerRunning
                                    ? const Color(0xFF22C55E).withValues(alpha: 0.2)
                                    : AppColors.danger.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isTimerRunning ? 'COUNTING' : 'PAUSED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: isTimerRunning
                                      ? const Color(0xFF22C55E)
                                      : AppColors.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      // Biomechanics Quick Stats Card
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.surfaceLight,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Torso: ${torsoInc.toStringAsFixed(1)}°',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Tilt: ${pelvicTilt.toStringAsFixed(1)}° • Sway: ${sway.toStringAsFixed(1)}°',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Center Warning Banner if Timer is Paused or Balance Lost
                if (!isTimerRunning &&
                    stabilityState != BalanceStabilityState.initializing)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: statusColor,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, color: statusColor, size: 36),
                          const SizedBox(height: 6),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: statusColor,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            stabilityState == BalanceStabilityState.balanceLost
                                ? 'ASSESSMENT STOPPED'
                                : 'OFFICIAL TIMER PAUSED',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Bottom Real-time Posture Guidance Banner
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(statusIcon, color: statusColor, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            feedbackMessage,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAgilityConeDiagram() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceLight),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Expanded(
                child: _ConeItem(
                  label: 'Cone 2 (Left)',
                  distance: '10 yd cut',
                  isTarget: _agilityStage == 2,
                ),
              ),
              Expanded(
                child: _ConeItem(
                  label: 'Cone 1 (Center)',
                  distance: 'Start / Finish',
                  isTarget: _agilityStage == 3,
                ),
              ),
              Expanded(
                child: _ConeItem(
                  label: 'Cone 3 (Right)',
                  distance: '5 yd cut',
                  isTarget: _agilityStage == 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _agilityStage == 1
                ? 'Step 1/3: Sprint 5 yds Right to touch Cone 3'
                : _agilityStage == 2
                ? 'Step 2/3: Cut & sprint 10 yds Left to touch Cone 2'
                : 'Step 3/3: Cut & sprint 5 yds through Center Finish',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.secondary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: AppColors.secondary.withValues(alpha: 0.3),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sensors_rounded,
                  size: 13,
                  color: AppColors.secondary,
                ),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'IMU turn & deceleration tracking • Tap cone on touch',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.secondary,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionButton(String type) {
    if (type == 'Reaction') {
      return CustomButton(
        text: 'COMPLETE 10 TARGETS ($_reactionValidTapsCount/10)',
        icon: Icons.check_circle_rounded,
        backgroundColor: AppColors.accentGold,
        textColor: Colors.black,
        onPressed: null, // Reaction completes automatically on 10th valid trial
      );
    }

    if (type == 'Agility') {
      final buttonText = _agilityStage == 1
          ? 'CONE 3 TOUCHED (RIGHT)'
          : _agilityStage == 2
          ? 'CONE 2 TOUCHED (LEFT)'
          : 'FINISH SHUTTLE (CENTER LINE)';
      return CustomButton(
        text: buttonText,
        icon: Icons.check_circle_rounded,
        backgroundColor: AppColors.secondary,
        textColor: Colors.black,
        onPressed: _isFinishing ? null : _advanceAgilityStage,
      );
    }

    if (type == 'Endurance') {
      if (widget.testData['enduranceProtocol'] == 'cooper') {
        final isComplete = _elapsedMilliseconds >= 720000;
        return CustomButton(
          text: isComplete
              ? '12 MINUTES COMPLETE (FINISH RUN)'
              : 'FINISH RUN / EXHAUSTION (STOP)',
          icon: isComplete ? Icons.flag_rounded : Icons.stop_circle_rounded,
          backgroundColor: isComplete ? AppColors.primary : AppColors.danger,
          textColor: isComplete ? Colors.black : Colors.white,
          onPressed: _isFinishing ? null : _finishTest,
        );
      }
      if (_isCameraPlank) {
        return CustomButton(
          text: 'FINISH CAMERA PLANK HOLD (STOP)',
          icon: Icons.stop_circle_rounded,
          backgroundColor: AppColors.danger,
          textColor: Colors.white,
          onPressed: _isFinishing ? null : _finishTest,
        );
      }
      return CustomButton(
        text: 'FORM BROKE / LOSS OF POSTURE (STOP)',
        icon: Icons.stop_circle_rounded,
        backgroundColor: AppColors.danger,
        textColor: Colors.white,
        onPressed: _isFinishing ? null : _finishTest,
      );
    }

    if (type == 'Balance') {
      return CustomButton(
        text: 'LOSS OF BALANCE / FOOT TOUCH (STOP)',
        icon: Icons.stop_circle_rounded,
        backgroundColor: AppColors.danger,
        textColor: Colors.white,
        onPressed: _isFinishing ? null : _finishTest,
      );
    }

    // Speed
    return CustomButton(
      text: 'CROSS FINISH LINE (STOP SPRINT)',
      icon: Icons.flag_rounded,
      backgroundColor: AppColors.primary,
      textColor: Colors.black,
      onPressed: _isFinishing ? null : _finishTest,
    );
  }
}

class _ConeItem extends StatelessWidget {
  final String label;
  final String distance;
  final bool isTarget;

  const _ConeItem({
    required this.label,
    required this.distance,
    required this.isTarget,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.change_history_rounded,
          color: isTarget ? AppColors.secondary : AppColors.textMuted,
          size: 28,
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isTarget ? FontWeight.bold : FontWeight.w500,
            color: isTarget ? AppColors.secondary : AppColors.textMuted,
          ),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
        Text(
          distance,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ],
    );
  }
}
