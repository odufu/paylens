import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'admin_date_range_picker.dart';
import 'admin_excel_table.dart';
import 'admin_user_detail_screen.dart';

class AdminMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color accentColor;
  final bool isDark;

  const AdminMetricCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161920) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF262B36) : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: accentColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: isDark ? const Color(0xFF949DAA) : AppColors.textGrey,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: isDark ? const Color(0xFFE6EAF0) : AppColors.textDark,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.2,
                      color: isDark ? const Color(0xFF7B8594) : AppColors.textGrey,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Users Management Tab — contextual KPI cards above a full-space Excel-style table.
class AdminUsersTab extends StatefulWidget {
  final List<Map<String, dynamic>> registeredUsers;
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> organizations;
  final bool isLoadingUsers;
  final Future<void> Function() onRefresh;
  final void Function(Map<String, dynamic> user) onViewUserTransactions;

  const AdminUsersTab({
    super.key,
    required this.registeredUsers,
    required this.systemTransactions,
    this.organizations = const [],
    required this.isLoadingUsers,
    required this.onRefresh,
    required this.onViewUserTransactions,
  });

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _minVolController = TextEditingController();
  final TextEditingController _maxVolController = TextEditingController();
  String _userRoleFilter = 'All';
  String _userKycFilter = 'All';
  String _accountTypeFilter = 'All';
  String _volumeFilter = 'All';
  AdminDateRangeSelection _joinDateRange = AdminDateRangeSelection.forPreset('all');

  @override
  void dispose() {
    _searchController.dispose();
    _minVolController.dispose();
    _maxVolController.dispose();
    super.dispose();
  }

  bool _matchesVolume(double vol) {
    switch (_volumeFilter) {
      case 'zero':
        return vol == 0;
      case 'under_5k':
        return vol > 0 && vol < 5000;
      case '5k_20k':
        return vol >= 5000 && vol < 20000;
      case '20k_100k':
        return vol >= 20000 && vol < 100000;
      case '100k_plus':
        return vol >= 100000;
      case 'custom':
        final minV = double.tryParse(_minVolController.text.trim());
        final maxV = double.tryParse(_maxVolController.text.trim());
        if (minV != null && vol < minV) return false;
        if (maxV != null && vol > maxV) return false;
        return true;
      default:
        return true;
    }
  }

