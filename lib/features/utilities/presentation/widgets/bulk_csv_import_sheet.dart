import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/localization/locale_provider.dart';
import 'package:mspay/core/utils/bulk_csv_utils.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';

class BulkCsvImportOutcome {
  final bool createNewList;
  final String? newListName;
  final String providerCode;
  final String providerName;
  final List<ParsedCsvReceiver> receivers;

  const BulkCsvImportOutcome({
    required this.createNewList,
    this.newListName,
    required this.providerCode,
    required this.providerName,
    required this.receivers,
  });
}

class BulkCsvImportSheet extends StatefulWidget {
  final String serviceType;
  final String currentProviderCode;
  final String currentProviderName;
  final String? activeListName;
  final String? activeListProviderCode;
  final Set<String> existingIdentifiers;

  const BulkCsvImportSheet({
    super.key,
    required this.serviceType,
    required this.currentProviderCode,
    required this.currentProviderName,
    this.activeListName,
    this.activeListProviderCode,
    this.existingIdentifiers = const {},
  });

  static Future<BulkCsvImportOutcome?> show(
    BuildContext context, {
    required String serviceType,
    required String currentProviderCode,
    required String currentProviderName,
    String? activeListName,
    String? activeListProviderCode,
    Set<String> existingIdentifiers = const {},
  }) {
    return showModalBottomSheet<BulkCsvImportOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BulkCsvImportSheet(
        serviceType: serviceType,
        currentProviderCode: currentProviderCode,
        currentProviderName: currentProviderName,
        activeListName: activeListName,
        activeListProviderCode: activeListProviderCode,
        existingIdentifiers: existingIdentifiers,
      ),
    );
  }

  @override
  State<BulkCsvImportSheet> createState() => _BulkCsvImportSheetState();
}

class _BulkCsvImportSheetState extends State<BulkCsvImportSheet> {
  final _csvController = TextEditingController();
  final _listNameController = TextEditingController();

  bool _createNewList = true;
  bool _keepAllNetworks = true;
  bool _isPickingFile = false;
  String? _loadedFileName;
  CsvParseResult? _parsed;

  bool get _isPhoneService => widget.serviceType == 'Airtime' || widget.serviceType == 'Data';
  bool get _canAppendToCurrent => widget.activeListName != null;

  @override
  void initState() {
    super.initState();
    _createNewList = !_canAppendToCurrent;
    if (_isPhoneService && widget.activeListProviderCode != null && widget.activeListProviderCode != 'all') {
      _keepAllNetworks = false;
    }
  }

  @override
  void dispose() {
    _csvController.dispose();
    _listNameController.dispose();
    super.dispose();
  }

  void _reparse() {
    final text = _csvController.text;
    if (text.trim().isEmpty) {
      setState(() => _parsed = null);
      return;
    }
    String? restrictTo;
    if (_isPhoneService) {
      if (_createNewList) {
        restrictTo = _keepAllNetworks ? null : widget.currentProviderCode;
      } else {
        final targetCode = widget.activeListProviderCode ?? 'all';
        restrictTo = targetCode == 'all' ? null : targetCode;
      }
    }
    final existing = _createNewList ? const <String>{} : widget.existingIdentifiers;
    setState(() {
      _parsed = BulkCsvUtils.parseCsvReceivers(
        text,
        serviceType: widget.serviceType,
        restrictToProviderCode: restrictTo,
        existingIdentifiers: existing,
      );
    });
  }

