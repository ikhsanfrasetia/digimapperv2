import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/markers/domain/models/marker_category.dart';
import 'package:geotrack/features/markers/domain/providers/markers_providers.dart';
import 'package:geotrack/features/markers/presentation/widgets/field_marking_detail_sheet.dart';
import 'package:geotrack/features/markers/presentation/widgets/waypoint_detail_sheet.dart';
import 'package:geotrack/features/markers/presentation/widgets/waypoint_dialog.dart';
import 'package:geotrack/core/services/gps_service.dart';

class MarkersListScreen extends ConsumerStatefulWidget {
  const MarkersListScreen({super.key});

  @override
  ConsumerState<MarkersListScreen> createState() => _MarkersListScreenState();
}

class _MarkersListScreenState extends ConsumerState<MarkersListScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedCategory = ref.watch(markerFilterCategoryProvider);
    final markingsAsync = ref.watch(filteredFieldMarkingsProvider);
    final waypointsAsync = ref.watch(filteredWaypointsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('OBSERVATIONS & MARKS'),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Theme.of(context).colorScheme.primary,
          tabs: const [
            Tab(text: 'FIELD MARKS', icon: Icon(Icons.location_on)),
            Tab(text: 'WAYPOINTS', icon: Icon(Icons.flag)),
          ],
        ),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search title, note, category...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(markerSearchQueryProvider.notifier).state = '';
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (val) {
                ref.read(markerSearchQueryProvider.notifier).state = val;
              },
            ),
          ),

          // Category Filter Chips
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('All'),
                    selected: selectedCategory == null,
                    onSelected: (_) {
                      ref.read(markerFilterCategoryProvider.notifier).state = null;
                    },
                  ),
                ),
                ...MarkerCategory.values.map((cat) {
                  final isSelected = selectedCategory?.toLowerCase() == cat.label.toLowerCase();
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: Icon(cat.icon, size: 16, color: cat.color),
                      label: Text(cat.label),
                      selected: isSelected,
                      onSelected: (selected) {
                        ref.read(markerFilterCategoryProvider.notifier).state = selected ? cat.label : null;
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Tab views
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Field Markings Tab
                markingsAsync.when(
                  data: (markings) {
                    if (markings.isEmpty) {
                      return const Center(
                        child: Text('No field markings found', style: TextStyle(color: Colors.grey)),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: markings.length,
                      itemBuilder: (ctx, i) {
                        final m = markings[i];
                        final cat = m.markerCategory;
                        final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(m.createdAt);

                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: cat.color.withValues(alpha: 0.2),
                              child: Icon(cat.icon, color: cat.color),
                            ),
                            title: Text(m.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                Text(
                                  m.note != null && m.note!.isNotEmpty ? m.note! : '${cat.label} • $dateStr',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: m.note != null ? Colors.white70 : Colors.grey),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${m.latitude.toStringAsFixed(5)}, ${m.longitude.toStringAsFixed(5)}',
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                            onTap: () => FieldMarkingDetailSheet.show(context, m),
                          ),
                        );
                      },
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, s) => Center(child: Text('Error: $e')),
                ),

                // Waypoints Tab
                waypointsAsync.when(
                  data: (waypoints) {
                    if (waypoints.isEmpty) {
                      return const Center(
                        child: Text('No waypoints found', style: TextStyle(color: Colors.grey)),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: waypoints.length,
                      itemBuilder: (ctx, i) {
                        final w = waypoints[i];
                        final cat = w.markerCategory;
                        final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(w.createdAt);

                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: cat.color.withValues(alpha: 0.2),
                              child: Icon(cat.icon, color: cat.color),
                            ),
                            title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 2),
                                Text(
                                  w.description != null && w.description!.isNotEmpty
                                      ? w.description!
                                      : '${cat.label} • $dateStr',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: w.description != null ? Colors.white70 : Colors.grey),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${w.latitude.toStringAsFixed(5)}, ${w.longitude.toStringAsFixed(5)}',
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                            onTap: () => WaypointDetailSheet.show(context, w),
                          ),
                        );
                      },
                    );
                  },
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, s) => Center(child: Text('Error: $e')),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add_waypoint_btn',
        onPressed: () async {
          final pos = await GPSService().getCurrentLocation();
          if (context.mounted) {
            final result = await WaypointDialog.show(
              context,
              latitude: pos?.latitude ?? 0.0,
              longitude: pos?.longitude ?? 0.0,
              altitude: pos?.altitude,
              accuracy: pos?.accuracy,
            );
            if (result != null && context.mounted) {
              ref.invalidate(waypointsProvider);
              final photoCountText = result.photoCount > 0 ? ' dengan ${result.photoCount} foto' : '';
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Waypoint "${result.name}" berhasil disimpan$photoCountText'),
                  backgroundColor: const Color(0xFF059669),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          }
        },
        child: const Icon(Icons.add_location_alt),
      ),
    );
  }
}
