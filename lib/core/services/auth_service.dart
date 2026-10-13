import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart';
import '../../models/athlete_profile.dart';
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
      _firebaseUser != null || (_isDemoMode && _currentProfile != null);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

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
      _firebaseAuth!.authStateChanges().listen((fb_auth.User? user) async {
        _firebaseUser = user;
        if (user != null) {
          _isDemoMode = false;
          try {
            _currentProfile = await _firestoreService.getAthleteProfile(
              user.uid,
            );
          } catch (e) {
            debugPrint('Firestore authStateChanges getProfile error: $e');
          }
        } else if (!_isDemoMode) {
          _currentProfile = null;
        }
        notifyListeners();
      });
    }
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

        await _firestoreService.saveAthleteProfile(profile);
        _currentProfile = profile;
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
        try {
          _currentProfile = await _firestoreService.getAthleteProfile(user.uid);
        } catch (e) {
          debugPrint('Firestore signIn getProfile error: $e');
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
    _isDemoMode = true;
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
      overallScore: 82.0,
      attributeScores: {
        'Speed': 88.0,
        'Agility': 72.0,
        'Reaction': 91.0,
        'Endurance': 76.0,
        'Balance': 69.0,
      },
    );
    notifyListeners();
  }

  /// Update Athlete Profile
  Future<void> updateProfile(AthleteProfile updatedProfile) async {
    _currentProfile = updatedProfile;
    if (_configStatus == FirebaseConfigStatus.configured &&
        _firebaseUser != null) {
      await _firestoreService.saveAthleteProfile(updatedProfile);
    }
    notifyListeners();
  }

  /// Sign Out
  Future<void> signOut() async {
    if (_configStatus == FirebaseConfigStatus.configured &&
        _firebaseAuth != null) {
      await _firebaseAuth!.signOut();
    }
    _firebaseUser = null;
    _currentProfile = null;
    _isDemoMode = false;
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
