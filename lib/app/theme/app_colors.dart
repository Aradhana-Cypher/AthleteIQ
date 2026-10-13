import 'package:flutter/material.dart';

class AppColors {
  // Brand Background & Surface
  static const Color background = Color(0xFF0F172A); // Deep Slate
  static const Color surface = Color(0xFF1E293B);    // Slate Dark Card
  static const Color surfaceLight = Color(0xFF334155); // Slate Card Light
  static const Color cardBorder = Color(0xFF475569);

  // Vibrant Sports-Tech Accents
  static const Color primary = Color(0xFF06B6D4);    // Neon Cyan
  static const Color secondary = Color(0xFF10B981);  // Electric Emerald
  static const Color accentGold = Color(0xFFF59E0B); // Gold / High Performance
  static const Color danger = Color(0xFFEF4444);     // Crimson Red / Warning
  static const Color indigo = Color(0xFF6366F1);     // Deep Purple Accent
  static const Color cyanGlow = Color(0x3306B6D4);

  // Text Colors
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF06B6D4), Color(0xFF3B82F6)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient accentGradient = LinearGradient(
    colors: [Color(0xFF10B981), Color(0xFF06B6D4)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient warningGradient = LinearGradient(
    colors: [Color(0xFFF59E0B), Color(0xFFEF4444)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
