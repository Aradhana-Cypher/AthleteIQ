import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:athlete_iq/core/config/gemini_config.dart';
import 'package:athlete_iq/core/services/ai_coach_service.dart';
import 'package:athlete_iq/models/athlete_profile.dart';
import 'package:athlete_iq/models/assessment_result.dart';
import 'package:athlete_iq/models/training_plan.dart';

void main() {
  group('AICoachService Unit Tests', () {
    late AthleteProfile testProfile;

    setUp(() {
      GeminiConfig.proxyEndpoint = '';
      GeminiConfig.setConnectionStatus(AICoachConnectionStatus.setupRequired);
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
      expect(
        AICoachService.isMedicalInquiry(
          'I have sharp knee pain after sprinting',
        ),
        isTrue,
      );
      expect(AICoachService.isMedicalInquiry('My ankle is swollen'), isTrue);
      expect(
        AICoachService.isMedicalInquiry('Did I fracture my wrist?'),
        isTrue,
      );
      expect(
        AICoachService.isMedicalInquiry(
          'How can I improve my agility shuttle time?',
        ),
        isFalse,
      );
    });

    test(
      'buildSystemPrompt includes athlete profile details and attribute scores',
      () {
        final prompt = AICoachService.buildSystemPrompt(profile: testProfile);

        expect(prompt, contains('Jordan Lee'));
        expect(prompt, contains('Basketball'));
        expect(prompt, contains('Advanced'));
        expect(prompt, contains('Speed: 90 / 100'));
        expect(prompt, contains('Balance: 70 / 100'));
        expect(prompt, contains('AthleteIQ AI Sports Performance Coach'));
      },
    );

    test(
      'buildSystemPrompt includes recent assessment history when provided',
      () {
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
            timingMethod: 'coach_stopwatch_30m',
          ),
        ];

        final prompt = AICoachService.buildSystemPrompt(
          profile: testProfile,
          history: history,
        );

        expect(prompt, contains('Recent Assessment History'));
        expect(prompt, contains('Speed: 4.12 seconds'));
      },
    );

    test(
      'getCoachResponse returns medical safety disclaimer when medical query is sent',
      () async {
        final response = await AICoachService.getCoachResponse(
          userPrompt: 'My knee hurts badly after jumping',
          profile: testProfile,
        );

        expect(response.isMedicalSafetyWarning, isTrue);
        expect(response.text, contains('Medical Safety Disclaimer'));
      },
    );

    test(
      'getCoachResponse returns setup mode fallback when API is unconfigured',
      () async {
        // Ensure config is empty
        GeminiConfig.proxyEndpoint = '';

        final response = await AICoachService.getCoachResponse(
          userPrompt: 'Analyze my performance',
          profile: testProfile,
        );

        expect(response.text, contains('Setup Mode'));
        expect(response.text, contains('Jordan Lee'));
      },
    );

    test(
      'getCoachResponse processes successful mock HTTP proxy response',
      () async {
        GeminiConfig.proxyEndpoint =
            'https://mock-proxy.cloudfunctions.net/aiCoachProxy';

        final mockClient = MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer fresh-id-token');
          expect(request.headers['content-type'], 'application/json');
          expect(jsonDecode(request.body), {
            'userPrompt': 'How can I improve?',
          });
          return http.Response(
            '{"reply": "🏆 Excellent performance, Jordan! Focus on single-leg balance drills to unlock higher agility."}',
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final response = await AICoachService.getCoachResponse(
          userPrompt: 'How can I improve?',
          profile: testProfile,
          firebaseIdToken: 'fresh-id-token',
          httpClient: mockClient,
        );

        expect(response.text, contains('Focus on single-leg balance drills'));
        expect(
          GeminiConfig.connectionStatus.value,
          AICoachConnectionStatus.liveProxy,
        );

        // Reset config
        GeminiConfig.proxyEndpoint = '';
      },
    );

    test('missing Firebase token never invokes the configured proxy', () async {
      GeminiConfig.proxyEndpoint =
          'https://mock-proxy.cloudfunctions.net/aiCoachProxy';
      var requestCount = 0;
      final mockClient = MockClient((request) async {
        requestCount++;
        return http.Response('{}', 500);
      });

      final response = await AICoachService.getCoachResponse(
        userPrompt: 'Analyze my performance',
        profile: testProfile,
        httpClient: mockClient,
      );

      expect(requestCount, 0);
      expect(response.text, contains('Sign-in Required'));
      expect(
        GeminiConfig.connectionStatus.value,
        AICoachConnectionStatus.authenticationRequired,
      );
    });

    test('Demo Mode never invokes the proxy or direct Gemini API', () async {
      GeminiConfig.proxyEndpoint =
          'https://mock-proxy.cloudfunctions.net/aiCoachProxy';
      var requestCount = 0;
      final mockClient = MockClient((request) async {
        requestCount++;
        return http.Response('{}', 500);
      });

      final response = await AICoachService.getCoachResponse(
        userPrompt: 'Analyze my performance',
        profile: testProfile,
        useLocalOnly: true,
        httpClient: mockClient,
      );

      expect(requestCount, 0);
      expect(response.text, contains('Demo Mode'));
      expect(
        GeminiConfig.connectionStatus.value,
        AICoachConnectionStatus.localDemo,
      );
    });

    test(
      'failed proxy responses are reported as local fallback, not live AI',
      () async {
        GeminiConfig.proxyEndpoint =
            'https://mock-proxy.cloudfunctions.net/aiCoachProxy';
        final mockClient = MockClient((request) async {
          return http.Response('{"error":"Unauthorized"}', 401);
        });

        final response = await AICoachService.getCoachResponse(
          userPrompt: 'Analyze my performance',
          profile: testProfile,
          firebaseIdToken: 'expired-or-rejected-token',
          httpClient: mockClient,
        );

        expect(response.text, contains('Live AI Unavailable'));
        expect(
          GeminiConfig.connectionStatus.value,
          AICoachConnectionStatus.localFallback,
        );
        expect(
          GeminiConfig.statusDescription,
          isNot(contains('Connected via Secure Firebase Cloud Function Proxy')),
        );
      },
    );
  });

  group('Milestone 8 — AI Coach Personalized Insights Tests', () {
    late AthleteProfile blankProfile;
    late AthleteProfile partialProfile;

    setUp(() {
      blankProfile = AthleteProfile(
        id: 'user_empty',
        email: 'empty@athleteiq.app',
        name: 'Alex Novice',
        age: 19,
        gender: 'Male',
        height: 175.0,
        weight: 68.0,
        preferredSport: 'Running',
        fitnessLevel: 'Beginner',
        athleticGoal: 'Build stamina',
        createdAt: DateTime.now(),
        overallScore: 0.0,
        attributeScores: {
          'Speed': 0.0,
          'Agility': 0.0,
          'Reaction': 0.0,
          'Endurance': 0.0,
          'Balance': 0.0,
        },
      );

      partialProfile = AthleteProfile(
        id: 'user_partial',
        email: 'partial@athleteiq.app',
        name: 'Sam Runner',
        age: 22,
        gender: 'Female',
        height: 168.0,
        weight: 58.0,
        preferredSport: 'Football',
        fitnessLevel: 'Intermediate',
        athleticGoal: 'Improve speed & acceleration',
        createdAt: DateTime.now(),
        overallScore: 35.0,
        attributeScores: {
          'Speed': 88.0,
          'Agility': 82.0,
          'Reaction': 0.0,
          'Endurance': 0.0,
          'Balance': 0.0,
        },
      );
    });

    test('Zero assessments: Explains missing data honestly without inventing scores or weaknesses', () {
      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'Analyze my performance',
        profile: blankProfile,
        history: [],
      );

      expect(response.text, contains('Welcome Alex Novice! You haven\'t completed any verified athletic assessments yet'));
      expect(response.text, contains('**Speed**: 30-meter Sprint'));
      expect(response.text, contains('**Agility**: 5-10-5 Pro Agility Shuttle'));
      expect(response.text, isNot(contains('/ 100')));
    });

    test('Zero assessments: Declines to fabricate weaknesses', () {
      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'What is my weakest area to improve?',
        profile: blankProfile,
        history: [],
      );

      expect(response.text, contains('Assessment Required for Focus Areas'));
      expect(response.text, contains('AthleteIQ does not fabricate weaknesses or guess baseline data'));
      expect(response.text, isNot(contains('Your lowest attribute is')));
    });

    test('Partial assessments (2 of 5): Lists verified measurements and pending tests; never labels unassessed tests as weaknesses', () {
      final now = DateTime.now();
      final history = [
        AssessmentResult(
          id: 'speed-1',
          userId: 'user_partial',
          type: 'Speed',
          rawMetric: 4.10,
          metricUnit: 'seconds',
          normalizedScore: 88.0,
          performanceRating: 'Excellent',
          strengthHighlight: 'Acceleration',
          focusArea: 'Stride',
          timestamp: now,
          timingMethod: 'coach_stopwatch_30m',
        ),
        AssessmentResult(
          id: 'agility-1',
          userId: 'user_partial',
          type: 'Agility',
          rawMetric: 4.95,
          metricUnit: 'seconds',
          normalizedScore: 82.0,
          performanceRating: 'Good',
          strengthHighlight: 'Turn speed',
          focusArea: 'Hip sink',
          timestamp: now,
          timingMethod: 'sensor_assisted_5_10_5_shuttle',
        ),
      ];

      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'Explain my score breakdown',
        profile: partialProfile,
        history: history,
      );

      // Verifies honest count
      expect(response.text, contains('2 of 5 physical attributes verified'));
      expect(response.text, contains('Recorded Measurements (Verified Baseline)'));
      expect(response.text, contains('**Speed**: 88 / 100'));
      expect(response.text, contains('4.1 seconds'));
      expect(response.text, contains('**Agility**: 82 / 100'));
      expect(response.text, contains('4.95 seconds'));

      // Pending attributes explicitly listed
      expect(response.text, contains('Pending Assessments'));
      expect(response.text, contains('**Reaction**: Not yet assessed'));
      expect(response.text, contains('**Endurance**: Not yet assessed'));
      expect(response.text, contains('**Balance**: Not yet assessed'));

      // Distinct AI Coach suggestions section
      expect(response.text, contains('AI Coach Suggestions (Actionable Insights)'));

      // In improvement query, unassessed tests (Reaction, Endurance, Balance) are NOT diagnosed as weaknesses
      final improveResponse = AICoachService.generateRuleBasedResponse(
        userPrompt: 'What should I improve?',
        profile: partialProfile,
        history: history,
      );
      expect(improveResponse.text, contains('Personalized Focus Analysis'));
      expect(improveResponse.text, contains('**Unassessed Attributes**: Reaction, Endurance, Balance'));
      expect(improveResponse.text, isNot(contains('Reaction is your weakness')));
      expect(improveResponse.text, isNot(contains('Balance is your weakness')));
    });

    test('Sport suitability: Rejects recommendations when fewer than 3 physical attributes are completed', () {
      final history = [
        AssessmentResult(
          id: 'speed-1',
          userId: 'user_partial',
          type: 'Speed',
          rawMetric: 4.10,
          metricUnit: 'seconds',
          normalizedScore: 88.0,
          performanceRating: 'Excellent',
          strengthHighlight: 'Acceleration',
          focusArea: 'Stride',
          timestamp: DateTime.now(),
          timingMethod: 'coach_stopwatch_30m',
        ),
        AssessmentResult(
          id: 'agility-1',
          userId: 'user_partial',
          type: 'Agility',
          rawMetric: 4.95,
          metricUnit: 'seconds',
          normalizedScore: 82.0,
          performanceRating: 'Good',
          strengthHighlight: 'Turn speed',
          focusArea: 'Hip sink',
          timestamp: DateTime.now(),
          timingMethod: 'sensor_assisted_5_10_5_shuttle',
        ),
      ];

      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'Which sport suits me best?',
        profile: partialProfile,
        history: history,
      );

      expect(response.text, contains('Sport Suitability Analysis — Insufficient Data'));
      expect(response.text, contains('3 distinct completed physical attributes'));
      expect(response.text, contains('**Missing Tests (3/5)**: Reaction, Endurance, Balance'));
      expect(response.text, contains('Please complete at least 1 more test(s)'));
    });

    test('Sport suitability: Provides provisional matches with explicit non-validation disclosure when >= 3 attributes completed', () {
      final now = DateTime.now();
      final history = [
        AssessmentResult(
          id: 'speed-1',
          userId: 'user_partial',
          type: 'Speed',
          rawMetric: 4.10,
          metricUnit: 'seconds',
          normalizedScore: 88.0,
          performanceRating: 'Excellent',
          strengthHighlight: 'Acceleration',
          focusArea: 'Stride',
          timestamp: now,
          timingMethod: 'coach_stopwatch_30m',
        ),
        AssessmentResult(
          id: 'agility-1',
          userId: 'user_partial',
          type: 'Agility',
          rawMetric: 4.95,
          metricUnit: 'seconds',
          normalizedScore: 82.0,
          performanceRating: 'Good',
          strengthHighlight: 'Turn speed',
          focusArea: 'Hip sink',
          timestamp: now,
          timingMethod: 'sensor_assisted_5_10_5_shuttle',
        ),
        AssessmentResult(
          id: 'reaction-1',
          userId: 'user_partial',
          type: 'Reaction',
          rawMetric: 230.0,
          metricUnit: 'ms',
          normalizedScore: 80.0,
          performanceRating: 'Good',
          strengthHighlight: 'Visual reaction',
          focusArea: 'Anticipation',
          timestamp: now,
          timingMethod: 'touchscreen_visual_stimulus',
          trialLatenciesMs: List.filled(10, 230),
        ),
      ];

      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'What sport suits me?',
        profile: partialProfile,
        history: history,
      );

      expect(response.text, contains('Provisional Sport Suitability for Sam Runner'));
      expect(response.text, contains('Based on 3 of 5 verified physical attributes: Speed, Agility, Reaction'));
      expect(response.text, contains('These sport recommendations are provisional athletic suitability matches'));
      expect(response.text, contains('They are not scientifically validated predictions of sporting success'));
      expect(response.text, contains('Endurance, Balance were not assessed'));
    });

    test('Training plan integration: Guides to generate plan when currentPlan is null', () {
      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'What should I train today?',
        profile: partialProfile,
        currentPlan: null,
      );

      expect(response.text, contains('You currently do not have an active 7-day training plan generated'));
      expect(response.text, contains('Generate Training Plan'));
    });

    test('Training plan integration: References active scheduled workout when plan is provided', () {
      final todayName = DateFormat('EEEE').format(DateTime.now());
      final plan = TrainingPlan(
        id: 'plan_1',
        userId: 'user_partial',
        generatedDate: DateTime.now(),
        primaryFocusAreas: ['Speed', 'Agility'],
        weeklySchedule: [
          DailyWorkout(
            dayName: todayName,
            focusTitle: 'Sprint Mechanics & Acceleration',
            exercises: [
              ExerciseItem(
                id: 'ex_1',
                name: 'Wall March Drives',
                description: 'Drive knee up with toe flexed',
                sets: 3,
                repsOrDuration: '10 per leg',
                restSeconds: 45,
                difficulty: 'Intermediate',
                categoryAttribute: 'Speed',
              ),
              ExerciseItem(
                id: 'ex_2',
                name: 'A-Skips Dynamic',
                description: 'Maintain upright posture',
                sets: 3,
                repsOrDuration: '30 seconds',
                restSeconds: 30,
                difficulty: 'Intermediate',
                categoryAttribute: 'Speed',
              ),
            ],
          ),
        ],
      );

      final response = AICoachService.generateRuleBasedResponse(
        userPrompt: 'What should I train today?',
        profile: partialProfile,
        currentPlan: plan,
      );

      expect(response.text, contains('Active 7-Day Training Plan (Focus: Speed & Agility)'));
      expect(response.text, contains('Sprint Mechanics & Acceleration'));
      expect(response.text, contains('Wall March Drives'));
      expect(response.text, contains('3 sets × 10 per leg'));
    });

    test('Multi-account data isolation: User A data is never passed to User B response', () {
      final userBProfile = AthleteProfile(
        id: 'user_b',
        email: 'user_b@athleteiq.app',
        name: 'Jordan Novice',
        age: 25,
        gender: 'Male',
        height: 180.0,
        weight: 75.0,
        preferredSport: 'Basketball',
        fitnessLevel: 'Beginner',
        athleticGoal: 'Improve vertical jump',
        createdAt: DateTime.now(),
        overallScore: 0.0,
      );

      // User B query with User B empty history
      final responseB = AICoachService.generateRuleBasedResponse(
        userPrompt: 'Analyze my performance',
        profile: userBProfile,
        history: [], // User B has no assessments
      );

      expect(responseB.text, contains('Welcome Jordan Novice! You haven\'t completed any verified athletic assessments yet'));
      expect(responseB.text, isNot(contains('3.90')));
      expect(responseB.text, isNot(contains('98')));
      expect(responseB.text, isNot(contains('World-class burst')));
      expect(responseB.text, isNot(contains('Sam Runner')));
    });
  });
}
