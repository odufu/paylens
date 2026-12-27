import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/bulk_csv_utils.dart';
import 'package:mspay/core/utils/network_prefix_utils.dart';
import 'package:mspay/features/company/data/models/organization_model.dart';

/// Special Beneficiaries Tab for PayLenze Business:
/// Create & manage reusable lists of phone numbers (type, paste, or upload CSV),
/// electricity meters (with DisCo provider & prepaid/postpaid), and cable decoders.
/// Saves directly to `bulk_receiver_lists` / `bulk_receivers` so Bulk & Scheduled Subscriptions pick them up immediately!
class CompanyBeneficiariesTab extends StatefulWidget {
  final OrganizationModel org;
  final List<Map<String, dynamic>> lists;
  final bool isLoading;
  final bool isDark;
  final Future<void> Function() onRefresh;
  final void Function(String serviceType, String listId, {bool scheduleMode}) onUseListInBulk;

  const CompanyBeneficiariesTab({
    super.key,
    required this.org,
    required this.lists,
    required this.isLoading,
    required this.isDark,
    required this.onRefresh,
    required this.onUseListInBulk,
  });

  @override
  State<CompanyBeneficiariesTab> createState() => CompanyBeneficiariesTabState();
}

class CompanyBeneficiariesTabState extends State<CompanyBeneficiariesTab> {
  final _searchCtrl = TextEditingController();
  String _filterType = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Exposed so Dashboard quick action can open Create List directly.
  void openCreateListDialog({String initialServiceType = 'Airtime'}) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateOrAddBeneficiaryDialog(
        orgId: widget.org.id,
        initialServiceType: initialServiceType,
        isDark: widget.isDark,
        onSaved: widget.onRefresh,
      ),
    );
  }

  void _openManageListSheet(Map<String, dynamic> listRow) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDark ? const Color(0xFF161920) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _ManageListSheet(
        listRow: listRow,
        orgId: widget.org.id,
        isDark: widget.isDark,
        onChanged: widget.onRefresh,
        onUseListInBulk: widget.onUseListInBulk,
      ),
    );
  }

  Future<void> _deleteList(Map<String, dynamic> listRow) async {
    final name = listRow['name']?.toString() ?? 'this list';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Beneficiary List?'),
        content: Text('Delete "$name" and all saved entries inside it? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.errorRed, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SupabaseService.client.from('bulk_receiver_lists').delete().eq('id', listRow['id']);
      await widget.onRefresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "$name"'), backgroundColor: AppColors.primaryForest),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete list: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  IconData _serviceIcon(String service) {
    switch (service) {
      case 'Data':
        return LucideIcons.barChart2;
      case 'Electricity':
        return LucideIcons.zap;
      case 'Cable TV':
        return LucideIcons.tv;
      case 'Smile':
        return LucideIcons.wifi;
      default:
        return LucideIcons.smartphone;
    }
  }

  Color _serviceColor(String service) {
    switch (service) {
      case 'Data':
        return const Color(0xFF2563EB);
      case 'Electricity':
        return const Color(0xFFD97706);
      case 'Cable TV':
        return const Color(0xFFDC2626);
      case 'Smile':
        return const Color(0xFF0D9488);
      default:
        return const Color(0xFF16A34A);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.isDark ? const Color(0xFF161920) : Colors.white;
    final border = widget.isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = widget.isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = widget.isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.lists.where((l) {
      final st = (l['service_type'] ?? '').toString();
      if (_filterType == 'Phones' && st != 'Airtime' && st != 'Data') return false;
      if (_filterType == 'Electricity' && st != 'Electricity') return false;
      if (_filterType == 'Cable TV' && st != 'Cable TV') return false;
      if (q.isEmpty) return true;
      final name = (l['name'] ?? '').toString().toLowerCase();
      final prov = (l['provider_name'] ?? '').toString().toLowerCase();
      final receivers = (l['receivers'] as List<dynamic>? ?? []);
      final matchReceiver = receivers.any((r) {
        final m = r as Map<String, dynamic>;
        return (m['identifier'] ?? '').toString().toLowerCase().contains(q) ||
            (m['label'] ?? '').toString().toLowerCase().contains(q);
      });
      return name.contains(q) || prov.contains(q) || st.toLowerCase().contains(q) || matchReceiver;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header bar
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saved Beneficiary Lists', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor)),
                  Text(
                    'Create reusable lists of phone numbers, electricity meters & cable decoders — ready for Bulk & Scheduled runs.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: () => openCreateListDialog(initialServiceType: 'Airtime'),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('Create Beneficiary List', style: TextStyle(fontWeight: FontWeight.w800)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryForest,
                  foregroundColor: AppColors.accentLime,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Search + Type filter row
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search list, phone, meter or label...',
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    filled: true,
                    fillColor: surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: border)),
                  ),
                ),
              ),
              ...['All', 'Phones', 'Electricity', 'Cable TV'].map((f) {
                final selected = _filterType == f;
                final label = f == 'Phones' ? 'Phone Lists' : (f == 'Electricity' ? 'Electric Meters' : f);
                return ChoiceChip(
                  label: Text(label),
                  selected: selected,
                  onSelected: (_) => setState(() => _filterType = f),
                  selectedColor: AppColors.primaryForest,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.accentLime : titleColor,
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 12),

          // Content
          Expanded(
            child: widget.isLoading && widget.lists.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? _buildEmptyState(surface, border, titleColor, muted)
                    : LayoutBuilder(
                        builder: (_, c) {
                          final cols = c.maxWidth >= 980 ? 3 : (c.maxWidth >= 620 ? 2 : 1);
                          if (cols == 1) {
                            return ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => _buildListCard(filtered[i], surface, border, titleColor, muted),
                            );
                          }
                          return GridView.builder(
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              mainAxisExtent: 215,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) => _buildListCard(filtered[i], surface, border, titleColor, muted),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(Color surface, Color border, Color titleColor, Color muted) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.users, size: 40, color: AppColors.primaryForest),
            const SizedBox(height: 10),
            Text('No Beneficiary Lists Yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: titleColor)),
            const SizedBox(height: 6),
            Text(
              'Save staff phone numbers (type, paste, or CSV upload) or electricity meters with their DisCo providers to reuse in Bulk & Scheduled Subscriptions.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => openCreateListDialog(initialServiceType: 'Airtime'),
                  icon: const Icon(LucideIcons.smartphone, size: 15),
                  label: const Text('New Phone List'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: AppColors.accentLime),
                ),
                OutlinedButton.icon(
                  onPressed: () => openCreateListDialog(initialServiceType: 'Electricity'),
                  icon: const Icon(LucideIcons.zap, size: 15),
                  label: const Text('New Meter List'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListCard(Map<String, dynamic> row, Color surface, Color border, Color titleColor, Color muted) {
    final service = (row['service_type'] ?? 'Airtime').toString();
    final provName = (row['provider_name'] ?? 'All Networks').toString();
    final receivers = List<Map<String, dynamic>>.from(
      (row['receivers'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
    final icon = _serviceIcon(service);
    final color = _serviceColor(service);

    // Count carrier breakdown for phone lists
    final Map<String, int> netCounts = {};
    if (service == 'Airtime' || service == 'Data') {
      for (final r in receivers) {
        final net = NetworkPrefixUtils.detectNetworkCode(r['identifier']?.toString() ?? '');
        if (net != null) netCounts[net] = (netCounts[net] ?? 0) + 1;
      }
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['name']?.toString() ?? 'Untitled List',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: titleColor),
                    ),
                    Text(
                      '$service • $provName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(LucideIcons.moreVertical, size: 17, color: muted),
                onSelected: (v) {
                  if (v == 'manage') _openManageListSheet(row);
                  if (v == 'delete') _deleteList(row);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'manage', child: Text('Manage / Add Entries')),
                  PopupMenuItem(value: 'delete', child: Text('Delete List', style: TextStyle(color: AppColors.errorRed))),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              _chip('${receivers.length} ${service == 'Electricity' ? 'meter' : (service == 'Cable TV' ? 'decoder' : 'beneficiar')}${receivers.length == 1 ? (service == 'Airtime' || service == 'Data' ? 'y' : '') : (service == 'Airtime' || service == 'Data' ? 'ies' : 's')}', AppColors.primaryForest),
              ...netCounts.entries.take(3).map(
                    (e) => _chip('${NetworkPrefixUtils.providerDisplayName(e.key)}: ${e.value}', const Color(0xFF2563EB)),
                  ),
              if (service == 'Electricity' && receivers.isNotEmpty)
                _chip(
                  '${receivers.where((r) => (r['meter_type'] ?? 'prepaid') == 'prepaid').length} prepaid',
                  const Color(0xFFD97706),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (receivers.isNotEmpty)
            Text(
              receivers
                  .take(2)
                  .map((r) => '${r['identifier']}${(r['label'] ?? '').toString().isNotEmpty ? ' (${r['label']})' : ''}')
                  .join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: muted),
            ),
          const Spacer(),
          const Divider(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openManageListSheet(row),
                  icon: const Icon(LucideIcons.pencil, size: 13),
                  label: const Text('Edit', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 8)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => widget.onUseListInBulk(service, row['id'].toString(), scheduleMode: false),
                  icon: const Icon(LucideIcons.send, size: 13),
                  label: const Text('Bulk Run', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: AppColors.accentLime,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Schedule Subscription',
                onPressed: () => widget.onUseListInBulk(service, row['id'].toString(), scheduleMode: true),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.accentLime.withValues(alpha: 0.2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: Icon(LucideIcons.calendarClock, size: 16, color: widget.isDark ? AppColors.accentLime : AppColors.primaryForest),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: widget.isDark ? 0.22 : 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.2,
          fontWeight: FontWeight.w800,
          color: widget.isDark ? Colors.white : color,
        ),
      ),
    );
  }
}

class _CreateOrAddBeneficiaryDialog extends StatefulWidget {
  final String orgId;
  final String? existingListId;
  final String? existingListName;
  final String initialServiceType;
  final String? lockedProviderCode;
  final String? lockedProviderName;
  final Set<String> existingIdentifiers;
  final bool isDark;
  final Future<void> Function() onSaved;

  const _CreateOrAddBeneficiaryDialog({
    required this.orgId,
    this.existingListId,
    this.existingListName,
    this.initialServiceType = 'Airtime',
    this.lockedProviderCode,
    this.lockedProviderName,
    this.existingIdentifiers = const {},
    required this.isDark,
    required this.onSaved,
  });

  @override
  State<_CreateOrAddBeneficiaryDialog> createState() => _CreateOrAddBeneficiaryDialogState();
}

class _CreateOrAddBeneficiaryDialogState extends State<_CreateOrAddBeneficiaryDialog> {
  final _listNameCtrl = TextEditingController();
  final _singleIdCtrl = TextEditingController();
  final _singleLabelCtrl = TextEditingController();
  final _pasteCtrl = TextEditingController();

  late String _serviceType;
  String _providerCode = 'all';
  String _meterType = 'prepaid';
  int _inputMode = 0; // 0 = Type One-by-One, 1 = Paste / CSV
  bool _isSaving = false;
  bool _isPickingCsv = false;
  String? _csvFileName;
  String? _singleError;

  final List<ParsedCsvReceiver> _typedEntries = [];
  CsvParseResult? _parsedBatch;

  bool get _isAppend => widget.existingListId != null;
  bool get _isPhoneService => _serviceType == 'Airtime' || _serviceType == 'Data';

  @override
  void initState() {
    super.initState();
    _serviceType = widget.initialServiceType;
    _providerCode = widget.lockedProviderCode ?? _defaultProviderCode(_serviceType);
  }

  String _defaultProviderCode(String service) {
    if (service == 'Electricity') return 'abuja-electric';
    if (service == 'Cable TV') return 'dstv';
    return 'all';
  }

  String _providerDisplayName() {
    if (widget.lockedProviderName != null) return widget.lockedProviderName!;
    if (_serviceType == 'Electricity') {
      return OrganizationModel.electricityProviders[_providerCode] ?? _providerCode.toUpperCase();
    }
    if (_serviceType == 'Cable TV') {
      return OrganizationModel.cableProviders[_providerCode] ?? _providerCode.toUpperCase();
    }
    if (_providerCode == 'all') return 'All Networks';
    return NetworkPrefixUtils.providerDisplayName(_providerCode);
  }

  @override
  void dispose() {
    _listNameCtrl.dispose();
    _singleIdCtrl.dispose();
    _singleLabelCtrl.dispose();
    _pasteCtrl.dispose();
    super.dispose();
  }

  void _addSingleEntry() {
    final raw = _singleIdCtrl.text.trim();
    final label = _singleLabelCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _singleError = 'Enter a ${_isPhoneService ? 'phone number' : (_serviceType == 'Electricity' ? 'meter number' : 'smartcard/IUC')}.');
      return;
    }

    String normalizedId = raw;
    String? detected;
    if (_isPhoneService) {
      normalizedId = NetworkPrefixUtils.toLocalNumber(raw);
      if (normalizedId.length != 11 || !normalizedId.startsWith('0')) {
        setState(() => _singleError = 'Enter a valid 11-digit Nigerian phone number (e.g. 08031234567).');
        return;
      }
      detected = NetworkPrefixUtils.detectNetworkCode(normalizedId);
      if (detected == null) {
        setState(() => _singleError = 'Unrecognized Nigerian prefix (${normalizedId.substring(0, 4)}).');
        return;
      }
      if (_providerCode != 'all' && detected != _providerCode) {
        final detectedName = NetworkPrefixUtils.providerDisplayName(detected);
        final expectedName = NetworkPrefixUtils.providerDisplayName(_providerCode);
        setState(() => _singleError = 'This is $detectedName, not $expectedName. Switch provider to All Networks to mix carriers.');
        return;
      }
    } else if (_serviceType == 'Electricity') {
      final err = NetworkPrefixUtils.validateMeterNumber(raw);
      if (err != null) {
        setState(() => _singleError = err);
        return;
      }
      normalizedId = raw.replaceAll(RegExp(r'\D'), '');
    } else {
      normalizedId = raw.replaceAll(RegExp(r'\s'), '');
    }

    final duplicate = widget.existingIdentifiers.contains(normalizedId) ||
        _typedEntries.any((e) => e.identifier == normalizedId);
    if (duplicate) {
      setState(() => _singleError = '$normalizedId is already in this list.');
      return;
    }

    setState(() {
      _singleError = null;
      _typedEntries.add(
        ParsedCsvReceiver(
          identifier: normalizedId,
          label: label,
          meterType: _serviceType == 'Electricity' ? _meterType : null,
          detectedNetwork: detected,
        ),
      );
      _singleIdCtrl.clear();
      _singleLabelCtrl.clear();
    });
  }

  void _reparsePaste() {
    final text = _pasteCtrl.text;
    if (text.trim().isEmpty) {
      setState(() => _parsedBatch = null);
      return;
    }
    final restrict = _isPhoneService && _providerCode != 'all' ? _providerCode : null;
    final existing = <String>{
      ...widget.existingIdentifiers,
      ..._typedEntries.map((e) => e.identifier),
    };
    setState(() {
      _parsedBatch = BulkCsvUtils.parseCsvReceivers(
        text,
        serviceType: _serviceType,
        restrictToProviderCode: restrict,
        existingIdentifiers: existing,
      );
    });
  }

  Future<void> _pickCsvFile() async {
    setState(() => _isPickingCsv = true);
    try {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'txt'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final bytes = res.files.first.bytes;
      if (bytes == null || bytes.isEmpty) return;
      final content = utf8.decode(bytes, allowMalformed: true);
      setState(() {
        _csvFileName = res.files.first.name;
        _pasteCtrl.text = content;
        _inputMode = 1;
      });
      _reparsePaste();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read file: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isPickingCsv = false);
    }
  }

  Future<void> _save() async {
    final uid = SupabaseService.client.auth.currentUser?.id;
    if (uid == null) return;

    final entries = <ParsedCsvReceiver>[
      ..._typedEntries,
      if (_parsedBatch != null) ..._parsedBatch!.valid,
    ];
    if (!_isAppend && _listNameCtrl.text.trim().length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a list name (e.g. Sales Team or Branch Meters).'), backgroundColor: AppColors.errorRed),
      );
      return;
    }
    if (entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one beneficiary by typing, pasting, or uploading CSV.'), backgroundColor: AppColors.errorRed),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      String listId = widget.existingListId ?? '';
      if (!_isAppend) {
        final created = await SupabaseService.client
            .from('bulk_receiver_lists')
            .insert({
              'profile_id': uid,
              'organization_id': widget.orgId,
              'name': _listNameCtrl.text.trim(),
              'service_type': _serviceType,
              'provider_code': _providerCode,
              'provider_name': _providerDisplayName(),
            })
            .select('id')
            .single();
        listId = created['id'].toString();
      }

      // Chunk inserts for large CSV lists
      final rows = entries
          .map((e) => {
                'list_id': listId,
                'profile_id': uid,
                'identifier': e.identifier,
                'label': e.label,
                'meter_type': _serviceType == 'Electricity' ? (e.meterType ?? _meterType) : null,
              })
          .toList();
      for (int i = 0; i < rows.length; i += 200) {
        final chunk = rows.sublist(i, (i + 200).clamp(0, rows.length));
        await SupabaseService.client.from('bulk_receivers').insert(chunk);
      }

      await widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isAppend
                  ? 'Added ${entries.length} entries to ${widget.existingListName ?? 'list'}!'
                  : 'Saved "${_listNameCtrl.text.trim()}" with ${entries.length} entries!',
            ),
            backgroundColor: AppColors.successGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.isDark ? const Color(0xFF161920) : Colors.white;
    final border = widget.isDark ? const Color(0xFF262B36) : Colors.grey.shade300;
    final titleColor = widget.isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = widget.isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    final totalReady = _typedEntries.length + (_parsedBatch?.valid.length ?? 0);

    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
        child: Column(
          children: [
            // Title Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
              child: Row(
                children: [
                  const Icon(LucideIcons.listPlus, color: AppColors.primaryForest, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isAppend ? 'Add Entries — ${widget.existingListName}' : 'Create Beneficiary List',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: titleColor),
                    ),
                  ),
                  IconButton(onPressed: _isSaving ? null : () => Navigator.pop(context), icon: const Icon(LucideIcons.x, size: 18)),
                ],
              ),
            ),
            const Divider(height: 1),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_isAppend) ...[
                      TextField(
                        controller: _listNameCtrl,
                        decoration: InputDecoration(
                          labelText: 'List Name *',
                          hintText: _serviceType == 'Electricity'
                              ? 'e.g. Lagos Branch Meters'
                              : 'e.g. Sales Team / Riders / Church Media',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (_, c) {
                          final wide = c.maxWidth >= 460;
                          final svc = DropdownButtonFormField<String>(
                            initialValue: _serviceType,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Beneficiary Type',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'Airtime', child: Text('Phone List (Airtime & Data)')),
                              DropdownMenuItem(value: 'Data', child: Text('Phone List (Data Focus)')),
                              DropdownMenuItem(value: 'Electricity', child: Text('Electricity Meters')),
                              DropdownMenuItem(value: 'Cable TV', child: Text('Cable TV Decoders')),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _serviceType = v;
                                _providerCode = _defaultProviderCode(v);
                                _typedEntries.clear();
                                _parsedBatch = null;
                                _singleError = null;
                              });
                            },
                          );
                          final prov = DropdownButtonFormField<String>(
                            initialValue: _providerCode,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: _serviceType == 'Electricity' ? 'DisCo Provider' : (_serviceType == 'Cable TV' ? 'Cable Provider' : 'Mobile Network'),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            items: _serviceType == 'Electricity'
                                ? OrganizationModel.electricityProviders.entries
                                    .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                                    .toList()
                                : (_serviceType == 'Cable TV'
                                    ? OrganizationModel.cableProviders.entries
                                        .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                                        .toList()
                                    : const [
                                        DropdownMenuItem(value: 'all', child: Text('All Networks (Auto-Filter)')),
                                        DropdownMenuItem(value: 'mtn', child: Text('MTN Only')),
                                        DropdownMenuItem(value: 'airtel', child: Text('Airtel Only')),
                                        DropdownMenuItem(value: 'glo', child: Text('Glo Only')),
                                        DropdownMenuItem(value: '9mobile', child: Text('9mobile Only')),
                                      ]),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _providerCode = v;
                                _singleError = null;
                              });
                              _reparsePaste();
                            },
                          );
                          return wide
                              ? Row(children: [Expanded(child: svc), const SizedBox(width: 10), Expanded(child: prov)])
                              : Column(children: [svc, const SizedBox(height: 10), prov]);
                        },
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Input Mode Switcher
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Text('Type Entry'),
                            avatar: const Icon(LucideIcons.keyboard, size: 14),
                            selected: _inputMode == 0,
                            onSelected: (_) => setState(() => _inputMode = 0),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Text('Paste / Upload CSV'),
                            avatar: const Icon(LucideIcons.fileSpreadsheet, size: 14),
                            selected: _inputMode == 1,
                            onSelected: (_) => setState(() => _inputMode = 1),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    if (_inputMode == 0) ...[
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _singleIdCtrl,
                              keyboardType: TextInputType.number,
                              onSubmitted: (_) => _addSingleEntry(),
                              decoration: InputDecoration(
                                labelText: _isPhoneService ? 'Phone Number' : (_serviceType == 'Electricity' ? 'Meter Number' : 'Smartcard / IUC'),
                                hintText: _isPhoneService ? '08031234567' : (_serviceType == 'Electricity' ? '45012345678' : '1029384756'),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _singleLabelCtrl,
                              onSubmitted: (_) => _addSingleEntry(),
                              decoration: InputDecoration(
                                labelText: 'Label (optional)',
                                hintText: _serviceType == 'Electricity' ? 'Head Office' : 'Ada / Sales',
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_serviceType == 'Electricity') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Text('Meter Type:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted)),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('Prepaid'),
                              selected: _meterType == 'prepaid',
                              onSelected: (_) => setState(() => _meterType = 'prepaid'),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: const Text('Postpaid'),
                              selected: _meterType == 'postpaid',
                              onSelected: (_) => setState(() => _meterType = 'postpaid'),
                            ),
                          ],
                        ),
                      ],
                      if (_singleError != null) ...[
                        const SizedBox(height: 6),
                        Text(_singleError!, style: const TextStyle(fontSize: 11.5, color: AppColors.errorRed)),
                      ],
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ElevatedButton.icon(
                          onPressed: _addSingleEntry,
                          icon: const Icon(LucideIcons.plus, size: 15),
                          label: const Text('Add to List'),
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                        ),
                      ),
                      if (_typedEntries.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _typedEntries.map((e) {
                            final net = e.detectedNetwork != null ? ' • ${NetworkPrefixUtils.providerDisplayName(e.detectedNetwork!)}' : '';
                            final mt = e.meterType != null ? ' • ${e.meterType}' : '';
                            return InputChip(
                              label: Text('${e.identifier}${e.label.isNotEmpty ? ' (${e.label})' : ''}$net$mt', style: const TextStyle(fontSize: 11.5)),
                              onDeleted: () => setState(() => _typedEntries.remove(e)),
                            );
                          }).toList(),
                        ),
                      ],
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            onPressed: _isPickingCsv ? null : _pickCsvFile,
                            icon: const Icon(LucideIcons.upload, size: 15),
                            label: Text(_csvFileName != null ? 'Loaded: $_csvFileName' : 'Upload CSV / TXT'),
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              final tpl = BulkCsvUtils.sampleCsvTemplate(_serviceType);
                              Clipboard.setData(ClipboardData(text: tpl));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Sample CSV template copied!')),
                              );
                            },
                            icon: const Icon(LucideIcons.copy, size: 14),
                            label: const Text('Copy Sample CSV'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _pasteCtrl,
                        maxLines: 6,
                        onChanged: (_) => _reparsePaste(),
                        decoration: InputDecoration(
                          labelText: 'Paste Numbers / CSV Rows',
                          alignLabelWithHint: true,
                          hintText: BulkCsvUtils.sampleCsvTemplate(_serviceType),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                      ),
                      if (_parsedBatch != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.primaryForest.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: border),
                          ),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              Text('${_parsedBatch!.valid.length} valid', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.successGreen)),
                              if (_parsedBatch!.duplicateCount > 0)
                                Text('${_parsedBatch!.duplicateCount} duplicates skipped', style: TextStyle(fontSize: 12, color: muted)),
                              if (_parsedBatch!.invalidEntries.isNotEmpty)
                                Text('${_parsedBatch!.invalidEntries.length} invalid skipped', style: const TextStyle(fontSize: 12, color: AppColors.errorRed)),
                              ..._parsedBatch!.networkCounts.entries.map(
                                (e) => Text('${NetworkPrefixUtils.providerDisplayName(e.key)}: ${e.value}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: titleColor)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),

            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Text('$totalReady ready to save', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: muted)),
                  const Spacer(),
                  TextButton(onPressed: _isSaving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accentLime))
                        : const Icon(LucideIcons.save, size: 15),
                    label: Text(_isAppend ? 'Add Entries' : 'Save List', style: const TextStyle(fontWeight: FontWeight.w900)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: AppColors.accentLime,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManageListSheet extends StatefulWidget {
  final Map<String, dynamic> listRow;
  final String orgId;
  final bool isDark;
  final Future<void> Function() onChanged;
  final void Function(String serviceType, String listId, {bool scheduleMode}) onUseListInBulk;

  const _ManageListSheet({
    required this.listRow,
    required this.orgId,
    required this.isDark,
    required this.onChanged,
    required this.onUseListInBulk,
  });

  @override
  State<_ManageListSheet> createState() => _ManageListSheetState();
}

class _ManageListSheetState extends State<_ManageListSheet> {
  late List<Map<String, dynamic>> _receivers;

  @override
  void initState() {
    super.initState();
    _receivers = List<Map<String, dynamic>>.from(
      (widget.listRow['receivers'] as List<dynamic>? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
  }

  Future<void> _removeReceiver(Map<String, dynamic> r) async {
    try {
      await SupabaseService.client.from('bulk_receivers').delete().eq('id', r['id']);
      setState(() => _receivers.removeWhere((x) => x['id'] == r['id']));
      await widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = (widget.listRow['service_type'] ?? 'Airtime').toString();
    final provName = (widget.listRow['provider_name'] ?? 'All Networks').toString();
    final titleColor = widget.isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final muted = widget.isDark ? const Color(0xFF949DAA) : AppColors.textGrey;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.listRow['name']?.toString() ?? 'Beneficiaries', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: titleColor)),
                      Text('$service • $provName • ${_receivers.length} entries', style: TextStyle(fontSize: 12, color: muted)),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _CreateOrAddBeneficiaryDialog(
                        orgId: widget.orgId,
                        existingListId: widget.listRow['id'].toString(),
                        existingListName: widget.listRow['name']?.toString() ?? 'List',
                        initialServiceType: service,
                        lockedProviderCode: widget.listRow['provider_code']?.toString(),
                        lockedProviderName: provName,
                        existingIdentifiers: _receivers.map((r) => r['identifier'].toString()).toSet(),
                        isDark: widget.isDark,
                        onSaved: widget.onChanged,
                      ),
                    );
                  },
                  icon: const Icon(LucideIcons.plus, size: 15),
                  label: const Text('Add More'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: AppColors.accentLime),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onUseListInBulk(service, widget.listRow['id'].toString(), scheduleMode: false);
                    },
                    icon: const Icon(LucideIcons.send, size: 15),
                    label: const Text('Use in Bulk Sub'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onUseListInBulk(service, widget.listRow['id'].toString(), scheduleMode: true);
                    },
                    icon: const Icon(LucideIcons.calendarClock, size: 15),
                    label: const Text('Schedule Run'),
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Expanded(
              child: _receivers.isEmpty
                  ? Center(child: Text('No entries saved in this list yet.', style: TextStyle(color: muted)))
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: _receivers.length,
                      itemBuilder: (_, i) {
                        final r = _receivers[i];
                        final idStr = r['identifier']?.toString() ?? '';
                        final detected = (service == 'Airtime' || service == 'Data')
                            ? NetworkPrefixUtils.detectNetworkCode(idStr)
                            : null;
                        final meta = detected != null
                            ? NetworkPrefixUtils.providerDisplayName(detected)
                            : (r['meter_type']?.toString().toUpperCase() ?? provName);
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: AppColors.primaryForest.withValues(alpha: 0.12),
                            child: Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primaryForest)),
                          ),
                          title: Text(idStr, style: TextStyle(fontWeight: FontWeight.w700, color: titleColor)),
                          subtitle: Text('${(r['label'] ?? '').toString().isNotEmpty ? '${r['label']} • ' : ''}$meta', style: TextStyle(fontSize: 11.5, color: muted)),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            onPressed: () => _removeReceiver(r),
                            icon: const Icon(LucideIcons.trash2, size: 16, color: AppColors.errorRed),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