  String _formatDate(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return 'N/A';
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = AdminTablePalette.of(context);
    final isDark = p.isDark;

    final totalUsers = widget.registeredUsers.length;
    final totalWalletBal = widget.registeredUsers.fold<double>(
      0.0,
      (sum, u) => sum + ((u['wallet_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final totalCashbackBal = widget.registeredUsers.fold<double>(
      0.0,
      (sum, u) => sum + ((u['cashback_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final totalBonusBal = widget.registeredUsers.fold<double>(
      0.0,
      (sum, u) => sum + ((u['bonus_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final txVolumeByUser = <String, double>{};
    final interestByUser = <String, double>{};
    double totalInterest = 0.0;
    for (final tx in widget.systemTransactions) {
      final st = (tx['status'] ?? '').toString().toLowerCase();
      final uid = tx['profile_id']?.toString();
      if (uid == null || uid.isEmpty) continue;
      if (st == 'success') {
        final amt = ((tx['amount'] as num?)?.toDouble() ?? 0.0).abs();
        txVolumeByUser[uid] = (txVolumeByUser[uid] ?? 0.0) + amt;
      }
      final sl = tx['settlement_ledger'];
      double profit = 0.0;
      if (sl is List) {
        for (final item in sl) {
          if (item is Map) {
            profit += (item['net_profit'] as num?)?.toDouble() ?? 0.0;
          }
        }
      } else if (sl is Map) {
        profit = (sl['net_profit'] as num?)?.toDouble() ?? 0.0;
      }
      if (profit != 0.0) {
        interestByUser[uid] = (interestByUser[uid] ?? 0.0) + profit;
        totalInterest += profit;
      }
    }
    final staffCount = widget.registeredUsers.where((u) {
      final r = (u['role'] ?? 'user').toString().toLowerCase();
      return r == 'admin' || r == 'accountant' || r == 'support';
    }).length;

    final orgByOwner = <String, Map<String, dynamic>>{};
    for (final org in widget.organizations) {
      final oid = org['owner_id']?.toString();
      if (oid != null && oid.isNotEmpty) {
        orgByOwner[oid] = org;
      }
    }

    final q = _searchController.text.trim().toLowerCase();
    final filteredUsers = widget.registeredUsers.where((u) {
      final name = (u['full_name'] ?? '').toString().toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final phone = (u['phone'] ?? '').toString().toLowerCase();
      final id = (u['id'] ?? '').toString().toLowerCase();
      final org = orgByOwner[id];
      final orgName = (org?['company_name'] ?? '').toString().toLowerCase();
      final matchesQ = q.isEmpty ||
          name.contains(q) ||
          email.contains(q) ||
          phone.contains(q) ||
          id.contains(q) ||
          orgName.contains(q);
      final role = (u['role'] ?? 'user').toString().toLowerCase();
      final matchesRole = _userRoleFilter == 'All' || role == _userRoleFilter.toLowerCase();
      final verified = u['kyc_verified'] == true;
      final matchesKyc = _userKycFilter == 'All' ||
          (_userKycFilter == 'Verified' && verified) ||
          (_userKycFilter == 'Unverified' && !verified);
      final isCompany = org != null;
      final matchesAcctType = _accountTypeFilter == 'All' ||
          (_accountTypeFilter == 'Company' && isCompany) ||
          (_accountTypeFilter == 'Individual' && !isCompany);
      final vol = txVolumeByUser[id] ?? 0.0;
      final matchesVol = _matchesVolume(vol);
      final matchesDate = _joinDateRange.contains(u['created_at']);
      return matchesQ && matchesRole && matchesKyc && matchesAcctType && matchesVol && matchesDate;
    }).toList();

    Color roleColor(String role) {
      if (role == 'admin') return p.purpleMuted;
      if (role == 'accountant') return p.blueMuted;
      if (role == 'support') return p.amberMuted;
      return p.mutedColor;
    }

    final columns = <AdminExcelColumn<Map<String, dynamic>>>[
      AdminExcelColumn(
        key: 'idx',
        label: '#',
        defaultWidth: 50,
        minWidth: 44,
        align: TextAlign.center,
        cellBuilder: (_, __, i, pal) => adminExcelText('${i + 1}', color: pal.mutedColor, fontSize: 11.5, align: TextAlign.center),
      ),
      AdminExcelColumn(
        key: 'name',
        label: 'Full Name',
        defaultWidth: 210,
        minWidth: 130,
        comparator: (a, b) => (a['full_name'] ?? '').toString().toLowerCase().compareTo((b['full_name'] ?? '').toString().toLowerCase()),
        cellBuilder: (_, u, _, pal) => adminExcelText((u['full_name'] ?? 'User').toString(), color: pal.titleColor, weight: FontWeight.w600),
      ),
      AdminExcelColumn(
        key: 'account_type',
        label: 'Account Type',
        defaultWidth: 132,
        minWidth: 100,
        align: TextAlign.center,
        comparator: (a, b) => (orgByOwner.containsKey(a['id']?.toString() ?? '') ? 1 : 0).compareTo(orgByOwner.containsKey(b['id']?.toString() ?? '') ? 1 : 0),
        cellBuilder: (_, u, _, pal) {
          final org = orgByOwner[u['id']?.toString() ?? ''];
          if (org != null) {
            return adminExcelPill('COMPANY', pal.isDark ? AppColors.accentLime : AppColors.primaryForest);
          }
          return adminExcelPill('INDIVIDUAL', pal.mutedColor);
        },
      ),
      AdminExcelColumn(
        key: 'role',
        label: 'Role',
        defaultWidth: 130,
        minWidth: 92,
        align: TextAlign.center,
        comparator: (a, b) => (a['role'] ?? 'user').toString().compareTo((b['role'] ?? 'user').toString()),
        cellBuilder: (_, u, __, pal) {
          final r = (u['role'] ?? 'user').toString().toLowerCase();
          final label = r == 'admin'
              ? 'SUPER ADMIN'
              : (r == 'accountant' ? 'ACCOUNTANT' : (r == 'support' ? 'SUPPORT' : 'USER'));
          return adminExcelPill(label, roleColor(r));
        },
      ),
      AdminExcelColumn(
        key: 'phone',
        label: 'Phone',
        defaultWidth: 150,
        minWidth: 110,
        comparator: (a, b) => (a['phone'] ?? '').toString().compareTo((b['phone'] ?? '').toString()),
        cellBuilder: (_, u, __, pal) => adminExcelText((u['phone'] ?? 'N/A').toString(), color: pal.titleColor, tabular: true),
      ),
      AdminExcelColumn(
        key: 'email',
        label: 'Email',
        defaultWidth: 220,
        minWidth: 130,
        comparator: (a, b) => (a['email'] ?? '').toString().compareTo((b['email'] ?? '').toString()),
        cellBuilder: (_, u, __, pal) => adminExcelText((u['email'] ?? 'N/A').toString(), color: pal.mutedColor),
      ),
      AdminExcelColumn(
        key: 'wallet',
        label: 'Wallet Balance',
        defaultWidth: 140,
        minWidth: 100,
        align: TextAlign.right,
        comparator: (a, b) => ((a['wallet_balance'] as num?)?.toDouble() ?? 0).compareTo((b['wallet_balance'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, u, __, pal) => adminExcelText(
          CurrencyFormatter.format(((u['wallet_balance'] as num?)?.toDouble() ?? 0.0)),
          color: pal.emerald,
          weight: FontWeight.w700,
          tabular: true,
          align: TextAlign.right,
        ),
      ),
      AdminExcelColumn(
        key: 'cashback',
        label: 'Cashback',
        defaultWidth: 112,
        minWidth: 85,
        align: TextAlign.right,
        comparator: (a, b) => ((a['cashback_balance'] as num?)?.toDouble() ?? 0).compareTo((b['cashback_balance'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, u, _, pal) => adminExcelText(
          CurrencyFormatter.format(((u['cashback_balance'] as num?)?.toDouble() ?? 0.0)),
          color: pal.mutedColor,
          tabular: true,
          align: TextAlign.right,
        ),
      ),
      AdminExcelColumn(
        key: 'bonus',
        label: 'Bonus Bal',
        defaultWidth: 115,
        minWidth: 88,
        align: TextAlign.right,
        comparator: (a, b) => ((a['bonus_balance'] as num?)?.toDouble() ?? 0).compareTo((b['bonus_balance'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, u, _, pal) => adminExcelText(
          CurrencyFormatter.format(((u['bonus_balance'] as num?)?.toDouble() ?? 0.0)),
          color: pal.isDark ? AppColors.accentLime : AppColors.primaryForest,
          weight: FontWeight.w600,
          tabular: true,
          align: TextAlign.right,
        ),
      ),
      AdminExcelColumn(
        key: 'tx_volume',
        label: 'Tx Volume (₦)',
        defaultWidth: 138,
        minWidth: 105,
        align: TextAlign.right,
        comparator: (a, b) {
          final va = txVolumeByUser[a['id']?.toString() ?? ''] ?? 0.0;
          final vb = txVolumeByUser[b['id']?.toString() ?? ''] ?? 0.0;
          return va.compareTo(vb);
        },
        cellBuilder: (_, u, _, pal) {
          final vol = txVolumeByUser[u['id']?.toString() ?? ''] ?? 0.0;
          return adminExcelText(
            CurrencyFormatter.format(vol),
            color: vol > 0 ? pal.titleColor : pal.mutedColor,
            weight: vol > 0 ? FontWeight.w700 : FontWeight.w400,
            tabular: true,
            align: TextAlign.right,
          );
        },
      ),
      AdminExcelColumn(
        key: 'interest',
        label: 'Interest (₦)',
        defaultWidth: 128,
        minWidth: 96,
        align: TextAlign.right,
        comparator: (a, b) {
          final ia = interestByUser[a['id']?.toString() ?? ''] ?? 0.0;
          final ib = interestByUser[b['id']?.toString() ?? ''] ?? 0.0;
          return ia.compareTo(ib);
        },
        cellBuilder: (_, u, _, pal) {
          final interest = interestByUser[u['id']?.toString() ?? ''] ?? 0.0;
          final color = interest > 0
              ? pal.emerald
              : (interest < 0 ? pal.redMuted : pal.mutedColor);
          return adminExcelText(
            CurrencyFormatter.format(interest),
            color: color,
            weight: interest != 0 ? FontWeight.w700 : FontWeight.w400,
            tabular: true,
            align: TextAlign.right,
          );
        },
      ),
      AdminExcelColumn(
        key: 'kyc',
        label: 'KYC',
        defaultWidth: 106,
        minWidth: 82,
        align: TextAlign.center,
        comparator: (a, b) => ((a['kyc_verified'] == true) ? 1 : 0).compareTo((b['kyc_verified'] == true) ? 1 : 0),
        cellBuilder: (_, u, __, pal) => u['kyc_verified'] == true
            ? adminExcelPill('Verified', pal.emerald)
            : adminExcelPill('Pending', pal.amberMuted),
      ),
      AdminExcelColumn(
        key: 'joined',
        label: 'Joined',
        defaultWidth: 112,
        minWidth: 88,
        comparator: (a, b) => (a['created_at'] ?? '').toString().compareTo((b['created_at'] ?? '').toString()),
        cellBuilder: (_, u, __, pal) => adminExcelText(_formatDate(u['created_at']), color: pal.mutedColor, fontSize: 11.5, tabular: true),
      ),
    ];

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Contextual KPI Cards Row
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 720;
              final cards = [
                AdminMetricCard(title: 'TOTAL USERS', value: '$totalUsers', icon: LucideIcons.users, accentColor: p.mutedColor, isDark: isDark),
                AdminMetricCard(title: 'USER BALANCES HELD', value: CurrencyFormatter.format(totalWalletBal), icon: LucideIcons.wallet, accentColor: p.emerald, isDark: isDark),
                AdminMetricCard(title: 'TOTAL INTEREST', value: CurrencyFormatter.format(totalInterest), icon: LucideIcons.trendingUp, accentColor: totalInterest < 0 ? p.redMuted : p.emerald, isDark: isDark),
                AdminMetricCard(title: 'TOTAL CASHBACK', value: CurrencyFormatter.format(totalCashbackBal), icon: LucideIcons.coins, accentColor: p.blueMuted, isDark: isDark),
                AdminMetricCard(title: 'TOTAL BONUS VAULT', value: CurrencyFormatter.format(totalBonusBal), icon: LucideIcons.gift, accentColor: isDark ? AppColors.accentLime : AppColors.primaryForest, isDark: isDark),
              ];
              if (narrow) {
                return GridView.count(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 2.3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: cards,
                );
              }
              return Row(
                children: [
                  for (int i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: cards[i]),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 10),

          // Compact Filter Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.gridColor),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                adminTableSearchField(
                  controller: _searchController,
                  hint: 'Search name, email, phone...',
                  p: p,
                  width: 260,
                  onChanged: () => setState(() {}),
                ),
                adminFilterDropdown<String>(
                  label: 'Role',
                  value: _userRoleFilter,
                  width: 150,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Roles')),
                    DropdownMenuItem(value: 'Admin', child: Text('Super Admin')),
                    DropdownMenuItem(value: 'Accountant', child: Text('Accountant')),
                    DropdownMenuItem(value: 'Support', child: Text('Support Agent')),
                    DropdownMenuItem(value: 'User', child: Text('Standard User')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _userRoleFilter = v);
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Account Type',
                  value: _accountTypeFilter,
                  width: 142,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Accounts')),
                    DropdownMenuItem(value: 'Individual', child: Text('Individual')),
                    DropdownMenuItem(value: 'Company', child: Text('Company')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _accountTypeFilter = v);
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'KYC Status',
                  value: _userKycFilter,
                  width: 128,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All KYC')),
                    DropdownMenuItem(value: 'Verified', child: Text('Verified')),
                    DropdownMenuItem(value: 'Unverified', child: Text('Pending')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _userKycFilter = v);
                  },
                ),
                adminFilterDropdown<String>(
                  label: 'Tx Volume',
                  value: _volumeFilter,
                  width: 152,
                  p: p,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Volumes')),
                    DropdownMenuItem(value: 'zero', child: Text('₦0 (No Tx)')),
                    DropdownMenuItem(value: 'under_5k', child: Text('₦1 – ₦4,999')),
                    DropdownMenuItem(value: '5k_20k', child: Text('₦5k – ₦19,999')),
                    DropdownMenuItem(value: '20k_100k', child: Text('₦20k – ₦99,999')),
                    DropdownMenuItem(value: '100k_plus', child: Text('₦100,000+')),
                    DropdownMenuItem(value: 'custom', child: Text('Custom Range')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _volumeFilter = v);
                  },
                ),
                if (_volumeFilter == 'custom') ...[
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _minVolController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: p.titleColor, fontSize: 12),
                      decoration: InputDecoration(
                        labelText: 'Min ₦',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _maxVolController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: p.titleColor, fontSize: 12),
                      decoration: InputDecoration(
                        labelText: 'Max ₦',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                      ),
                    ),
                  ),
                ],
                AdminDateRangeButton(
                  selection: _joinDateRange,
                  palette: p,
                  onChanged: (next) => setState(() => _joinDateRange = next),
                ),
                ElevatedButton.icon(
                  onPressed: widget.isLoadingUsers ? null : widget.onRefresh,
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryForest,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Full-space Excel Table
          Expanded(
            child: AdminExcelTable<Map<String, dynamic>>(
              columns: columns,
              rows: filteredUsers,
              isLoading: widget.isLoadingUsers,
              loadingText: 'Loading registered users...',
              emptyText: 'No users match the selected filters.',
              initialSortKey: 'joined',
              initialSortAsc: false,
              onRowTap: (user) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AdminUserDetailScreen(
                      user: user,
                      allTransactions: widget.systemTransactions,
                      onRefresh: widget.onRefresh,
                      onViewAllTransactions: widget.onViewUserTransactions,
                    ),
                  ),
                );
              },
              footerSummary: '${filteredUsers.length} of $totalUsers users  •  $staffCount staff/admins',
              footerHint: 'Tap any row to open full user profile, KYC, bonus & tx history',
            ),
          ),
        ],
      ),
    );
  }

  void _showUserDetailModal(BuildContext context, Map<String, dynamic> user, AdminTablePalette p) {
    final creditController = TextEditingController();
    final noteController = TextEditingController();
    String selectedRole = (user['role'] ?? 'user').toString().toLowerCase();
    bool isSavingRole = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final double currentWallet = (user['wallet_balance'] as num?)?.toDouble() ?? 0.0;
          final double cashback = (user['cashback_balance'] as num?)?.toDouble() ?? 0.0;

          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.gridColor)),
            backgroundColor: p.surface,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Manage User Role & Wallet',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: p.titleColor)),
                        IconButton(onPressed: () => Navigator.pop(context), icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor)),
                      ],
                    ),
                    const Divider(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.headerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.gridColor),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: AppColors.primaryForest,
                            child: Text(
                              (user['full_name'] ?? 'U').toString().isNotEmpty
                                  ? (user['full_name'] ?? 'U').toString()[0].toUpperCase()
                                  : 'U',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(user['full_name'] ?? 'Guest User',
                                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: p.titleColor)),
                                Text(user['email'] ?? 'No email', style: TextStyle(color: p.mutedColor, fontSize: 12)),
                                const SizedBox(height: 2),
                                Text('Phone: ${user['phone'] ?? 'N/A'}',
                                    style: TextStyle(fontSize: 11.5, color: p.mutedColor)),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onViewUserTransactions(user);
                            },
                            icon: const Icon(LucideIcons.listOrdered, size: 14),
                            label: const Text('View Txns', style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.titleColor,
                              side: BorderSide(color: p.gridColor),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      dropdownColor: p.headerBg,
                      style: TextStyle(color: p.titleColor, fontSize: 13),
                      decoration: const InputDecoration(labelText: 'System Access Role', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'admin', child: Text('Super Admin (Full Unrestricted Access)')),
                        DropdownMenuItem(value: 'accountant', child: Text('Accountant (Dashboard, Audit & Ledgers)')),
                        DropdownMenuItem(value: 'support', child: Text('Support Agent (Support Desk & Users)')),
                        DropdownMenuItem(value: 'user', child: Text('Standard User (Customer App Only)')),
                      ],
                      onChanged: (val) {
                        if (val != null) setModalState(() => selectedRole = val);
                      },
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isSavingRole
                            ? null
                            : () async {
                                setModalState(() => isSavingRole = true);
                                try {
                                  await SupabaseService.client.rpc('update_user_role', params: {
                                    'target_user_id': user['id'],
                                    'new_role': selectedRole,
                                  });
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('User role updated to ${selectedRole.toUpperCase()}!'),
                                        backgroundColor: AppColors.primaryForest,
                                      ),
                                    );
                                    Navigator.pop(context);
                                    widget.onRefresh();
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Failed to update role: $e'), backgroundColor: AppColors.errorRed),
                                    );
                                  }
                                } finally {
                                  setModalState(() => isSavingRole = false);
                                }
                              },
                        icon: isSavingRole
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(LucideIcons.shieldCheck, size: 15),
                        label: const Text('Update Access Role'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                      ),
                    ),
                    const Divider(height: 28),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: p.headerBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.gridColor)),
                            child: Column(children: [
                              Text('WALLET', style: TextStyle(fontSize: 9.5, color: p.mutedColor, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(CurrencyFormatter.format(currentWallet), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: p.emerald)),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: p.headerBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.gridColor)),
                            child: Column(children: [
                              Text('CASHBACK', style: TextStyle(fontSize: 9.5, color: p.mutedColor, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(CurrencyFormatter.format(cashback), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: p.titleColor)),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: p.headerBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.warningOrange.withValues(alpha: 0.4))),
                            child: Column(children: [
                              Text('BONUS BAL', style: TextStyle(fontSize: 9.5, color: AppColors.warningOrange, fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(
                                CurrencyFormatter.format((user['bonus_balance'] as num?)?.toDouble() ?? 0.0),
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.warningOrange),
                              ),
                            ]),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: creditController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(labelText: 'Manual Credit Amount (₦)', isDense: true),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteController,
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(labelText: 'Adjustment Reason / Note', isDense: true),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final amt = double.tryParse(creditController.text.trim());
                          if (amt == null || amt <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please enter a valid credit amount.'), backgroundColor: AppColors.errorRed),
                            );
                            return;
                          }
                          try {
                            final note = noteController.text.trim().isNotEmpty ? noteController.text.trim() : 'Manual admin credit';
                            final adminId = SupabaseService.client.auth.currentUser?.id;
                            if (adminId == null) throw Exception('Admin session expired.');
                            await SupabaseService.client.rpc('process_admin_wallet_credit', params: {
                              'p_user_id': user['id'],
                              'p_amount': amt,
                              'p_admin_id': adminId,
                              'p_reason': note,
                            });
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Credited ${CurrencyFormatter.format(amt)} to user wallet!'), backgroundColor: AppColors.primaryForest),
                              );
                              Navigator.pop(context);
                              widget.onRefresh();
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Credit failed: $e'), backgroundColor: AppColors.errorRed),
                              );
                            }
                          }
                        },
                        icon: const Icon(LucideIcons.plusCircle, size: 16),
                        label: const Text('Execute Wallet Credit'),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                      ),
                    ),
                    const Divider(height: 28),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _showGrantBonusDialog(context, user, p);
                        },
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: p.isDark ? AppColors.accentLime.withValues(alpha: 0.65) : AppColors.primaryForest),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: Icon(LucideIcons.gift, size: 16, color: p.isDark ? AppColors.accentLime : AppColors.primaryForest),
                        label: Text(
                          'Grant Bonus & Unlock Rules',
                          style: TextStyle(color: p.isDark ? AppColors.accentLime : AppColors.primaryForest, fontWeight: FontWeight.w700),
                        ),
                      ),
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

  void _showGrantBonusDialog(BuildContext context, Map<String, dynamic> user, AdminTablePalette p) {
    showAdminGrantBonusDialog(context, user: user, p: p, onSuccess: widget.onRefresh);
  }
}

