import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../../models/athlete_profile.dart';
import '../../models/assessment_result.dart';
import '../../models/chat_message.dart';
import '../../models/training_plan.dart';
import '../config/gemini_config.dart';
import '../constants/drills_repository.dart';
import '../utils/scoring_engine.dart';
import '../utils/recommendation_engine.dart';

class AICoachService {
  static final _uuid = const Uuid();

  static const List<String> medicalKeywords = [
    'pain',
    'hurt',
    'injury',
    'injured',
    'doctor',
    'medication',
    'swelling',
    'swollen',
    'tear',
    'sprain',
    'fracture',
    'broken',
    'dislocation',
    'chest pain',
    'ache',
    'dizzy',
    'faint',
    'nausea',
    'bleeding',
  ];

  /// Medical Safety Pre-check
  static bool isMedicalInquiry(String text) {
    final lower = text.toLowerCase();
    return medicalKeywords.any((kw) => lower.contains(kw));
  }

  /// Construct comprehensive athlete context prompt for Gemini
  static String buildSystemPrompt({
    required AthleteProfile profile,
    List<AssessmentResult>? history,
    TrainingPlan? currentPlan,
  }) {
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(profile.attributeScores);
    final strengths = eval['strengths'] ?? [];
    final weaknesses = eval['weaknesses'] ?? [];
    final sportRecs = RecommendationEngine.getSportRecommendations(profile.attributeScores);

    final sb = StringBuffer();
    sb.writeln('You are the AthleteIQ AI Sports Performance Coach — an expert elite athletic trainer, sports scientist, and performance analyst.');
    sb.writeln('System Directive: Provide concise, highly actionable, encouraging, and scientifically sound sports performance coaching.');
    sb.writeln('Tone: Energetic, professional, concise, structured with Markdown (bolding, bullet points, numbered steps).');
    sb.writeln('Safety Constraint: Do NOT give medical diagnoses or injury treatment instructions. For pain or injuries, advise consulting a healthcare professional.');
    sb.writeln('Factual Constraint: Do NOT invent fake assessment scores or claim drills have been completed unless explicitly listed in context.');
    sb.writeln();

    sb.writeln('--- ATHLETE CONTEXT DATA ---');
    sb.writeln('Name: ${profile.name}');
    sb.writeln('Age: ${profile.age} | Gender: ${profile.gender}');
    sb.writeln('Height: ${profile.height} cm | Weight: ${profile.weight} kg');
    sb.writeln('Preferred Sport: ${profile.preferredSport}');
    sb.writeln('Fitness Level: ${profile.fitnessLevel}');
    sb.writeln('Athletic Goal: ${profile.athleticGoal}');
    sb.writeln('Overall Athletic Score: ${profile.overallScore.round()} / 100 (${ScoringEngine.getPerformanceRating(profile.overallScore)})');
    sb.writeln();

    sb.writeln('Attribute Scores (0-100):');
    profile.attributeScores.forEach((key, val) {
      sb.writeln(' - $key: ${val.round()} / 100');
    });
    sb.writeln();

    sb.writeln('Primary Strengths: ${strengths.join(', ')}');
    sb.writeln('Primary Focus Areas (Weaknesses): ${weaknesses.join(', ')}');
    sb.writeln();

    if (sportRecs.isNotEmpty) {
      sb.writeln('Top Sport Matches:');
      for (final rec in sportRecs.take(3)) {
        sb.writeln(' - ${rec.sportName}: ${rec.suitabilityPercentage}% match (${rec.category})');
      }
      sb.writeln();
    }

    if (history != null && history.isNotEmpty) {
      sb.writeln('Recent Assessment History (Latest to Oldest):');
      for (final item in history.take(5)) {
        sb.writeln(' - [${item.timestamp.toString().substring(0, 10)}] ${item.type}: ${item.rawMetric} ${item.metricUnit} (Score: ${item.normalizedScore.round()}/100)');
      }
      sb.writeln();
    }

    if (currentPlan != null) {
      sb.writeln('Active 7-Day Training Schedule Focus:');
      for (final workout in currentPlan.weeklySchedule) {
        sb.writeln(' - ${workout.dayName}: ${workout.focusTitle} (${workout.exercises.length} exercises)');
      }
      sb.writeln();
    }

    sb.writeln('Relevant Drills Available in AthleteIQ Library:');
    final relevantDrills = DrillsRepository.allDrills
        .where((d) => weaknesses.any((w) => w.toLowerCase() == d.categoryAttribute.toLowerCase()))
        .take(4)
        .toList();
    for (final drill in relevantDrills) {
      sb.writeln(' - ${drill.title} (${drill.categoryAttribute}, ${drill.difficulty}): ${drill.targetMetric}');
    }
    sb.writeln('------------------------------');

    return sb.toString();
  }

