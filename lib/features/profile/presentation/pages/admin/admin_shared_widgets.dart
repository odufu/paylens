import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/core/services/supabase_service.dart';

class AdminMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color accentColor;
  final bool isDark;

  const AdminMetricCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.accentColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161E1A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: accentColor.withValues(alpha: 0.12),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10, fontWeight: FontWeight.bold,
                    color: AppColors.textGrey, letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : AppColors.textDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Users Tab — registered users table with role switcher, search/filter, and wallet management modals.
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
  String _userSearchQuery = '';
  String _userRoleFilter = 'All';
  String _userSortFilter = 'Newest';

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final totalUsers = widget.registeredUsers.length;
    final totalWalletBal = widget.registeredUsers.fold<double>(
      0.0, (sum, u) => sum + ((u['wallet_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final totalCashbackBal = widget.registeredUsers.fold<double>(
      0.0, (sum, u) => sum + ((u['cashback_balance'] as num?)?.toDouble() ?? 0.0),
    );

    final filteredUsers = widget.registeredUsers.where((u) {
      final q = _userSearchQuery.toLowerCase();
      final name = (u['full_name'] ?? '').toString().toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final phone = (u['phone'] ?? '').toString().toLowerCase();
      final id = (u['id'] ?? '').toString().toLowerCase();
      final matchesQ = q.isEmpty || name.contains(q) || email.contains(q) || phone.contains(q) || id.contains(q);
      final role = (u['role'] ?? 'user').toString().toLowerCase();
      final matchesRole = _userRoleFilter == 'All' || role == _userRoleFilter.toLowerCase();
      return matchesQ && matchesRole;
    }).toList();

    if (_userSortFilter == 'Highest Wallet') {
      filteredUsers.sort((a, b) => ((b['wallet_balance'] as num?)?.toDouble() ?? 0.0).compareTo((a['wallet_balance'] as num?)?.toDouble() ?? 0.0));
    } else if (_userSortFilter == 'Highest Cashback') {
      filteredUsers.sort((a, b) => ((b['cashback_balance'] as num?)?.toDouble() ?? 0.0).compareTo((a['cashback_balance'] as num?)?.toDouble() ?? 0.0));
    } else {
      filteredUsers.sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    }

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      color: AppColors.primaryForest,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Registered Users & Access Roles',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : AppColors.textDark,
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.refreshCw, size: 18),
                  onPressed: widget.onRefresh,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Summary Metrics
            Row(
              children: [
                Expanded(child: AdminMetricCard(title: 'TOTAL REGISTERED USERS', value: '$totalUsers', icon: LucideIcons.users, accentColor: AppColors.primaryForest, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'USER BALANCES HELD', value: CurrencyFormatter.format(totalWalletBal), icon: LucideIcons.wallet, accentColor: AppColors.successGreen, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'TOTAL REWARDS DISBURSED', value: CurrencyFormatter.format(totalCashbackBal), icon: LucideIcons.gift, accentColor: Colors.amber, isDark: isDark)),
              ],
            ),
            const SizedBox(height: 20),

            // Search & Filters Row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (val) => setState(() => _userSearchQuery = val),
                    decoration: InputDecoration(
                      hintText: 'Search by user name, email, phone...',
                      prefixIcon: const Icon(LucideIcons.search, size: 18),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF161E1A) : Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade300)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                DropdownButton<String>(
                  value: _userRoleFilter,
                  dropdownColor: isDark ? const Color(0xFF161E1A) : Colors.white,
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Roles')),
                    DropdownMenuItem(value: 'Admin', child: Text('Super Admin')),
                    DropdownMenuItem(value: 'Accountant', child: Text('Accountant')),
                    DropdownMenuItem(value: 'Support', child: Text('Support Agent')),
                    DropdownMenuItem(value: 'User', child: Text('Standard User')),
                  ],
                  onChanged: (val) => setState(() => _userRoleFilter = val ?? 'All'),
                ),
                const SizedBox(width: 12),
                DropdownButton<String>(
                  value: _userSortFilter,
                  dropdownColor: isDark ? const Color(0xFF161E1A) : Colors.white,
                  items: const [
                    DropdownMenuItem(value: 'Newest', child: Text('Sort: Newest')),
                    DropdownMenuItem(value: 'Highest Wallet', child: Text('Sort: Highest Balance')),
                    DropdownMenuItem(value: 'Highest Cashback', child: Text('Sort: Highest Rewards')),
                  ],
                  onChanged: (val) => setState(() => _userSortFilter = val ?? 'Newest'),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Users Table
            if (widget.isLoadingUsers)
              const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AppColors.primaryForest)))
            else if (filteredUsers.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(40), child: Text('No users match search criteria.')))
            else
              Card(
                color: isDark ? const Color(0xFF161E1A) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200)),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(color: isDark ? Colors.white10 : Colors.grey.shade100, borderRadius: const BorderRadius.vertical(top: Radius.circular(14))),
                      child: Row(
                        children: [
                          _hdr('USER / PROFILE', isDark, flex: 3),
                          _hdr('PHONE', isDark, flex: 2),
                          _hdr('WALLET', isDark, flex: 2),
                          _hdr('REWARDS', isDark, flex: 2),
                          _hdr('ACTIONS', isDark, flex: 2),
                        ],
                      ),
                    ),
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredUsers.length,
                      separatorBuilder: (context, index) => Divider(height: 1, color: isDark ? Colors.white10 : Colors.grey.shade200),
                      itemBuilder: (context, index) {
                        final user = filteredUsers[index];
                        final name = user['full_name'] ?? 'User';
                        final email = user['email'] ?? 'N/A';
                        final phone = user['phone'] ?? 'N/A';
                        final wallet = (user['wallet_balance'] as num?)?.toDouble() ?? 0.0;
                        final cashback = (user['cashback_balance'] as num?)?.toDouble() ?? 0.0;
                        final role = (user['role'] ?? 'user').toString().toLowerCase();

                        Color roleBadgeColor = AppColors.primaryForest;
                        String roleText = 'USER';
                        if (role == 'admin') {
                          roleBadgeColor = Colors.purple;
                          roleText = 'SUPER ADMIN';
                        } else if (role == 'accountant') {
                          roleBadgeColor = Colors.blue;
                          roleText = 'ACCOUNTANT';
                        } else if (role == 'support') {
                          roleBadgeColor = Colors.orange;
                          roleText = 'SUPPORT AGENT';
                        }

                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Expanded(flex: 3, child: Row(children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: roleBadgeColor.withValues(alpha: 0.2),
                                  child: Text(
                                    name.isNotEmpty ? name[0].toUpperCase() : 'U',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: roleBadgeColor),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Row(children: [
                                    Expanded(child: Text(name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isDark ? Colors.white : AppColors.textDark), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    Container(
                                      margin: const EdgeInsets.only(left: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(color: roleBadgeColor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
                                      child: Text(roleText, style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: roleBadgeColor)),
                                    ),
                                  ]),
                                  const SizedBox(height: 2),
                                  Text(email, style: const TextStyle(fontSize: 10, color: AppColors.textGrey), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ])),
                              ])),
                              Expanded(flex: 2, child: Text(phone, style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : AppColors.textDark), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              Expanded(flex: 2, child: Text(CurrencyFormatter.format(wallet), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.successGreen))),
                              Expanded(flex: 2, child: Text(CurrencyFormatter.format(cashback), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amber))),
                              Expanded(flex: 2, child: Row(children: [
                                IconButton(
                                  icon: const Icon(LucideIcons.listOrdered, size: 16),
                                  color: AppColors.primaryForest,
                                  tooltip: 'View User Transactions',
                                  onPressed: () => widget.onViewUserTransactions(user),
                                ),
                                IconButton(
                                  icon: const Icon(LucideIcons.shieldAlert, size: 16),
                                  color: roleBadgeColor,
                                  tooltip: 'Change Role / Manage Account',
                                  onPressed: () => _showUserDetailModal(context, user, isDark),
                                ),
                              ])),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hdr(String text, bool isDark, {int flex = 1}) => Expanded(
        flex: flex,
        child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: isDark ? Colors.white70 : AppColors.textGrey)),
      );

  void _showUserDetailModal(BuildContext context, Map<String, dynamic> user, bool isDark) {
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            backgroundColor: isDark ? const Color(0xFF161E1A) : Colors.white,
            child: Container(
              width: MediaQuery.of(context).size.width * 0.85,
              constraints: const BoxConstraints(maxWidth: 600),
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Manage User Access Role & Wallet', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.x)),
                      ],
                    ),
                    const Divider(height: 20),

                    // User Info Header
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white10 : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: AppColors.primaryForest,
                          child: Text(
                            (user['full_name'] ?? 'U')[0].toUpperCase(),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(user['full_name'] ?? 'Guest User', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          Text(user['email'] ?? 'No email', style: const TextStyle(color: AppColors.textGrey, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text('Phone: ${user['phone'] ?? 'N/A'}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        ])),
                      ]),
                    ),
                    const SizedBox(height: 20),

                    // SECTION 1: ROLE SWITCHER SELECTION
                    const Text('Assign System Access Role:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      decoration: BoxDecoration(
                        border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedRole,
                          isExpanded: true,
                          dropdownColor: isDark ? const Color(0xFF161E1A) : Colors.white,
                          items: const [
                            DropdownMenuItem(value: 'admin', child: Text('👑 Super Admin (Full Unrestricted Access)')),
                            DropdownMenuItem(value: 'accountant', child: Text('💼 Accountant (Dashboard, Transactions Audit & Ledgers)')),
                            DropdownMenuItem(value: 'support', child: Text('🎧 Support Agent (Support Desk & User Accounts)')),
                            DropdownMenuItem(value: 'user', child: Text('👤 Standard User (Customer App Access Only)')),
                          ],
                          onChanged: (val) {
                            if (val != null) setModalState(() => selectedRole = val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        onPressed: isSavingRole ? null : () async {
                          setModalState(() => isSavingRole = true);
                          try {
                            // Call atomic update_user_role RPC or table fallback
                            try {
                              await SupabaseService.client.rpc('update_user_role', params: {
                                'target_user_id': user['id'],
                                'new_role': selectedRole,
                              });
                            } catch (_) {
                              await SupabaseService.client.from('profiles').update({'role': selectedRole}).eq('id', user['id']);
                            }

                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('User role updated to ${selectedRole.toUpperCase()}!'), backgroundColor: AppColors.successGreen),
                              );
                              Navigator.pop(context);
                              widget.onRefresh();
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Failed to update user role: $e'), backgroundColor: AppColors.errorRed),
                              );
                            }
                          } finally {
                            setModalState(() => isSavingRole = false);
                          }
                        },
                        icon: isSavingRole
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(LucideIcons.shieldCheck, size: 16),
                        label: const Text('Update User Access Role', style: TextStyle(fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.purple,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),

                    const Divider(height: 32),

                    // SECTION 2: WALLET ADJUSTMENT & CREDIT
                    const Text('Wallet Balance Overview:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.successGreen.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                        child: Column(children: [
                          const Text('WALLET BALANCE', style: TextStyle(fontSize: 10, color: AppColors.textGrey, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text(CurrencyFormatter.format(currentWallet), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.successGreen)),
                        ]),
                      )),
                      const SizedBox(width: 12),
                      Expanded(child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                        child: Column(children: [
                          const Text('REWARDS CASHBACK', style: TextStyle(fontSize: 10, color: AppColors.textGrey, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text(CurrencyFormatter.format(cashback), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.amber)),
                        ]),
                      )),
                    ]),
                    const SizedBox(height: 16),

                    const Text('Manual Wallet Balance Credit / Adjustment:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: creditController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Credit Amount (₦)', hintText: 'Enter amount to credit user wallet'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteController,
                      decoration: const InputDecoration(labelText: 'Adjustment Reason / Note', hintText: 'e.g., Manual refund or admin adjustment'),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final amtStr = creditController.text.trim();
                          final amt = double.tryParse(amtStr);
                          if (amt == null || amt <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a valid credit amount.'), backgroundColor: AppColors.errorRed));
                            return;
                          }

                          try {
                            final note = noteController.text.trim().isNotEmpty ? noteController.text.trim() : 'Manual admin credit';
                            await SupabaseService.client.rpc('process_admin_wallet_credit', params: {
                              'p_user_id': user['id'],
                              'p_amount': amt,
                              'p_reason': note,
                            });

                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Successfully credited ${CurrencyFormatter.format(amt)} to user wallet!'), backgroundColor: AppColors.successGreen),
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
                        icon: const Icon(LucideIcons.plusCircle, size: 18),
                        label: const Text('Execute Wallet Credit', style: TextStyle(fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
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
