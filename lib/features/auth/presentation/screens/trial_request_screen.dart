import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/trial_request.dart';
import '../../domain/providers/auth_providers.dart';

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

  String _accountType = 'PERSONAL';
  int? _selectedDurationDays;
  bool _accountTypeInitialized = false;

  bool _isLoading = false;
  bool _isCheckingStatus = false;
  String? _statusMessage;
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

  int? _resolveSelectedDuration(List<TrialPackageOption> packages) {
    if (packages.isEmpty) return null;
    if (_selectedDurationDays != null &&
        packages.any((p) => p.durationDays == _selectedDurationDays)) {
      return _selectedDurationDays;
    }
    final defaultPkg = packages.cast<TrialPackageOption?>().firstWhere(
      (p) => p!.isDefault,
      orElse: () => packages.first,
    );
    return defaultPkg?.durationDays;
  }

  Future<void> _handleSubmitRequest(int? selectedDurationDays) async {
    if (!_formKey.currentState!.validate()) return;
    if (selectedDurationDays == null || selectedDurationDays < 1) {
      setState(() {
        _errorMessage = 'Pilih paket trial terlebih dahulu.';
      });
      return;
    }

    final trialRepo = ref.read(trialRequestRepositoryProvider);
    final authUser = ref.read(authStateProvider).valueOrNull;

    final customerName = _customerNameController.text.trim();
    final estateName = _estateNameController.text.trim();
    final contactPerson = _contactPersonController.text.trim();
    final contactPhone = _contactPhoneController.text.trim();
    final purpose = _purposeController.text.trim();
    final durationDays = selectedDurationDays;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      if (authUser == null) {
        throw Exception('Pengguna belum masuk.');
      }

      final request = TrialRequest(
        userId: authUser.id,
        contactEmail: authUser.email,
        accountType: _accountType,
        customerName: customerName,
        estateName: estateName.isEmpty ? '-' : estateName,
        contactPerson: contactPerson,
        contactPhone: contactPhone,
        purpose: purpose,
        requestedDurationDays: durationDays,
      );

      final created = await trialRepo.submitTrialRequest(request);
      ref.invalidate(currentTrialRequestProvider);

      if (mounted) {
        setState(() {
          _submittedRequest = created;
          _retryRejectedRequestId = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Permohonan lisensi trial berhasil diajukan!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Checks `GET /api/v1/trial-requests/current`.
  /// When `APPROVED`, calls `POST /api/v1/auth/refresh` + `GET /api/v1/customer/workspace`
  /// and activates `OfflineEntitlementService`.
  Future<void> _checkApprovalStatus() async {
    setState(() {
      _isCheckingStatus = true;
      _statusMessage = null;
      _errorMessage = null;
    });

    try {
      final trialRepo = ref.read(trialRequestRepositoryProvider);
      final authRepo = ref.read(authRepositoryProvider);

      final latest = await trialRepo.fetchCurrentTrialRequest();
      ref.invalidate(currentTrialRequestProvider);

      if (!mounted) return;
      if (latest == null) {
        setState(() {
          _submittedRequest = null;
          _statusMessage = 'Belum ada permohonan trial aktif.';
        });
        return;
      }

      setState(() {
        _submittedRequest = latest;
      });

      if (latest.isApproved) {
        // Refresh JWT so it carries the newly provisioned organizationId & permissions.
        try {
          await authRepo.refreshSession();
        } catch (_) {}
        ref.invalidate(offlineEntitlementVerificationProvider);
        ref.invalidate(licenseAccessTimeProvider);
        ref.invalidate(currentWorkspaceProvider);
        final workspace = await ref.read(currentWorkspaceProvider.future);
        if (!mounted) return;
        if (workspace != null && workspace.isActive) {
          ref.invalidate(appGateStatusProvider);
          return;
        }
        setState(() {
          _statusMessage =
              'Trial disetujui, namun workspace belum aktif sepenuhnya. Coba muat ulang beberapa detik lagi.';
        });
      } else if (latest.isPending) {
        setState(() {
          _statusMessage =
              'Permohonan masih menunggu tinjauan Provider Admin.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isCheckingStatus = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authUser = ref.watch(authStateProvider).valueOrNull;
    if (!_accountTypeInitialized && authUser != null) {
      _accountType = authUser.accountType == 'ENTERPRISE' ? 'ENTERPRISE' : 'PERSONAL';
      _accountTypeInitialized = true;
    }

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
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Gagal memuat status: $err',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFEF4444)),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(currentTrialRequestProvider),
                    child: const Text('Coba Lagi'),
                  ),
                ],
              ),
            ),
          ),
          data: (trialRequest) {
            final activeRequest = _submittedRequest ?? trialRequest;
            if (trialRequest != null &&
                _submittedRequest != null &&
                trialRequest.requestId == _submittedRequest!.requestId &&
                trialRequest.status == _submittedRequest!.status) {
              _submittedRequest = null;
            }

            if (activeRequest != null &&
                (activeRequest.isPending ||
                    (activeRequest.isApproved && !expired))) {
              return _buildPendingOrApprovedView(activeRequest);
            }
            if (activeRequest != null &&
                activeRequest.isRejected &&
                _retryRejectedRequestId != activeRequest.requestId) {
              return _buildRejectedStatusView(activeRequest);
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

  Widget _buildPendingOrApprovedView(TrialRequest request) {
    final isApproved = request.isApproved;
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
                  child: Icon(
                    isApproved
                        ? Icons.verified_outlined
                        : Icons.hourglass_top_rounded,
                    size: 56,
                    color: const Color(0xFF10B981),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                isApproved
                    ? 'Permohonan Trial Disetujui'
                    : 'Permohonan Sedang Ditinjau',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isApproved
                    ? 'Permohonan trial Anda telah disetujui. Tekan tombol di bawah untuk mengaktifkan workspace dan lisensi perangkat.'
                    : 'Permohonan lisensi trial Anda telah diterima dan sedang menunggu review Provider Admin.',
                textAlign: TextAlign.center,
                style: const TextStyle(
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
                    if (request.requestId.isNotEmpty)
                      _detailRow('ID Permohonan', request.requestId),
                    _detailRow('Tipe Akun', request.accountType),
                    _detailRow('Perusahaan / Pemohon', request.customerName),
                    _detailRow('Estate / Lokasi', request.estateName),
                    _detailRow('Nama PIC', request.contactPerson),
                    _detailRow(
                      'Durasi Diajukan',
                      '${request.requestedDurationDays} Hari',
                    ),
                    _detailRow('Status', request.status),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              if (_statusMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(
                      color: Color(0xFF1D4ED8),
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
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

              ElevatedButton.icon(
                onPressed: _isCheckingStatus ? null : _checkApprovalStatus,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                icon: _isCheckingStatus
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
                label: Text(
                  isApproved
                      ? 'Aktifkan Workspace Sekarang'
                      : 'Cek Status Persetujuan',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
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
                'Alasan: ${request.decisionReason ?? 'Permohonan ditolak oleh Provider Admin.'}',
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
                    _submittedRequest = null;
                    _retryRejectedRequestId = request.requestId;
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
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
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _isCheckingStatus ? null : _checkApprovalStatus,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Cek Status Persetujuan'),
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
                  'Lengkapi informasi perusahaan & kebutuhan pemetaan GIS Anda untuk mengaktifkan workspace DigiMapper.',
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

                // Account Type
                const Text(
                  'TIPE AKUN / WORKSPACE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(
                      value: 'PERSONAL',
                      label: Text('Personal'),
                      icon: Icon(Icons.person_outline, size: 18),
                    ),
                    ButtonSegment<String>(
                      value: 'ENTERPRISE',
                      label: Text('Enterprise'),
                      icon: Icon(Icons.business_outlined, size: 18),
                    ),
                  ],
                  selected: {_accountType},
                  onSelectionChanged: _isLoading
                      ? null
                      : (selection) {
                          setState(() => _accountType = selection.first);
                        },
                ),
                const SizedBox(height: 16),

                // Nama Perusahaan / Customer
                const Text(
                  'NAMA PERUSAHAAN / PEMOHON',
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
                      ? 'Nama perusahaan / pemohon wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // Estate / Lokasi
                const Text(
                  'NAMA KEBUN / ESTATE / LOKASI KERJA',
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
                    hint: 'Estate Bangun Bandar',
                    icon: Icons.location_on_outlined,
                  ),
                  validator: (val) => (val == null || val.trim().isEmpty)
                      ? 'Nama estate / lokasi kerja wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // Nama PIC
                const Text(
                  'NAMA PIC / SURVEYOR',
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
                    hint: 'Nama Lengkap PIC',
                    icon: Icons.person_outline,
                  ),
                  validator: (val) => (val == null || val.trim().isEmpty)
                      ? 'Nama PIC wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // No Telepon / WA
                const Text(
                  'NO. TELEPON / WHATSAPP PIC',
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
                      ? 'Nomor telepon PIC wajib diisi'
                      : null,
                ),
                const SizedBox(height: 16),

                // Tujuan Penggunaan
                const Text(
                  'TUJUAN PENGGUNAAN / CATATAN SURVEI',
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

                // Paket / Durasi Trial (diambil dinamis dari GET /api/v1/public/trial-packages)
                const Text(
                  'PAKET LISENSI TRIAL',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Builder(
                  builder: (context) {
                    final packagesAsync = ref.watch(publicTrialPackagesProvider);
                    final isPackagesLoading = packagesAsync.isLoading;
                    final packagesResult = packagesAsync.valueOrNull;
                    final packages = packagesResult?.packages ?? const [];
                    final effectiveDuration = _resolveSelectedDuration(packages);
                    final selectedPackage = packages
                        .cast<TrialPackageOption?>()
                        .firstWhere(
                          (p) => p!.durationDays == effectiveDuration,
                          orElse: () => null,
                        );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                          child: isPackagesLoading && packages.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Color(0xFF10B981),
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      Text(
                                        'Memuat paket trial...',
                                        style: TextStyle(
                                          color: Color(0xFF64748B),
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : packages.isEmpty
                                  ? Row(
                                      children: [
                                        const Expanded(
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            child: Text(
                                              'Tidak ada paket trial tersedia',
                                              style: TextStyle(
                                                color: Color(0xFF64748B),
                                                fontSize: 13.5,
                                              ),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Muat ulang paket',
                                          icon: const Icon(
                                            Icons.refresh,
                                            size: 18,
                                            color: Color(0xFF64748B),
                                          ),
                                          onPressed: () => ref.invalidate(
                                            publicTrialPackagesProvider,
                                          ),
                                        ),
                                      ],
                                    )
                                  : DropdownButtonHideUnderline(
                                      child: DropdownButton<int>(
                                        value: effectiveDuration,
                                        dropdownColor: const Color(0xFFF8FAFC),
                                        iconEnabledColor: const Color(0xFF64748B),
                                        isExpanded: true,
                                        style: const TextStyle(
                                          color: Color(0xFF0F172A),
                                          fontSize: 14,
                                        ),
                                        items: packages.map((pkg) {
                                          return DropdownMenuItem<int>(
                                            value: pkg.durationDays,
                                            child: Text(
                                              pkg.dropdownLabel,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          );
                                        }).toList(),
                                        onChanged: (val) {
                                          if (val != null) {
                                            setState(() {
                                              _selectedDurationDays = val;
                                            });
                                          }
                                        },
                                      ),
                                    ),
                        ),
                        if (selectedPackage?.maxSeats != null &&
                            selectedPackage!.maxSeats! > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 2),
                            child: Text(
                              'Kuota paket: maks. ${selectedPackage.maxSeats} pengguna',
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        if (packagesResult?.isFallback == true)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.cloud_off,
                                    size: 13,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Menggunakan daftar fallback (${packagesResult?.errorMessage ?? 'server tidak terjangkau'}).',
                                    style: const TextStyle(
                                      color: Color(0xFFB45309),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => ref.invalidate(
                                    publicTrialPackagesProvider,
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Muat Ulang',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 28),

                // Submit Button
                Consumer(
                  builder: (context, ref, _) {
                    final packages =
                        ref.watch(publicTrialPackagesProvider).valueOrNull?.packages ??
                        const <TrialPackageOption>[];
                    final effectiveDuration = _resolveSelectedDuration(packages);
                    return ElevatedButton(
                      onPressed: (_isLoading || effectiveDuration == null)
                          ? null
                          : () => _handleSubmitRequest(effectiveDuration),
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
                            'Kirim Permohonan Trial',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                    );
                  },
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
            width: 135,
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