  /// Asynchronous Gemini API / Proxy Client Call
  static Future<ChatMessage> getCoachResponse({
    required String userPrompt,
    required AthleteProfile profile,
    List<AssessmentResult>? history,
    TrainingPlan? currentPlan,
    http.Client? httpClient,
  }) async {
    final client = httpClient ?? http.Client();

    // 1. Safety Filter Check
    if (isMedicalInquiry(userPrompt)) {
      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            '⚠️ **Medical Safety Disclaimer**\n\nAthleteIQ is an athletic performance enhancement application, not a medical provider. I cannot diagnose injuries or prescribe medical treatments.\n\nFor any physical pain, joint swelling, dizziness, or suspected injury, please stop training immediately and consult a certified physical therapist, sports physician, or healthcare provider.',
        timestamp: DateTime.now(),
        isMedicalSafetyWarning: true,
        suggestedActions: [
          'What should I improve in my agility?',
          'What should I train today?',
          'Explain my athletic score',
        ],
      );
    }

    final systemPrompt = buildSystemPrompt(
      profile: profile,
      history: history,
      currentPlan: currentPlan,
    );

    // 2. Try Secure Cloud Function Proxy Endpoint if configured
    if (GeminiConfig.proxyEndpoint.isNotEmpty) {
      try {
        final response = await client.post(
          Uri.parse(GeminiConfig.proxyEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'userPrompt': userPrompt,
            'systemPrompt': systemPrompt,
            'userId': profile.id,
          }),
        ).timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final String replyText = data['reply'] ?? data['text'] ?? '';
          if (replyText.isNotEmpty) {
            return ChatMessage(
              id: _uuid.v4(),
              sender: 'ai',
              text: replyText,
              timestamp: DateTime.now(),
              suggestedActions: _extractSuggestedActions(profile),
            );
          }
        }
      } catch (e) {
        debugPrint('[AICoachService] Cloud Function Proxy Error: $e');
      }
    }

    // 3. Try Direct Gemini API Key if configured (e.g. via --dart-define=GEMINI_API_KEY=xxx)
    if (GeminiConfig.directApiKey.isNotEmpty) {
      try {
        final model = GenerativeModel(
          model: GeminiConfig.modelName,
          apiKey: GeminiConfig.directApiKey,
          systemInstruction: Content.system(systemPrompt),
        );

        final response = await model.generateContent([
          Content.text(userPrompt),
        ]).timeout(const Duration(seconds: 15));

        if (response.text != null && response.text!.isNotEmpty) {
          return ChatMessage(
            id: _uuid.v4(),
            sender: 'ai',
            text: response.text!,
            timestamp: DateTime.now(),
            suggestedActions: _extractSuggestedActions(profile),
          );
        }
      } catch (e) {
        debugPrint('[AICoachService] Direct Gemini API Error: $e');
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              '⚠️ **Gemini API Error**\n\nCould not fetch response from Gemini API: ${e.toString()}.\n\nPlease check your network connection or verify API key configuration.',
          timestamp: DateTime.now(),
          suggestedActions: [
            'Try again',
            'Explain my athletic score',
          ],
        );
      }
    }

    // 4. Fallback when unconfigured (Graceful Setup Mode Notice + Deterministic Rule Engine)
    final ruleResponse = generateRuleBasedResponse(
      userPrompt: userPrompt,
      profile: profile,
      currentPlan: currentPlan,
    );

    final String unconfiguredBanner =
        'ℹ️ **AI Coach Status: Setup Mode**\n'
        '_(Gemini API Proxy / Key is unconfigured. Showing local contextual athletic analysis)_ \n\n';

    return ChatMessage(
      id: _uuid.v4(),
      sender: 'ai',
      text: unconfiguredBanner + ruleResponse.text,
      timestamp: DateTime.now(),
      suggestedActions: ruleResponse.suggestedActions,
    );
  }

  /// Extracted Rule-Based Generator for local fallback & offline mode
  static ChatMessage generateRuleBasedResponse({
    required String userPrompt,
    required AthleteProfile profile,
    TrainingPlan? currentPlan,
  }) {
    if (isMedicalInquiry(userPrompt)) {
      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            '⚠️ **Medical Safety Disclaimer**\n\nAthleteIQ is an athletic performance enhancement application, not a medical provider. I cannot diagnose injuries or prescribe medical treatments.\n\nFor any physical pain, joint swelling, dizziness, or suspected injury, please stop training immediately and consult a certified physical therapist, sports physician, or healthcare provider.',
        timestamp: DateTime.now(),
        isMedicalSafetyWarning: true,
        suggestedActions: [
          'What should I improve in my agility?',
          'What should I train today?',
          'Explain my athletic score',
        ],
      );
    }

    final hasAssessment = profile.hasCompletedAssessment;
    final scores = profile.attributeScores;
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(scores);
    final strengths = eval['strengths'] ?? [];
    final weaknesses = eval['weaknesses'] ?? [];
    final recommendations = RecommendationEngine.getSportRecommendations(scores);
    final topSport = recommendations.isNotEmpty ? recommendations.first.sportName : profile.preferredSport;
    final lower = userPrompt.toLowerCase();

    if (lower.contains('analyze') || lower.contains('performance') || lower.contains('explain') || lower.contains('score')) {
      if (!hasAssessment) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              'Welcome ${profile.name}! You haven\'t completed your first athletic assessment yet. Complete the Speed, Agility, Reaction, Endurance, and Balance tests to generate your baseline performance profile.',
          timestamp: DateTime.now(),
          suggestedActions: ['Start Assessment', 'Which sport suits me?'],
        );
      }

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            '🏆 **Athletic Performance Analysis for ${profile.name}**\n\n'
            '• **Overall Athletic Score**: ${profile.overallScore.round()} / 100 (${ScoringEngine.getPerformanceRating(profile.overallScore)})\n\n'
            '**Attribute Breakdown**:\n'
            '⚡ Speed: ${scores['Speed']?.round()} / 100\n'
            '🔄 Agility: ${scores['Agility']?.round()} / 100\n'
            '⏱️ Reaction: ${scores['Reaction']?.round()} / 100\n'
            '❤️ Endurance: ${scores['Endurance']?.round()} / 100\n'
            '⚖️ Balance: ${scores['Balance']?.round()} / 100\n\n'
            '**Key Insights**:\n'
            '• **Primary Strength**: ${strengths.join(' & ')} — Excellent neuromuscular coordination.\n'
            '• **Primary Focus Area**: ${weaknesses.join(' & ')} — Target this attribute to unlock higher performance.',
        timestamp: DateTime.now(),
        suggestedActions: [
          'How can I improve my ${weaknesses.isNotEmpty ? weaknesses.first : "agility"}?',
          'What should I train today?',
          'Which sport suits me?',
        ],
      );
    }

    if (lower.contains('improve') || lower.contains('weakest') || lower.contains('focus')) {
      final primaryWeakness = weaknesses.isNotEmpty ? weaknesses.first : 'Agility';
      final weaknessScore = scores[primaryWeakness]?.round() ?? 65;

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            '🎯 **Customized Coaching Recommendation for ${profile.name}**\n\n'
            'Based on your recent assessment data, your lowest attribute is **$primaryWeakness** ($weaknessScore / 100).\n\n'
            '**Why focus on $primaryWeakness?**\n'
            'Improving $primaryWeakness will directly boost your kinetic efficiency and increase your match suitability for **$topSport**.\n\n'
            '**Recommended Action Plan**:\n'
            '1. Incorporate 5-10-5 shuttle ladder drills 3x weekly from the Drills Library.\n'
            '2. Perform plyometric deceleration bounds to build joint stability.\n'
            '3. Follow today\'s prescribed workout in the Training tab.',
        timestamp: DateTime.now(),
        suggestedActions: [
          'What should I train today?',
          'Analyze my latest performance',
        ],
      );
    }

    if (lower.contains('sport') || lower.contains('suits me') || lower.contains('recommend')) {
      if (!hasAssessment) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              'To recommend the most suitable sports, I need your actual assessment metrics. Please complete the assessment tests first!',
          timestamp: DateTime.now(),
          suggestedActions: ['Start Assessment'],
        );
      }

      final top3 = recommendations.take(3).toList();
      final sb = StringBuffer();
      sb.writeln('🏅 **Sport Suitability Analysis**\n');
      for (int i = 0; i < top3.length; i++) {
        final rec = top3[i];
        sb.writeln('${i + 1}. **${rec.sportName}** — Match: **${rec.suitabilityPercentage}%**');
        sb.writeln('   _${rec.whyExplanation}_\n');
      }

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text: sb.toString(),
        timestamp: DateTime.now(),
        suggestedActions: [
          'How can I improve for ${top3.first.sportName}?',
          'What should I train today?',
        ],
      );
    }

    return ChatMessage(
      id: _uuid.v4(),
      sender: 'ai',
      text:
          'Hello ${profile.name}! I am your AthleteIQ Sports Performance Coach. I analyze your physical metrics (${scores.entries.map((e) => "${e.key}: ${e.value.round()}").join(', ')}) to give you athletic insights.\n\nHow can I help you reach your goals in **${profile.preferredSport}** today?',
      timestamp: DateTime.now(),
      suggestedActions: [
        'Analyze my latest performance',
        'What should I improve?',
        'What should I train today?',
        'Which sport suits me?',
      ],
    );
  }

  static List<String> _extractSuggestedActions(AthleteProfile profile) {
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(profile.attributeScores);
    final weaknesses = eval['weaknesses'] ?? [];
    return [
      'How to improve ${weaknesses.isNotEmpty ? weaknesses.first : "Agility"}?',
      'What should I train today?',
      'Which sport suits me?',
      'Explain my athletic score',
    ];
  }
}
