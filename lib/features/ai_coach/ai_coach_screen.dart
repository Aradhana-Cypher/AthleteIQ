import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme/app_colors.dart';
import '../../core/config/gemini_config.dart';
import '../../core/services/ai_coach_service.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/firestore_service.dart';
import '../../models/assessment_result.dart';
import '../../models/chat_message.dart';
import '../../models/training_plan.dart';

class AICoachScreen extends StatefulWidget {
  const AICoachScreen({super.key});

  @override
  State<AICoachScreen> createState() => _AICoachScreenState();
}

class _AICoachScreenState extends State<AICoachScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FirestoreService _firestoreService = FirestoreService();
  final _uuid = const Uuid();

  final List<ChatMessage> _demoMessages = [];
  bool _isTyping = false;
  String? _lastFailedPrompt;
  final List<AssessmentResult> _assessmentHistory = [];
  TrainingPlan? _currentPlan;

  final List<String> _suggestedPrompts = [
    'Analyze my latest performance',
    'What should I improve?',
    'What should I train today?',
    'Which sport suits me?',
    'Explain my athletic score',
  ];

  @override
  void initState() {
    super.initState();
    _loadAthleteContext();
    _initDemoMessagesIfNeeded();
  }

  void _loadAthleteContext() async {
    final authService = Provider.of<AuthService>(context, listen: false);
    final user = authService.firebaseUser;
    if (user != null && !authService.isDemoMode) {
      try {
        final plan = await _firestoreService.getLatestTrainingPlan(user.uid);
        if (mounted) {
          setState(() {
            _currentPlan = plan;
          });
        }
      } catch (e) {
        debugPrint('[AICoachScreen] Error loading context: $e');
      }
    }
  }

  void _initDemoMessagesIfNeeded() {
    final authService = Provider.of<AuthService>(context, listen: false);
    if (authService.isDemoMode && _demoMessages.isEmpty) {
      final profile = authService.currentProfile;
      _demoMessages.add(
        ChatMessage(
          id: _uuid.v4(),
          sender: 'ai',
          text:
              'Hello ${profile?.name ?? "Athlete"}! ⚡ I am your **AthleteIQ AI Sports Performance Coach**.\n\n'
              'I analyze your Speed, Agility, Reaction, Endurance, and Balance metrics to provide tailored performance recommendations.\n\n'
              'What would you like to focus on today?',
          timestamp: DateTime.now(),
          suggestedActions: _suggestedPrompts,
        ),
      );
    }
  }

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isTyping) return;

    final authService = Provider.of<AuthService>(context, listen: false);
    final profile = authService.currentProfile;
    if (profile == null) return;

    _textController.clear();
    _lastFailedPrompt = null;

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      sender: 'user',
      text: trimmed,
      timestamp: DateTime.now(),
    );

    final userId = profile.id;
    final isDemo = authService.isDemoMode;

    if (isDemo) {
      setState(() {
        _demoMessages.add(userMsg);
        _isTyping = true;
      });
    } else {
      await _firestoreService.saveChatMessage(userId, userMsg);
      setState(() {
        _isTyping = true;
      });
    }

    _scrollToBottom();

    try {
      final aiResponse = await AICoachService.getCoachResponse(
        userPrompt: trimmed,
        profile: profile,
        history: _assessmentHistory,
        currentPlan: _currentPlan,
      );

      if (mounted) {
        if (isDemo) {
          setState(() {
            _demoMessages.add(aiResponse);
            _isTyping = false;
          });
        } else {
          await _firestoreService.saveChatMessage(userId, aiResponse);
          setState(() {
            _isTyping = false;
          });
        }
        _scrollToBottom();
      }
    } catch (e) {
      debugPrint('[AICoachScreen] Send error: $e');
      if (mounted) {
        setState(() {
          _isTyping = false;
          _lastFailedPrompt = trimmed;
        });
      }
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context);
    final isDemo = authService.isDemoMode;
    final userId = authService.currentProfile?.id ?? '';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.smart_toy_rounded, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Text('AI Sports Coach'),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Status Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppColors.surface,
              child: Row(
                children: [
                  Icon(
                    GeminiConfig.isConfigured
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 16,
                    color: GeminiConfig.isConfigured
                        ? AppColors.secondary
                        : AppColors.accentGold,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      GeminiConfig.statusDescription,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: GeminiConfig.isConfigured
                            ? AppColors.textSecondary
                            : AppColors.accentGold,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const Divider(color: AppColors.surfaceLight, height: 1),

            // Suggested Prompt Chips Header
            SizedBox(
              height: 48,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                itemCount: _suggestedPrompts.length,
                itemBuilder: (context, index) {
                  final prompt = _suggestedPrompts[index];
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ActionChip(
                      backgroundColor: AppColors.surface,
                      side: const BorderSide(color: AppColors.surfaceLight),
                      label: Text(
                        prompt,
                        style: TextStyle(
                          fontSize: 12,
                          color: _isTyping ? AppColors.textMuted : AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _isTyping ? null : () => _sendMessage(prompt),
                    ),
                  );
                },
              ),
            ),

            const Divider(color: AppColors.surfaceLight, height: 1),

            // Messages View (Stream for Live Auth Users, Local State for Demo Mode)
            Expanded(
              child: isDemo
                  ? _buildMessagesList(_demoMessages)
                  : StreamBuilder<List<ChatMessage>>(
                      stream: _firestoreService.getChatMessages(userId),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Error loading chat history: ${snapshot.error}',
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          );
                        }
                        if (snapshot.connectionState == ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(child: CircularProgressIndicator());
                        }

                        final messages = snapshot.data ?? [];
                        if (messages.isEmpty && !_isTyping) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.forum_outlined, size: 48, color: AppColors.textMuted),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Start a conversation with AI Coach',
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Ask about your speed, agility, endurance, or personalized drill plans.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return _buildMessagesList(messages);
                      },
                    ),
            ),

            // Retry Bar for Failed API Requests
            if (_lastFailedPrompt != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: AppColors.danger.withValues(alpha: 0.15),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Last message failed to send.',
                        style: TextStyle(fontSize: 12, color: AppColors.danger),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        final failed = _lastFailedPrompt;
                        setState(() => _lastFailedPrompt = null);
                        if (failed != null) _sendMessage(failed);
                      },
                      child: const Text('RETRY', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.danger)),
                    ),
                  ],
                ),
              ),

            // Typing Indicator
            if (_isTyping)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),
                    SizedBox(width: 10),
                    Text(
                      'AI Coach is analyzing performance context...',
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),

            // Input Bar
            Container(
              padding: const EdgeInsets.all(12),
              color: AppColors.surface,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      enabled: !_isTyping,
                      style: const TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        hintText: _isTyping ? 'AI Coach is responding...' : 'Ask AI Coach anything...',
                        hintStyle: const TextStyle(color: AppColors.textMuted),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                      onSubmitted: _isTyping ? null : _sendMessage,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: _isTyping ? AppColors.surfaceLight : AppColors.primary,
                      foregroundColor: _isTyping ? AppColors.textMuted : Colors.black,
                    ),
                    icon: const Icon(Icons.send_rounded),
                    onPressed: _isTyping ? null : () => _sendMessage(_textController.text),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessagesList(List<ChatMessage> messages) {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final msg = messages[index];
        return _MessageBubble(
          message: msg,
          onActionTap: _isTyping ? (_) {} : _sendMessage,
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final Function(String) onActionTap;

  const _MessageBubble({
    required this.message,
    required this.onActionTap,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: message.isMedicalSafetyWarning
                  ? AppColors.danger
                  : AppColors.primary,
              child: Icon(
                message.isMedicalSafetyWarning
                    ? Icons.warning_amber_rounded
                    : Icons.smart_toy_rounded,
                size: 18,
                color: Colors.black,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isUser
                    ? AppColors.primary
                    : message.isMedicalSafetyWarning
                        ? AppColors.danger.withValues(alpha: 0.15)
                        : AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isUser
                      ? AppColors.primary
                      : message.isMedicalSafetyWarning
                          ? AppColors.danger
                          : AppColors.surfaceLight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.text,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: isUser ? Colors.black : AppColors.textPrimary,
                      fontWeight: isUser ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  if (message.suggestedActions != null &&
                      message.suggestedActions!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: message.suggestedActions!
                          .map(
                            (act) => InkWell(
                              onTap: () => onActionTap(act),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceLight,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.5)),
                                ),
                                child: Text(
                                  '💬 $act',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 10),
            const CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.surfaceLight,
              child: Icon(Icons.person_rounded, size: 18, color: AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}
