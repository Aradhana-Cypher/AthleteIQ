import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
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
    try {
      await db
          .collection('users')
          .doc(profile.id)
          .set(profile.toMap(), SetOptions(merge: true));
    } catch (e) {
      debugPrint('Firestore saveAthleteProfile error: $e');
    }
  }

  /// Retrieve Athlete Profile from Firestore
  Future<AthleteProfile?> getAthleteProfile(String userId) async {
    final db = _db;
    if (db == null) return null;
    try {
      final doc = await db.collection('users').doc(userId).get();
      if (doc.exists && doc.data() != null) {
        return AthleteProfile.fromMap(doc.data()!, doc.id);
      }
    } catch (e) {
      debugPrint('Firestore getAthleteProfile error: $e');
    }
    return null;
  }

  /// Save Physical Assessment Result
  Future<void> saveAssessmentResult(AssessmentResult result) async {
    final db = _db;
    if (db == null) return;
    await db
        .collection('users')
        .doc(result.userId)
        .collection('assessments')
        .doc(result.id)
        .set(result.toMap());

    // Automatically update athlete's overall profile scores in Firestore
    final profile = await getAthleteProfile(result.userId);
    if (profile != null) {
      final updatedScores = Map<String, double>.from(profile.attributeScores);
      updatedScores[result.type] = result.normalizedScore;

      // Recalculate overall score
      final speed = updatedScores['Speed'] ?? 0.0;
      final agility = updatedScores['Agility'] ?? 0.0;
      final reaction = updatedScores['Reaction'] ?? 0.0;
      final endurance = updatedScores['Endurance'] ?? 0.0;
      final balance = updatedScores['Balance'] ?? 0.0;

      final overall = (speed * 0.22) +
          (agility * 0.22) +
          (reaction * 0.20) +
          (endurance * 0.18) +
          (balance * 0.18);

      final updatedProfile = profile.copyWith(
        overallScore: overall.roundToDouble(),
        attributeScores: updatedScores,
      );

      await saveAthleteProfile(updatedProfile);
    }
  }

  /// Stream of all historical Assessment Results for progress tracking
  Stream<List<AssessmentResult>> getAssessmentHistory(String userId) {
    final db = _db;
    if (db == null) return Stream.value([]);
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
    if (db == null) return null;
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
    if (db == null) return Stream.value([]);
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
