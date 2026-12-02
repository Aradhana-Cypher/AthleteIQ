import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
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
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(
      profile.attributeScores,
    );
    final strengths = eval['strengths'] ?? [];
    final weaknesses = eval['weaknesses'] ?? [];
    final sportRecs = RecommendationEngine.getSportRecommendations(
      profile.attributeScores,
    );

    final sb = StringBuffer();
    sb.writeln(
      'You are the AthleteIQ AI Sports Performance Coach — an expert elite athletic trainer, sports scientist, and performance analyst.',
    );
    sb.writeln(
      'System Directive: Provide concise, highly actionable, encouraging, and scientifically sound sports performance coaching.',
    );
    sb.writeln(
      'Tone: Energetic, professional, concise, structured with Markdown (bolding, bullet points, numbered steps).',
    );
    sb.writeln(
      'Safety Constraint: Do NOT give medical diagnoses or injury treatment instructions. For pain or injuries, advise consulting a healthcare professional.',
    );
    sb.writeln(
      'Factual Constraint: Do NOT invent fake assessment scores or claim drills have been completed unless explicitly listed in context.',
    );
    sb.writeln();

    sb.writeln('--- ATHLETE CONTEXT DATA ---');
    sb.writeln('Name: ${profile.name}');
    sb.writeln('Age: ${profile.age} | Gender: ${profile.gender}');
    sb.writeln('Height: ${profile.height} cm | Weight: ${profile.weight} kg');
    sb.writeln('Preferred Sport: ${profile.preferredSport}');
    sb.writeln('Fitness Level: ${profile.fitnessLevel}');
    sb.writeln('Athletic Goal: ${profile.athleticGoal}');
    sb.writeln(
      'Overall Athletic Score: ${profile.overallScore.round()} / 100 (${ScoringEngine.getPerformanceRating(profile.overallScore)})',
    );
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
        sb.writeln(
          ' - ${rec.sportName}: ${rec.suitabilityPercentage}% match (${rec.category})',
        );
      }
      sb.writeln();
    }

    if (history != null && history.isNotEmpty) {
      final eligibleHistory = history
          .where((item) => item.isEligibleForOfficialAnalytics)
          .take(5)
          .toList();
      if (eligibleHistory.isNotEmpty) {
        sb.writeln('Recent Assessment History (Latest to Oldest):');
        for (final item in eligibleHistory) {
          sb.writeln(
            ' - [${item.timestamp.toString().substring(0, 10)}] ${item.type}: ${item.rawMetric} ${item.metricUnit} (Score: ${item.normalizedScore.round()}/100)',
          );
        }
        sb.writeln();
      }

      final incompleteAttempts = history
          .where((item) => item.isIncomplete)
          .take(2)
          .toList();
      if (incompleteAttempts.isNotEmpty) {
        sb.writeln('Recent Incomplete Practice Attempts (Unranked):');
        for (final item in incompleteAttempts) {
          sb.writeln(
            ' - [${item.timestamp.toString().substring(0, 10)}] ${item.type}: Incomplete (${item.timeoutCount ?? 0} timeouts, not counted in baseline)',
          );
        }
        sb.writeln();
      }
    }

    if (currentPlan != null) {
      sb.writeln('Active 7-Day Training Schedule Focus:');
      for (final workout in currentPlan.weeklySchedule) {
        sb.writeln(
          ' - ${workout.dayName}: ${workout.focusTitle} (${workout.exercises.length} exercises)',
        );
      }
      sb.writeln();
    }

    sb.writeln('Relevant Drills Available in AthleteIQ Library:');
    final relevantDrills = DrillsRepository.allDrills
        .where(
          (d) => weaknesses.any(
            (w) => w.toLowerCase() == d.categoryAttribute.toLowerCase(),
          ),
        )
        .take(4)
        .toList();
    for (final drill in relevantDrills) {
      sb.writeln(
        ' - ${drill.title} (${drill.categoryAttribute}, ${drill.difficulty}): ${drill.targetMetric}',
      );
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
    String? firebaseIdToken,
    bool useLocalOnly = false,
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

    // Demo Mode is always local and never calls a Cloud Function or Gemini.
    if (useLocalOnly) {
      GeminiConfig.setConnectionStatus(AICoachConnectionStatus.localDemo);
      final ruleResponse = generateRuleBasedResponse(
        userPrompt: userPrompt,
        profile: profile,
        history: history,
        currentPlan: currentPlan,
      );
      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            'AI Coach Status: Demo Mode\n'
            '_(Showing local contextual athletic analysis)_ \n\n'
            '${ruleResponse.text}',
        timestamp: DateTime.now(),
        suggestedActions: ruleResponse.suggestedActions,
      );
    }

    // 2. Try Secure Cloud Function Proxy Endpoint if configured
    if (GeminiConfig.proxyEndpoint.isNotEmpty) {
      if (firebaseIdToken == null || firebaseIdToken.trim().isEmpty) {
        GeminiConfig.setConnectionStatus(
          AICoachConnectionStatus.authenticationRequired,
        );
        final ruleResponse = generateRuleBasedResponse(
          userPrompt: userPrompt,
          profile: profile,
          history: history,
          currentPlan: currentPlan,
        );
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              'AI Coach Status: Sign-in Required\n'
              '_(Live AI is unavailable until you sign in again. Showing local contextual athletic analysis.)_ \n\n'
              '${ruleResponse.text}',
          timestamp: DateTime.now(),
          suggestedActions: ruleResponse.suggestedActions,
        );
      }

      GeminiConfig.setConnectionStatus(AICoachConnectionStatus.connecting);
      try {
        final response = await client
            .post(
              Uri.parse(GeminiConfig.proxyEndpoint),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${firebaseIdToken.trim()}',
              },
              // The Function's required prompt field remains unchanged, but
              // user IDs and system instructions never come from the client.
              body: jsonEncode({'userPrompt': userPrompt}),
            )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final String replyText = data['reply'] ?? data['text'] ?? '';
          if (replyText.isNotEmpty) {
            GeminiConfig.setConnectionStatus(AICoachConnectionStatus.liveProxy);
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
        debugPrint(
          '[AICoachService] Cloud Function Proxy Error: ${e.runtimeType}',
        );
      }

      GeminiConfig.setConnectionStatus(AICoachConnectionStatus.localFallback);
      final ruleResponse = generateRuleBasedResponse(
        userPrompt: userPrompt,
        profile: profile,
        history: history,
        currentPlan: currentPlan,
      );
      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            'AI Coach Status: Live AI Unavailable\n'
            '_(Showing local contextual athletic analysis. Please try again later.)_ \n\n'
            '${ruleResponse.text}',
        timestamp: DateTime.now(),
        suggestedActions: ruleResponse.suggestedActions,
      );
    }

    // 3. Fallback when the secure proxy is unconfigured. Gemini API keys are
    // never accepted by the Flutter client.
    GeminiConfig.setConnectionStatus(AICoachConnectionStatus.setupRequired);
    final ruleResponse = generateRuleBasedResponse(
      userPrompt: userPrompt,
      profile: profile,
      history: history,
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
    List<AssessmentResult>? history,
    TrainingPlan? currentPlan,
  }) {
    if (isMedicalInquiry(userPrompt)) {
      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text:
            '⚠️ **Medical Safety Disclaimer**\n\n'
            'AthleteIQ is an athletic performance enhancement application, not a medical provider. '
            'I cannot diagnose injuries or prescribe medical treatments.\n\n'
            'For any physical pain, joint swelling, dizziness, or suspected injury, '
            'please stop training immediately and consult a certified physical therapist, sports physician, or healthcare provider.',
        timestamp: DateTime.now(),
        isMedicalSafetyWarning: true,
        suggestedActions: [
          'What should I improve in my agility?',
          'What should I train today?',
          'Explain my athletic score',
        ],
      );
    }

    const standardAttributes = [
      'Speed',
      'Agility',
      'Reaction',
      'Endurance',
      'Balance',
    ];

    // Map of verified latest assessment record per attribute type
    final Map<String, AssessmentResult> verifiedHistoryMap = {};
    if (history != null && history.isNotEmpty) {
      final sorted = List<AssessmentResult>.from(history)
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      for (final item in sorted) {
        if (!verifiedHistoryMap.containsKey(item.type) &&
            item.isEligibleForOfficialAnalytics) {
          verifiedHistoryMap[item.type] = item;
        }
      }
    }

    // Determine verified scores:
    // If history is provided, strictly use verifiedHistoryMap.
    // If history is null, fall back to profile.attributeScores only if profile.overallScore > 0.
    final Map<String, double> verifiedScores = {};
    if (history != null) {
      for (final entry in verifiedHistoryMap.entries) {
        verifiedScores[entry.key] = entry.value.normalizedScore;
      }
    } else if (profile.overallScore > 0) {
      for (final entry in profile.attributeScores.entries) {
        if (entry.value > 0) {
          verifiedScores[entry.key] = entry.value;
        }
      }
    }

    final assessedKeys = standardAttributes
        .where((attr) => verifiedScores.containsKey(attr))
        .toList();
    final pendingKeys = standardAttributes
        .where((attr) => !verifiedScores.containsKey(attr))
        .toList();
    final lower = userPrompt.toLowerCase();

    // 1. Performance Analysis / Score / Breakdown Query
    if (lower.contains('analyze') ||
        lower.contains('performance') ||
        lower.contains('explain') ||
        lower.contains('score') ||
        lower.contains('breakdown') ||
        lower.contains('metrics') ||
        lower.contains('stats')) {
      if (assessedKeys.isEmpty) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              'Welcome ${profile.name}! You haven\'t completed any verified athletic assessments yet.\n\n'
              'AthleteIQ requires completed physical test data to generate an evidence-based baseline. '
              'Please complete the assessments in the Assessment tab:\n'
              '• ⚡ **Speed**: 30-meter Sprint\n'
              '• 🔄 **Agility**: 5-10-5 Pro Agility Shuttle\n'
              '• ⏱️ **Reaction**: Visual Stimulus Latency\n'
              '• ❤️ **Endurance**: Forearm Plank Hold or 12-Min Cooper Run\n'
              '• ⚖️ **Balance**: Single-Leg Stance Balance Test\n\n'
              'Once you log your first test, your verified metrics and coaching insights will appear here.',
          timestamp: DateTime.now(),
          suggestedActions: ['Start Assessment', 'What should I train today?'],
        );
      }

      final sb = StringBuffer();
      sb.writeln('🏆 **Athletic Performance Analysis for ${profile.name}**');
      sb.writeln('_${assessedKeys.length} of 5 physical attributes verified_\n');

      sb.writeln('📊 **Recorded Measurements (Verified Baseline)**:');
      for (final key in assessedKeys) {
        final score = verifiedScores[key]!;
        final rating = ScoringEngine.getPerformanceRating(score);
        final item = verifiedHistoryMap[key];
        final emoji = _getAttributeEmoji(key);
        if (item != null) {
          sb.writeln(
              '• $emoji **$key**: ${score.round()} / 100 ($rating) — ${item.rawMetric} ${item.metricUnit}');
        } else {
          sb.writeln('• $emoji **$key**: ${score.round()} / 100 ($rating)');
        }
      }
      sb.writeln();

      if (pendingKeys.isNotEmpty) {
        sb.writeln('⏳ **Pending Assessments**:');
        for (final key in pendingKeys) {
          final emoji = _getAttributeEmoji(key);
          sb.writeln('• $emoji **$key**: Not yet assessed');
        }
        sb.writeln(
            '_Complete pending tests to unlock your full athletic profile._\n');
      }

      // Strengths & Focus Areas based ONLY on verified scores
      final strengths =
          assessedKeys.where((k) => verifiedScores[k]! >= 70).toList();
      final focusArea = assessedKeys.reduce(
          (a, b) => verifiedScores[a]! < verifiedScores[b]! ? a : b);

      sb.writeln('🤖 **AI Coach Suggestions (Actionable Insights)**:');
      if (strengths.isNotEmpty) {
        sb.writeln(
            '• **Demonstrated Strengths**: ${strengths.join(' & ')} — strong neuromuscular output.');
      }
      if (verifiedScores[focusArea]! < 70) {
        sb.writeln(
            '• **Priority Focus Area**: **$focusArea** (${verifiedScores[focusArea]!.round()}/100) — targeting this attribute will yield the greatest kinetic improvement.');
      } else {
        sb.writeln(
            '• **Baseline Status**: Strong performance across all verified attributes! Maintain current power output while completing remaining tests.');
      }

      if (currentPlan != null) {
        sb.writeln(
            '• **Active Training Plan**: Align workouts with your active 7-Day Plan (Focus: ${currentPlan.primaryFocusAreas.join(' & ')}) in the Training tab.');
      } else {
        sb.writeln(
            '• **Next Step**: Generate a 7-day adaptive plan in the Training tab to structure your workouts.');
      }

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text: sb.toString().trim(),
        timestamp: DateTime.now(),
        suggestedActions: [
          'What should I improve?',
          'What should I train today?',
          'Which sport suits me?',
        ],
      );
    }

    // 2. Focus / Weakness / Improvement Query
    if (lower.contains('improve') ||
        lower.contains('weakest') ||
        lower.contains('focus') ||
        lower.contains('weakness') ||
        lower.contains('boost') ||
        lower.contains('get better')) {
      if (assessedKeys.isEmpty) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              '🎯 **Assessment Required for Focus Areas**\n\n'
              'I cannot identify your athletic focus areas or weaknesses because you haven\'t completed any physical assessments yet. AthleteIQ does not fabricate weaknesses or guess baseline data.\n\n'
              'Please complete at least one assessment (such as the 30m Sprint or 5-10-5 Shuttle) in the Assessment tab so we can analyze your verified metrics.',
          timestamp: DateTime.now(),
          suggestedActions: ['Start Assessment', 'What should I train today?'],
        );
      }

      final focusAttr = assessedKeys.reduce(
          (a, b) => verifiedScores[a]! < verifiedScores[b]! ? a : b);
      final focusScore = verifiedScores[focusAttr]!.round();
      final focusRating =
          ScoringEngine.getPerformanceRating(verifiedScores[focusAttr]!);

      final sb = StringBuffer();
      sb.writeln('🎯 **Personalized Focus Analysis for ${profile.name}**\n');

      sb.writeln('📊 **Recorded Measurements (Verified)**:');
      sb.writeln(
          '• Primary focus area among assessed attributes: **$focusAttr** ($focusScore / 100 — $focusRating)');
      final item = verifiedHistoryMap[focusAttr];
      if (item != null) {
        sb.writeln('• Latest verified result: ${item.rawMetric} ${item.metricUnit}');
      }
      if (pendingKeys.isNotEmpty) {
        sb.writeln(
            '• **Unassessed Attributes**: ${pendingKeys.join(', ')} (not factored into weaknesses until tested)');
      }
      sb.writeln();

      sb.writeln('🤖 **AI Coach Suggestions (Targeted Improvement)**:');
      final drills = DrillsRepository.allDrills
          .where((d) =>
              d.categoryAttribute.toLowerCase() == focusAttr.toLowerCase())
          .take(3)
          .toList();

      if (drills.isNotEmpty) {
        sb.writeln('**Recommended Drills from AthleteIQ Library**:');
        for (int i = 0; i < drills.length; i++) {
          final drill = drills[i];
          sb.writeln(
              '${i + 1}. **${drill.title}** (${drill.difficulty}): ${drill.targetMetric}');
        }
      } else {
        sb.writeln('1. Incorporate sport-specific progressive overload 3x weekly.');
        sb.writeln('2. Focus on movement quality and joint stability before intensity.');
      }

      if (currentPlan != null) {
        sb.writeln(
            '\n• **Training Plan Context**: Review your active 7-Day Plan (Focus: ${currentPlan.primaryFocusAreas.join(' & ')}) to ensure $focusAttr development is scheduled.');
      } else {
        sb.writeln(
            '\n• **Training Plan Context**: Generate an adaptive 7-day plan in the Training tab to structure your $focusAttr progression.');
      }

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text: sb.toString().trim(),
        timestamp: DateTime.now(),
        suggestedActions: [
          'What should I train today?',
          'Analyze my latest performance',
          'Which sport suits me?',
        ],
      );
    }

    // 3. Sport Suitability Query
    if (lower.contains('sport') ||
        lower.contains('suits me') ||
        lower.contains('recommend') ||
        lower.contains('match')) {
      if (assessedKeys.length < 3) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              '🏅 **Sport Suitability Analysis — Insufficient Data**\n\n'
              'Sport suitability analysis requires at least **3 distinct completed physical attributes** to evaluate kinetic and metabolic transfer responsibly.\n\n'
              '• **Assessed Attributes (${assessedKeys.length}/5)**: ${assessedKeys.isEmpty ? "None" : assessedKeys.join(", ")}\n'
              '• **Missing Tests (${pendingKeys.length}/5)**: ${pendingKeys.join(", ")}\n\n'
              'Please complete at least ${3 - assessedKeys.length} more test(s) in the Assessment tab to unlock provisional sport matches.',
          timestamp: DateTime.now(),
          suggestedActions: ['Start Assessment', 'What should I train today?'],
        );
      }

      final recs =
          RecommendationEngine.getSportRecommendations(verifiedScores);
      final top3 = recs.take(3).toList();

      final sb = StringBuffer();
      sb.writeln('🏅 **Provisional Sport Suitability for ${profile.name}**');
      sb.writeln(
          '_Based on ${assessedKeys.length} of 5 verified physical attributes: ${assessedKeys.join(', ')}_\n');

      sb.writeln(
          '⚠️ **Important Disclosure**: These sport recommendations are provisional athletic suitability matches based solely on your ${assessedKeys.length} completed physical tests. They are not scientifically validated predictions of sporting success or future competitive outcomes.\n');

      sb.writeln('📊 **Top Provisional Sport Matches**:');
      for (int i = 0; i < top3.length; i++) {
        final rec = top3[i];
        sb.writeln(
            '${i + 1}. **${rec.sportName}** — Match: **${rec.suitabilityPercentage}%** (${rec.category})');
        sb.writeln('   _${rec.whyExplanation}_\n');
      }

      if (pendingKeys.isNotEmpty) {
        sb.writeln(
            '• **Pending Tests**: ${pendingKeys.join(', ')} were not assessed and are not factored into these provisional scores.');
      }

      sb.writeln('\n🤖 **AI Coach Suggestions**:');
      sb.writeln(
          '• To refine your athletic profile, complete your pending assessments in the Assessment tab.');
      sb.writeln(
          '• Leverage your primary strengths to build fundamental motor patterns suited for ${top3.first.sportName}.');

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text: sb.toString().trim(),
        timestamp: DateTime.now(),
        suggestedActions: [
          'What should I train today?',
          'How can I improve for ${top3.first.sportName}?',
          'Analyze my latest performance',
        ],
      );
    }

    // 4. Training / Workout / Schedule Query
    if (lower.contains('train') ||
        lower.contains('workout') ||
        lower.contains('schedule') ||
        lower.contains('today') ||
        lower.contains('exercise')) {
      if (currentPlan == null) {
        return ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              '🏋️ **Training Guidance for ${profile.name}**\n\n'
              'You currently do not have an active 7-day training plan generated.\n\n'
              '🤖 **AI Coach Suggestions**:\n'
              '1. Go to the **Training tab** and tap **Generate Training Plan** to create an adaptive 7-day schedule tailored to your goal (**${profile.athleticGoal}**) and sport (**${profile.preferredSport}**).\n'
              '2. Before each session, perform a 5–10 minute dynamic mobility warmup.\n'
              '3. After generating your plan, ask me again for today\'s specific prescribed workout!',
          timestamp: DateTime.now(),
          suggestedActions: [
            'Analyze my latest performance',
            'Which sport suits me?',
          ],
        );
      }

      final todayName = DateFormat('EEEE').format(DateTime.now());
      final todaysWorkout = currentPlan.weeklySchedule
          .where((w) => w.dayName.toLowerCase() == todayName.toLowerCase())
          .firstOrNull;

      final sb = StringBuffer();
      sb.writeln('🏋️ **Training Plan Schedule for ${profile.name}**');
      sb.writeln(
          '_Active 7-Day Training Plan (Focus: ${currentPlan.primaryFocusAreas.join(' & ')})_\n');

      if (todaysWorkout != null) {
        sb.writeln('📅 **Scheduled for Today ($todayName)**:');
        sb.writeln('• **Session Focus**: **${todaysWorkout.focusTitle}**');
        final targetAttributes = todaysWorkout.exercises
            .map((e) => e.categoryAttribute)
            .toSet()
            .join(', ');
        if (targetAttributes.isNotEmpty) {
          sb.writeln('• **Target Attributes**: $targetAttributes');
        }
        sb.writeln('• **Exercises (${todaysWorkout.exercises.length})**:');
        for (final ex in todaysWorkout.exercises) {
          sb.writeln(
              '  - **${ex.name}**: ${ex.sets} sets × ${ex.repsOrDuration} (Rest: ${ex.restSeconds}s)');
        }
      } else {
        sb.writeln(
            '📅 **Today ($todayName)** is designated for **Active Recovery & Mobility** in your weekly schedule.');
        sb.writeln(
            '• Focus on light stretching, foam rolling, hydration, and adequate sleep.');
      }

      sb.writeln('\n🤖 **AI Coach Suggestions**:');
      sb.writeln('• Maintain strict movement form over volume or speed.');
      sb.writeln(
          '• If fatigue sets in, reduce resistance and prioritize kinetic alignment.');

      return ChatMessage(
        id: _uuid.v4(),
        sender: 'ai',
        text: sb.toString().trim(),
        timestamp: DateTime.now(),
        suggestedActions: [
          'What should I improve?',
          'Analyze my latest performance',
        ],
      );
    }

    // 5. Default / Greeting
    final sb = StringBuffer();
    sb.writeln(
        'Hello ${profile.name}! ⚡ I am your AthleteIQ AI Sports Performance Coach.\n');
    if (assessedKeys.isEmpty) {
      sb.writeln(
          'You have not completed any physical assessments yet. Complete tests in the Assessment tab to unlock personalized athletic insights.\n');
    } else {
      sb.writeln(
          '📊 **Profile Status**: ${assessedKeys.length} of 5 physical assessments verified (${assessedKeys.join(', ')}).\n');
    }
    if (currentPlan != null) {
      sb.writeln(
          '🏋️ **Training Plan**: 7-Day Plan (Focus: ${currentPlan.primaryFocusAreas.join(' & ')}) is active.\n');
    }
    sb.writeln(
        'How can I help you reach your goals in **${profile.preferredSport}** today?');

    return ChatMessage(
      id: _uuid.v4(),
      sender: 'ai',
      text: sb.toString().trim(),
      timestamp: DateTime.now(),
      suggestedActions: [
        'Analyze my latest performance',
        'What should I improve?',
        'What should I train today?',
        'Which sport suits me?',
      ],
    );
  }

  static String _getAttributeEmoji(String key) {
    switch (key.toLowerCase()) {
      case 'speed':
        return '⚡';
      case 'agility':
        return '🔄';
      case 'reaction':
        return '⏱️';
      case 'endurance':
        return '❤️';
      case 'balance':
        return '⚖️';
      default:
        return '🏅';
    }
  }

  static List<String> _extractSuggestedActions(AthleteProfile profile) {
    final eval = ScoringEngine.evaluateStrengthsAndWeaknesses(
      profile.attributeScores,
    );
    final weaknesses = eval['weaknesses'] ?? [];
    return [
      'How to improve ${weaknesses.isNotEmpty ? weaknesses.first : "Agility"}?',
      'What should I train today?',
      'Which sport suits me?',
      'Explain my athletic score',
    ];
  }
}
