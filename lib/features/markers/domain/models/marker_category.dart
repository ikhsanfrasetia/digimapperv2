import 'package:flutter/material.dart';

enum MarkerCategory {
  boundary(label: 'Boundary', icon: Icons.crop_square, color: Colors.purpleAccent),
  road(label: 'Road', icon: Icons.alt_route, color: Colors.amberAccent),
  bridge(label: 'Bridge', icon: Icons.straighten, color: Colors.blueGrey),
  drainage(label: 'Drainage', icon: Icons.water, color: Colors.cyanAccent),
  tree(label: 'Tree', icon: Icons.park, color: Colors.greenAccent),
  pest(label: 'Pest', icon: Icons.pest_control, color: Colors.redAccent),
  disease(label: 'Disease', icon: Icons.coronavirus, color: Colors.deepOrangeAccent),
  facility(label: 'Facility', icon: Icons.home_work, color: Colors.indigoAccent),
  sample(label: 'Sample', icon: Icons.science, color: Colors.tealAccent),
  damage(label: 'Damage', icon: Icons.warning_amber, color: Colors.orangeAccent),
  maintenance(label: 'Maintenance', icon: Icons.build, color: Colors.brown),
  other(label: 'Other', icon: Icons.location_on, color: Colors.lightBlueAccent);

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
