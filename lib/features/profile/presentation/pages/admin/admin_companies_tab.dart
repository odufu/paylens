import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_excel_table.dart';
import 'admin_shared_widgets.dart';

class AdminCompaniesTab extends StatefulWidget {
  final List<Map<String, dynamic>> organizations;
  final List<Map<String, dynamic>> registeredUsers;
  final List<Map<String, dynamic>> systemTransactions;
  final Map<String, int> listCountsByOrg;
  final Map<String, int> beneficiaryCountsByOrg;
  final bool isLoading;
  final Future<void> Function() onRefresh;
  final void Function(Map<String, dynamic> user)? onViewOwnerTransactions;

  const AdminCompaniesTab({
    super.key,
    required this.organizations,
    required this.registeredUsers,
    this.systemTransactions = const [],
    required this.listCountsByOrg,
    required this.beneficiaryCountsByOrg,
    required this.isLoading,
    required this.onRefresh,
    this.onViewOwnerTransactions,
  });

  @override
  State<AdminCompaniesTab> createState() => _AdminCompaniesTabState();
}

class _AdminCompaniesTabState extends State<AdminCompaniesTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _findOwner(String? ownerId) {
    if (ownerId == null || ownerId.isEmpty) return null;
    for (final u in widget.registeredUsers) {
      if (u['id']?.toString() == ownerId) return u;
    }
    return null;
  }

  ({Map<String, double> volumeByOwner, Map<String, double> interestByOwner}) _computeCompanyMetrics() {
    final vol = <String, double>{};
    final profit = <String, double>{};
    for (final tx in widget.systemTransactions) {
      final uid = tx['profile_id']?.toString();
      if (uid == null || uid.isEmpty) continue;
      if ((tx['status'] ?? '').toString().toLowerCase() == 'success') {
        vol[uid] = (vol[uid] ?? 0.0) + ((tx['amount'] as num?)?.toDouble() ?? 0.0).abs();
      }
      final sl = tx['settlement_ledger'];
      double p = 0.0;
      if (sl is List) {
        for (final item in sl) {
          if (item is Map) p += (item['net_profit'] as num?)?.toDouble() ?? 0.0;
        }
      } else if (sl is Map) {
        p = (sl['net_profit'] as num?)?.toDouble() ?? 0.0;
      }
      if (p != 0.0) {
        profit[uid] = (profit[uid] ?? 0.0) + p;
      }
    }
    return (volumeByOwner: vol, interestByOwner: profit);
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '—';
    try {
      final dt = DateTime.parse(raw.toString()).toLocal();
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
    } catch (_) {
      return raw.toString();
    }
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'active':
      case 'approved':
        return AppColors.successGreen;
      case 'pending':
      case 'pending_review':
        return AppColors.warningOrange;
      case 'suspended':
      case 'rejected':
        return AppColors.errorRed;
      default:
        return Colors.blueGrey;
    }
  }

  Future<void> _updateOrgStatus(Map<String, dynamic> org, String newStatus) async {
    final orgId = org['id']?.toString();
    if (orgId == null || orgId.isEmpty) return;
    try {
      await SupabaseService.client
          .from('organizations')
          .update({'status': newStatus, 'updated_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', orgId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${org['company_name'] ?? 'Company'} status updated to ${newStatus.toUpperCase()}.'),
          backgroundColor: newStatus == 'suspended' ? AppColors.errorRed : AppColors.primaryForest,
        ),
      );
      await widget.onRefresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update status: $e'), backgroundColor: AppColors.errorRed),
      );
    }
  }

  void _showCompanyModal(
    BuildContext context,
    Map<String, dynamic> org,
    AdminTablePalette p, {
    required double ownerTxVolume,
    required double ownerInterest,
  }) {
    final orgId = org['id']?.toString() ?? '';
    final owner = _findOwner(org['owner_id']?.toString());
    final ownerWallet = (owner?['wallet_balance'] as num?)?.toDouble() ?? 0.0;
    final ownerBonus = (owner?['bonus_balance'] as num?)?.toDouble() ?? 0.0;
    final status = (org['status'] ?? 'active').toString().toLowerCase();
    final target = (org['monthly_budget_target'] as num?)?.toDouble() ?? 0.0;
    final listCount = widget.listCountsByOrg[orgId] ?? 0;
    final benCount = widget.beneficiaryCountsByOrg[orgId] ?? 0;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.gridColor)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryForest.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(LucideIcons.building2, color: p.isDark ? AppColors.accentLime : AppColors.primaryForest, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (org['company_name'] ?? 'Company Account').toString(),
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: p.titleColor),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${org['business_type'] ?? 'Organization'} • ${org['industry'] ?? 'General'}',
                            style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: _statusColor(status).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        status.toUpperCase(),
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _statusColor(status)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _miniStat(p, 'TX VOLUME', CurrencyFormatter.format(ownerTxVolume), p.titleColor)),
                    const SizedBox(width: 8),
                    Expanded(child: _miniStat(p, 'INTEREST EARNED', CurrencyFormatter.format(ownerInterest), ownerInterest < 0 ? p.redMuted : p.emerald)),
                    const SizedBox(width: 8),
                    Expanded(child: _miniStat(p, 'MONTHLY TARGET', CurrencyFormatter.format(target), p.titleColor)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _miniStat(p, 'OWNER WALLET', CurrencyFormatter.format(ownerWallet), p.emerald)),
                    const SizedBox(width: 8),
                    Expanded(child: _miniStat(p, 'BONUS BAL', CurrencyFormatter.format(ownerBonus), p.isDark ? AppColors.accentLime : AppColors.primaryForest)),
                    const SizedBox(width: 8),
                    Expanded(child: _miniStat(p, 'LISTS / BEN.', '$listCount / $benCount', p.titleColor)),
                  ],
                ),
                const Divider(height: 26),
                _detailRow(p, 'Owner', '${owner?['full_name'] ?? org['contact_person_name'] ?? '—'} (${owner?['phone'] ?? '—'})'),
                _detailRow(p, 'Company Email', (org['company_email'] ?? '—').toString()),
                _detailRow(p, 'Company Phone', (org['company_phone'] ?? '—').toString()),
                _detailRow(p, 'RC Number', (org['rc_number'] ?? '—').toString()),
                _detailRow(p, 'TIN', (org['tin'] ?? '—').toString()),
                _detailRow(p, 'Staff Size', (org['staff_size'] ?? '—').toString()),
                _detailRow(p, 'Address', [org['address'], org['city'], org['state']].where((e) => (e ?? '').toString().trim().isNotEmpty).join(', ')),
                _detailRow(p, 'Website', (org['website'] ?? '—').toString()),
                _detailRow(p, 'Registered', _formatDate(org['created_at'])),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (status != 'active')
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _updateOrgStatus(org, 'active');
                        },
                        icon: const Icon(LucideIcons.checkCircle2, size: 15),
                        label: const Text('Approve / Reactivate'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    if (status != 'suspended')
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _updateOrgStatus(org, 'suspended');
                        },
                        icon: const Icon(LucideIcons.ban, size: 15, color: AppColors.errorRed),
                        label: const Text('Suspend', style: TextStyle(color: AppColors.errorRed)),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.errorRed)),
                      ),
                    if (owner != null && widget.onViewOwnerTransactions != null)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          widget.onViewOwnerTransactions!(owner);
                        },
                        icon: const Icon(LucideIcons.listOrdered, size: 15),
                        label: const Text('Owner Transactions'),
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniStat(AdminTablePalette p, String label, String value, Color valueColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.gridColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: p.mutedColor)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: valueColor),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _detailRow(AdminTablePalette p, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(label, style: TextStyle(fontSize: 11.5, color: p.mutedColor, fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(
              value.trim().isEmpty ? '—' : value,
              style: TextStyle(fontSize: 12, color: p.titleColor, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AdminTablePalette.of(context);
    final query = _searchCtrl.text.trim().toLowerCase();
    final metrics = _computeCompanyMetrics();

    final filtered = widget.organizations.where((org) {
      final status = (org['status'] ?? 'active').toString().toLowerCase();
      if (_statusFilter != 'All' && status != _statusFilter.toLowerCase()) return false;
      if (query.isEmpty) return true;
      final owner = _findOwner(org['owner_id']?.toString());
      final haystack = [
        org['company_name'],
        org['rc_number'],
        org['tin'],
        org['company_email'],
        org['company_phone'],
        org['industry'],
        org['state'],
        owner?['full_name'],
        owner?['phone'],
      ].map((e) => (e ?? '').toString().toLowerCase()).join(' ');
      return haystack.contains(query);
    }).toList();

    final totalCount = widget.organizations.length;
    final activeCount = widget.organizations.where((o) => (o['status'] ?? 'active').toString().toLowerCase() == 'active').length;
    final totalB2bVol = widget.organizations.fold<double>(
      0.0,
      (s, o) => s + (metrics.volumeByOwner[o['owner_id']?.toString() ?? ''] ?? 0.0),
    );
    final totalB2bInterest = widget.organizations.fold<double>(
      0.0,
      (s, o) => s + (metrics.interestByOwner[o['owner_id']?.toString() ?? ''] ?? 0.0),
    );
    final totalTarget = widget.organizations.fold<double>(
      0.0,
      (s, o) => s + ((o['monthly_budget_target'] as num?)?.toDouble() ?? 0.0),
    );

    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'company',
        label: 'Company',
        defaultWidth: 210,
        comparator: (a, b) => (a['company_name'] ?? '').toString().toLowerCase().compareTo((b['company_name'] ?? '').toString().toLowerCase()),
        cellBuilder: (ctx, o, idx, pal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text((o['company_name'] ?? '—').toString(),
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: pal.titleColor)),
            Text('${o['business_type'] ?? 'Org'} • ${o['industry'] ?? 'General'}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: pal.mutedColor)),
          ],
        ),
      ),
      AdminExcelColumn(
        key: 'owner',
        label: 'Owner / Phone',
        defaultWidth: 185,
        comparator: (a, b) {
          final na = (_findOwner(a['owner_id']?.toString())?['full_name'] ?? a['contact_person_name'] ?? '').toString().toLowerCase();
          final nb = (_findOwner(b['owner_id']?.toString())?['full_name'] ?? b['contact_person_name'] ?? '').toString().toLowerCase();
          return na.compareTo(nb);
        },
        cellBuilder: (ctx, o, idx, pal) {
          final owner = _findOwner(o['owner_id']?.toString());
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text((owner?['full_name'] ?? o['contact_person_name'] ?? '—').toString(),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: pal.titleColor, fontWeight: FontWeight.w600)),
              Text((owner?['phone'] ?? o['company_phone'] ?? '—').toString(),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: pal.mutedColor)),
            ],
          );
        },
      ),
      AdminExcelColumn(
        key: 'rc_tin',
        label: 'RC / TIN',
        defaultWidth: 135,
        cellBuilder: (ctx, o, idx, pal) => Text(
          '${o['rc_number'] ?? '—'} / ${o['tin'] ?? '—'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: pal.titleColor),
        ),
      ),
      AdminExcelColumn(
        key: 'wallet',
        label: 'Owner Wallet',
        defaultWidth: 126,
        align: TextAlign.right,
        comparator: (a, b) {
          final wa = (_findOwner(a['owner_id']?.toString())?['wallet_balance'] as num?)?.toDouble() ?? 0.0;
          final wb = (_findOwner(b['owner_id']?.toString())?['wallet_balance'] as num?)?.toDouble() ?? 0.0;
          return wa.compareTo(wb);
        },
        cellBuilder: (ctx, o, idx, pal) {
          final w = (_findOwner(o['owner_id']?.toString())?['wallet_balance'] as num?)?.toDouble() ?? 0.0;
          return Text(CurrencyFormatter.format(w), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: pal.emerald));
        },
      ),
      AdminExcelColumn(
        key: 'volume',
        label: 'Tx Volume (₦)',
        defaultWidth: 134,
        align: TextAlign.right,
        comparator: (a, b) {
          final va = metrics.volumeByOwner[a['owner_id']?.toString() ?? ''] ?? 0.0;
          final vb = metrics.volumeByOwner[b['owner_id']?.toString() ?? ''] ?? 0.0;
          return va.compareTo(vb);
        },
        cellBuilder: (ctx, o, idx, pal) {
          final v = metrics.volumeByOwner[o['owner_id']?.toString() ?? ''] ?? 0.0;
          return Text(CurrencyFormatter.format(v), style: TextStyle(fontWeight: v > 0 ? FontWeight.w700 : FontWeight.w400, fontSize: 12, color: v > 0 ? pal.titleColor : pal.mutedColor));
        },
      ),
      AdminExcelColumn(
        key: 'interest',
        label: 'Interest (₦)',
        defaultWidth: 122,
        align: TextAlign.right,
        comparator: (a, b) {
          final ia = metrics.interestByOwner[a['owner_id']?.toString() ?? ''] ?? 0.0;
          final ib = metrics.interestByOwner[b['owner_id']?.toString() ?? ''] ?? 0.0;
          return ia.compareTo(ib);
        },
        cellBuilder: (ctx, o, idx, pal) {
          final i = metrics.interestByOwner[o['owner_id']?.toString() ?? ''] ?? 0.0;
          return Text(
            CurrencyFormatter.format(i),
            style: TextStyle(
              fontWeight: i != 0 ? FontWeight.w700 : FontWeight.w400,
              fontSize: 12,
              color: i > 0 ? pal.emerald : (i < 0 ? pal.redMuted : pal.mutedColor),
            ),
          );
        },
      ),
      AdminExcelColumn(
        key: 'lists',
        label: 'Lists / Ben.',
        defaultWidth: 112,
        comparator: (a, b) {
          final ba = widget.beneficiaryCountsByOrg[a['id']?.toString() ?? ''] ?? 0;
          final bb = widget.beneficiaryCountsByOrg[b['id']?.toString() ?? ''] ?? 0;
          return ba.compareTo(bb);
        },
        cellBuilder: (ctx, o, idx, pal) {
          final id = o['id']?.toString() ?? '';
          final lc = widget.listCountsByOrg[id] ?? 0;
          final bc = widget.beneficiaryCountsByOrg[id] ?? 0;
          return Text('$lc lists • $bc', style: TextStyle(fontSize: 11.5, color: pal.titleColor));
        },
      ),
      AdminExcelColumn(
        key: 'target',
        label: 'Monthly Target',
        defaultWidth: 128,
        align: TextAlign.right,
        comparator: (a, b) {
          final ta = (a['monthly_budget_target'] as num?)?.toDouble() ?? 0.0;
          final tb = (b['monthly_budget_target'] as num?)?.toDouble() ?? 0.0;
          return ta.compareTo(tb);
        },
        cellBuilder: (ctx, o, idx, pal) => Text(
          CurrencyFormatter.format((o['monthly_budget_target'] as num?)?.toDouble() ?? 0.0),
          style: TextStyle(fontSize: 12, color: pal.titleColor, fontWeight: FontWeight.w600),
        ),
      ),
      AdminExcelColumn(
        key: 'status',
        label: 'Status',
        defaultWidth: 108,
        comparator: (a, b) => (a['status'] ?? 'active').toString().compareTo((b['status'] ?? 'active').toString()),
        cellBuilder: (ctx, o, idx, pal) {
          final s = (o['status'] ?? 'active').toString().toLowerCase();
          final c = _statusColor(s);
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
            child: Text(s.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: c)),
          );
        },
      ),
      AdminExcelColumn(
        key: 'joined',
        label: 'Registered',
        defaultWidth: 112,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (ctx, o, idx, pal) => Text(_formatDate(o['created_at']), style: TextStyle(fontSize: 11.5, color: pal.mutedColor)),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 740;
              final cards = [
                AdminMetricCard(title: 'TOTAL COMPANIES', value: '$totalCount', subtitle: '$activeCount active', icon: LucideIcons.building2, accentColor: isDark ? AppColors.accentLime : AppColors.primaryForest, isDark: isDark),
                AdminMetricCard(title: 'B2B TX VOLUME', value: CurrencyFormatter.format(totalB2bVol), icon: LucideIcons.activity, accentColor: p.blueMuted, isDark: isDark),
                AdminMetricCard(title: 'B2B INTEREST', value: CurrencyFormatter.format(totalB2bInterest), icon: LucideIcons.trendingUp, accentColor: totalB2bInterest < 0 ? p.redMuted : p.emerald, isDark: isDark),
                AdminMetricCard(title: 'MONTHLY TARGETS', value: CurrencyFormatter.format(totalTarget), icon: LucideIcons.target, accentColor: isDark ? AppColors.accentLime : AppColors.primaryForest, isDark: isDark),
              ];
              if (narrow) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: cards.map((c) => Padding(padding: const EdgeInsets.only(right: 10), child: SizedBox(width: 190, height: 86, child: c))).toList(),
                  ),
                );
              }
              return Row(
                children: cards.map((c) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: SizedBox(height: 86, child: c)))).toList(),
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.gridColor),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(color: p.titleColor, fontSize: 12.5),
                    decoration: InputDecoration(
                      prefixIcon: Icon(LucideIcons.search, size: 15, color: p.mutedColor),
                      hintText: 'Search company, RC, TIN, owner...',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    ),
                  ),
                ),
                adminFilterDropdown<String>(
                  label: 'Status',
                  value: _statusFilter,
                  width: 138,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'Active', child: Text('Active')),
                    DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'Suspended', child: Text('Suspended')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _statusFilter = v);
                  },
                ),
                ElevatedButton.icon(
                  onPressed: widget.isLoading ? null : widget.onRefresh,
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AdminExcelTable<Map<String, dynamic>>(
              columns: columns,
              rows: filtered,
              isLoading: widget.isLoading,
              loadingText: 'Loading registered companies...',
              emptyText: 'No company accounts found.',
              initialSortKey: 'joined',
              initialSortAsc: false,
              onRowTap: (org) {
                final oid = org['owner_id']?.toString() ?? '';
                _showCompanyModal(
                  context,
                  org,
                  p,
                  ownerTxVolume: metrics.volumeByOwner[oid] ?? 0.0,
                  ownerInterest: metrics.interestByOwner[oid] ?? 0.0,
                );
              },
              footerSummary: '${filtered.length} of $totalCount companies  •  $activeCount active',
              footerHint: 'Tap any row to inspect & approve/suspend • Drag column edges to resize',
            ),
          ),
        ],
      ),
    );
  }
}
