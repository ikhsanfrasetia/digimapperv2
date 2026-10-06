import 'package:flutter/material.dart';

enum MarkerCategory {
  boundary(label: 'Boundary', icon: Icons.crop_square, color: Color(0xFF8B5CF6)),
  road(label: 'Road', icon: Icons.alt_route, color: Color(0xFFF59E0B)),
  bridge(label: 'Bridge', icon: Icons.straighten, color: Color(0xFF64748B)),
  drainage(label: 'Drainage', icon: Icons.water, color: Color(0xFF06B6D4)),
  tree(label: 'Tree', icon: Icons.park, color: Color(0xFF059669)),
  pest(label: 'Pest', icon: Icons.pest_control, color: Color(0xFFEF4444)),
  disease(label: 'Disease', icon: Icons.coronavirus, color: Color(0xFFF97316)),
  facility(label: 'Facility', icon: Icons.home_work, color: Color(0xFF6366F1)),
  sample(label: 'Sample', icon: Icons.science, color: Color(0xFF0D9488)),
  damage(label: 'Damage', icon: Icons.warning_amber, color: Color(0xFFEAB308)),
  maintenance(label: 'Maintenance', icon: Icons.build, color: Color(0xFF92400E)),
  other(label: 'Other', icon: Icons.location_on, color: Color(0xFF0284C7));

  final String label;
  final IconData icon;
  final Color color;

  const MarkerCategory({
    required this.label,
    required this.icon,
    required this.color,
  });

  static MarkerCategory fromString(String? val) {
    if (val == null) return MarkerCategory.other;
    return MarkerCategory.values.firstWhere(
      (c) =>
          c.name.toLowerCase() == val.toLowerCase() ||
          c.label.toLowerCase() == val.toLowerCase(),
      orElse: () => MarkerCategory.other,
    );
  }
}
