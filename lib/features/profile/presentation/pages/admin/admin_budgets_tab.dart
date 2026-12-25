import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_excel_table.dart';
import 'admin_shared_widgets.dart';

/// Admin tab for inspecting and managing user locked budgets and scheduled bulk subscriptions.
class AdminBudgetsTab extends StatefulWidget {
  final List<Map<String, dynamic>> allBudgets;
  final List<Map<String, dynamic>> scheduledBulkSubs;
  final List<Map<String, dynamic>> registeredUsers;
  final bool isLoading;
  final Future<void> Function() onRefresh;

  const AdminBudgetsTab({
    super.key,
    required this.allBudgets,
    required this.scheduledBulkSubs,
    required this.registeredUsers,
    required this.isLoading,
    required this.onRefresh,
  });

  @override
  State<AdminBudgetsTab> createState() => _AdminBudgetsTabState();
}

class _AdminBudgetsTabState extends State<AdminBudgetsTab> {
  final TextEditingController _searchController = TextEditingController();
  int _subViewIndex = 0; // 0 = Locked Budgets, 1 = Scheduled Bulk Runs
  String _statusFilter = 'All';
  String _serviceFilter = 'All';
  bool _isRunningScheduler = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Map<String, Map<String, dynamic>> get _userById {
    final map = <String, Map<String, dynamic>>{};
    for (final u in widget.registeredUsers) {
      final id = (u['id'] ?? '').toString();
      if (id.isNotEmpty) map[id] = u;
    }
    return map;
  }

  Map<String, Map<String, dynamic>> get _budgetById {
    final map = <String, Map<String, dynamic>>{};
    for (final b in widget.allBudgets) {
      final id = (b['id'] ?? '').toString();
      if (id.isNotEmpty) map[id] = b;
    }
    return map;
  }

  String _userName(Map<String, dynamic> row, Map<String, Map<String, dynamic>> users) {
    final pid = (row['profile_id'] ?? '').toString();
    final u = users[pid];
    final name = (u?['full_name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    if (pid.length > 8) return 'User ${pid.substring(0, 8)}';
    return 'Unknown';
  }

  String _userPhone(Map<String, dynamic> row, Map<String, Map<String, dynamic>> users) {
    final pid = (row['profile_id'] ?? '').toString();
    final u = users[pid];
    final phone = (u?['phone'] ?? '').toString().trim();
    return phone.isNotEmpty ? phone : '—';
  }

  DateTime? _parseLocal(dynamic raw) {
    if (raw == null) return null;
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    return DateTime.tryParse(str)?.toLocal();
  }

  String _formatDateTime(dynamic raw) {
    final l = _parseLocal(raw);
    if (l == null) return '—';
    final hour12 = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final ampm = l.hour >= 12 ? 'PM' : 'AM';
    final mm = l.month.toString().padLeft(2, '0');
    final dd = l.day.toString().padLeft(2, '0');
    final min = l.minute.toString().padLeft(2, '0');
    return '${l.year}-$mm-$dd $hour12:$min $ampm';
  }

  String _relativeSchedule(dynamic raw, {required bool active}) {
    if (!active) return '';
    final dt = _parseLocal(raw);
    if (dt == null) return '';
    final diff = dt.difference(DateTime.now());
    if (diff.isNegative) {
      final overdue = diff.abs();
      if (overdue.inMinutes < 60) return 'Overdue ${overdue.inMinutes}m';
      if (overdue.inHours < 24) return 'Overdue ${overdue.inHours}h';
      return 'Overdue ${overdue.inDays}d';
    }
    if (diff.inMinutes < 1) return 'Due now';
    if (diff.inMinutes < 60) return 'In ${diff.inMinutes}m';
    if (diff.inHours < 24) return 'In ${diff.inHours}h ${diff.inMinutes % 60}m';
    return 'In ${diff.inDays}d';
  }

  bool _isOverdueBudget(Map<String, dynamic> b) {
    final status = (b['status'] ?? '').toString().toLowerCase();
    if (status != 'active' || b['is_automatic'] != true) return false;
    final dt = _parseLocal(b['next_run_date']);
    return dt != null && dt.isBefore(DateTime.now());
  }

  bool _isOverdueBulk(Map<String, dynamic> s) {
    final status = (s['status'] ?? '').toString().toLowerCase();
    if (status != 'active') return false;
    final dt = _parseLocal(s['next_run_date']);
    return dt != null && dt.isBefore(DateTime.now());
  }

  bool _hasError(Map<String, dynamic> row) {
    return (row['last_error'] ?? '').toString().trim().isNotEmpty;
  }

  Color _statusColor(String status, bool overdue, bool hasErr, AdminTablePalette p) {
    final s = status.toLowerCase();
    if (s == 'completed' || s == 'fulfilled') return p.emerald;
    if (s == 'cancelled' || s == 'unlocked' || s == 'released') return p.mutedColor;
    if (s == 'paused') return p.amberMuted;
    if (s == 'active') {
      if (hasErr) return p.redMuted;
      if (overdue) return p.amberMuted;
      return p.blueMuted;
    }
    return p.mutedColor;
  }

  String _statusLabel(String status, bool overdue, bool hasErr, {bool isManual = false}) {
    final s = status.toLowerCase();
    if (s == 'active') {
      if (hasErr) return 'ERROR';
      if (overdue) return 'OVERDUE';
      if (isManual) return 'MANUAL HOLD';
      return 'SCHEDULED';
    }
    if (s == 'completed' || s == 'fulfilled') return 'COMPLETED';
    if (s == 'cancelled' || s == 'unlocked' || s == 'released') return 'CLEARED';
    if (s == 'paused') return 'PAUSED';
    return s.toUpperCase();
  }

  String _providerLabel(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '—';
    if (s.toLowerCase() == 'all') return 'All Networks';
    return s.toUpperCase();
  }

  String _extractSchedulerSummary(dynamic data) {
    if (data is Map) {
      final b = data['budgets'];
      final s = data['bulk_schedules'];
      final bDone = b is Map ? (b['processed'] ?? b['claimed'] ?? 0) : 0;
      final bOk = b is Map ? (b['succeeded'] ?? 0) : 0;
      final bFail = b is Map ? (b['failed'] ?? 0) : 0;
      final sDone = s is Map ? (s['processed'] ?? s['claimed'] ?? 0) : 0;
      final sOk = s is Map ? (s['succeeded'] ?? 0) : 0;
      final sFail = s is Map ? (s['failed'] ?? 0) : 0;
      return 'Budgets: $bOk ok / $bFail failed ($bDone claimed) • Bulk: $sOk ok / $sFail failed ($sDone claimed)';
    }
    return 'Scheduler run completed.';
  }

  Future<void> _invokeSchedulerNow({String? contextLabel}) async {
    if (_isRunningScheduler) return;
    setState(() => _isRunningScheduler = true);
    try {
      final res = await SupabaseService.client.functions.invoke(
        'run-scheduled-subscriptions',
        body: const <String, dynamic>{},
      );
      await widget.onRefresh();
      if (!mounted) return;
      final summary = _extractSchedulerSummary(res.data);
      final ok = res.status >= 200 && res.status < 300;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(contextLabel != null ? '$contextLabel — $summary' : summary),
          backgroundColor: ok ? AppColors.successGreen : AppColors.errorRed,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Scheduler trigger failed: $e'),
          backgroundColor: AppColors.errorRed,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) setState(() => _isRunningScheduler = false);
    }
  }

  Future<DateTime?> _pickScheduleDateTime(BuildContext context, DateTime initialLocal) async {
    final now = DateTime.now();
    final safeInit = initialLocal.isBefore(now) ? now.add(const Duration(minutes: 5)) : initialLocal;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: safeInit,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (pickedDate == null || !context.mounted) return null;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(safeInit),
    );
    if (pickedTime == null) return null;

    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
  }

