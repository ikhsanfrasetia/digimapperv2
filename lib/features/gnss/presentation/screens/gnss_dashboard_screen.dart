import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/providers/gnss_providers.dart';
import '../../domain/models/gnss_status_data.dart';
import '../widgets/sky_view_widget.dart';
import '../widgets/satellite_list_widget.dart';

class GnssDashboardScreen extends ConsumerStatefulWidget {
  const GnssDashboardScreen({super.key});

  static const Color _bgCanvas = Color(0xFFF8FAFC);
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const Color _borderSlate = Color(0xFFE2E8F0);
  static const Color _primaryEmerald = Color(0xFF10B981);

  static void show(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (ctx) => const GnssDashboardScreen()));
  }

  @override
  ConsumerState<GnssDashboardScreen> createState() =>
      _GnssDashboardScreenState();
}

class _GnssDashboardScreenState extends ConsumerState<GnssDashboardScreen>
    with SingleTickerProviderStateMixin {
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
      backgroundColor: GnssDashboardScreen._bgCanvas,
      appBar: AppBar(
        toolbarHeight: 56,
        centerTitle: true,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'GNSS STATUS',
            style: TextStyle(
              color: GnssDashboardScreen._textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ),
        backgroundColor: Colors.white,
        foregroundColor: GnssDashboardScreen._textPrimary,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.refresh,
              color: GnssDashboardScreen._textSecondary,
            ),
            tooltip: 'Refresh',
            onPressed: () => ref.refresh(gnssStatusProvider),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: GnssDashboardScreen._borderSlate,
                  width: 1,
                ),
              ),
            ),
            child: Container(
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: TabBar(
                controller: _tabController,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                labelColor: GnssDashboardScreen._primaryEmerald,
                unselectedLabelColor: GnssDashboardScreen._textSecondary,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.radar, size: 15),
                        SizedBox(width: 6),
                        Text('SKY VIEW'),
                      ],
                    ),
                  ),
                  Tab(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.table_chart_outlined, size: 15),
                        SizedBox(width: 6),
                        Text('SATELLITES'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: gnssAsync.when(
        data: (data) => Column(
          children: [
            // 1. TOP UNIFIED SUMMARY CARD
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
                      ref.read(gnssConstellationFilterProvider.notifier).state =
                          c;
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
              CircularProgressIndicator(
                color: GnssDashboardScreen._primaryEmerald,
              ),
              SizedBox(height: 16),
              Text(
                'Acquiring GNSS constellation status...',
                style: TextStyle(
                  color: GnssDashboardScreen._textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.signal_cellular_connected_no_internet_4_bar,
                  size: 48,
                  color: Color(0xFFF59E0B),
                ),
                const SizedBox(height: 16),
                Text(
                  'GNSS Status stream unavailable: $err',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: GnssDashboardScreen._textPrimary,
                    fontSize: 13,
                  ),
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
        ? GnssDashboardScreen._primaryEmerald
        : (data.fixStatus == GnssFixStatus.fix2D
              ? const Color(0xFF16A34A)
              : const Color(0xFFD97706));
    final fixBg = data.fixStatus == GnssFixStatus.fix3D
        ? const Color(0xFFDCFCE7)
        : (data.fixStatus == GnssFixStatus.fix2D
              ? const Color(0xFFDCFCE7)
              : const Color(0xFFFEF3C7));

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GnssDashboardScreen._borderSlate),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Fix Status Pill
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: fixBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fixColor,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      data.fixStatus.label,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5,
                        color: fixColor,
                      ),
                    ),
                  ],
                ),
              ),

              // Dual-band chip if reported
              if (data.hasDualBandSignals)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: GnssDashboardScreen._borderSlate),
                  ),
                  child: const Text(
                    'DUAL-BAND L1+L5',
                    style: TextStyle(
                      fontSize: 10,
                      color: Color(0xFF475569),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SATELLITES',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${data.satellitesUsedInFix} / ${data.satellitesVisible}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Used / Visible',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              Container(
                height: 42,
                width: 1,
                color: const Color(0xFFF1F5F9),
                margin: const EdgeInsets.symmetric(horizontal: 16),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'AVERAGE C/N0',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${data.averageCn0.toStringAsFixed(1)} dB-Hz',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.overallQuality.label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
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
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: GnssDashboardScreen._borderSlate),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: c.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  c.displayName,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isZero
                        ? const Color(0xFF94A3B8)
                        : GnssDashboardScreen._textPrimary,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '${count.used}/${count.visible}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isZero
                        ? const Color(0xFF94A3B8)
                        : GnssDashboardScreen._textPrimary,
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
