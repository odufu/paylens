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

/// Users Tab — registered users table with search/filter and user management modals.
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
      final matchesQ = q.isEmpty ||
          name.contains(q) || email.contains(q) || phone.contains(q) || id.contains(q);
      final role = (u['role'] ?? 'user').toString().toLowerCase();
      final matchesRole = _userRoleFilter == 'All' || role == _userRoleFilter.toLowerCase();
      return matchesQ && matchesRole;
    }).toList();

    if (_userSortFilter == 'Highest Wallet') {
      filteredUsers.sort((a, b) =>
          ((b['wallet_balance'] as num?)?.toDouble() ?? 0.0)
              .compareTo((a['wallet_balance'] as num?)?.toDouble() ?? 0.0));
    } else if (_userSortFilter == 'Highest Cashback') {
      filteredUsers.sort((a, b) =>
          ((b['cashback_balance'] as num?)?.toDouble() ?? 0.0)
              .compareTo((a['cashback_balance'] as num?)?.toDouble() ?? 0.0));
    } else {
      filteredUsers.sort((a, b) =>
          (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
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
                  'Registered Users & Accounts',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : AppColors.textDark,
                  ),
                ),
                Text('$totalUsers Total Users', style: const TextStyle(fontSize: 12, color: AppColors.textGrey, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: AdminMetricCard(title: 'TOTAL USERS', value: '$totalUsers', icon: LucideIcons.users, accentColor: AppColors.primaryForest, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'WALLET CAPITAL', value: CurrencyFormatter.format(totalWalletBal), icon: LucideIcons.wallet, accentColor: AppColors.successGreen, isDark: isDark)),
                const SizedBox(width: 12),
                Expanded(child: AdminMetricCard(title: 'CASHBACK POOL', value: CurrencyFormatter.format(totalCashbackBal), icon: LucideIcons.coins, accentColor: Colors.amber, isDark: isDark)),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (val) => setState(() => _userSearchQuery = val),
              decoration: InputDecoration(
                hintText: 'Search by user name, email, phone number, or ID...',
                prefixIcon: const Icon(LucideIcons.search, size: 20),
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.02),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Role:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                const SizedBox(width: 8),
                ...['All', 'user', 'admin'].map((role) {
                  final isSelected = _userRoleFilter == role;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: ChoiceChip(
                      label: Text(role.toUpperCase()),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _userRoleFilter = role),
                      selectedColor: AppColors.primaryForest.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        color: isSelected ? AppColors.primaryForest : (isDark ? Colors.white70 : AppColors.textDark),
                        fontSize: 11, fontWeight: FontWeight.bold,
                      ),
                    ),
                  );
                }),
                const Spacer(),
                DropdownButton<String>(
                  value: _userSortFilter,
                  dropdownColor: isDark ? const Color(0xFF1E201E) : Colors.white,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppColors.textDark),
                  underline: const SizedBox(),
                  icon: const Icon(LucideIcons.arrowUpDown, size: 14),
                  items: ['Newest', 'Highest Wallet', 'Highest Cashback']
                      .map((s) => DropdownMenuItem(value: s, child: Text('Sort: $s')))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _userSortFilter = val);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (widget.isLoadingUsers)
              const Center(child: Padding(padding: EdgeInsets.all(48.0), child: CircularProgressIndicator(color: AppColors.primaryForest)))
            else if (filteredUsers.isEmpty)
              const Center(child: Padding(padding: EdgeInsets.all(48.0), child: Text('No users matching your search criteria found.', style: TextStyle(color: AppColors.textGrey))))
            else
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161E1A) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.03),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                      ),
                      child: Row(
                        children: [
                          _hdr('USER PROFILE', isDark, flex: 3),
                          _hdr('CONTACT', isDark, flex: 2),
                          _hdr('WALLET BAL', isDark, flex: 2),
                          _hdr('CASHBACK', isDark, flex: 2),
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

                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              Expanded(flex: 3, child: Row(children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: role == 'admin'
                                      ? Colors.purple.withValues(alpha: 0.2)
                                      : AppColors.primaryForest.withValues(alpha: 0.15),
                                  child: Text(
                                    name.isNotEmpty ? name[0].toUpperCase() : 'U',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: role == 'admin' ? Colors.purple : AppColors.primaryForest),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Row(children: [
                                    Expanded(child: Text(name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: isDark ? Colors.white : AppColors.textDark), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    if (role == 'admin')
                                      Container(
                                        margin: const EdgeInsets.only(left: 4),
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(color: Colors.purple.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4)),
                                        child: const Text('ADMIN', style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.purple)),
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
                                  icon: const Icon(LucideIcons.userCheck, size: 16),
                                  color: isDark ? Colors.white70 : AppColors.textDark,
                                  tooltip: 'Manage / Credit User',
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
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('User Profile & Wallet Adjust', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.x)),
                      ],
                    ),
                    const Divider(height: 20),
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
                          Text('Phone: ${user['phone'] ?? 'N/A'} • Role: ${(user['role'] ?? 'user').toString().toUpperCase()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                        ])),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.successGreen.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('WALLET BALANCE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                          const SizedBox(height: 4),
                          Text(CurrencyFormatter.format(currentWallet), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.successGreen)),
                        ]),
                      )),
                      const SizedBox(width: 12),
                      Expanded(child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('CASHBACK BALANCE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                          const SizedBox(height: 4),
                          Text(CurrencyFormatter.format(cashback), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.amber)),
                        ]),
                      )),
                    ]),
                    const SizedBox(height: 16),
                    TextField(
                      controller: creditController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Credit / Debit Amount (₦)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteController,
                      decoration: InputDecoration(
                        labelText: 'Note / Reason',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final amtText = creditController.text.trim();
                          final amount = double.tryParse(amtText);
                          final reason = noteController.text.trim();
                          final adminId = SupabaseService.client.auth.currentUser?.id;
                          final userId = user['id'];

                          if (amount == null || amount == 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Please enter a valid non-zero amount'), backgroundColor: AppColors.errorRed),
                            );
                            return;
                          }

                          try {
                            if (userId != null && adminId != null) {
                              await SupabaseService.client.rpc('process_admin_wallet_credit', params: {
                                'p_user_id': userId,
                                'p_amount': amount,
                                'p_admin_id': adminId,
                                'p_reason': reason.isEmpty ? 'Admin wallet adjustment' : reason,
                              });
                              if (context.mounted) {
                                Navigator.pop(context);
                                widget.onRefresh();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Successfully adjusted user wallet by ${CurrencyFormatter.format(amount)}!'), backgroundColor: AppColors.successGreen),
                                );
                              }
                            } else {
                              throw Exception('User ID or Admin authentication context is missing.');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Wallet adjustment failed: $e'), backgroundColor: AppColors.errorRed),
                              );
                            }
                          }
                        },
                        icon: const Icon(LucideIcons.save, size: 16),
                        label: const Text('Execute Atomic Balance Adjustment'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryForest,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
}
