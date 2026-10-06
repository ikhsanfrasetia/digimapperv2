import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:geotrack/features/gis/domain/models/gis_feature.dart';
import 'package:geotrack/features/gis/domain/models/dynamic_attribute.dart';
import 'package:geotrack/features/gis/domain/services/feature_attribute_service.dart';

/// Modal dialog for adding, modifying, and deleting dynamic attributes on a native GIS feature.
///
/// Implements working copy pattern with comprehensive validation.
class AttributeEditorDialog extends ConsumerStatefulWidget {
  final GisFeature feature;
  final VoidCallback? onSaved;

  const AttributeEditorDialog({
    super.key,
    required this.feature,
    this.onSaved,
  });

  static Future<bool?> show(
    BuildContext context, {
    required GisFeature feature,
    VoidCallback? onSaved,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AttributeEditorDialog(
        feature: feature,
        onSaved: onSaved,
      ),
    );
  }

  @override
  ConsumerState<AttributeEditorDialog> createState() => _AttributeEditorDialogState();
}

class _AttributeEditableRow {
  final TextEditingController keyController;
  final TextEditingController valueController;
  AttributeType type;
  bool boolValue;
  String? keyError;
  String? valueError;
  final String? originalKey;

  _AttributeEditableRow({
    required String initialKey,
    required dynamic initialValue,
    required this.type,
    this.originalKey,
  })  : keyController = TextEditingController(text: initialKey),
        valueController = TextEditingController(text: initialValue?.toString() ?? ''),
        boolValue = initialValue is bool
            ? initialValue
            : (initialValue?.toString().toLowerCase() == 'true' || initialValue?.toString().toLowerCase() == 'ya');

  void dispose() {
    keyController.dispose();
    valueController.dispose();
  }
}

class _AttributeEditorDialogState extends ConsumerState<AttributeEditorDialog> {
  final List<_AttributeEditableRow> _rows = [];
  bool _isSaving = false;
  String? _generalError;

  @override
  void initState() {
    super.initState();
    _initWorkingCopy();
  }