  Future<bool> _confirmAction(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        content: Text(message, style: const TextStyle(fontSize: 13.5, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: destructive ? AppColors.errorRed : AppColors.primaryForest,
              foregroundColor: Colors.white,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.errorRed : AppColors.successGreen,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  List<Map<String, dynamic>> _filterBudgets(Map<String, Map<String, dynamic>> users) {
    final q = _searchController.text.trim().toLowerCase();
    return widget.allBudgets.where((b) {
      final status = (b['status'] ?? '').toString().toLowerCase();
      final overdue = _isOverdueBudget(b);
      final hasErr = _hasError(b);
      final service = (b['service_type'] ?? '').toString().toLowerCase();

      if (_statusFilter == 'Active' && status != 'active') return false;
      if (_statusFilter == 'Overdue' && !overdue) return false;
      if (_statusFilter == 'Errors' && !hasErr) return false;
      if (_statusFilter == 'Paused' && !(status == 'active' && b['is_automatic'] != true)) return false;
      if (_statusFilter == 'Completed' && status != 'completed' && status != 'fulfilled') return false;
      if (_statusFilter == 'Cancelled' && status != 'cancelled' && status != 'unlocked' && status != 'released') return false;
      if (_serviceFilter != 'All' && service != _serviceFilter.toLowerCase()) return false;

      if (q.isEmpty) return true;
      final hay = [
        b['id'],
        b['title'],
        b['service_type'],
        b['provider_name'],
        b['target'],
        b['variation_code'],
        b['last_error'],
        _userName(b, users),
        _userPhone(b, users),
      ].map((e) => (e ?? '').toString().toLowerCase()).join(' ');
      return hay.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> _filterBulkSubs(Map<String, Map<String, dynamic>> users) {
    final q = _searchController.text.trim().toLowerCase();
    return widget.scheduledBulkSubs.where((s) {
      final status = (s['status'] ?? '').toString().toLowerCase();
      final overdue = _isOverdueBulk(s);
      final hasErr = _hasError(s);
      final service = (s['service_type'] ?? '').toString().toLowerCase();

      if (_statusFilter == 'Active' && status != 'active') return false;
      if (_statusFilter == 'Overdue' && !overdue) return false;
      if (_statusFilter == 'Errors' && !hasErr) return false;
      if (_statusFilter == 'Paused' && status != 'paused') return false;
      if (_statusFilter == 'Completed' && status != 'completed') return false;
      if (_statusFilter == 'Cancelled' && status != 'cancelled') return false;
      if (_serviceFilter != 'All' && service != _serviceFilter.toLowerCase()) return false;

      if (q.isEmpty) return true;
      final hay = [
        s['id'],
        s['title'],
        s['service_type'],
        s['provider_code'],
        s['package_name'],
        s['variation_code'],
        s['last_error'],
        _userName(s, users),
        _userPhone(s, users),
      ].map((e) => (e ?? '').toString().toLowerCase()).join(' ');
      return hay.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final users = _userById;
    final budgetsMap = _budgetById;

    // KPI aggregations
    double totalLockedEscrow = 0.0;
    int activeBudgetCount = 0;
    int autoScheduledCount = 0;
    int overdueCount = 0;
    int errorCount = 0;
    int completedCount = 0;
    int cancelledCount = 0;

    for (final b in widget.allBudgets) {
      final st = (b['status'] ?? '').toString().toLowerCase();
      final amt = (b['amount'] as num?)?.toDouble() ?? 0.0;
      if (_hasError(b) && st == 'active') errorCount++;
      if (st == 'active') {
        activeBudgetCount++;
        totalLockedEscrow += amt;
        if (b['is_automatic'] == true) {
          autoScheduledCount++;
          if (_isOverdueBudget(b)) overdueCount++;
        }
      } else if (st == 'completed' || st == 'fulfilled') {
        completedCount++;
      } else if (st == 'cancelled' || st == 'unlocked' || st == 'released') {
        cancelledCount++;
      }
    }

    int activeBulkCount = 0;
    int pausedBulkCount = 0;
    for (final s in widget.scheduledBulkSubs) {
      final st = (s['status'] ?? '').toString().toLowerCase();
      if (_hasError(s) && (st == 'active' || st == 'paused')) errorCount++;
      if (st == 'active') {
        activeBulkCount++;
        if (_isOverdueBulk(s)) overdueCount++;
      } else if (st == 'paused') {
        pausedBulkCount++;
      } else if (st == 'completed') {
        completedCount++;
      } else if (st == 'cancelled') {
        cancelledCount++;
      }
    }

    final filteredBudgets = _filterBudgets(users);
    final filteredBulk = _filterBulkSubs(users);

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // KPI Summary Row
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 1250 ? 6 : (w >= 760 ? 3 : 2);
              const spacing = 10.0;
              final itemW = (w - spacing * (cols - 1)) / cols;
              final cards = [
                AdminMetricCard(
                  title: 'LOCKED ESCROW',
                  value: CurrencyFormatter.format(totalLockedEscrow),
                  subtitle: '$activeBudgetCount active holds',
                  icon: LucideIcons.lock,
                  accentColor: p.emerald,
                  isDark: p.isDark,
                ),
                AdminMetricCard(
                  title: 'ACTIVE BUDGETS',
                  value: '$activeBudgetCount',
                  subtitle: '${widget.allBudgets.length} total recorded',
                  icon: LucideIcons.wallet,
                  accentColor: p.blueMuted,
                  isDark: p.isDark,
                ),
                AdminMetricCard(
                  title: 'AUTO-SCHEDULED',
                  value: '$autoScheduledCount',
                  subtitle: overdueCount > 0 ? '$overdueCount overdue' : 'All on schedule',
                  icon: LucideIcons.calendarClock,
                  accentColor: overdueCount > 0 ? p.amberMuted : p.emerald,
                  isDark: p.isDark,
                ),
                AdminMetricCard(
                  title: 'BULK SCHEDULES',
                  value: '$activeBulkCount',
                  subtitle: '${widget.scheduledBulkSubs.length} total lists',
                  icon: LucideIcons.layers,
                  accentColor: p.purpleMuted,
                  isDark: p.isDark,
                ),
                AdminMetricCard(
                  title: 'FAILED / PAUSED',
                  value: '${errorCount + pausedBulkCount}',
                  subtitle: '$errorCount errors • $pausedBulkCount paused',
                  icon: LucideIcons.triangleAlert,
                  accentColor: errorCount > 0 ? p.redMuted : p.amberMuted,
                  isDark: p.isDark,
                ),
                AdminMetricCard(
                  title: 'CLEARED / DONE',
                  value: '${completedCount + cancelledCount}',
                  subtitle: '$completedCount done • $cancelledCount cleared',
                  icon: LucideIcons.circleCheck,
                  accentColor: p.emerald,
                  isDark: p.isDark,
                ),
              ];
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: cards.map((c) => SizedBox(width: itemW, child: c)).toList(),
              );
            },
          ),
          const SizedBox(height: 14),

          // Sub-view chips + Filters + Trigger Button
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.gridColor),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildSubViewChip(
                      label: 'Locked Budgets (${widget.allBudgets.length})',
                      icon: LucideIcons.lock,
                      selected: _subViewIndex == 0,
                      p: p,
                      onTap: () => setState(() => _subViewIndex = 0),
                    ),
                    _buildSubViewChip(
                      label: 'Scheduled Bulk Runs (${widget.scheduledBulkSubs.length})',
                      icon: LucideIcons.layers,
                      selected: _subViewIndex == 1,
                      p: p,
                      onTap: () => setState(() => _subViewIndex = 1),
                    ),
                    adminTableSearchField(
                      controller: _searchController,
                      hint: 'Search title, user, phone, target, error...',
                      p: p,
                      width: 260,
                      onChanged: () => setState(() {}),
                    ),
                    adminFilterDropdown<String>(
                      label: 'Status',
                      value: _statusFilter,
                      width: 138,
                      p: p,
                      items: const ['All', 'Active', 'Overdue', 'Errors', 'Paused', 'Completed', 'Cancelled']
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) => setState(() => _statusFilter = v ?? 'All'),
                    ),
                    adminFilterDropdown<String>(
                      label: 'Service',
                      value: _serviceFilter,
                      width: 138,
                      p: p,
                      items: const ['All', 'airtime', 'data', 'electricity', 'cable', 'betting', 'waec', 'jamb']
                          .map((s) => DropdownMenuItem(
                                value: s,
                                child: Text(s == 'All' ? 'All Services' : s.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _serviceFilter = v ?? 'All'),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: _isRunningScheduler
                      ? null
                      : () async {
                          final ok = await _confirmAction(
                            context,
                            title: 'Run Scheduled Subscriptions Now?',
                            message:
                                'This triggers the live server runner to execute any due automatic budgets and scheduled bulk runs immediately.',
                            confirmLabel: 'Run Due Jobs',
                          );
                          if (ok) {
                            await _invokeSchedulerNow(contextLabel: 'Manual runner trigger');
                          }
                        },
                  icon: _isRunningScheduler
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.play, size: 15),
                  label: Text(_isRunningScheduler ? 'Running...' : 'Run Due Now'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Full-space Excel Table
          Expanded(
            child: _subViewIndex == 0
                ? _buildBudgetsTable(filteredBudgets, users, p)
                : _buildBulkTable(filteredBulk, users, budgetsMap, p),
          ),
        ],
      ),
    );
  }

  Widget _buildSubViewChip({
    required String label,
    required IconData icon,
    required bool selected,
    required AdminTablePalette p,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryForest : p.inputFill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primaryForest : p.gridColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: selected ? Colors.white : p.mutedColor),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : p.titleColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBudgetsTable(
    List<Map<String, dynamic>> rows,
    Map<String, Map<String, dynamic>> users,
    AdminTablePalette p,
  ) {
    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'idx',
        label: '#',
        defaultWidth: 46,
        minWidth: 40,
        align: TextAlign.center,
        cellBuilder: (_, _, i, pal) =>
            adminExcelText('${i + 1}', color: pal.mutedColor, fontSize: 11.5, align: TextAlign.center),
      ),
      AdminExcelColumn(
        key: 'title',
        label: 'Budget Title',
        defaultWidth: 210,
        minWidth: 130,
        comparator: (a, b) => (a['title'] ?? '').toString().compareTo((b['title'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) =>
            adminExcelText((b['title'] ?? 'Budget').toString(), color: pal.titleColor, weight: FontWeight.w600),
      ),
      AdminExcelColumn(
        key: 'user',
        label: 'Customer',
        defaultWidth: 155,
        minWidth: 110,
        comparator: (a, b) => _userName(a, users).compareTo(_userName(b, users)),
        cellBuilder: (_, b, _, pal) => adminExcelText(_userName(b, users), color: pal.titleColor),
      ),
      AdminExcelColumn(
        key: 'phone',
        label: 'Phone',
        defaultWidth: 135,
        minWidth: 105,
        cellBuilder: (_, b, _, pal) => adminExcelText(_userPhone(b, users), color: pal.mutedColor, tabular: true),
      ),
      AdminExcelColumn(
        key: 'service',
        label: 'Service',
        defaultWidth: 105,
        minWidth: 80,
        align: TextAlign.center,
        comparator: (a, b) => (a['service_type'] ?? '').toString().compareTo((b['service_type'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) =>
            adminExcelPill((b['service_type'] ?? '—').toString().toUpperCase(), pal.blueMuted),
      ),
      AdminExcelColumn(
        key: 'provider',
        label: 'Provider',
        defaultWidth: 105,
        minWidth: 80,
        comparator: (a, b) => (a['provider_name'] ?? '').toString().compareTo((b['provider_name'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) => adminExcelText(_providerLabel(b['provider_name']), color: pal.titleColor),
      ),
      AdminExcelColumn(
        key: 'target',
        label: 'Target',
        defaultWidth: 135,
        minWidth: 100,
        cellBuilder: (_, b, _, pal) =>
            adminExcelText((b['target'] ?? '—').toString(), color: pal.mutedColor, tabular: true),
      ),
      AdminExcelColumn(
        key: 'amount',
        label: 'Locked Escrow',
        defaultWidth: 125,
        minWidth: 96,
        align: TextAlign.right,
        comparator: (a, b) =>
            ((a['amount'] as num?)?.toDouble() ?? 0).compareTo((b['amount'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, b, _, pal) => adminExcelText(
          CurrencyFormatter.format((b['amount'] as num?)?.toDouble() ?? 0),
          color: pal.emerald,
          weight: FontWeight.w700,
          tabular: true,
          align: TextAlign.right,
        ),
      ),
      AdminExcelColumn(
        key: 'mode',
        label: 'Mode',
        defaultWidth: 92,
        minWidth: 74,
        align: TextAlign.center,
        comparator: (a, b) => (a['is_automatic'] == true ? 1 : 0).compareTo(b['is_automatic'] == true ? 1 : 0),
        cellBuilder: (_, b, _, pal) => adminExcelPill(
          b['is_automatic'] == true ? 'AUTO' : 'MANUAL',
          b['is_automatic'] == true ? pal.emerald : pal.mutedColor,
        ),
      ),
      AdminExcelColumn(
        key: 'frequency',
        label: 'Frequency',
        defaultWidth: 95,
        minWidth: 74,
        cellBuilder: (_, b, _, pal) => adminExcelText(
          (b['frequency'] ?? 'once').toString().toUpperCase(),
          color: pal.mutedColor,
          fontSize: 11.5,
        ),
      ),
      AdminExcelColumn(
        key: 'next_run',
        label: 'Next Run (Local)',
        defaultWidth: 165,
        minWidth: 130,
        comparator: (a, b) => (a['next_run_date'] ?? '').toString().compareTo((b['next_run_date'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) => adminExcelText(
          _formatDateTime(b['next_run_date']),
          color: _isOverdueBudget(b) ? pal.amberMuted : pal.titleColor,
          tabular: true,
          fontSize: 11.5,
        ),
      ),
      AdminExcelColumn(
        key: 'status',
        label: 'Status',
        defaultWidth: 118,
        minWidth: 90,
        align: TextAlign.center,
        comparator: (a, b) => (a['status'] ?? '').toString().compareTo((b['status'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) {
          final st = (b['status'] ?? 'active').toString();
          final overdue = _isOverdueBudget(b);
          final hasErr = _hasError(b);
          final isManual = b['is_automatic'] != true;
          return adminExcelPill(
            _statusLabel(st, overdue, hasErr, isManual: isManual),
            _statusColor(st, overdue, hasErr, pal),
          );
        },
      ),
      AdminExcelColumn(
        key: 'attempts',
        label: 'Tries',
        defaultWidth: 62,
        minWidth: 52,
        align: TextAlign.center,
        comparator: (a, b) => ((a['attempt_count'] as num?) ?? 0).compareTo((b['attempt_count'] as num?) ?? 0),
        cellBuilder: (_, b, _, pal) => adminExcelText(
          '${b['attempt_count'] ?? 0}',
          color: pal.mutedColor,
          tabular: true,
          align: TextAlign.center,
        ),
      ),
      AdminExcelColumn(
        key: 'error',
        label: 'Last Error',
        defaultWidth: 210,
        minWidth: 120,
        cellBuilder: (_, b, _, pal) {
          final err = (b['last_error'] ?? '').toString().trim();
          return adminExcelText(err.isEmpty ? '—' : err, color: err.isEmpty ? pal.mutedColor : pal.redMuted, fontSize: 11.5);
        },
      ),
      AdminExcelColumn(
        key: 'created',
        label: 'Created',
        defaultWidth: 155,
        minWidth: 120,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (_, b, _, pal) => adminExcelText(
          _formatDateTime(b['created_at']),
          color: pal.mutedColor,
          tabular: true,
          fontSize: 11.5,
        ),
      ),
    ];

    final sum = rows
        .where((b) => (b['status'] ?? '').toString().toLowerCase() == 'active')
        .fold<double>(0.0, (acc, b) => acc + ((b['amount'] as num?)?.toDouble() ?? 0.0));

    return AdminExcelTable<Map<String, dynamic>>(
      key: const ValueKey('admin-budgets-table'),
      columns: columns,
      rows: rows,
      isLoading: widget.isLoading,
      loadingText: 'Loading budgets...',
      emptyText: 'No budgets match the selected filters.',
      initialSortKey: 'created',
      initialSortAsc: false,
      footerSummary: '${rows.length} budgets • Active escrow shown: ${CurrencyFormatter.format(sum)}',
      footerHint: 'Tap any row to execute, reschedule, pause, or clear • Drag column edges to resize',
      onRowTap: (row) => _showBudgetManageModal(row, users),
    );
  }

  Widget _buildBulkTable(
    List<Map<String, dynamic>> rows,
    Map<String, Map<String, dynamic>> users,
    Map<String, Map<String, dynamic>> budgetsMap,
    AdminTablePalette p,
  ) {
    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'idx',
        label: '#',
        defaultWidth: 46,
        minWidth: 40,
        align: TextAlign.center,
        cellBuilder: (_, _, i, pal) =>
            adminExcelText('${i + 1}', color: pal.mutedColor, fontSize: 11.5, align: TextAlign.center),
      ),
      AdminExcelColumn(
        key: 'title',
        label: 'Schedule Title',
        defaultWidth: 205,
        minWidth: 130,
        comparator: (a, b) => (a['title'] ?? '').toString().compareTo((b['title'] ?? '').toString()),
        cellBuilder: (_, s, _, pal) =>
            adminExcelText((s['title'] ?? 'Bulk Schedule').toString(), color: pal.titleColor, weight: FontWeight.w600),
      ),
      AdminExcelColumn(
        key: 'user',
        label: 'Customer',
        defaultWidth: 150,
        minWidth: 110,
        comparator: (a, b) => _userName(a, users).compareTo(_userName(b, users)),
        cellBuilder: (_, s, _, pal) => adminExcelText(_userName(s, users), color: pal.titleColor),
      ),
      AdminExcelColumn(
        key: 'phone',
        label: 'Phone',
        defaultWidth: 130,
        minWidth: 100,
        cellBuilder: (_, s, _, pal) => adminExcelText(_userPhone(s, users), color: pal.mutedColor, tabular: true),
      ),
      AdminExcelColumn(
        key: 'service',
        label: 'Service',
        defaultWidth: 100,
        minWidth: 78,
        align: TextAlign.center,
        comparator: (a, b) => (a['service_type'] ?? '').toString().compareTo((b['service_type'] ?? '').toString()),
        cellBuilder: (_, s, _, pal) =>
            adminExcelPill((s['service_type'] ?? '—').toString().toUpperCase(), pal.purpleMuted),
      ),
      AdminExcelColumn(
        key: 'provider',
        label: 'Network',
        defaultWidth: 120,
        minWidth: 90,
        cellBuilder: (_, s, _, pal) => adminExcelText(_providerLabel(s['provider_code']), color: pal.titleColor),
      ),
      AdminExcelColumn(
        key: 'package',
        label: 'Package',
        defaultWidth: 185,
        minWidth: 115,
        cellBuilder: (_, s, _, pal) =>
            adminExcelText((s['package_name'] ?? s['variation_code'] ?? '—').toString(), color: pal.mutedColor),
      ),
      AdminExcelColumn(
        key: 'unit',
        label: 'Unit Price',
        defaultWidth: 105,
        minWidth: 82,
        align: TextAlign.right,
        comparator: (a, b) =>
            ((a['unit_amount'] as num?)?.toDouble() ?? 0).compareTo((b['unit_amount'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, s, _, pal) => adminExcelText(
          CurrencyFormatter.format((s['unit_amount'] as num?)?.toDouble() ?? 0),
          color: pal.titleColor,
          tabular: true,
          align: TextAlign.right,
        ),
      ),
      AdminExcelColumn(
        key: 'escrow',
        label: 'Escrow Hold',
        defaultWidth: 118,
        minWidth: 90,
        align: TextAlign.right,
        cellBuilder: (_, s, _, pal) {
          final linked = budgetsMap[(s['budget_id'] ?? '').toString()];
          final amt = (linked?['amount'] as num?)?.toDouble();
          return adminExcelText(
            amt == null ? '—' : CurrencyFormatter.format(amt),
            color: amt != null && (linked?['status'] ?? '') == 'active' ? pal.emerald : pal.mutedColor,
            weight: FontWeight.w600,
            tabular: true,
            align: TextAlign.right,
          );
        },
      ),
      AdminExcelColumn(
        key: 'frequency',
        label: 'Frequency',
        defaultWidth: 95,
        minWidth: 74,
        cellBuilder: (_, s, _, pal) => adminExcelText(
          (s['frequency'] ?? 'once').toString().toUpperCase(),
          color: pal.mutedColor,
          fontSize: 11.5,
        ),
      ),
      AdminExcelColumn(
        key: 'next_run',
        label: 'Next Run (Local)',
        defaultWidth: 165,
        minWidth: 130,
        comparator: (a, b) => (a['next_run_date'] ?? '').toString().compareTo((b['next_run_date'] ?? '').toString()),
        cellBuilder: (_, s, _, pal) => adminExcelText(
          _formatDateTime(s['next_run_date']),
          color: _isOverdueBulk(s) ? pal.amberMuted : pal.titleColor,
          tabular: true,
          fontSize: 11.5,
        ),
      ),
      AdminExcelColumn(
        key: 'status',
        label: 'Status',
        defaultWidth: 112,
        minWidth: 84,
        align: TextAlign.center,
        comparator: (a, b) => (a['status'] ?? '').toString().compareTo((b['status'] ?? '').toString()),
        cellBuilder: (_, s, _, pal) {
          final st = (s['status'] ?? 'active').toString();
          final overdue = _isOverdueBulk(s);
          final hasErr = _hasError(s);
          return adminExcelPill(_statusLabel(st, overdue, hasErr), _statusColor(st, overdue, hasErr, pal));
        },
      ),
      AdminExcelColumn(
        key: 'attempts',
        label: 'Tries',
        defaultWidth: 62,
        minWidth: 52,
        align: TextAlign.center,
        cellBuilder: (_, s, _, pal) => adminExcelText(
          '${s['attempt_count'] ?? 0}',
          color: pal.mutedColor,
          tabular: true,
          align: TextAlign.center,
        ),
      ),
      AdminExcelColumn(
        key: 'error',
        label: 'Last Error',
        defaultWidth: 210,
        minWidth: 120,
        cellBuilder: (_, s, _, pal) {
          final err = (s['last_error'] ?? '').toString().trim();
          return adminExcelText(err.isEmpty ? '—' : err, color: err.isEmpty ? pal.mutedColor : pal.redMuted, fontSize: 11.5);
        },
      ),
      AdminExcelColumn(
        key: 'created',
        label: 'Created',
        defaultWidth: 155,
        minWidth: 120,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (_, s, _, pal) => adminExcelText(
          _formatDateTime(s['created_at']),
          color: pal.mutedColor,
          tabular: true,
          fontSize: 11.5,
        ),
      ),
    ];

    return AdminExcelTable<Map<String, dynamic>>(
      key: const ValueKey('admin-bulk-schedules-table'),
      columns: columns,
      rows: rows,
      isLoading: widget.isLoading,
      loadingText: 'Loading scheduled bulk runs...',
      emptyText: 'No scheduled bulk subscriptions match the selected filters.',
      initialSortKey: 'created',
      initialSortAsc: false,
      footerSummary: '${rows.length} scheduled bulk runs',
      footerHint: 'Tap any row to run, pause, resume, reschedule, or cancel • Drag column edges to resize',
      onRowTap: (row) => _showBulkManageModal(row, users, budgetsMap),
    );
  }

  void _showBudgetManageModal(Map<String, dynamic> budget, Map<String, Map<String, dynamic>> users) {
    final p = AdminTablePalette.of(context);
    final id = (budget['id'] ?? '').toString();
    final status = (budget['status'] ?? 'active').toString().toLowerCase();
    final isActive = status == 'active';
    final isAuto = budget['is_automatic'] == true;
    final amount = (budget['amount'] as num?)?.toDouble() ?? 0.0;
    final err = (budget['last_error'] ?? '').toString().trim();
    final overdue = _isOverdueBudget(budget);
    final rel = _relativeSchedule(budget['next_run_date'], active: isActive && isAuto);

    bool waiveFee = true;
    bool busy = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> runBusy(Future<void> Function() task) async {
            setModalState(() => busy = true);
            try {
              await task();
            } finally {
              if (ctx.mounted) setModalState(() => busy = false);
            }
          }

          return Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: p.gridColor),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (budget['title'] ?? 'Locked Budget').toString(),
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: p.titleColor),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  adminExcelPill(
                                    _statusLabel(status, overdue, err.isNotEmpty, isManual: !isAuto),
                                    _statusColor(status, overdue, err.isNotEmpty, p),
                                  ),
                                  if (rel.isNotEmpty)
                                    Text(rel, style: TextStyle(fontSize: 11.5, color: overdue ? p.amberMuted : p.mutedColor)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.x, color: p.mutedColor, size: 18),
                          onPressed: busy ? null : () => Navigator.pop(dialogCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (err.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.redMuted.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.redMuted.withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(LucideIcons.triangleAlert, size: 16, color: p.redMuted),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: SelectableText(
                                        'Last Auto-Run Error:\n$err',
                                        style: TextStyle(fontSize: 12, color: p.redMuted, height: 1.35),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            _detailGrid(p, [
                              _DetailRow('Customer', _userName(budget, users)),
                              _DetailRow('Phone', _userPhone(budget, users)),
                              _DetailRow('Locked Amount', CurrencyFormatter.format(amount)),
                              _DetailRow('Service', (budget['service_type'] ?? '—').toString().toUpperCase()),
                              _DetailRow('Provider', _providerLabel(budget['provider_name'])),
                              _DetailRow('Target', (budget['target'] ?? '—').toString()),
                              _DetailRow('Variation Code', (budget['variation_code'] ?? '—').toString()),
                              _DetailRow('Execution Mode', isAuto ? 'Automatic' : 'Manual Reservation'),
                              _DetailRow('Frequency', (budget['frequency'] ?? 'once').toString().toUpperCase()),
                              _DetailRow('Next Run (Local)', _formatDateTime(budget['next_run_date'])),
                              _DetailRow('Last Run At', _formatDateTime(budget['last_run_at'])),
                              _DetailRow('Attempts', '${budget['attempt_count'] ?? 0}'),
                              _DetailRow('Created At', _formatDateTime(budget['created_at'])),
                              _DetailRow('Budget ID', id),
                            ]),
                            if (isActive) ...[
                              const SizedBox(height: 16),
                              Divider(color: p.gridColor),
                              const SizedBox(height: 10),
                              Text(
                                'Manage Budget',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.titleColor),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final ok = await _confirmAction(
                                              ctx,
                                              title: 'Execute Budget Now?',
                                              message:
                                                  'Queue "${budget['title']}" (${CurrencyFormatter.format(amount)}) to run immediately via the live vending gateway?',
                                              confirmLabel: 'Execute Now',
                                            );
                                            if (!ok) return;
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_update_budget_schedule', params: {
                                                'p_budget_id': id,
                                                'p_is_automatic': true,
                                                'p_next_run_date': DateTime.now().toUtc().toIso8601String(),
                                                'p_clear_error': true,
                                              });
                                              final res = await SupabaseService.client.functions.invoke(
                                                'run-scheduled-subscriptions',
                                                body: const <String, dynamic>{},
                                              );
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack('Executed — ${_extractSchedulerSummary(res.data)}');
                                            }).catchError((e) => _showSnack('Execute failed: $e', isError: true));
                                          },
                                    icon: const Icon(LucideIcons.play, size: 15),
                                    label: const Text('Execute Now'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryForest,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final init = _parseLocal(budget['next_run_date']) ??
                                                DateTime.now().add(const Duration(minutes: 10));
                                            final picked = await _pickScheduleDateTime(ctx, init);
                                            if (picked == null) return;
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_update_budget_schedule', params: {
                                                'p_budget_id': id,
                                                'p_is_automatic': true,
                                                'p_next_run_date': picked.toUtc().toIso8601String(),
                                                'p_clear_error': true,
                                              });
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack('Rescheduled to ${_formatDateTime(picked.toIso8601String())}');
                                            }).catchError((e) => _showSnack('Reschedule failed: $e', isError: true));
                                          },
                                    icon: const Icon(LucideIcons.calendarClock, size: 15),
                                    label: const Text('Reschedule'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_update_budget_schedule', params: {
                                                'p_budget_id': id,
                                                'p_is_automatic': !isAuto,
                                                'p_next_run_date': null,
                                                'p_clear_error': false,
                                              });
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack(isAuto ? 'Auto-run paused (held manually).' : 'Auto-run enabled.');
                                            }).catchError((e) => _showSnack('Update failed: $e', isError: true));
                                          },
                                    icon: Icon(isAuto ? LucideIcons.pause : LucideIcons.refreshCw, size: 15),
                                    label: Text(isAuto ? 'Pause Auto-Run' : 'Enable Auto-Run'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.headerBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.gridColor),
                                ),
                                child: Column(
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      title: Text(
                                        'Waive Unlock Fee (0% Charge)',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.titleColor),
                                      ),
                                      subtitle: Text(
                                        waiveFee
                                            ? 'User receives full ${CurrencyFormatter.format(amount)}'
                                            : 'Standard early unlock fee applies',
                                        style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                                      ),
                                      value: waiveFee,
                                      activeTrackColor: AppColors.primaryForest,
                                      onChanged: busy ? null : (v) => setModalState(() => waiveFee = v),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () async {
                                                final ok = await _confirmAction(
                                                  ctx,
                                                  title: 'Release & Clear Budget?',
                                                  message: waiveFee
                                                      ? 'Refund ${CurrencyFormatter.format(amount)} (0% fee waived) back to ${_userName(budget, users)}?'
                                                      : 'Release "${budget['title']}" back to ${_userName(budget, users)} with the standard unlock fee deducted?',
                                                  confirmLabel: 'Clear Budget',
                                                  destructive: true,
                                                );
                                                if (!ok) return;
                                                await runBusy(() async {
                                                  await SupabaseService.client.rpc('admin_release_budget', params: {
                                                    'p_budget_id': id,
                                                    'p_waive_fee': waiveFee,
                                                  });
                                                  await widget.onRefresh();
                                                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                                  _showSnack(
                                                    waiveFee
                                                        ? 'Cleared full ${CurrencyFormatter.format(amount)} (0% fee).'
                                                        : 'Budget released with standard fee.',
                                                  );
                                                }).catchError((e) => _showSnack('Release failed: $e', isError: true));
                                              },
                                        icon: const Icon(LucideIcons.lockOpen, size: 15),
                                        label: const Text('Clear / Release Budget'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.errorRed,
                                          foregroundColor: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: id));
                            _showSnack('Budget ID copied');
                          },
                          icon: const Icon(LucideIcons.copy, size: 14),
                          label: const Text('Copy ID'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: busy ? null : () => Navigator.pop(dialogCtx),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showBulkManageModal(
    Map<String, dynamic> schedule,
    Map<String, Map<String, dynamic>> users,
    Map<String, Map<String, dynamic>> budgetsMap,
  ) {
    final p = AdminTablePalette.of(context);
    final id = (schedule['id'] ?? '').toString();
    final status = (schedule['status'] ?? 'active').toString().toLowerCase();
    final canManage = status == 'active' || status == 'paused';
    final err = (schedule['last_error'] ?? '').toString().trim();
    final overdue = _isOverdueBulk(schedule);
    final linkedBudget = budgetsMap[(schedule['budget_id'] ?? '').toString()];
    final escrowAmt = (linkedBudget?['amount'] as num?)?.toDouble();

    bool waiveFee = true;
    bool busy = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> runBusy(Future<void> Function() task) async {
            setModalState(() => busy = true);
            try {
              await task();
            } finally {
              if (ctx.mounted) setModalState(() => busy = false);
            }
          }

          return Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: p.gridColor),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (schedule['title'] ?? 'Scheduled Bulk Run').toString(),
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: p.titleColor),
                              ),
                              const SizedBox(height: 6),
                              adminExcelPill(
                                _statusLabel(status, overdue, err.isNotEmpty),
                                _statusColor(status, overdue, err.isNotEmpty, p),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.x, color: p.mutedColor, size: 18),
                          onPressed: busy ? null : () => Navigator.pop(dialogCtx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (err.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.redMuted.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.redMuted.withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(LucideIcons.triangleAlert, size: 16, color: p.redMuted),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: SelectableText(
                                        'Last Run Error:\n$err',
                                        style: TextStyle(fontSize: 12, color: p.redMuted, height: 1.35),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            _detailGrid(p, [
                              _DetailRow('Customer', _userName(schedule, users)),
                              _DetailRow('Phone', _userPhone(schedule, users)),
                              _DetailRow('Service', (schedule['service_type'] ?? '—').toString().toUpperCase()),
                              _DetailRow('Network / Provider', _providerLabel(schedule['provider_code'])),
                              _DetailRow('Package', (schedule['package_name'] ?? '—').toString()),
                              _DetailRow('Variation Code', (schedule['variation_code'] ?? '—').toString()),
                              _DetailRow('Unit Amount', CurrencyFormatter.format((schedule['unit_amount'] as num?)?.toDouble() ?? 0)),
                              _DetailRow(
                                'Linked Escrow',
                                escrowAmt == null
                                    ? 'None'
                                    : '${CurrencyFormatter.format(escrowAmt)} (${linkedBudget?['status'] ?? ''})',
                              ),
                              _DetailRow('Frequency', (schedule['frequency'] ?? 'once').toString().toUpperCase()),
                              _DetailRow('Next Run (Local)', _formatDateTime(schedule['next_run_date'])),
                              _DetailRow('Last Run At', _formatDateTime(schedule['last_run_at'])),
                              _DetailRow('Attempts', '${schedule['attempt_count'] ?? 0}'),
                              _DetailRow('Created At', _formatDateTime(schedule['created_at'])),
                              _DetailRow('Schedule ID', id),
                            ]),
                            if (canManage) ...[
                              const SizedBox(height: 16),
                              Divider(color: p.gridColor),
                              const SizedBox(height: 10),
                              Text(
                                'Manage Bulk Schedule',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.titleColor),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final ok = await _confirmAction(
                                              ctx,
                                              title: 'Run Bulk Schedule Now?',
                                              message:
                                                  'Re-queue "${schedule['title']}" for immediate execution and run the live vending scheduler now?',
                                              confirmLabel: 'Run Now',
                                            );
                                            if (!ok) return;
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_manage_bulk_schedule', params: {
                                                'p_schedule_id': id,
                                                'p_action': 'requeue',
                                                'p_next_run_date': DateTime.now().toUtc().toIso8601String(),
                                                'p_waive_fee': true,
                                              });
                                              final res = await SupabaseService.client.functions.invoke(
                                                'run-scheduled-subscriptions',
                                                body: const <String, dynamic>{},
                                              );
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack('Executed — ${_extractSchedulerSummary(res.data)}');
                                            }).catchError((e) => _showSnack('Run failed: $e', isError: true));
                                          },
                                    icon: const Icon(LucideIcons.play, size: 15),
                                    label: const Text('Run Now'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryForest,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final init = _parseLocal(schedule['next_run_date']) ??
                                                DateTime.now().add(const Duration(minutes: 10));
                                            final picked = await _pickScheduleDateTime(ctx, init);
                                            if (picked == null) return;
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_manage_bulk_schedule', params: {
                                                'p_schedule_id': id,
                                                'p_action': 'requeue',
                                                'p_next_run_date': picked.toUtc().toIso8601String(),
                                                'p_waive_fee': true,
                                              });
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack('Rescheduled to ${_formatDateTime(picked.toIso8601String())}');
                                            }).catchError((e) => _showSnack('Reschedule failed: $e', isError: true));
                                          },
                                    icon: const Icon(LucideIcons.calendarClock, size: 15),
                                    label: const Text('Reschedule'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final nextAction = status == 'paused' ? 'resume' : 'pause';
                                            await runBusy(() async {
                                              await SupabaseService.client.rpc('admin_manage_bulk_schedule', params: {
                                                'p_schedule_id': id,
                                                'p_action': nextAction,
                                                'p_next_run_date': null,
                                                'p_waive_fee': true,
                                              });
                                              await widget.onRefresh();
                                              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                              _showSnack(nextAction == 'pause' ? 'Schedule paused.' : 'Schedule resumed.');
                                            }).catchError((e) => _showSnack('Action failed: $e', isError: true));
                                          },
                                    icon: Icon(status == 'paused' ? LucideIcons.play : LucideIcons.pause, size: 15),
                                    label: Text(status == 'paused' ? 'Resume' : 'Pause'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.headerBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.gridColor),
                                ),
                                child: Column(
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      title: Text(
                                        'Waive Unlock Fee (0% Charge)',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.titleColor),
                                      ),
                                      subtitle: Text(
                                        waiveFee
                                            ? 'Release full linked escrow (if active)'
                                            : 'Apply standard early unlock fee to linked escrow',
                                        style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                                      ),
                                      value: waiveFee,
                                      activeTrackColor: AppColors.primaryForest,
                                      onChanged: busy ? null : (v) => setModalState(() => waiveFee = v),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () async {
                                                final ok = await _confirmAction(
                                                  ctx,
                                                  title: 'Cancel Schedule & Release Funds?',
                                                  message:
                                                      'Cancel "${schedule['title']}" and release any linked active escrow back to ${_userName(schedule, users)}?',
                                                  confirmLabel: 'Cancel & Release',
                                                  destructive: true,
                                                );
                                                if (!ok) return;
                                                await runBusy(() async {
                                                  await SupabaseService.client.rpc('admin_manage_bulk_schedule', params: {
                                                    'p_schedule_id': id,
                                                    'p_action': 'cancel',
                                                    'p_next_run_date': null,
                                                    'p_waive_fee': waiveFee,
                                                  });
                                                  await widget.onRefresh();
                                                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                                                  _showSnack('Bulk schedule cancelled & funds released.');
                                                }).catchError((e) => _showSnack('Cancel failed: $e', isError: true));
                                              },
                                        icon: const Icon(LucideIcons.ban, size: 15),
                                        label: const Text('Cancel & Release Funds'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.errorRed,
                                          foregroundColor: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: id));
                            _showSnack('Schedule ID copied');
                          },
                          icon: const Icon(LucideIcons.copy, size: 14),
                          label: const Text('Copy ID'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: busy ? null : () => Navigator.pop(dialogCtx),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _detailGrid(AdminTablePalette p, List<_DetailRow> rows) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.gridColor),
      ),
      child: Column(
        children: [
          for (int i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 12, color: p.gridColor.withValues(alpha: 0.6)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 132,
                  child: Text(
                    rows[i].label,
                    style: TextStyle(fontSize: 12, color: p.mutedColor, fontWeight: FontWeight.w500),
                  ),
                ),
                Expanded(
                  child: SelectableText(
                    rows[i].value,
                    style: TextStyle(fontSize: 12.5, color: p.titleColor, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);
}
