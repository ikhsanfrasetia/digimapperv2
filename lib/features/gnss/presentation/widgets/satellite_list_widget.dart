import 'package:flutter/material.dart';
import '../../domain/models/gnss_status_data.dart';
import '../../domain/models/satellite_info.dart';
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              FilterChip(
                label: const Text('ALL'),
                selected: selectedConstellation == null,
                onSelected: (_) => onSelectConstellation(null),
                selectedColor: Colors.tealAccent.withValues(alpha: 0.3),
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
                    selectedColor: c.color.withValues(alpha: 0.3),
                    avatar: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),

        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.white.withValues(alpha: 0.05),
          child: const Row(
            children: [
              SizedBox(width: 48, child: Text('SAT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
              Expanded(flex: 2, child: Text('SYSTEM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
              Expanded(child: Text('ELEV', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
              Expanded(child: Text('AZIM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
              Expanded(flex: 2, child: Text('C/N0 (dB-Hz)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
              SizedBox(width: 36, child: Text('FIX', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey))),
            ],
          ),
        ),

        // Satellite List Rows
        Expanded(
          child: filteredSats.isEmpty
              ? const Center(
                  child: Text('No satellites reported', style: TextStyle(color: Colors.grey)),
                )
              : ListView.separated(
                  itemCount: filteredSats.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.white10),
                  itemBuilder: (context, index) {
                    final sat = filteredSats[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      color: sat.usedInFix
                          ? sat.constellation.color.withValues(alpha: 0.06)
                          : Colors.transparent,
                      child: Row(
                        children: [
                          // SVID Badge
                          SizedBox(
                            width: 48,
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: sat.constellation.color.withValues(alpha: sat.usedInFix ? 0.3 : 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: sat.constellation.color.withValues(alpha: 0.6)),
                                  ),
                                  child: Text(
                                    sat.displayCode,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: sat.usedInFix ? Colors.white : Colors.grey,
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
                                fontWeight: sat.usedInFix ? FontWeight.w600 : FontWeight.normal,
                                color: sat.usedInFix ? Colors.white : Colors.white60,
                              ),
                            ),
                          ),

                          // Elevation
                          Expanded(
                            child: Text(
                              '${sat.elevation.toInt()}°',
                              style: const TextStyle(fontSize: 12, color: Colors.white70),
                            ),
                          ),

                          // Azimuth
                          Expanded(
                            child: Text(
                              '${sat.azimuth.toInt()}°',
                              style: const TextStyle(fontSize: 12, color: Colors.white70),
                            ),
                          ),

                          // C/N0 with mini progress bar
                          Expanded(
                            flex: 2,
                            child: Row(
                              children: [
                                Text(
                                  sat.cn0DbHz.toStringAsFixed(1),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: sat.signalQuality == SignalQuality.excellent
                                        ? Colors.greenAccent
                                        : sat.signalQuality == SignalQuality.good
                                            ? Colors.lightGreenAccent
                                            : Colors.amberAccent,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: (sat.cn0DbHz / 50.0).clamp(0.0, 1.0),
                                      backgroundColor: Colors.white10,
                                      color: sat.signalQuality == SignalQuality.excellent
                                          ? Colors.greenAccent
                                          : sat.signalQuality == SignalQuality.good
                                              ? Colors.lightGreenAccent
                                              : Colors.amberAccent,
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
                                  ? const Icon(Icons.check_circle, color: Colors.greenAccent, size: 16)
                                  : const Text('—', style: TextStyle(color: Colors.white24)),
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
