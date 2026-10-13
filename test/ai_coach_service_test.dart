import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:athlete_iq/core/config/gemini_config.dart';
import 'package:athlete_iq/core/services/ai_coach_service.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:athlete_iq/models/assessment_result.dart';

void main() {
  group('AICoachService Unit Tests', () {
    late AthleteProfile testProfile;

    setUp(() {
      testProfile = AthleteProfile(
        id: 'test_athlete_001',
        email: 'athlete@test.com',
        name: 'Jordan Lee',
        age: 20,
        gender: 'Female',
        height: 172.0,
        weight: 65.0,
        preferredSport: 'Basketball',
        fitnessLevel: 'Advanced',
        athleticGoal: 'Improve vertical jump and speed',
        createdAt: DateTime.now(),
        overallScore: 85.0,
        attributeScores: {
          'Speed': 90.0,
          'Agility': 82.0,
          'Reaction': 88.0,
          'Endurance': 78.0,
          'Balance': 70.0,
        },
      );
    });

    test('isMedicalInquiry correctly detects medical safety keywords', () {
      expect(AICoachService.isMedicalInquiry('I have sharp knee pain after sprinting'), isTrue);
      expect(AICoachService.isMedicalInquiry('My ankle is swollen'), isTrue);
      expect(AICoachService.isMedicalInquiry('Did I fracture my wrist?'), isTrue);
      expect(AICoachService.isMedicalInquiry('How can I improve my agility shuttle time?'), isFalse);
    });

    test('buildSystemPrompt includes athlete profile details and attribute scores', () {
      final prompt = AICoachService.buildSystemPrompt(profile: testProfile);

      expect(prompt, contains('Jordan Lee'));
      expect(prompt, contains('Basketball'));
      expect(prompt, contains('Advanced'));
      expect(prompt, contains('Speed: 90 / 100'));
      expect(prompt, contains('Balance: 70 / 100'));
      expect(prompt, contains('AthleteIQ AI Sports Performance Coach'));
    });

    test('buildSystemPrompt includes recent assessment history when provided', () {
      final List<AssessmentResult> history = [
        AssessmentResult(
          id: 'assess_01',
          userId: 'test_athlete_001',
          type: 'Speed',
          rawMetric: 4.12,
          metricUnit: 'seconds',
          normalizedScore: 90.0,
          performanceRating: 'Excellent',
          strengthHighlight: 'Explosive start',
          focusArea: 'Maintain stride rate',
          timestamp: DateTime.now(),
        ),
      ];

      final prompt = AICoachService.buildSystemPrompt(
        profile: testProfile,
        history: history,
      );

      expect(prompt, contains('Recent Assessment History'));
      expect(prompt, contains('Speed: 4.12 seconds'));
    });

    test('getCoachResponse returns medical safety disclaimer when medical query is sent', () async {
      final response = await AICoachService.getCoachResponse(
        userPrompt: 'My knee hurts badly after jumping',
        profile: testProfile,
      );

      expect(response.isMedicalSafetyWarning, isTrue);
      expect(response.text, contains('Medical Safety Disclaimer'));
    });

    test('getCoachResponse returns setup mode fallback when API is unconfigured', () async {
      // Ensure config is empty
      GeminiConfig.proxyEndpoint = '';
      GeminiConfig.directApiKey = '';

      final response = await AICoachService.getCoachResponse(
        userPrompt: 'Analyze my performance',
        profile: testProfile,
      );

      expect(response.text, contains('Setup Mode'));
      expect(response.text, contains('Jordan Lee'));
    });

    test('getCoachResponse processes successful mock HTTP proxy response', () async {
      GeminiConfig.proxyEndpoint = 'https://mock-proxy.cloudfunctions.net/aiCoachProxy';

      final mockClient = MockClient((request) async {
        return http.Response(
          '{"reply": "🏆 Excellent performance, Jordan! Focus on single-leg balance drills to unlock higher agility."}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final response = await AICoachService.getCoachResponse(
        userPrompt: 'How can I improve?',
        profile: testProfile,
        httpClient: mockClient,
      );

      expect(response.text, contains('Focus on single-leg balance drills'));

      // Reset config
      GeminiConfig.proxyEndpoint = '';
    });
  });
}