/// Shared Admin dialog for granting Bonus Balance & configuring unlock rules.
Future<void> showAdminGrantBonusDialog(
  BuildContext context, {
  required Map<String, dynamic> user,
  required AdminTablePalette p,
  required Future<void> Function() onSuccess,
}) async {
    String defaultTargetServiceFor(String actionType) {
      switch (actionType) {
        case 'funding':
          return 'fund_wallet';
        case 'airtime':
          return 'airtime';
        case 'data':
          return 'data';
        case 'electricity':
          return 'electricity';
        case 'cable':
          return 'cable';
        case 'betting':
          return 'betting';
        case 'account_upgrade':
          return 'kyc';
        case 'referral':
          return 'referral';
        default:
          return 'data';
      }
    }

    final bonusCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final List<Map<String, dynamic>> rules = [
      {
        'rule_type': 'aggregation',
        'action_type': 'funding',
        'target_service': 'fund_wallet',
        'target': TextEditingController(text: '20000'),
        'unlock': TextEditingController(text: '100'),
        'title': TextEditingController(),
      },
    ];
    bool isSaving = false;
    List<Map<String, dynamic>> existingRules = [];
    bool loadedExisting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (!loadedExisting) {
            loadedExisting = true;
            SupabaseService.client
                .from('bonus_unlock_rules')
                .select('*')
                .eq('profile_id', user['id'])
                .order('created_at', ascending: false)
                .limit(20)
                .then((res) {
              if (ctx.mounted) {
                setModalState(() => existingRules = List<Map<String, dynamic>>.from(res));
              }
            }).catchError((_) {});
          }

          return Dialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.gridColor)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640, maxHeight: 740),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Grant Bonus & Unlock Rules',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.titleColor)),
                              Text(
                                '${user['full_name'] ?? 'User'} • Current Bonus: ${CurrencyFormatter.format((user['bonus_balance'] as num?)?.toDouble() ?? 0.0)}',
                                style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                              ),
                            ],
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: Icon(LucideIcons.x, size: 18, color: p.mutedColor)),
                      ],
                    ),
                    const Divider(height: 20),
                    TextField(
                      controller: bonusCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(
                        labelText: 'Bonus Amount to Add (₦)',
                        hintText: 'e.g. 5000',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      style: TextStyle(color: p.titleColor),
                      decoration: const InputDecoration(
                        labelText: 'Campaign / Reason (Optional)',
                        hintText: 'e.g. Welcome Bonus Vault',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Unlock Rules (Released to Cashback Balance)',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.titleColor)),
                        TextButton.icon(
                          onPressed: () {
                            setModalState(() {
                              rules.add({
                                'rule_type': 'aggregation',
                                'action_type': 'electricity',
                                'target_service': 'electricity',
                                'target': TextEditingController(text: '20000'),
                                'unlock': TextEditingController(text: '200'),
                                'title': TextEditingController(),
                              });
                            });
                          },
                          icon: const Icon(LucideIcons.plus, size: 14),
                          label: const Text('Add Term', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    ...List.generate(rules.length, (i) {
                      final r = rules[i];
                      final isUpgrade = r['action_type'] == 'account_upgrade';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.headerBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.gridColor),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    key: ValueKey('type_${i}_${r['rule_type']}'),
                                    initialValue: r['rule_type'] as String,
                                    dropdownColor: p.surface,
                                    style: TextStyle(color: p.titleColor, fontSize: 12),
                                    decoration: const InputDecoration(labelText: 'Bonus Type', isDense: true),
                                    items: const [
                                      DropdownMenuItem(value: 'aggregation', child: Text('Aggregation (Cumulative)')),
                                      DropdownMenuItem(value: 'one_time', child: Text('One-Time (Single Tx)')),
                                    ],
                                    onChanged: isUpgrade
                                        ? null
                                        : (v) {
                                            if (v != null) setModalState(() => r['rule_type'] = v);
                                          },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    initialValue: r['action_type'] as String,
                                    dropdownColor: p.surface,
                                    style: TextStyle(color: p.titleColor, fontSize: 12),
                                    decoration: const InputDecoration(labelText: 'Transaction', isDense: true),
                                    items: const [
                                      DropdownMenuItem(value: 'funding', child: Text('Wallet Funding')),
                                      DropdownMenuItem(value: 'airtime', child: Text('Airtime')),
                                      DropdownMenuItem(value: 'data', child: Text('Data')),
                                      DropdownMenuItem(value: 'electricity', child: Text('Electricity')),
                                      DropdownMenuItem(value: 'cable', child: Text('Cable TV')),
                                      DropdownMenuItem(value: 'betting', child: Text('Betting')),
                                      DropdownMenuItem(value: 'account_upgrade', child: Text('Account Upgrade (Tier 2 KYC)')),
                                      DropdownMenuItem(value: 'referral', child: Text('Referral (Qualified Friend)')),
                                      DropdownMenuItem(value: 'any_bill', child: Text('Any Bill (excl. betting)')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) {
                                        setModalState(() {
                                          r['action_type'] = v;
                                          r['target_service'] = defaultTargetServiceFor(v);
                                          if (v == 'account_upgrade') {
                                            r['rule_type'] = 'one_time';
                                          }
                                        });
                                      }
                                    },
                                  ),
                                ),
                                if (rules.length > 1)
                                  IconButton(
                                    icon: const Icon(LucideIcons.trash2, size: 16, color: AppColors.errorRed),
                                    onPressed: () => setModalState(() => rules.removeAt(i)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (!isUpgrade)
                                  Expanded(
                                    child: TextField(
                                      controller: r['target'] as TextEditingController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      style: TextStyle(color: p.titleColor, fontSize: 12.5),
                                      decoration: InputDecoration(
                                        labelText: r['action_type'] == 'referral' ? 'Friends Count' : 'Target Value (₦)',
                                        hintText: r['action_type'] == 'referral' ? 'e.g. 1' : null,
                                        isDense: true,
                                      ),
                                    ),
                                  )
                                else
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryForest.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: AppColors.primaryForest.withValues(alpha: 0.3)),
                                      ),
                                      child: Text(
                                        'Unlocks on Tier 2 BVN upgrade',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.isDark ? AppColors.accentLime : AppColors.primaryForest),
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: r['unlock'] as TextEditingController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: TextStyle(color: p.titleColor, fontSize: 12.5),
                                    decoration: const InputDecoration(labelText: 'Unlock Value (₦)', isDense: true),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              key: ValueKey('svc_${i}_${r['target_service']}'),
                              initialValue: (r['target_service'] as String?) ?? defaultTargetServiceFor(r['action_type'] as String),
                              dropdownColor: p.surface,
                              style: TextStyle(color: p.titleColor, fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Service CTA Leads To (Action Destination)',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'fund_wallet', child: Text('Wallet Funding Screen')),
                                DropdownMenuItem(value: 'airtime', child: Text('Airtime Screen')),
                                DropdownMenuItem(value: 'data', child: Text('Data Bundles Screen')),
                                DropdownMenuItem(value: 'electricity', child: Text('Electricity Bill Screen')),
                                DropdownMenuItem(value: 'cable', child: Text('Cable TV Screen')),
                                DropdownMenuItem(value: 'betting', child: Text('Betting Funding Screen')),
                                DropdownMenuItem(value: 'waec', child: Text('WAEC e-PIN Screen')),
                                DropdownMenuItem(value: 'jamb', child: Text('JAMB e-PIN Screen')),
                                DropdownMenuItem(value: 'budget', child: Text('Smart Budgeting')),
                                DropdownMenuItem(value: 'bulk_sub', child: Text('Bulk Subscriptions')),
                                DropdownMenuItem(value: 'transfer', child: Text('Wallet Transfer')),
                                DropdownMenuItem(value: 'kyc', child: Text('Account Upgrade (Tier 2 KYC)')),
                                DropdownMenuItem(value: 'referral', child: Text('Referral & Share Sheet')),
                                DropdownMenuItem(value: 'profile', child: Text('Profile Screen')),
                              ],
                              onChanged: (v) {
                                if (v != null) setModalState(() => r['target_service'] = v);
                              },
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: r['title'] as TextEditingController,
                              style: TextStyle(color: p.titleColor, fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Rule Label (Optional — auto-generated if empty)',
                                isDense: true,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final bonusAmt = double.tryParse(bonusCtrl.text.trim()) ?? 0.0;
                                final payload = <Map<String, dynamic>>[];
                                for (final r in rules) {
                                  final action = r['action_type'] as String;
                                  final isUpgrade = action == 'account_upgrade';
                                  final target = isUpgrade
                                      ? 1.0
                                      : (double.tryParse((r['target'] as TextEditingController).text.trim()) ?? 0.0);
                                  final unlock = double.tryParse((r['unlock'] as TextEditingController).text.trim()) ?? 0.0;
                                  if ((!isUpgrade && target <= 0) || unlock <= 0) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(content: Text('Every rule needs valid target and unlock amounts > 0.'), backgroundColor: AppColors.errorRed),
                                    );
                                    return;
                                  }
                                  payload.add({
                                    'rule_type': isUpgrade ? 'one_time' : r['rule_type'],
                                    'action_type': action,
                                    'target_service': (r['target_service'] as String?) ?? defaultTargetServiceFor(action),
                                    'target_amount': target,
                                    'unlock_amount': unlock,
                                    'title': (r['title'] as TextEditingController).text.trim(),
                                  });
                                }
                                if (bonusAmt <= 0 && payload.isEmpty) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(content: Text('Enter a bonus amount or at least one rule.'), backgroundColor: AppColors.errorRed),
                                  );
                                  return;
                                }
                                setModalState(() => isSaving = true);
                                try {
                                  final res = await SupabaseService.client.rpc('admin_grant_bonus', params: {
                                    'p_user_id': user['id'],
                                    'p_bonus_amount': bonusAmt,
                                    'p_reason': reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
                                    'p_rules': payload,
                                  });
                                  if (res is Map && res['success'] == true) {
                                    if (ctx.mounted) {
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        SnackBar(
                                          content: Text('Granted ${CurrencyFormatter.format(bonusAmt)} bonus with ${payload.length} rule(s)!'),
                                          backgroundColor: AppColors.primaryForest,
                                        ),
                                      );
                                      Navigator.pop(ctx);
                                      await onSuccess();
                                    }
                                  } else {
                                    throw Exception(res is Map ? (res['message'] ?? 'Failed') : 'Failed');
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(content: Text('Bonus grant failed: $e'), backgroundColor: AppColors.errorRed),
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) setModalState(() => isSaving = false);
                                }
                              },
                        icon: isSaving
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(LucideIcons.gift, size: 16),
                        label: const Text('Grant Bonus & Save Rules'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: AppColors.accentLime,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    if (existingRules.isNotEmpty) ...[
                      const Divider(height: 28),
                      Text('Existing Bonus Rules (${existingRules.length})',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: p.mutedColor)),
                      const SizedBox(height: 8),
                      ...existingRules.map((er) {
                        final st = (er['status'] ?? 'active').toString();
                        final cur = (er['current_amount'] as num?)?.toDouble() ?? 0.0;
                        final tgt = (er['target_amount'] as num?)?.toDouble() ?? 1.0;
                        final unl = (er['unlock_amount'] as num?)?.toDouble() ?? 0.0;
                        final isDone = st == 'completed';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: p.headerBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: isDone ? AppColors.successGreen.withValues(alpha: 0.4) : p.gridColor),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                isDone ? LucideIcons.checkCircle2 : (st == 'cancelled' ? LucideIcons.ban : LucideIcons.clock),
                                size: 15,
                                color: isDone ? AppColors.successGreen : (st == 'cancelled' ? AppColors.errorRed : AppColors.warningOrange),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text((er['title'] ?? 'Rule').toString(),
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.titleColor)),
                                    Text(
                                      er['action_type'] == 'account_upgrade'
                                          ? 'account_upgrade • Unlock ${CurrencyFormatter.format(unl)} on Tier 2 KYC${er['target_service'] != null ? ' • → ${er['target_service']}' : ''}'
                                          : '${er['rule_type']} • ${CurrencyFormatter.format(cur)} / ${CurrencyFormatter.format(tgt)} → Unlock ${CurrencyFormatter.format(unl)}${er['target_service'] != null ? ' • → ${er['target_service']}' : ''}',
                                      style: TextStyle(fontSize: 10.5, color: p.mutedColor),
                                    ),
                                  ],
                                ),
                              ),
                              if (st == 'active')
                                TextButton(
                                  onPressed: () async {
                                    await SupabaseService.client.rpc('admin_cancel_bonus_rule', params: {'p_rule_id': er['id']});
                                    final refreshed = await SupabaseService.client
                                        .from('bonus_unlock_rules')
                                        .select('*')
                                        .eq('profile_id', user['id'])
                                        .order('created_at', ascending: false)
                                        .limit(20);
                                    if (ctx.mounted) {
                                      setModalState(() => existingRules = List<Map<String, dynamic>>.from(refreshed));
                                    }
                                  },
                                  child: const Text('Cancel', style: TextStyle(color: AppColors.errorRed, fontSize: 11)),
                                ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
