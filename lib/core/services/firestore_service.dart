import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../utils/scoring_engine.dart';
import '../../models/athlete_profile.dart';
import '../../models/assessment_result.dart';
import '../../models/training_plan.dart';
import '../../models/chat_message.dart';

class FirestoreService {
  FirebaseFirestore? get _db {
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  /// Save or Update Athlete Profile in Firestore
  Future<void> saveAthleteProfile(AthleteProfile profile) async {
    final db = _db;
    if (db == null) return;
    if (profile.id.trim().isEmpty) {
      throw ArgumentError('AthleteProfile id cannot be empty');
    }
    try {
      await db
          .collection('users')
          .doc(profile.id)
          .set(profile.toMap(), SetOptions(merge: true));
    } catch (e) {
      debugPrint('Firestore saveAthleteProfile error: $e');
      rethrow;
    }
  }

  /// Retrieve Athlete Profile from Firestore
  Future<AthleteProfile?> getAthleteProfile(String userId) async {
    final db = _db;
    if (db == null || userId.trim().isEmpty) return null;
    try {
      final doc = await db.collection('users').doc(userId).get();
      if (doc.exists && doc.data() != null) {
        return AthleteProfile.fromMap(doc.data()!, doc.id);
      }
    } catch (e) {
      debugPrint('Firestore getAthleteProfile error: $e');
      rethrow;
    }
    return null;
  }

  /// Save Physical Assessment Result
  Future<void> saveAssessmentResult(AssessmentResult result) async {
    final db = _db;
    if (db == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        message: 'Firestore service is unavailable',
      );
    }
    if (result.userId.trim().isEmpty) {
      throw ArgumentError('AssessmentResult userId cannot be empty');
    }
    try {
      await db
          .collection('users')
          .doc(result.userId)
          .collection('assessments')
          .doc(result.id)
          .set(result.toMap());
    } catch (e) {
      debugPrint('Firestore saveAssessmentResult error: $e');
      rethrow;
    }

    // Incomplete assessments must never update profile scores or ratings
    if (result.performanceRating == 'Incomplete') {
      return;
    }

    // Automatically update athlete's overall profile scores in Firestore
    final profile = await getAthleteProfile(result.userId);
    if (profile != null) {
      final updatedProfile = applyAssessmentToProfile(profile, result);
      if (updatedProfile != null) {
        await saveAthleteProfile(updatedProfile);
      }
    }
  }

  /// Applies an assessment result to an athlete profile according to production rules:
  /// - Returns `null` if the assessment is 'Incomplete' (preventing score alteration)
  /// - Updates `attributeScores[result.type]` with `result.normalizedScore`
  /// - Recalculates `overallScore` using [ScoringEngine.calculateOverallScore]
  static AthleteProfile? applyAssessmentToProfile(
    AthleteProfile profile,
    AssessmentResult result,
  ) {
    if (result.performanceRating == 'Incomplete') {
      return null;
    }

    final updatedScores = Map<String, double>.from(profile.attributeScores);
    updatedScores[result.type] = result.normalizedScore;
    final overall = ScoringEngine.calculateOverallScore(updatedScores);

    return profile.copyWith(
      overallScore: overall,
      attributeScores: updatedScores,
    );
  }

  /// Stream of all historical Assessment Results for progress tracking
  Stream<List<AssessmentResult>> getAssessmentHistory(String userId) {
    final db = _db;
    if (db == null || userId.trim().isEmpty) return Stream.value([]);
    return db
        .collection('users')
        .doc(userId)
        .collection('assessments')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => AssessmentResult.fromMap(doc.data(), doc.id))
          .toList();
    });
  }

  /// Save Dynamic Training Plan
  Future<void> saveTrainingPlan(TrainingPlan plan) async {
    final db = _db;
    if (db == null) return;
    if (plan.userId.trim().isEmpty) {
      throw ArgumentError('TrainingPlan userId cannot be empty');
    }
    await db
        .collection('users')
        .doc(plan.userId)
        .collection('trainingPlans')
        .doc(plan.id)
        .set(plan.toMap());
  }

  /// Retrieve Latest Training Plan
  Future<TrainingPlan?> getLatestTrainingPlan(String userId) async {
    final db = _db;
    if (db == null || userId.trim().isEmpty) return null;
    final query = await db
        .collection('users')
        .doc(userId)
        .collection('trainingPlans')
        .orderBy('generatedDate', descending: true)
        .limit(1)
        .get();

    if (query.docs.isNotEmpty) {
      final doc = query.docs.first;
      return TrainingPlan.fromMap(doc.data(), doc.id);
    }
    return null;
  }

  /// Save AI Coach Chat Message
  Future<void> saveChatMessage(String userId, ChatMessage message) async {
    final db = _db;
    if (db == null) return;
    if (userId.trim().isEmpty) {
      throw ArgumentError('userId cannot be empty');
    }
    await db
        .collection('users')
        .doc(userId)
        .collection('aiConversations')
        .doc(message.id)
        .set(message.toMap());
  }

  /// Stream AI Coach Chat Messages
  Stream<List<ChatMessage>> getChatMessages(String userId) {
    final db = _db;
    if (db == null || userId.trim().isEmpty) return Stream.value([]);
    return db
        .collection('users')
        .doc(userId)
        .collection('aiConversations')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => ChatMessage.fromMap(doc.data(), doc.id))
          .toList();
    });
  }
}
