import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/gnss_providers.dart';
import '../../domain/models/gnss_status_data.dart';
import '../../domain/models/satellite_info.dart';
import '../widgets/sky_view_widget.dart';
import '../widgets/satellite_list_widget.dart';

class GnssDashboardScreen extends ConsumerStatefulWidget {
  const GnssDashboardScreen({super.key});

  static void show(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => const GnssDashboardScreen(),
      ),
    );
  }

  @override
  ConsumerState<GnssDashboardScreen> createState() => _GnssDashboardScreenState();
}

class _GnssDashboardScreenState extends ConsumerState<GnssDashboardScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gnssAsync = ref.watch(gnssStatusProvider);
    final selectedConstellation = ref.watch(gnssConstellationFilterProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('GNSS SATELLITE STATUS'),
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => ref.refresh(gnssStatusProvider),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.tealAccent,
          labelColor: Colors.tealAccent,
          unselectedLabelColor: Colors.grey,
          tabs: const [
            Tab(icon: Icon(Icons.radar, size: 18), text: 'SKY VIEW'),
            Tab(icon: Icon(Icons.table_chart_outlined, size: 18), text: 'SATELLITES'),
          ],
        ),
      ),
      body: gnssAsync.when(
        data: (data) => Column(
          children: [
            // 1. TOP SUMMARY CARD
            _buildSummaryCard(context, data),

            // 2. CONSTELLATION BREAKDOWN STRIP
            _buildConstellationBreakdown(data),

            // 3. TAB VIEWS (SKY VIEW & SATELLITE LIST)
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  SkyViewWidget(
                    data: data,
                    selectedConstellation: selectedConstellation,
                  ),
                  SatelliteListWidget(
                    data: data,
                    selectedConstellation: selectedConstellation,
                    onSelectConstellation: (c) {
                      ref.read(gnssConstellationFilterProvider.notifier).state = c;
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        loading: () => const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Acquiring GNSS constellation status...', style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.signal_cellular_connected_no_internet_4_bar, size: 48, color: Colors.orangeAccent),
                const SizedBox(height: 16),
                Text(
                  'GNSS Status stream unavailable: $err',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, GnssStatusData data) {
    final fixColor = data.fixStatus == GnssFixStatus.fix3D
        ? Colors.greenAccent
        : (data.fixStatus == GnssFixStatus.fix2D ? Colors.lightGreenAccent : Colors.orangeAccent);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Fix Status
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: fixColor,
                      boxShadow: [
                        BoxShadow(color: fixColor.withValues(alpha: 0.8), blurRadius: 6),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    data.fixStatus.label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: fixColor,
                    ),
                  ),
                ],
              ),

              // Dual-band chip if reported
              if (data.hasDualBandSignals)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.blueAccent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.blueAccent),
                  ),
                  child: const Text(
                    'DUAL-BAND L1+L5',
                    style: TextStyle(fontSize: 10, color: Colors.lightBlueAccent, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MetricBox(
                  label: 'SATELLITES',
                  value: '${data.satellitesUsedInFix} / ${data.satellitesVisible}',
                  sublabel: 'Used / Visible',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricBox(
                  label: 'AVERAGE C/N0',
                  value: '${data.averageCn0.toStringAsFixed(1)} dB-Hz',
                  sublabel: data.overallQuality.label,
                  valueColor: data.overallQuality == SignalQuality.excellent
                      ? Colors.greenAccent
                      : Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConstellationBreakdown(GnssStatusData data) {
    final breakdown = data.constellationBreakdown;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: breakdown.entries.map((entry) {
          final c = entry.key;
          final count = entry.value;
          final isZero = count.visible == 0;

          return Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isZero ? Colors.white.withValues(alpha: 0.02) : c.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: isZero ? Colors.white10 : c.color.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  c.displayName,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isZero ? Colors.grey : Colors.white),
                ),
                const SizedBox(width: 6),
                Text(
                  '${count.used} / ${count.visible}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isZero ? Colors.grey : (count.used > 0 ? Colors.greenAccent : Colors.white70),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final String value;
  final String sublabel;
  final Color? valueColor;

  const _MetricBox({
    required this.label,
    required this.value,
    required this.sublabel,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black38,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: valueColor ?? Colors.white),
          ),
          const SizedBox(height: 1),
          Text(sublabel, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        ],
      ),
    );
  }
}
