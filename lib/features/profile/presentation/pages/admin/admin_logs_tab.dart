import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'admin_excel_table.dart';
import 'admin_shared_widgets.dart';

/// Admin System & Activity Logs Tab — server-side paginated, searchable,
/// categorized & date-filtered audit trail with full JSON inspector modal.
class AdminLogsTab extends StatefulWidget {
  const AdminLogsTab({super.key});

  @override
  State<AdminLogsTab> createState() => _AdminLogsTabState();
}

class _AdminLogsTabState extends State<AdminLogsTab> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  static const List<String> _categories = [
    'all',
    'auth',
    'wallet',
    'bills',
    'transfers',
    'budgets',
    'bulk_sub',
    'support',
    'kyc',
    'admin',
    'pricing',
    'security',
    'system',
  ];

  static const List<String> _severities = [
    'all',
    'info',
    'success',
    'warning',
    'error',
    'critical',
  ];

  static const List<String> _roles = [
    'all',
    'user',
    'support',
    'accountant',
    'admin',
    'system',
  ];

  String _category = 'all';
  String _severity = 'all';
  String _role = 'all';
  String _datePreset = '7d'; // 'all' | 'today' | '24h' | '7d' | '30d' | 'custom'
  DateTimeRange? _customRange;

  static const int _pageSize = 50;
  int _pageOffset = 0;

  bool _isLoading = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  int _totalCount = 0;
  int _errorCount = 0;
  int _securityCount = 0;
  int _supportCount = 0;

  @override
  void initState() {
    super.initState();
    _fetchLogs(resetPage: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?) _resolvedDates() {
    final now = DateTime.now();
    switch (_datePreset) {
      case 'today':
        return (DateTime(now.year, now.month, now.day), now);
      case '24h':
        return (now.subtract(const Duration(hours: 24)), now);
      case '7d':
        return (now.subtract(const Duration(days: 7)), now);
      case '30d':
        return (now.subtract(const Duration(days: 30)), now);
      case 'custom':
        if (_customRange == null) return (null, null);
        final start = DateTime(
          _customRange!.start.year,
          _customRange!.start.month,
          _customRange!.start.day,
        );
        final end = DateTime(
          _customRange!.end.year,
          _customRange!.end.month,
          _customRange!.end.day,
          23,
          59,
          59,
        );
        return (start, end);
      default:
        return (null, null);
    }
  }

  Future<void> _fetchLogs({bool resetPage = false}) async {
    if (resetPage) _pageOffset = 0;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final (from, to) = _resolvedDates();
    try {
      final res = await SupabaseService.client.rpc('get_activity_logs', params: {
        'p_search': _searchController.text.trim(),
        'p_category': _category,
        'p_severity': _severity,
        'p_actor_role': _role,
        'p_date_from': from?.toUtc().toIso8601String(),
        'p_date_to': to?.toUtc().toIso8601String(),
        'p_limit': _pageSize,
        'p_offset': _pageOffset,
      });
      if (!mounted) return;
      if (res is Map) {
        final rawRows = res['rows'];
        setState(() {
          _rows = rawRows is List
              ? rawRows.map((e) => Map<String, dynamic>.from(e as Map)).toList()
              : [];
          _totalCount = (res['total_count'] as num?)?.toInt() ?? 0;
          _errorCount = (res['error_count'] as num?)?.toInt() ?? 0;
          _securityCount = (res['security_count'] as num?)?.toInt() ?? 0;
          _supportCount = (res['support_count'] as num?)?.toInt() ?? 0;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load activity logs: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025, 1, 1),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 7)),
            end: now,
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _datePreset = 'custom';
      });
      _fetchLogs(resetPage: true);
    }
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _fetchLogs(resetPage: true);
    });
  }

  Color _severityColor(String sev, AdminTablePalette p) {
    switch (sev.toLowerCase()) {
      case 'success':
        return p.emerald;
      case 'warning':
        return p.amberMuted;
      case 'error':
      case 'critical':
        return p.redMuted;
      default:
        return p.blueMuted;
    }
  }

  Color _categoryColor(String cat, AdminTablePalette p) {
    switch (cat.toLowerCase()) {
      case 'security':
        return p.redMuted;
      case 'support':
        return p.purpleMuted;
      case 'pricing':
      case 'admin':
        return p.amberMuted;
      case 'bills':
      case 'wallet':
      case 'transfers':
        return p.emerald;
      default:
        return p.blueMuted;
    }
  }

  String _fmtTime(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'N/A';
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(dt.toLocal());
  }

  void _inspectLog(Map<String, dynamic> row) {
    final p = AdminTablePalette.of(context);
    final prettyMeta = const JsonEncoder.withIndent('  ').convert(row['metadata'] ?? {});
    final sev = (row['severity'] ?? 'info').toString();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            adminExcelPill(sev.toUpperCase(), _severityColor(sev, p)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                (row['action'] ?? 'event').toString(),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.titleColor),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              icon: Icon(LucideIcons.x, color: p.mutedColor, size: 18),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (row['summary'] ?? '').toString(),
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.titleColor),
                ),
                const SizedBox(height: 12),
                _metaLine('Timestamp', _fmtTime(row['created_at']), p),
                _metaLine('Category', (row['category'] ?? '').toString().toUpperCase(), p),
                _metaLine('Actor', '${row['actor_name'] ?? 'System'} (${row['actor_role'] ?? 'system'})', p),
                _metaLine('Source', (row['source'] ?? 'db_trigger').toString(), p),
                if (row['target_type'] != null || row['target_id'] != null)
                  _metaLine('Target', '${row['target_type'] ?? ''} : ${row['target_id'] ?? ''}', p),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('METADATA (JSON)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.mutedColor)),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: prettyMeta));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Log metadata copied!')),
                        );
                      },
                      icon: const Icon(LucideIcons.copy, size: 13),
                      label: const Text('Copy', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.inputFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.gridColor),
                  ),
                  child: SelectableText(
                    prettyMeta,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: p.titleColor),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _metaLine(String label, String value, AdminTablePalette p) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: TextStyle(fontSize: 11.5, color: p.mutedColor, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: SelectableText(value, style: TextStyle(fontSize: 12, color: p.titleColor, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;
    final pageNum = (_pageOffset ~/ _pageSize) + 1;
    final totalPages = _totalCount <= 0 ? 1 : ((_totalCount + _pageSize - 1) ~/ _pageSize);

    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'time',
        label: 'Timestamp',
        defaultWidth: 155,
        minWidth: 125,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (_, r, _, pal) => adminExcelText(_fmtTime(r['created_at']), color: pal.mutedColor, fontSize: 11, tabular: true),
      ),
      AdminExcelColumn(
        key: 'severity',
        label: 'Level',
        defaultWidth: 96,
        minWidth: 78,
        align: TextAlign.center,
        comparator: (a, b) => (a['severity'] ?? '').toString().compareTo((b['severity'] ?? '').toString()),
        cellBuilder: (_, r, _, pal) {
          final sev = (r['severity'] ?? 'info').toString();
          return adminExcelPill(sev.toUpperCase(), _severityColor(sev, pal));
        },
      ),
      AdminExcelColumn(
        key: 'category',
        label: 'Category',
        defaultWidth: 112,
        minWidth: 88,
        align: TextAlign.center,
        comparator: (a, b) => (a['category'] ?? '').toString().compareTo((b['category'] ?? '').toString()),
        cellBuilder: (_, r, _, pal) {
          final cat = (r['category'] ?? 'system').toString();
          return adminExcelPill(cat.toUpperCase(), _categoryColor(cat, pal));
        },
      ),
      AdminExcelColumn(
        key: 'actor',
        label: 'Actor',
        defaultWidth: 155,
        minWidth: 105,
        cellBuilder: (_, r, _, pal) => adminExcelText(
          '${r['actor_name'] ?? 'System'}',
          color: pal.titleColor,
          weight: FontWeight.w600,
        ),
      ),
      AdminExcelColumn(
        key: 'role',
        label: 'Role',
        defaultWidth: 98,
        minWidth: 78,
        cellBuilder: (_, r, _, pal) => adminExcelText(
          (r['actor_role'] ?? 'system').toString().toUpperCase(),
          color: pal.mutedColor,
          fontSize: 11,
        ),
      ),
      AdminExcelColumn(
        key: 'action',
        label: 'Action',
        defaultWidth: 185,
        minWidth: 120,
        cellBuilder: (_, r, _, pal) => adminExcelText(
          (r['action'] ?? '').toString(),
          color: pal.titleColor,
          monospace: true,
          fontSize: 11.2,
        ),
      ),
      AdminExcelColumn(
        key: 'summary',
        label: 'Summary',
        defaultWidth: 320,
        minWidth: 180,
        cellBuilder: (_, r, _, pal) => adminExcelText(
          (r['summary'] ?? '').toString(),
          color: pal.titleColor,
        ),
      ),
      AdminExcelColumn(
        key: 'source',
        label: 'Source',
        defaultWidth: 100,
        minWidth: 80,
        cellBuilder: (_, r, _, pal) => adminExcelText(
          (r['source'] ?? 'db_trigger').toString(),
          color: pal.mutedColor,
          fontSize: 11,
        ),
      ),
    ];

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // KPI Cards Row
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 720;
              final cards = [
                AdminMetricCard(
                  title: 'TOTAL EVENTS',
                  value: '$_totalCount',
                  subtitle: 'Matching active filters',
                  icon: LucideIcons.scrollText,
                  accentColor: p.blueMuted,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'ERRORS / CRITICAL',
                  value: '$_errorCount',
                  subtitle: 'Failed bills & alerts',
                  icon: LucideIcons.alertOctagon,
                  accentColor: p.redMuted,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'SECURITY EVENTS',
                  value: '$_securityCount',
                  subtitle: 'Risk flags & freezes',
                  icon: LucideIcons.shieldAlert,
                  accentColor: p.amberMuted,
                  isDark: isDark,
                ),
                AdminMetricCard(
                  title: 'SUPPORT ACTIONS',
                  value: '$_supportCount',
                  subtitle: 'Tickets, PIN unlocks & notes',
                  icon: LucideIcons.headphones,
                  accentColor: p.purpleMuted,
                  isDark: isDark,
                ),
              ];
              if (narrow) {
                return GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  mainAxisExtent: 86,
                  children: cards,
                );
              }
              return Row(
                children: [
                  for (int i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: SizedBox(height: 86, child: cards[i])),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Filter Toolbar
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.gridColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 260,
                      height: 38,
                      child: TextField(
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        style: TextStyle(fontSize: 12.5, color: p.titleColor),
                        decoration: InputDecoration(
                          hintText: 'Search action, actor, ref, summary...',
                          hintStyle: TextStyle(fontSize: 12, color: p.mutedColor),
                          prefixIcon: Icon(LucideIcons.search, size: 15, color: p.mutedColor),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: Icon(LucideIcons.x, size: 14, color: p.mutedColor),
                                  onPressed: () {
                                    _searchController.clear();
                                    _fetchLogs(resetPage: true);
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: p.inputFill,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: p.gridColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: p.gridColor),
                          ),
                        ),
                      ),
                    ),
                    _dropdown('Category', _category, _categories, p, (v) {
                      setState(() => _category = v);
                      _fetchLogs(resetPage: true);
                    }),
                    _dropdown('Level', _severity, _severities, p, (v) {
                      setState(() => _severity = v);
                      _fetchLogs(resetPage: true);
                    }),
                    _dropdown('Role', _role, _roles, p, (v) {
                      setState(() => _role = v);
                      _fetchLogs(resetPage: true);
                    }),
                    IconButton(
                      onPressed: () => _fetchLogs(),
                      tooltip: 'Refresh Logs',
                      icon: Icon(LucideIcons.refreshCw, size: 16, color: p.titleColor),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final preset in const [
                      ('today', 'Today'),
                      ('24h', 'Last 24h'),
                      ('7d', 'Last 7d'),
                      ('30d', 'Last 30d'),
                      ('all', 'All Time'),
                    ])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(preset.$2, style: const TextStyle(fontSize: 11)),
                        selected: _datePreset == preset.$1,
                        selectedColor: AppColors.primaryForest,
                        labelStyle: TextStyle(
                          color: _datePreset == preset.$1 ? Colors.white : p.titleColor,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) {
                          setState(() => _datePreset = preset.$1);
                          _fetchLogs(resetPage: true);
                        },
                      ),
                    ActionChip(
                      avatar: Icon(LucideIcons.calendarRange, size: 14, color: _datePreset == 'custom' ? Colors.white : p.emerald),
                      backgroundColor: _datePreset == 'custom' ? AppColors.primaryForest : p.inputFill,
                      label: Text(
                        _datePreset == 'custom' && _customRange != null
                            ? '${DateFormat('MMM d').format(_customRange!.start)} – ${DateFormat('MMM d').format(_customRange!.end)}'
                            : 'Custom Date',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _datePreset == 'custom' ? Colors.white : p.titleColor,
                        ),
                      ),
                      onPressed: _pickCustomDateRange,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: p.redMuted, fontSize: 12)),
          ],
          const SizedBox(height: 10),

          // Full-space Excel Table
          Expanded(
            child: AdminExcelTable<Map<String, dynamic>>(
              columns: columns,
              rows: _rows,
              isLoading: _isLoading,
              loadingText: 'Loading activity logs...',
              emptyText: 'No logs match the selected search and date filters.',
              footerSummary: 'Showing ${_rows.length} of $_totalCount server events',
              footerHint: 'Tap any log row to inspect full JSON metadata',
              onRowTap: _inspectLog,
              initialPageSize: 50,
              pageSizeOptions: const [25, 50, 100],
            ),
          ),

          // Server-side page bar
          if (totalPages > 1) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'Server Page $pageNum / $totalPages  ($_totalCount total)',
                  style: TextStyle(fontSize: 11.5, color: p.mutedColor, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _pageOffset > 0 && !_isLoading
                      ? () {
                          _pageOffset = (_pageOffset - _pageSize).clamp(0, _totalCount);
                          _fetchLogs();
                        }
                      : null,
                  icon: const Icon(LucideIcons.chevronLeft, size: 15),
                  label: const Text('Prev'),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: (_pageOffset + _pageSize) < _totalCount && !_isLoading
                      ? () {
                          _pageOffset += _pageSize;
                          _fetchLogs();
                        }
                      : null,
                  icon: const Icon(LucideIcons.chevronRight, size: 15),
                  label: const Text('Next'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _dropdown(
    String label,
    String value,
    List<String> items,
    AdminTablePalette p,
    ValueChanged<String> onChanged,
  ) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.inputFill,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.gridColor),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          dropdownColor: p.surface,
          style: TextStyle(fontSize: 12, color: p.titleColor, fontWeight: FontWeight.w600),
          items: items
              .map((v) => DropdownMenuItem(
                    value: v,
                    child: Text('$label: ${v == 'all' ? 'All' : v.toUpperCase()}'),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}
