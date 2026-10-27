import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/trial_request.dart';
import '../../domain/providers/auth_providers.dart';
import '../../domain/services/device_identity_service.dart';

class TrialRequestScreen extends ConsumerStatefulWidget {
  const TrialRequestScreen({super.key});

  @override
  ConsumerState<TrialRequestScreen> createState() => _TrialRequestScreenState();
}

class _TrialRequestScreenState extends ConsumerState<TrialRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _customerNameController = TextEditingController();
  final _estateNameController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _contactPhoneController = TextEditingController();
  final _purposeController = TextEditingController();
  int _durationDays = 30;

  bool _isLoading = false;
  String? _errorMessage;
  String? _retryRejectedRequestId;
  TrialRequest? _submittedRequest;

  @override
  void dispose() {
    _customerNameController.dispose();
    _estateNameController.dispose();
    _contactPersonController.dispose();
    _contactPhoneController.dispose();
    _purposeController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmitRequest() async {
    if (!_formKey.currentState!.validate()) return;

    // ── PHASE 1: Capture ALL ref.read() and form values SYNCHRONOUSLY ──
    // Must happen BEFORE any await, because reloadCurrentUser() triggers
    // authStateProvider → appGateStatusProvider rebuild → widget disposal.
    final authRepo = ref.read(authRepositoryProvider);
    final trialRepo = ref.read(trialRequestRepositoryProvider);
    final fallbackUser = ref.read(authStateProvider).valueOrNull;

    // Capture form values before any async gap (widget may dispose)
    final customerName = _customerNameController.text.trim();
    final estateName = _estateNameController.text.trim().isEmpty
        ? '-'
        : _estateNameController.text.trim();
    final contactPerson = _contactPersonController.text.trim();
    final contactPhone = _contactPhoneController.text.trim();
    final purpose = _purposeController.text.trim();
    final durationDays = _durationDays;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      debugPrint('[TRIAL_DEBUG] submit start');

      // ── PHASE 2: Async operations (widget may dispose after this) ──
      debugPrint('[TRIAL_DEBUG] reloadCurrentUser start');
      final authUser = await authRepo.reloadCurrentUser() ?? fallbackUser;
      debugPrint('[TRIAL_DEBUG] reloadCurrentUser success');
      if (authUser == null) {
        debugPrint('[TRIAL_DEBUG] authUser is null');
        throw Exception('Pengguna belum masuk.');
      }
      debugPrint('[TRIAL_DEBUG] uid=${authUser.uid}');
      debugPrint('[TRIAL_DEBUG] emailVerified=${authUser.emailVerified}');
      if (!authUser.emailVerified) {
        throw Exception('Email belum terverifikasi.');
      }
      debugPrint('[TRIAL_DEBUG] step=auth_verified');

      debugPrint('[TRIAL_DEBUG] step=before_request_id');
      final reqId =
          'req_${DateTime.now().millisecondsSinceEpoch}_${authUser.uid.substring(0, 6)}';
      debugPrint('[TRIAL_DEBUG] step=after_request_id requestId=$reqId');

      debugPrint('[TRIAL_DEBUG] step=before_device_identity');
      String installationId;
      try {
        debugPrint('[TRIAL_DEBUG] before getInstallationId');
        installationId = await DeviceIdentityService.getInstallationId()
            .timeout(
              const Duration(seconds: 6),
              onTimeout: () {
                debugPrint(
                  '[TRIAL_DEBUG] installationId CALL-SITE TIMEOUT (6s)',
                );
                throw TimeoutException(
                  'DeviceIdentityService call-site timeout',
                  const Duration(seconds: 6),
                );
              },
            );
        debugPrint('[TRIAL_DEBUG] after getInstallationId');
        debugPrint(
          '[TRIAL_DEBUG] step=after_device_identity installationId=$installationId',
        );
      } on TimeoutException catch (e) {
        debugPrint('[TRIAL_DEBUG] installationId ERROR: TimeoutException $e');
        throw Exception(
          'Penyimpanan identitas perangkat timeout. Silakan restart aplikasi dan coba lagi.',
        );
      } catch (e) {
        debugPrint('[TRIAL_DEBUG] installationId ERROR: ${e.runtimeType} $e');
        rethrow;
      }

      // ── PHASE 3: Build request & submit (no ref needed) ──
      debugPrint('[TRIAL_DEBUG] step=before_model_create');
      final request = TrialRequest(
        requestId: reqId,
        userId: authUser.uid,
        contactEmail: authUser.email?.trim() ?? '',
        customerName: customerName,
        estateName: estateName,
        contactPerson: contactPerson,
        contactPhone: contactPhone,
        purpose: purpose,
        requestedDurationDays: durationDays,
        deviceInfo: {
          'deviceModel': 'Mobile Client (DigiMapper)',
          'osVersion': 'Android / Flutter',
          'appVersion': '1.0.0+1',
          'installationId': installationId,
        },
      );
      debugPrint('[TRIAL_DEBUG] step=after_model_create');

      debugPrint('[TRIAL_DEBUG] step=before_repository');
      await trialRepo.submitTrialRequest(request);
      debugPrint('[TRIAL_DEBUG] step=repository_called');

      if (mounted) {
        setState(() {
          _submittedRequest = request;
          _retryRejectedRequestId = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Permohonan lisensi trial berhasil diajukan!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e, stackTrace) {
      debugPrint(
        '[TRIAL_DEBUG] CATCH: mounted=$mounted error=${e.runtimeType}: $e',
      );
      debugPrint(
        '[TRIAL_DEBUG] CATCH stackTrace: ${stackTrace.toString().split('\n').take(3).join(' | ')}',
      );
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      debugPrint('[TRIAL_DEBUG] FINALLY: mounted=$mounted');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trialRequestAsync = ref.watch(currentTrialRequestProvider);
    final expired =
        ref.watch(appGateStatusProvider) == AppGateStatus.trialExpired;

    return Scaffold(
      backgroundColor: const Color(0xFFFFFFFF),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: const Text(
          'LISENSI DIGIMAPPER',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Color(0xFF64748B), size: 20),
            tooltip: 'Keluar',
            onPressed: () {
              ref.read(authRepositoryProvider).signOut();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: trialRequestAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: Color(0xFF10B981)),
          ),
          error: (err, _) => Center(
            child: Text(
              'Gagal memuat status: $err',
              style: const TextStyle(color: Color(0xFFEF4444)),
            ),
          ),
          data: (trialRequest) {
            if (trialRequest?.requestId == _submittedRequest?.requestId) {
              _submittedRequest = null;
            }
            // Keep pending visible while Firestore acknowledges the new write.
            if (_submittedRequest != null &&
                trialRequest?.requestId != _submittedRequest!.requestId) {
              return _buildPendingStatusView(_submittedRequest!);
            }
            if (trialRequest != null &&
                trialRequest.status == 'PENDING_APPROVAL') {
              return _buildPendingStatusView(trialRequest);
            }
            if (trialRequest != null &&
                trialRequest.status == 'REJECTED' &&
                _retryRejectedRequestId != trialRequest.requestId) {
              return _buildRejectedStatusView(trialRequest);
            }
            return Column(
              children: [
                if (expired)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Masa trial telah berakhir. Ajukan permohonan trial baru. '
                      'Aplikasi dapat digunakan kembali setelah disetujui '
                      'dan lisensi baru aktif. Data lama tetap tersimpan.',
                      style: TextStyle(color: Color(0xFFB91C1C)),
                    ),
                  ),
                Expanded(child: _buildRequestFormView()),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPendingStatusView(TrialRequest request) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.3),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withValues(alpha: 0.2),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.hourglass_top_rounded,
                    size: 56,
                    color: Color(0xFF10B981),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Permohonan Sedang Ditinjau',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Permohonan lisensi trial Anda telah diterima oleh sistem dan sedang menunggu persetujuan administrator.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF64748B),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),

              // Detail Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _detailRow('ID Permohonan', request.requestId),
                    _detailRow('Perusahaan', request.customerName),
                    _detailRow('Estate / Lokasi', request.estateName),
                    _detailRow('Nama Pemohon', request.contactPerson),
                    _detailRow(
                      'Durasi Diajukan',
                      '${request.requestedDurationDays} Hari',
                    ),
                    _detailRow('Status Notifikasi', request.notificationStatus),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.autorenew, color: Color(0xFF2563EB), size: 18),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Status diperbarui otomatis saat admin menyetujui permohonan.',
                        style: TextStyle(
                          color: Color(0xFF1D4ED8),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRejectedStatusView(TrialRequest request) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.3),
                      width: 2,
                    ),
                  ),
                  child: const Icon(
                    Icons.cancel_outlined,
                    size: 56,
                    color: Color(0xFFEF4444),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Permohonan Ditolak',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Alasan: ${request.rejectionReason ?? 'Permohonan ditolak oleh Administrator.'}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFFB91C1C),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 28),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _retryRejectedRequestId = request.requestId;
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Ajukan Permohonan Baru',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRequestFormView() {
    final authUser = ref.watch(authStateProvider).valueOrNull;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Pengajuan Lisensi Trial',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Lengkapi informasi perusahaan & kebutuhan pemetaan GIS Anda untuk mendapatkan akses lisensi DigiMapper.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF64748B),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),

                if (_errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Nama Perusahaan / Customer
                const Text(
                  'NAMA PERUSAHAAN / CUSTOMER',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _customerNameController,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                  ),
                  decoration: _inputDecoration(
                    hint: 'PT Sawit Makmur Lestari',
                    icon: Icons.business_outlined,
                  ),
                  validator: (val) => (val == null || val.trim().length < 2)
                      ? 'Nama perusahaan wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // Estate / Lokasi
                const Text(
                  'ESTATE / LOKASI PERKEBUNAN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _estateNameController,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                  ),
                  decoration: _inputDecoration(
                    hint: 'Estate Bangun Bandar (Opsional)',
                    icon: Icons.location_on_outlined,
                  ),
                ),
                const SizedBox(height: 16),

                // Nama Kontak
                const Text(
                  'NAMA KONTAK / SURVEYOR',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _contactPersonController,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                  ),
                  decoration: _inputDecoration(
                    hint: 'Nama Lengkap Kontak',
                    icon: Icons.person_outline,
                  ),
                  validator: (val) => (val == null || val.trim().isEmpty)
                      ? 'Nama kontak wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // No Telepon
                const Text(
                  'NO. TELEPON / WHATSAPP',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _contactPhoneController,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                  ),
                  decoration: _inputDecoration(
                    hint: '+628123456789',
                    icon: Icons.phone_outlined,
                  ),
                  validator: (val) => (val == null || val.trim().length < 8)
                      ? 'Nomor telepon wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // Tujuan Penggunaan
                const Text(
                  'TUJUAN PENGGUNAAN GIS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _purposeController,
                  maxLines: 3,
                  style: const TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 14,
                  ),
                  decoration: _inputDecoration(
                    hint:
                        'Pemetaan blok sawit, tracking rute batas kebun, dan sensus lapangan...',
                    icon: Icons.description_outlined,
                  ),
                  validator: (val) => (val == null || val.trim().length < 5)
                      ? 'Tujuan penggunaan minimal 5 karakter'
                      : null,
                ),
                const SizedBox(height: 16),

                // Durasi
                const Text(
                  'DURASI LISENSI TRIAL',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _durationDays,
                      dropdownColor: const Color(0xFFF8FAFC),
                      iconEnabledColor: const Color(0xFF64748B),
                      isExpanded: true,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 14,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 14,
                          child: Text('14 Hari (Evaluasi Cepat)'),
                        ),
                        DropdownMenuItem(
                          value: 30,
                          child: Text('30 Hari (Default Pilot Project)'),
                        ),
                        DropdownMenuItem(
                          value: 60,
                          child: Text('60 Hari (Survey Musiman)'),
                        ),
                        DropdownMenuItem(
                          value: 90,
                          child: Text('90 Hari (Maksimal Trial)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _durationDays = val;
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 28),

                // Submit Button
                ElevatedButton(
                  onPressed: _isLoading ? null : _handleSubmitRequest,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Kirim Permohonan Lisensi',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'Akun terverifikasi: ${authUser?.email ?? ''}',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
      prefixIcon: Icon(icon, color: const Color(0xFF64748B), size: 20),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFEF4444)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
      ),
    );
  }
}
