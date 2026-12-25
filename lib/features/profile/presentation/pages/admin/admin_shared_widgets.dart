import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'admin_excel_table.dart';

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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
  final bool isLoadingUsers;
  final Future<void> Function() onRefresh;
  final void Function(Map<String, dynamic> user) onViewUserTransactions;

  const AdminUsersTab({
    super.key,
    required this.registeredUsers,
    required this.systemTransactions,
    required this.isLoadingUsers,
    required this.onRefresh,
    required this.onViewUserTransactions,
  });

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  final TextEditingController _searchController = TextEditingController();
  String _userRoleFilter = 'All';
  String _userKycFilter = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
    final staffCount = widget.registeredUsers.where((u) {
      final r = (u['role'] ?? 'user').toString().toLowerCase();
      return r == 'admin' || r == 'accountant' || r == 'support';
    }).length;

    final q = _searchController.text.trim().toLowerCase();
    final filteredUsers = widget.registeredUsers.where((u) {
      final name = (u['full_name'] ?? '').toString().toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final phone = (u['phone'] ?? '').toString().toLowerCase();
      final id = (u['id'] ?? '').toString().toLowerCase();
      final matchesQ = q.isEmpty ||
          name.contains(q) ||
          email.contains(q) ||
          phone.contains(q) ||
          id.contains(q);
      final role = (u['role'] ?? 'user').toString().toLowerCase();
      final matchesRole = _userRoleFilter == 'All' || role == _userRoleFilter.toLowerCase();
      final verified = u['kyc_verified'] == true;
      final matchesKyc = _userKycFilter == 'All' ||
          (_userKycFilter == 'Verified' && verified) ||
          (_userKycFilter == 'Unverified' && !verified);
      return matchesQ && matchesRole && matchesKyc;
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
        cellBuilder: (_, u, __, pal) => adminExcelText((u['full_name'] ?? 'User').toString(), color: pal.titleColor, weight: FontWeight.w600),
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
        defaultWidth: 120,
        minWidth: 90,
        align: TextAlign.right,
        comparator: (a, b) => ((a['cashback_balance'] as num?)?.toDouble() ?? 0).compareTo((b['cashback_balance'] as num?)?.toDouble() ?? 0),
        cellBuilder: (_, u, __, pal) => adminExcelText(
          CurrencyFormatter.format(((u['cashback_balance'] as num?)?.toDouble() ?? 0.0)),
          color: pal.mutedColor,
          tabular: true,
          align: TextAlign.right,
        ),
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
                AdminMetricCard(title: 'TOTAL CASHBACK', value: CurrencyFormatter.format(totalCashbackBal), icon: LucideIcons.gift, accentColor: p.blueMuted, isDark: isDark),
                AdminMetricCard(title: 'ADMINS & STAFF', value: '$staffCount', icon: LucideIcons.shieldCheck, accentColor: p.purpleMuted, isDark: isDark),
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
                  label: 'KYC Status',
                  value: _userKycFilter,
                  width: 138,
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
                ElevatedButton.icon(
                  onPressed: widget.isLoadingUsers ? null : widget.onRefresh,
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
              onRowTap: (user) => _showUserDetailModal(context, user, p),
              footerSummary: '${filteredUsers.length} of $totalUsers users  •  $staffCount staff/admins',
              footerHint: 'Tap any row to manage role/wallet • Drag column edges to resize',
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
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: p.headerBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.gridColor)),
                            child: Column(children: [
                              Text('WALLET BALANCE', style: TextStyle(fontSize: 10, color: p.mutedColor, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(CurrencyFormatter.format(currentWallet), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.emerald)),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: p.headerBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.gridColor)),
                            child: Column(children: [
                              Text('CASHBACK BALANCE', style: TextStyle(fontSize: 10, color: p.mutedColor, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(CurrencyFormatter.format(cashback), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.titleColor)),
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
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
