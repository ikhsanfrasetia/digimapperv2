import 'package:flutter/material.dart';
import '../../domain/models/gnss_status_data.dart';
import '../../domain/models/gnss_constellation.dart';

class SatelliteListWidget extends StatelessWidget {
  final GnssStatusData data;
  final GnssConstellation? selectedConstellation;
  final ValueChanged<GnssConstellation?> onSelectConstellation;

  const SatelliteListWidget({
    super.key,
    required this.data,
    required this.selectedConstellation,
    required this.onSelectConstellation,
  });

  @override
  Widget build(BuildContext context) {
    final filteredSats = selectedConstellation != null
        ? data.satellites.where((s) => s.constellation == selectedConstellation).toList()
        : data.satellites;

    // Sort: Used in Fix first, then by C/N0 descending
    filteredSats.sort((a, b) {
      if (a.usedInFix != b.usedInFix) {
        return a.usedInFix ? -1 : 1;
      }
      return b.cn0DbHz.compareTo(a.cn0DbHz);
    });

    return Column(
      children: [
        // Constellation Filter Chips
        Container(
          color: Colors.white,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('ALL'),
                  selected: selectedConstellation == null,
                  onSelected: (_) => onSelectConstellation(null),
                  backgroundColor: Colors.white,
                  selectedColor: const Color(0xFFDCFCE7),
                  labelStyle: TextStyle(
                    color: selectedConstellation == null ? const Color(0xFF10B981) : const Color(0xFF64748B),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  side: BorderSide(
                    color: selectedConstellation == null ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                const SizedBox(width: 8),
                ...GnssConstellation.values.where((c) => c != GnssConstellation.unknown).map((c) {
                  final count = data.satellites.where((s) => s.constellation == c).length;
                  final isSelected = selectedConstellation == c;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text('${c.displayName} ($count)'),
                      selected: isSelected,
                      onSelected: (_) => onSelectConstellation(isSelected ? null : c),
                      backgroundColor: Colors.white,
                      selectedColor: const Color(0xFFECFDF5),
                      labelStyle: TextStyle(
                        color: isSelected ? const Color(0xFF047857) : const Color(0xFF475569),
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 12,
                      ),
                      side: BorderSide(
                        color: isSelected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
                      ),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      avatar: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),

        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            border: Border(
              top: BorderSide(color: Color(0xFFE2E8F0)),
              bottom: BorderSide(color: Color(0xFFE2E8F0)),
            ),
          ),
          child: const Row(
            children: [
              SizedBox(width: 48, child: Text('SAT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
              Expanded(flex: 2, child: Text('SYSTEM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
              Expanded(child: Text('ELEV', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
              Expanded(child: Text('AZIM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
              Expanded(flex: 2, child: Text('C/N0 (dB-Hz)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
              SizedBox(width: 36, child: Text('FIX', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
            ],
          ),
        ),

        // Satellite List Rows
        Expanded(
          child: filteredSats.isEmpty
              ? const Center(
                  child: Text('No satellites reported', style: TextStyle(color: Color(0xFF64748B))),
                )
              : ListView.separated(
                  itemCount: filteredSats.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  itemBuilder: (context, index) {
                    final sat = filteredSats[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      color: sat.usedInFix
                          ? const Color(0xFFF0FDF4)
                          : Colors.white,
                      child: Row(
                        children: [
                          // SVID Badge
                          SizedBox(
                            width: 48,
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Text(
                                    sat.displayCode,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: sat.constellation.color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Constellation Name
                          Expanded(
                            flex: 2,
                            child: Text(
                              sat.constellation.displayName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: sat.usedInFix ? FontWeight.bold : FontWeight.normal,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                          ),

                          // Elevation
                          Expanded(
                            child: Text(
                              '${sat.elevation.toInt()}°',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                            ),
                          ),

                          // Azimuth
                          Expanded(
                            child: Text(
                              '${sat.azimuth.toInt()}°',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                            ),
                          ),

                          // C/N0 with mini progress bar
                          Expanded(
                            flex: 2,
                            child: Row(
                              children: [
                                Text(
                                  sat.cn0DbHz.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: (sat.cn0DbHz / 50.0).clamp(0.0, 1.0),
                                      backgroundColor: const Color(0xFFE2E8F0),
                                      color: const Color(0xFF10B981),
                                      minHeight: 4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Used in Fix Checkmark
                          SizedBox(
                            width: 36,
                            child: Center(
                              child: sat.usedInFix
                                  ? const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 18)
                                  : const Text('—', style: TextStyle(color: Color(0xFFCBD5E1))),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