  void _initWorkingCopy() {
    final customAttrs = widget.feature.customAttributes;
    customAttrs.forEach((k, v) {
      if (k == 'photos' || k.startsWith('_')) return; // Skip internal system attributes
      final type = DynamicAttributeValidator.inferType(v);
      _rows.add(_AttributeEditableRow(
        initialKey: k,
        initialValue: v,
        type: type,
        originalKey: k,
      ));
    });
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _addNewRow() {
    setState(() {
      _rows.add(_AttributeEditableRow(
        initialKey: '',
        initialValue: '',
        type: AttributeType.text,
      ));
    });
  }

  void _removeRow(int index) {
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  bool _validateAll() {
    bool allValid = true;
    final keys = _rows.map((r) => r.keyController.text.trim()).toList();

    for (int i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      final key = row.keyController.text.trim();
      final keyErr = DynamicAttributeValidator.validateKey(
        key,
        existingKeys: keys.where((k) => k != key),
        originalKey: null,
      );

      String? valErr;
      if (row.type == AttributeType.boolean) {
        valErr = null;
      } else {
        valErr = DynamicAttributeValidator.validateValue(
          row.valueController.text,
          row.type,
        );
      }

      setState(() {
        row.keyError = keyErr;
        row.valueError = valErr;
      });

      if (keyErr != null || valErr != null) {
        allValid = false;
      }
    }

    return allValid;
  }

  Future<void> _handleSave() async {
    if (!_validateAll()) {
      setState(() {
        _generalError = 'Mohon perbaiki kesalahan input sebelum menyimpan.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _generalError = null;
    });

    try {
      final Map<String, dynamic> resultAttrs = {};
      // Preserve internal system attributes like 'photos'
      widget.feature.customAttributes.forEach((k, v) {
        if (k == 'photos' || k.startsWith('_')) {
          resultAttrs[k] = v;
        }
      });

      for (final row in _rows) {
        final key = row.keyController.text.trim();
        dynamic parsedVal;
        if (row.type == AttributeType.boolean) {
          parsedVal = row.boolValue;
        } else {
          parsedVal = DynamicAttributeValidator.parseValue(
            row.valueController.text,
            row.type,
          );
        }
        resultAttrs[key] = parsedVal;
      }

      final service = ref.read(featureAttributeServiceProvider);
      await service.saveAttributes(
        ref: ref,
        feature: widget.feature,
        newCustomAttributes: resultAttrs,
      );

      if (mounted) {
        widget.onSaved?.call();
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Atribut fitur berhasil diperbarui'),
            backgroundColor: Colors.teal,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _generalError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _selectDate(BuildContext context, _AttributeEditableRow row) async {
    DateTime initial = DateTime.now();
    if (row.valueController.text.isNotEmpty) {
      final parsed = DateTime.tryParse(row.valueController.text);
      if (parsed != null) initial = parsed;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (ctx, child) {
        return Theme(
          data: ThemeData.light().copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF10B981),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        row.valueController.text = DateFormat('yyyy-MM-dd').format(picked);
        row.valueError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
          maxWidth: 550,
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.edit_note_rounded, color: Color(0xFF10B981), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'EDIT ATRIBUT DINAMIS',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          letterSpacing: 0.3,
                        ),
                      ),
                      Text(
                        widget.feature.name,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Color(0xFF64748B), size: 20),
                  onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(color: Color(0xFFE2E8F0), height: 1),
            const SizedBox(height: 12),

            if (_generalError != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  _generalError!,
                  style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Content List
            Expanded(
              child: _rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.playlist_add_rounded, size: 48, color: Color(0xFF94A3B8)),
                          const SizedBox(height: 8),
                          const Text(
                            'Belum ada atribut kustom pada fitur ini.',
                            style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _addNewRow,
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Tambah Atribut Pertama', style: TextStyle(fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: _rows.length,
                      separatorBuilder: (ctx, i) => const SizedBox(height: 12),
                      itemBuilder: (ctx, index) {
                        final row = _rows[index];
                        return _buildRowCard(index, row);
                      },
                    ),
            ),

            const SizedBox(height: 14),
            const Divider(color: Color(0xFFE2E8F0), height: 1),
            const SizedBox(height: 14),

            // Footer Actions
            Row(
              children: [
                if (_rows.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _addNewRow,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('+ Atribut', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF10B981),
                      side: const BorderSide(color: Color(0xFF10B981)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF64748B)),
                  child: const Text('Batal', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isSaving ? null : _handleSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Text('Simpan', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRowCard(int index, _AttributeEditableRow row) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (row.keyError != null || row.valueError != null)
              ? const Color(0xFFEF4444)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Key Input
              Expanded(
                flex: 3,
                child: TextField(
                  controller: row.keyController,
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Nama Atribut',
                    labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                    errorText: row.keyError,
                    errorMaxLines: 2,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                  ),
                  onChanged: (_) {
                    if (row.keyError != null) {
                      setState(() => row.keyError = null);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),

              // Type Selector
              Expanded(
                flex: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<AttributeType>(
                      value: row.type,
                      isExpanded: true,
                      dropdownColor: Colors.white,
                      icon: const Icon(Icons.arrow_drop_down, color: Color(0xFF64748B), size: 18),
                      style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12, fontWeight: FontWeight.w600),
                      items: AttributeType.values.map((t) {
                        return DropdownMenuItem(
                          value: t,
                          child: Text(t.displayName, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (newType) {
                        if (newType != null) {
                          setState(() {
                            row.type = newType;
                            row.valueError = null;
                            if (newType == AttributeType.boolean && row.valueController.text.isEmpty) {
                              row.boolValue = true;
                            }
                          });
                        }
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),

              // Delete button
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444), size: 20),
                tooltip: 'Hapus atribut',
                onPressed: () => _removeRow(index),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Value Input (dependent on type)
          if (row.type == AttributeType.boolean) ...[
            Row(
              children: [
                const Text('Nilai: ', style: TextStyle(color: Color(0xFF64748B), fontSize: 12, fontWeight: FontWeight.w500)),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('YA (TRUE)'),
                  selected: row.boolValue == true,
                  selectedColor: const Color(0xFF10B981),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: row.boolValue == true ? const Color(0xFF10B981) : const Color(0xFFE2E8F0)),
                  labelStyle: TextStyle(
                    color: row.boolValue == true ? Colors.white : const Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (val) {
                    if (val) setState(() => row.boolValue = true);
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('TIDAK (FALSE)'),
                  selected: row.boolValue == false,
                  selectedColor: const Color(0xFFEF4444),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: row.boolValue == false ? const Color(0xFFEF4444) : const Color(0xFFE2E8F0)),
                  labelStyle: TextStyle(
                    color: row.boolValue == false ? Colors.white : const Color(0xFF64748B),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (val) {
                    if (val) setState(() => row.boolValue = false);
                  },
                ),
              ],
            )
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: row.valueController,
                    keyboardType: row.type == AttributeType.integer
                        ? TextInputType.number
                        : (row.type == AttributeType.decimal
                            ? const TextInputType.numberWithOptions(decimal: true)
                            : TextInputType.text),
                    style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Nilai Atribut (${row.type.displayName})',
                      labelStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                      errorText: row.valueError,
                      errorMaxLines: 2,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                        borderSide: const BorderSide(color: Color(0xFF10B981)),
                      ),
                    ),
                    onChanged: (_) {
                      if (row.valueError != null) {
                        setState(() => row.valueError = null);
                      }
                    },
                  ),
                ),
                if (row.type == AttributeType.date) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.calendar_month, color: Color(0xFF0284C7), size: 22),
                    tooltip: 'Pilih Tanggal',
                    onPressed: () => _selectDate(context, row),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
