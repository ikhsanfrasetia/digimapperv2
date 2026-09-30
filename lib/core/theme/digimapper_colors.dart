import 'package:flutter/material.dart';

/// Centralized design tokens and semantic color palette for DigiMapper.
class DigiMapperColors {
  // Brand Core Colors (Approved PM Palette)
  static const Color darkGreen = Color(0xFF0F5132);  // Primary Dark Green
  static const Color vividGreen = Color(0xFF16A34A); // Primary Vivid Green
  static const Color green = vividGreen;             // Shorthand for Vivid Green
  static const Color lime = Color(0xFF84CC16);       // Accent Lime
  static const Color teal = Color(0xFF10B981);       // Supporting Tech Accent
  static const Color soil = Color(0xFF8B5E3C);       // Earth / Field Tone

  // Canvas & Surfaces (Dark-First Professional Mobile GIS)
  static const Color bgDark = Color(0xFF0B131E);      // Deep Canvas Obsidian
  static const Color surfaceDark = Color(0xFF152232); // Sheet / Modal / Bar Surface
  static const Color cardDark = Color(0xFF1B2A3D);    // Card / Container Surface
  static const Color borderDark = Color(0xFF263A52);  // Subtle borders

  // Light Mode / Canvas Colors
  static const Color bgLight = Color(0xFFF8FAF5);     // Off-white Clean Canvas
  static const Color surfaceLight = Colors.white;

  // Text Hierarchy
  static const Color textPrimary = Color(0xFFF8FAF5);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  // Functional Semantic Status Colors (Protected for Safety)
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);

  // GIS / Map Spatial Layers
  static const Color liveGpsTrack = Color(0xFF1E88E5);
  static const Color defaultPolygonStroke = Color(0xFF16A34A);
  static const Color defaultPolygonFill = Color(0x3316A34A);
  static const Color defaultLine = Color(0xFF10B981);
}