  Future<void> _pickCsvFile() async {
    setState(() => _isPickingFile = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'txt'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not read file contents. Try pasting the CSV below.')),
          );
        }
        return;
      }
      final content = utf8.decode(bytes, allowMalformed: true);
      final baseName = file.name.replaceAll(RegExp(r'\.(csv|txt)$', caseSensitive: false), '').trim();
      setState(() {
        _loadedFileName = file.name;
        _csvController.text = content;
        if (_listNameController.text.trim().isEmpty && baseName.isNotEmpty) {
          _listNameController.text = baseName;
        }
      });
      _reparse();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('File import error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isPickingFile = false);
    }
  }

  void _copySample() {
    final sample = BulkCsvUtils.sampleCsvTemplate(widget.serviceType);
    Clipboard.setData(ClipboardData(text: sample));
    _csvController.text = sample;
    _loadedFileName = null;
    _reparse();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sample CSV copied & loaded into preview.')),
    );
  }

  void _confirmImport() {
    final parsed = _parsed;
    if (parsed == null || parsed.valid.isEmpty) return;

    if (_createNewList) {
      final name = _listNameController.text.trim();
      if (name.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a name for the new list.')),
        );
        return;
      }
      final pCode = (_isPhoneService && _keepAllNetworks) ? 'all' : widget.currentProviderCode;
      final pName = (_isPhoneService && _keepAllNetworks) ? 'All Networks' : widget.currentProviderName;
      Navigator.pop(
        context,
        BulkCsvImportOutcome(
          createNewList: true,
          newListName: name,
          providerCode: pCode,
          providerName: pName,
          receivers: parsed.valid,
        ),
      );
      return;
    }

    final targetCode = widget.activeListProviderCode ?? widget.currentProviderCode;
    final targetName = targetCode == 'all' ? 'All Networks' : NetworkPrefixUtils.providerDisplayName(targetCode);
    Navigator.pop(
      context,
      BulkCsvImportOutcome(
        createNewList: false,
        providerCode: targetCode,
        providerName: targetName,
        receivers: parsed.valid,
      ),
    );
  }

  Color _carrierColor(String code, bool isDark) {
    switch (code) {
      case 'mtn':
        return isDark ? const Color(0xFFFACC15) : const Color(0xFFB45309);
      case 'airtel':
        return isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      case 'glo':
        return isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
      case '9mobile':
        return isDark ? const Color(0xFF34D399) : const Color(0xFF0F766E);
      default:
        return isDark ? const Color(0xFFA8B6C0) : const Color(0xFF475569);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141B1F) : Colors.white;
    final surfaceAlt = isDark ? const Color(0xFF1C262B) : const Color(0xFFF4F7F6);
    final borderCol = isDark ? const Color(0xFF2D3A41) : const Color(0xFFD9E1E5);
    final primaryText = isDark ? const Color(0xFFF3F6F8) : const Color(0xFF0F172A);
    final secondaryText = isDark ? const Color(0xFFA8B6C0) : const Color(0xFF475569);
    final accentFg = isDark ? const Color(0xFF4ADE80) : AppColors.primaryForest;
    final accentTint = isDark ? const Color(0xFF1A3A2B) : const Color(0xFFE6F4ED);
    final dangerFg = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final warnFg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    final insets = MediaQuery.of(context).viewInsets;
    final maxH = MediaQuery.of(context).size.height * 0.90;
    final parsed = _parsed;

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 620, maxHeight: maxH),
          child: Container(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + insets.bottom),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: accentTint, borderRadius: BorderRadius.circular(11)),
                      child: Icon(LucideIcons.fileSpreadsheet, color: accentFg, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('csv_import_title'),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: primaryText),
                          ),
                          Text(
                            _isPhoneService
                                ? context.tr('csv_import_sub_phone')
                                : context.tr('csv_import_sub_other'),
                            style: TextStyle(fontSize: 11.5, color: secondaryText),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(LucideIcons.x, color: secondaryText),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_canAppendToCurrent) ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                showCheckmark: false,
                                selected: !_createNewList,
                                label: Text(context.tr('csv_add_to_list', {'name': widget.activeListName ?? ''})),
                                selectedColor: AppColors.primaryForest,
                                backgroundColor: surfaceAlt,
                                side: BorderSide(color: !_createNewList ? accentFg : borderCol),
                                labelStyle: TextStyle(
                                  color: !_createNewList ? Colors.white : primaryText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                                onSelected: (_) {
                                  setState(() => _createNewList = false);
                                  _reparse();
                                },
                              ),
                              ChoiceChip(
                                showCheckmark: false,
                                selected: _createNewList,
                                label: Text(context.tr('create_new_list')),
                                selectedColor: AppColors.primaryForest,
                                backgroundColor: surfaceAlt,
                                side: BorderSide(color: _createNewList ? accentFg : borderCol),
                                labelStyle: TextStyle(
                                  color: _createNewList ? Colors.white : primaryText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                                onSelected: (_) {
                                  setState(() => _createNewList = true);
                                  _reparse();
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],

                        if (_createNewList) ...[
                          TextField(
                            controller: _listNameController,
                            style: TextStyle(color: primaryText, fontWeight: FontWeight.w600),
                            decoration: InputDecoration(
                              labelText: context.tr('csv_list_name'),
                              hintText: 'e.g. All Staff Phones',
                              filled: true,
                              fillColor: surfaceAlt,
                              prefixIcon: Icon(LucideIcons.listPlus, color: accentFg, size: 19),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderCol)),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: accentFg, width: 1.6)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_isPhoneService)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: surfaceAlt,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: borderCol),
                              ),
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                value: _keepAllNetworks,
                                activeThumbColor: Colors.white,
                                activeTrackColor: const Color(0xFF16A34A),
                                title: Text(
                                  context.tr('csv_keep_all_nets'),
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: primaryText),
                                ),
                                subtitle: Text(
                                  _keepAllNetworks
                                      ? 'Accepts MTN, Airtel, Glo & 9mobile; Data will auto-filter by network.'
                                      : 'Only ${widget.currentProviderName} numbers will be imported.',
                                  style: TextStyle(fontSize: 11, color: secondaryText),
                                ),
                                onChanged: (v) {
                                  setState(() => _keepAllNetworks = v);
                                  _reparse();
                                },
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],

                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _isPickingFile ? null : _pickCsvFile,
                                icon: _isPickingFile
                                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(LucideIcons.upload, size: 17),
                                label: Text(
                                  _loadedFileName ?? context.tr('csv_upload_file'),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryForest,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: _copySample,
                              icon: Icon(LucideIcons.clipboardList, size: 16, color: accentFg),
                              label: Text(context.tr('csv_load_sample'), style: TextStyle(color: primaryText, fontWeight: FontWeight.w700)),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: surfaceAlt,
                                side: BorderSide(color: borderCol),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        Text(
                          'Or paste CSV / Excel rows directly:',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: secondaryText),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _csvController,
                          minLines: 4,
                          maxLines: 7,
                          style: TextStyle(fontSize: 12.5, color: primaryText, fontFamily: 'monospace'),
                          onChanged: (_) => _reparse(),
                          decoration: InputDecoration(
                            hintText: BulkCsvUtils.sampleCsvTemplate(widget.serviceType).trim(),
                            hintStyle: TextStyle(fontSize: 11.5, color: secondaryText.withValues(alpha: 0.6)),
                            filled: true,
                            fillColor: surfaceAlt,
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderCol)),
                            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: accentFg, width: 1.6)),
                          ),
                        ),

                        if (parsed != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: surfaceAlt,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: borderCol),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _statPill('${parsed.valid.length} Ready', accentFg),
                                    if (parsed.duplicateCount > 0)
                                      _statPill('${parsed.duplicateCount} Duplicates skipped', warnFg),
                                    if (parsed.invalidEntries.isNotEmpty)
                                      _statPill('${parsed.invalidEntries.length} Skipped', dangerFg),
                                  ],
                                ),
                                if (parsed.networkCounts.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: parsed.networkCounts.entries.map((e) {
                                      final col = _carrierColor(e.key, isDark);
                                      return Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: col.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: col.withValues(alpha: 0.4)),
                                        ),
                                        child: Text(
                                          '${NetworkPrefixUtils.providerDisplayName(e.key)}: ${e.value}',
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: col),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                                if (parsed.valid.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Preview (showing ${parsed.valid.length > 6 ? 6 : parsed.valid.length} of ${parsed.valid.length}):',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: secondaryText),
                                  ),
                                  const SizedBox(height: 6),
                                  for (final item in parsed.valid.take(6))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.label.isNotEmpty ? '${item.identifier} • ${item.label}' : item.identifier,
                                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: primaryText),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (item.detectedNetwork != null)
                                            Text(
                                              NetworkPrefixUtils.providerDisplayName(item.detectedNetwork!),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: _carrierColor(item.detectedNetwork!, isDark),
                                              ),
                                            ),
                                          if (item.meterType != null)
                                            Text(
                                              item.meterType!.toUpperCase(),
                                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: secondaryText),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                                if (parsed.invalidEntries.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'Skipped examples: ${parsed.invalidEntries.take(3).join(', ')}${parsed.invalidEntries.length > 3 ? '...' : ''}',
                                    style: TextStyle(fontSize: 11, color: dangerFg, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: (parsed == null || parsed.valid.isEmpty) ? null : _confirmImport,
                    icon: const Icon(LucideIcons.checkCircle2, size: 18),
                    label: Text(
                      parsed != null && parsed.valid.isNotEmpty
                          ? context.tr('csv_confirm_import', {'count': '${parsed.valid.length}'})
                          : context.tr('import_csv'),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: isDark ? const Color(0xFF223036) : Colors.grey.shade300,
                      disabledForegroundColor: secondaryText,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  Widget _statPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}
