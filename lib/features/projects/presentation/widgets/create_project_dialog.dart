import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/models/project_configuration.dart';
import '../../domain/providers/project_providers.dart';

class CreateProjectDialog extends ConsumerStatefulWidget {
  const CreateProjectDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const CreateProjectDialog(),
    );
  }

  @override
  ConsumerState<CreateProjectDialog> createState() => _CreateProjectDialogState();
}

class _CreateProjectDialogState extends ConsumerState<CreateProjectDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descController = TextEditingController();
  final _locationController = TextEditingController();

  ProjectDomain _selectedDomain = ProjectDomain.general;
  PlantationCropType? _selectedCrop;

  bool _setAsActive = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedDomain == ProjectDomain.plantation && _selectedCrop == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih jenis komoditas untuk proyek Perkebunan'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final name = _nameController.text.trim();
    final description = _descController.text.trim().isEmpty ? null : _descController.text.trim();
    final location = _locationController.text.trim().isEmpty ? null : _locationController.text.trim();

    final config = _selectedDomain == ProjectDomain.plantation
        ? ProjectConfiguration.plantation(cropType: _selectedCrop!)
        : ProjectConfiguration.general();

    setState(() => _isSaving = true);

    try {
      await ref.read(activeProjectProvider.notifier).createProject(
        name: name,
        description: description,
        locationDescription: location,
        metadataJson: config.toJsonString(),
        setAsActive: _setAsActive,
      );

      // Refresh project list provider
      ref.invalidate(projectsListProvider);

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Proyek "$name" berhasil dibuat'),
            backgroundColor: Colors.teal[800],
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membuat proyek: $e'),
            backgroundColor: Colors.red[800],
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      title: Row(
        children: [
          Container(
            padding: EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Color(0xFFECFDF5),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.create_new_folder_outlined, color: Color(0xFF10B981), size: 20),
          ),
          SizedBox(width: 10),
          Text(
            'Buat Proyek Baru',
            style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameController,
                autofocus: true,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Nama Proyek *',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  hintText: 'Contoh: Kebun Sei Putih Blok A',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Nama proyek wajib diisi';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _locationController,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Lokasi / Estate (Opsional)',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  hintText: 'Contoh: Divisi I, Afdeling 2',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descController,
                maxLines: 2,
                style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  labelText: 'Deskripsi (Opsional)',
                  labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  hintText: 'Contoh: Survei batas dan sensus pokok 2026',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),

              // Domain Selector Header
              const Text(
                'PILIH TEMPLATE / MODE DOMAIN',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),

              // Domain Mode Cards
              Row(
                children: [
                  Expanded(
                    child: _buildDomainCard(
                      domain: ProjectDomain.general,
                      title: 'General GIS',
                      subtitle: 'Pemetaan umum',
                      icon: Icons.map_outlined,
                      isSelected: _selectedDomain == ProjectDomain.general,
                      onTap: () {
                        setState(() {
                          _selectedDomain = ProjectDomain.general;
                          _selectedCrop = null;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildDomainCard(
                      domain: ProjectDomain.plantation,
                      title: 'Perkebunan',
                      subtitle: 'Estate • Blok • GIS',
                      icon: Icons.nature_outlined,
                      isSelected: _selectedDomain == ProjectDomain.plantation,
                      onTap: () {
                        setState(() {
                          _selectedDomain = ProjectDomain.plantation;
                          _selectedCrop ??= PlantationCropType.oilPalm;
                        });
                      },
                    ),
                  ),
                ],
              ),

              // Conditional Plantation Crop Selector
              if (_selectedDomain == ProjectDomain.plantation) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.spa_outlined, color: Color(0xFF10B981), size: 16),
                          SizedBox(width: 6),
                          Text(
                            'JENIS KOMODITAS',
                            style: TextStyle(
                              color: Color(0xFF059669),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _buildCropOption(
                              cropType: PlantationCropType.oilPalm,
                              title: 'Kelapa Sawit',
                              icon: Icons.eco,
                              isSelected: _selectedCrop == PlantationCropType.oilPalm,
                              onTap: () => setState(() => _selectedCrop = PlantationCropType.oilPalm),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildCropOption(
                              cropType: PlantationCropType.rubber,
                              title: 'Karet',
                              icon: Icons.forest_outlined,
                              isSelected: _selectedCrop == PlantationCropType.rubber,
                              onTap: () => setState(() => _selectedCrop = PlantationCropType.rubber),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),
              InkWell(
                onTap: () => setState(() => _setAsActive = !_setAsActive),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _setAsActive,
                        activeColor: const Color(0xFF10B981),
                        checkColor: Colors.white,
                        onChanged: (v) => setState(() => _setAsActive = v ?? true),
                      ),
                      const Expanded(
                        child: Text(
                          'Jadikan Proyek Aktif Sekarang',
                          style: TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          style: TextButton.styleFrom(
            minimumSize: const Size(80, 48),
            foregroundColor: const Color(0xFF64748B),
          ),
          child: const Text('BATAL', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _handleSave,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(100, 48),
            backgroundColor: const Color(0xFF10B981),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('SIMPAN', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildDomainCard({
    required ProjectDomain domain,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFFECFDF5)
                : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: isSelected ? const Color(0xFF10B981) : const Color(0xFF64748B),
                  ),
                  const Spacer(),
                  if (isSelected)
                    const Icon(Icons.check_circle, size: 16, color: Color(0xFF10B981))
                  else
                    const Icon(Icons.circle_outlined, size: 16, color: Color(0xFFCBD5E1)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF065F46) : const Color(0xFF0F172A),
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF059669) : const Color(0xFF64748B),
                  fontSize: 10,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCropOption({
    required PlantationCropType cropType,
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFFECFDF5)
                : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? const Color(0xFF10B981) : const Color(0xFFE2E8F0),
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? const Color(0xFF10B981) : const Color(0xFF64748B),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: isSelected ? const Color(0xFF065F46) : const Color(0xFF0F172A),
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
              if (isSelected)
                const Icon(Icons.check, size: 14, color: Color(0xFF10B981)),
            ],
          ),
        ),
      ),
    );
  }
}

