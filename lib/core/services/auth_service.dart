import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import '../../models/athlete_profile.dart';
import '../../models/assessment_result.dart';
import '../../models/training_plan.dart';
import 'firestore_service.dart';

enum FirebaseConfigStatus { configured, unconfigured, error }

class AuthService extends ChangeNotifier {
  final FirestoreService _firestoreService = FirestoreService();

  FirebaseConfigStatus _configStatus = FirebaseConfigStatus.unconfigured;
  bool _isDemoMode = false;
  AthleteProfile? _currentProfile;
  fb_auth.User? _firebaseUser;
  bool _isLoading = false;
  String? _errorMessage;
  final List<AssessmentResult> _demoAssessmentHistory = [];
  TrainingPlan? _demoTrainingPlan;

  // Persistent Auth & Session Resolution tracking
  Completer<void> _initialAuthCompleter = Completer<void>();
  bool _isInitialAuthResolved = false;
  int _authSessionSeq = 0;
  bool _isProfileLoading = false;
  String? _profileError;
  String? _mockUserId;

  fb_auth.FirebaseAuth? get _firebaseAuth {
    try {
      return fb_auth.FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseConfigStatus get configStatus => _configStatus;
  bool get isConfigured => _configStatus == FirebaseConfigStatus.configured;
  bool get isDemoMode => _isDemoMode;
  AthleteProfile? get currentProfile => _currentProfile;
  fb_auth.User? get firebaseUser => _firebaseUser;
  bool get isAuthenticated =>
      _mockUserId != null ||
      _firebaseUser != null ||
      (_isDemoMode && _currentProfile != null);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<AssessmentResult> get demoAssessmentHistory =>
      List.unmodifiable(_demoAssessmentHistory);
  TrainingPlan? get demoTrainingPlan => _demoTrainingPlan;

  /// Explicit, testable readiness state for initial authentication resolution.
  Future<void> get initialAuthReady => _initialAuthCompleter.future;
  bool get isInitialAuthResolved => _isInitialAuthResolved;
  bool get isProfileLoading => _isProfileLoading;
  String? get profileError => _profileError;

  /// Authoritative User ID for all live authenticated and demo operations.
  /// Strictly prevents relying on editable client profile objects for authorization.
  String? get effectiveUserId {
    if (_mockUserId != null) return _mockUserId;
    if (_isDemoMode) return 'demo_athlete_001';
    return _firebaseUser?.uid;
  }

  /// Gets a refreshed Firebase ID token for authenticated, non-demo requests.
  /// Tokens are never logged or persisted by the client.
  Future<String?> getFreshIdToken() async {
    if (_isDemoMode || _firebaseUser == null) return null;

    try {
      return await _firebaseUser!.getIdToken(true);
    } catch (e) {
      debugPrint('Firebase ID token refresh failed: ${e.runtimeType}');
      return null;
    }
  }

  AuthService() {
    _initAuth();
  }

  void checkFirebaseConfiguration() {
    try {
      final auth = _firebaseAuth;
      if (auth == null) {
        _configStatus = FirebaseConfigStatus.unconfigured;
        notifyListeners();
        return;
      }
      final app = auth.app;
      final options = app.options;
      if (options.apiKey.contains('PLACEHOLDER') ||
          (options.projectId.contains('athleteiq-app') &&
              options.apiKey.contains('PLACEHOLDER'))) {
        _configStatus = FirebaseConfigStatus.unconfigured;
      } else {
        _configStatus = FirebaseConfigStatus.configured;
      }
    } catch (e) {
      _configStatus = FirebaseConfigStatus.unconfigured;
    }
    notifyListeners();
  }

  void _initAuth() {
    checkFirebaseConfiguration();

    if (_configStatus == FirebaseConfigStatus.configured &&
        _firebaseAuth != null) {
      // Synchronously check for already cached persistent user on cold-start
      _firebaseUser = _firebaseAuth!.currentUser;

      _firebaseAuth!.authStateChanges().listen((fb_auth.User? user) async {
        _authSessionSeq++;
        final localSeq = _authSessionSeq;

        _firebaseUser = user;
        if (user != null) {
          _isDemoMode = false;
          _isProfileLoading = true;
          _profileError = null;
          notifyListeners();

          try {
            final profile = await _firestoreService.getAthleteProfile(user.uid);
            // Ensure response is applied only if session hasn't transitioned during fetch
            if (_authSessionSeq == localSeq && _firebaseUser?.uid == user.uid) {
              _currentProfile = profile;
              _isProfileLoading = false;
              _profileError = null;
            }
          } catch (e) {
            debugPrint('Firestore authStateChanges getProfile error: $e');
            if (_authSessionSeq == localSeq && _firebaseUser?.uid == user.uid) {
              _profileError = 'Could not load athlete profile: ${e.toString()}';
              _isProfileLoading = false;
            }
          }
        } else if (!_isDemoMode) {
          _currentProfile = null;
          _demoAssessmentHistory.clear();
          _isProfileLoading = false;
          _profileError = null;
        }

        if (!_isInitialAuthResolved) {
          _isInitialAuthResolved = true;
          if (!_initialAuthCompleter.isCompleted) {
            _initialAuthCompleter.complete();
          }
        }
        notifyListeners();
      });
    } else {
      // Unconfigured or no auth available: resolve initial check immediately
      _isInitialAuthResolved = true;
      if (!_initialAuthCompleter.isCompleted) {
        _initialAuthCompleter.complete();
      }
      notifyListeners();
    }
  }

  /// Explicitly marks initial auth as resolved for testing environments
  @visibleForTesting
  void markInitialAuthResolvedForTesting({
    fb_auth.User? mockUser,
    String? mockUserId,
    AthleteProfile? mockProfile,
    bool isDemo = false,
    bool isConfigured = true,
    bool isResolved = true,
  }) {
    if (isConfigured) {
      _configStatus = FirebaseConfigStatus.configured;
    }
    _mockUserId = mockUserId ?? mockUser?.uid ?? mockProfile?.id;
    _firebaseUser = mockUser;
    _currentProfile = mockProfile;
    _isDemoMode = isDemo;
    _isInitialAuthResolved = isResolved;
    _isProfileLoading = false;
    _profileError = null;
    if (isResolved && !_initialAuthCompleter.isCompleted) {
      _initialAuthCompleter.complete();
    }
    notifyListeners();
  }

  /// Resets initial auth resolution to unresolved state for startup test flows
  @visibleForTesting
  void resetAuthResolutionForTesting() {
    _isInitialAuthResolved = false;
    _initialAuthCompleter = Completer<void>();
    _configStatus = FirebaseConfigStatus.configured;
    _mockUserId = null;
    _firebaseUser = null;
    _mockUserId = null;
    _currentProfile = null;
    _isDemoMode = false;
    notifyListeners();
  }

  /// Manually refreshes the profile of the currently authenticated athlete
  Future<void> refreshProfile() async {
    final uid = effectiveUserId;
    if (uid == null || _isDemoMode || _configStatus != FirebaseConfigStatus.configured) {
      return;
    }

    _authSessionSeq++;
    final localSeq = _authSessionSeq;

    _isProfileLoading = true;
    _profileError = null;
    notifyListeners();

    try {
      final profile = await _firestoreService.getAthleteProfile(uid);
      if (_authSessionSeq == localSeq && _firebaseUser?.uid == uid) {
        _currentProfile = profile;
        _isProfileLoading = false;
        _profileError = null;
      }
    } catch (e) {
      if (_authSessionSeq == localSeq && _firebaseUser?.uid == uid) {
        _profileError = 'Failed to load profile: ${e.toString()}';
        _isProfileLoading = false;
      }
    }
    notifyListeners();
  }

  /// Creates or updates an athlete profile with the authoritative UID.
  /// Designed to be safe to retry on temporary network failure without duplicating data.
  Future<bool> saveOrUpdateProfile({
    required String name,
    required int age,
    required String gender,
    required double height,
    required double weight,
    required String preferredSport,
    required String fitnessLevel,
    required String athleticGoal,
  }) async {
    final uid = effectiveUserId;
    if (uid == null || uid.isEmpty) {
      _setError('User is not authenticated. Please log in or enter Demo Mode.');
      return false;
    }

    _setLoading(true);
    _clearError();

    final current = _currentProfile;
    final updated = AthleteProfile(
      id: uid,
      email: current?.email.isNotEmpty == true
          ? current!.email
          : (_firebaseUser?.email ?? (_isDemoMode ? 'demo@athleteiq.app' : '')),
      name: name,
      age: age,
      gender: gender,
      height: height,
      weight: weight,
      preferredSport: preferredSport,
      fitnessLevel: fitnessLevel,
      athleticGoal: athleticGoal,
      createdAt: current?.createdAt ?? DateTime.now(),
      overallScore: current?.overallScore ?? 0.0,
      attributeScores: current?.attributeScores ?? {
        'Speed': 0.0,
        'Agility': 0.0,
        'Reaction': 0.0,
        'Endurance': 0.0,
        'Balance': 0.0,
      },
    );

    if (_isDemoMode) {
      _currentProfile = updated;
      _setLoading(false);
      notifyListeners();
      return true;
    }

    if (_configStatus == FirebaseConfigStatus.configured && _firebaseUser != null) {
      try {
        await _firestoreService.saveAthleteProfile(updated);
        _currentProfile = updated;
        _profileError = null;
        _setLoading(false);
        notifyListeners();
        return true;
      } catch (e) {
        final errorMsg = 'Failed to save athlete profile: ${e.toString()}';
        _setError(errorMsg);
        _profileError = errorMsg;
        _setLoading(false);
        notifyListeners();
        return false;
      }
    }

    // Fallback if not configured
    _currentProfile = updated;
    _setLoading(false);
    notifyListeners();
    return true;
  }

  /// Sign Up with Firebase Authentication
  Future<bool> signUp({
    required String email,
    required String password,
    required String name,
  }) async {
    _setLoading(true);
    _clearError();

    try {
      if (_configStatus != FirebaseConfigStatus.configured ||
          _firebaseAuth == null) {
        throw Exception(
          'Firebase Authentication is not configured with real Firebase project credentials. Please configure firebase_options.dart.',
        );
      }

      final credential = await _firebaseAuth!.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = credential.user;
      if (user != null) {
        _isDemoMode = false;
        final profile = AthleteProfile(
          id: user.uid,
          email: email,
          name: name,
          age: 22,
          gender: 'Male',
          height: 178.0,
          weight: 74.0,
          preferredSport: 'Football',
          fitnessLevel: 'Intermediate',
          athleticGoal: 'Improve speed & performance',
          createdAt: DateTime.now(),
        );

        _authSessionSeq++;
        final localSeq = _authSessionSeq;

        try {
          await _firestoreService.saveAthleteProfile(profile);
          if (_authSessionSeq == localSeq) {
            _currentProfile = profile;
            _profileError = null;
          }
        } catch (e) {
          debugPrint('Initial profile save error during signup: $e');
          if (_authSessionSeq == localSeq) {
            _profileError = 'Initial profile save error: $e';
          }
        }
        _firebaseUser = user;
        _setLoading(false);
        return true;
      }
    } on fb_auth.FirebaseAuthException catch (e) {
      _setError(_parseFirebaseAuthException(e));
    } catch (e) {
      _setError('An unexpected error occurred: ${e.toString()}');
    }

    _setLoading(false);
    return false;
  }

  /// Sign In with Firebase Authentication
  Future<bool> signIn({required String email, required String password}) async {
    _setLoading(true);
    _clearError();

    try {
      if (_configStatus != FirebaseConfigStatus.configured ||
          _firebaseAuth == null) {
        throw Exception(
          'Firebase Authentication is not configured with real credentials.',
        );
      }

      final credential = await _firebaseAuth!.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      final user = credential.user;
      if (user != null) {
        _isDemoMode = false;
        _firebaseUser = user;
        _authSessionSeq++;
        final localSeq = _authSessionSeq;
        _isProfileLoading = true;
        _profileError = null;

        try {
          final profile = await _firestoreService.getAthleteProfile(user.uid);
          if (_authSessionSeq == localSeq && _firebaseUser?.uid == user.uid) {
            _currentProfile = profile;
            _isProfileLoading = false;
            _profileError = null;
          }
        } catch (e) {
          debugPrint('Firestore signIn getProfile error: $e');
          if (_authSessionSeq == localSeq && _firebaseUser?.uid == user.uid) {
            _profileError = 'Could not load profile: $e';
            _isProfileLoading = false;
          }
        }
        _setLoading(false);
        return true;
      }
    } on fb_auth.FirebaseAuthException catch (e) {
      _setError(_parseFirebaseAuthException(e));
    } catch (e) {
      _setError('An unexpected error occurred: ${e.toString()}');
    }

    _setLoading(false);
    return false;
  }

  String _parseFirebaseAuthException(fb_auth.FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'user-not-found':
      case 'wrong-password':
        return 'Invalid email or password. If you do not have an account yet, please register by tapping "Sign Up".';
      case 'email-already-in-use':
        return 'An account already exists with this email address. Please log in.';
      case 'weak-password':
        return 'The password is too weak. Please use at least 6 characters.';
      case 'invalid-email':
        return 'The email address format is invalid.';
      case 'user-disabled':
        return 'This user account has been disabled.';
      case 'operation-not-allowed':
        return 'Email/Password sign-in is not enabled in Firebase Console. Please enable Email/Password provider in Authentication > Sign-in method.';
      default:
        return e.message ?? 'Authentication failed. Code: ${e.code}';
    }
  }

  /// Explicit Demo Mode Toggle (clearly labelled as required by user specifications)
  void enableExplicitDemoMode() {
    _authSessionSeq++; // Invalidate pending firebase loads
    _isDemoMode = true;
    _isProfileLoading = false;
    _profileError = null;
    _currentProfile = AthleteProfile(
      id: 'demo_athlete_001',
      email: 'demo@athleteiq.app',
      name: 'Alex Mercer (Demo)',
      age: 21,
      gender: 'Male',
      height: 180.0,
      weight: 75.0,
      preferredSport: 'Football',
      fitnessLevel: 'Intermediate',
      athleticGoal: 'Improve agility and athletic score',
      createdAt: DateTime.now(),
      overallScore: 80.0,
      attributeScores: {
        'Speed': 88.0,
        'Agility': 72.0,
        'Reaction': 91.0,
        'Endurance': 76.0,
        'Balance': 69.0,
      },
    );
    _demoAssessmentHistory
      ..clear()
      ..addAll(_createDemoAssessmentHistory());
    _demoTrainingPlan = null;
    notifyListeners();
  }

  /// Updates the in-memory training plan for the active demo session.
  /// Never persists to Firebase or communicates with external services.
  void updateDemoTrainingPlan(TrainingPlan plan) {
    if (_isDemoMode) {
      _demoTrainingPlan = plan;
    }
  }

  /// Keeps explicitly labelled demo assessments available to the dashboard,
  /// progress charts, and local AI coaching for the current app session.
  void recordDemoAssessment(AssessmentResult result) {
    if (!_isDemoMode) return;
    _demoAssessmentHistory.insert(0, result);
    notifyListeners();
  }

  List<AssessmentResult> _createDemoAssessmentHistory() {
    final now = DateTime.now();
    AssessmentResult result({
      required String id,
      required String type,
      required double rawMetric,
      required String metricUnit,
      required double score,
      required int daysAgo,
    }) {
      return AssessmentResult(
        id: id,
        userId: 'demo_athlete_001',
        type: type,
        rawMetric: rawMetric,
        metricUnit: metricUnit,
        normalizedScore: score,
        performanceRating: 'Demo baseline',
        strengthHighlight: 'Illustrative demo result',
        focusArea: 'Complete a new test to compare',
        timestamp: now.subtract(Duration(days: daysAgo)),
        isDemoMode: true,
      );
    }

    return [
      result(
        id: 'demo-speed-latest',
        type: 'Speed',
        rawMetric: 4.1,
        metricUnit: 'seconds',
        score: 88,
        daysAgo: 7,
      ),
      result(
        id: 'demo-agility-latest',
        type: 'Agility',
        rawMetric: 5.4,
        metricUnit: 'seconds',
        score: 72,
        daysAgo: 7,
      ),
      result(
        id: 'demo-reaction-latest',
        type: 'Reaction',
        rawMetric: 210,
        metricUnit: 'ms',
        score: 91,
        daysAgo: 7,
      ),
      result(
        id: 'demo-endurance-latest',
        type: 'Endurance',
        rawMetric: 180,
        metricUnit: 'seconds',
        score: 76,
        daysAgo: 7,
      ),
      result(
        id: 'demo-balance-latest',
        type: 'Balance',
        rawMetric: 35,
        metricUnit: 'seconds',
        score: 69,
        daysAgo: 7,
      ),
      result(
        id: 'demo-speed-baseline',
        type: 'Speed',
        rawMetric: 4.8,
        metricUnit: 'seconds',
        score: 70,
        daysAgo: 14,
      ),
      result(
        id: 'demo-agility-baseline',
        type: 'Agility',
        rawMetric: 5.8,
        metricUnit: 'seconds',
        score: 65,
        daysAgo: 14,
      ),
      result(
        id: 'demo-reaction-baseline',
        type: 'Reaction',
        rawMetric: 260,
        metricUnit: 'ms',
        score: 72,
        daysAgo: 14,
      ),
      result(
        id: 'demo-endurance-baseline',
        type: 'Endurance',
        rawMetric: 130,
        metricUnit: 'seconds',
        score: 60,
        daysAgo: 14,
      ),
      result(
        id: 'demo-balance-baseline',
        type: 'Balance',
        rawMetric: 24,
        metricUnit: 'seconds',
        score: 55,
        daysAgo: 14,
      ),
    ];
  }

  /// Update Athlete Profile with authoritative UID enforcement
  Future<bool> updateProfile(AthleteProfile updatedProfile) async {
    final uid = effectiveUserId;
    if (uid == null || uid.isEmpty) return false;

    final scopedProfile = updatedProfile.id == uid
        ? updatedProfile
        : updatedProfile.copyWith(id: uid);

    _currentProfile = scopedProfile;
    if (_isDemoMode) {
      notifyListeners();
      return true;
    }

    if (_configStatus == FirebaseConfigStatus.configured &&
        _firebaseUser != null) {
      try {
        await _firestoreService.saveAthleteProfile(scopedProfile);
        _profileError = null;
        notifyListeners();
        return true;
      } catch (e) {
        _profileError = 'Failed to update profile: $e';
        notifyListeners();
        return false;
      }
    }
    notifyListeners();
    return true;
  }

  /// Sign Out: Completely tears down authenticated session and in-memory state
  Future<void> signOut() async {
    _authSessionSeq++; // Immediately invalidates any pending asynchronous loads
    if (_configStatus == FirebaseConfigStatus.configured &&
        _firebaseAuth != null) {
      try {
        await _firebaseAuth!.signOut();
      } catch (e) {
        debugPrint('FirebaseAuth signOut error: $e');
      }
    }
    _firebaseUser = null;
    _mockUserId = null;
    _currentProfile = null;
    _isDemoMode = false;
    _demoAssessmentHistory.clear();
    _demoTrainingPlan = null;
    _errorMessage = null;
    _profileError = null;
    _isProfileLoading = false;
    _isLoading = false;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  void _clearError() {
    _errorMessage = null;
  }
}
