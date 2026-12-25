import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/supabase_service.dart';
import 'package:mspay/core/theme/theme_provider.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'package:mspay/features/auth/presentation/state/auth_provider.dart';
import 'package:mspay/features/dashboard/presentation/pages/main_navigation_holder.dart';
import 'package:mspay/features/profile/presentation/pages/profile_screen.dart';
import 'admin/admin_excel_table.dart';
import 'admin/admin_operations_tab.dart';
import 'admin/admin_shared_widgets.dart';

/// Dedicated Customer Care (`support` role) least-privilege workbench.
/// Agents can triage/claim/resolve tickets, requery pending bills, unlock PIN lockouts,
/// inspect stuck budgets/schedules, flag suspicious accounts, send targeted customer updates,
/// and escalate refund / fee-waiver requests to Super Admins (Maker-Checker).
/// Zero access to Pricing, Provider API Keys, Broadcast Studio, Accounting Ledger, or Role Management.
class SupportConsoleScreen extends StatefulWidget {
  final bool isRootHome;
  const SupportConsoleScreen({super.key, this.isRootHome = false});

  @override
  State<SupportConsoleScreen> createState() => _SupportConsoleScreenState();
}

class _SupportConsoleScreenState extends State<SupportConsoleScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _customerSearchCtrl = TextEditingController();

  List<Map<String, dynamic>> _tickets = [];
  List<Map<String, dynamic>> _transactions = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _budgets = [];
  List<Map<String, dynamic>> _fundingAttempts = [];

  bool _isLoadingTickets = false;
  bool _isLoadingTx = false;
  bool _isLoadingCustomers = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _customerSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoadingTickets = true;
      _isLoadingTx = true;
      _isLoadingCustomers = true;
    });

    await Future.wait([
      () async {
        try {
          final res = await SupabaseService.client
              .from('support_tickets')
              .select('*, profiles!profile_id(full_name, phone, email, avatar_url), assignee:profiles!assigned_to(full_name, role)')
              .order('created_at', ascending: false);
          _tickets = List<Map<String, dynamic>>.from(res);
        } catch (e) {
          debugPrint('SupportConsole tickets load error: $e');
        } finally {
          if (mounted) setState(() => _isLoadingTickets = false);
        }
      }(),
      () async {
        try {
          final res = await SupabaseService.client
              .from('transactions')
              .select('*, profiles(full_name, phone, email)')
              .order('created_at', ascending: false)
              .limit(500);
          _transactions = List<Map<String, dynamic>>.from(res);
        } catch (e) {
          debugPrint('SupportConsole tx load error: $e');
        } finally {
          if (mounted) setState(() => _isLoadingTx = false);
        }
      }(),
      () async {
        try {
          final results = await Future.wait([
            SupabaseService.client
                .from('profiles')
                .select('id, full_name, phone, email, avatar_url, role, kyc_verified, kyc_tier, wallet_balance, cashback_balance, account_status, freeze_reason, pin_failed_attempts, pin_locked_until, preferred_language, created_at')
                .order('created_at', ascending: false)
                .limit(500),
            SupabaseService.client
                .from('budgets')
                .select('*')
                .order('created_at', ascending: false)
                .limit(500),
            SupabaseService.client
                .from('wallet_funding_attempts')
                .select('*')
                .order('created_at', ascending: false)
                .limit(500),
          ]);
          _customers = List<Map<String, dynamic>>.from(results[0]);
          _budgets = List<Map<String, dynamic>>.from(results[1]);
          _fundingAttempts = List<Map<String, dynamic>>.from(results[2]);
        } catch (e) {
          debugPrint('SupportConsole customers/budgets load error: $e');
        } finally {
          if (mounted) setState(() => _isLoadingCustomers = false);
        }
      }(),
    ]);
  }

  Future<Map<String, dynamic>?> _requeryTransaction(String vendorRef) async {
    try {
      final response = await SupabaseService.client.functions.invoke(
        'vtpass',
        body: {
          'endpoint': 'requery',
          'body': {'vendor_reference': vendorRef},
        },
      );
      if (response.data is Map) {
        final data = Map<String, dynamic>.from(response.data as Map);
        await _loadData();
        return data;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Requery failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
    return null;
  }

  Future<void> _resolveTicket(String ticketId) async {
    try {
      await SupabaseService.client.rpc('support_update_ticket', params: {
        'p_ticket_id': ticketId,
        'p_status': 'resolved',
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ticket marked resolved & customer notified!'), backgroundColor: AppColors.successGreen),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to resolve ticket: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  Future<void> _escalateRefundToAdmin(Map<String, dynamic> tx) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request Admin Refund Approval'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Reference: ${tx['reference']}'),
            Text('Amount: ${CurrencyFormatter.format(((tx['amount'] as num?)?.toDouble() ?? 0).abs())}'),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Reason / Verification Note',
                hintText: 'e.g. Debited but provider confirmed failed order',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
            child: const Text('Escalate to Admin'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirm != true || !mounted) return;

    final linkedTicket = _tickets.where((t) => t['transaction_id']?.toString() == tx['id']?.toString()).firstOrNull;
    if (linkedTicket == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Open a linked ticket for this customer to attach the refund approval request.')),
      );
      return;
    }

    try {
      await SupabaseService.client.rpc('support_request_admin_action', params: {
        'p_ticket_id': linkedTicket['id'].toString(),
        'p_action_type': 'refund_tx',
        'p_tx_id': tx['id'].toString(),
        'p_amount': ((tx['amount'] as num?)?.toDouble() ?? 0).abs(),
        'p_reason': reason.isEmpty ? 'Verified failed transaction — requesting refund' : reason,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Refund request escalated to Admin for approval!'), backgroundColor: AppColors.successGreen),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Escalation failed: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  void _openCustomerCareDrawer(Map<String, dynamic> customer) {
    final p = AdminTablePalette.of(context);
    final cid = customer['id'].toString();
    final custTx = _transactions.where((t) => t['profile_id']?.toString() == cid).take(12).toList();
    final custBudgets = _budgets.where((b) => b['profile_id']?.toString() == cid).toList();
    final custFunding = _fundingAttempts.where((f) => f['profile_id']?.toString() == cid).take(8).toList();
    final lockedUntilRaw = customer['pin_locked_until']?.toString();
    final isPinLocked = lockedUntilRaw != null &&
        (DateTime.tryParse(lockedUntilRaw)?.isAfter(DateTime.now()) ?? false);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.primaryForest.withValues(alpha: 0.16),
                  child: const Icon(LucideIcons.user, color: AppColors.primaryForest),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (customer['full_name'] ?? 'Customer').toString(),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.titleColor),
                      ),
                      Text(
                        '${customer['phone'] ?? 'No phone'} • Tier ${customer['kyc_tier'] ?? 1} • ${(customer['account_status'] ?? 'active').toString().toUpperCase()}',
                        style: TextStyle(fontSize: 11.5, color: p.mutedColor),
                      ),
                    ],
                  ),
                ),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(LucideIcons.x)),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                adminExcelPill('Wallet: ${CurrencyFormatter.format((customer['wallet_balance'] as num?)?.toDouble() ?? 0)}', p.emerald),
                adminExcelPill('Cashback: ${CurrencyFormatter.format((customer['cashback_balance'] as num?)?.toDouble() ?? 0)}', p.blueMuted),
                adminExcelPill('Lang: ${(customer['preferred_language'] ?? 'en').toString().toUpperCase()}', p.purpleMuted),
                if (isPinLocked) adminExcelPill('PIN LOCKED', p.redMuted),
              ],
            ),
            const SizedBox(height: 16),

            // Safe Support Quick Actions
            Text('CUSTOMER CARE ACTIONS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.mutedColor)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _promptUnlockPin(ctx, customer),
                  icon: const Icon(LucideIcons.unlock, size: 15),
                  label: const Text('Unlock PIN Lockout'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
                ),
                OutlinedButton.icon(
                  onPressed: () => _promptSendUpdate(ctx, customer),
                  icon: const Icon(LucideIcons.bellRing, size: 15),
                  label: const Text('Send Update'),
                ),
                OutlinedButton.icon(
                  onPressed: customer['account_status'] == 'frozen' ? null : () => _promptFlagReview(ctx, customer),
                  icon: const Icon(LucideIcons.shieldAlert, size: 15, color: Colors.orange),
                  label: const Text('Flag Under Review'),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Recent Transactions
            Text('RECENT TRANSACTIONS (${custTx.length})', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.mutedColor)),
            const SizedBox(height: 8),
            if (custTx.isEmpty)
              Text('No transactions found.', style: TextStyle(color: p.mutedColor, fontSize: 12))
            else
              ...custTx.map((tx) {
                final st = (tx['status'] ?? '').toString().toLowerCase();
                final hasVendorRef = (tx['vendor_reference'] ?? '').toString().isNotEmpty;
                return Card(
                  color: p.inputFill,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    title: Text('${tx['title']} (${CurrencyFormatter.format(((tx['amount'] as num?)?.toDouble() ?? 0).abs())})',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.titleColor)),
                    subtitle: Text('${tx['reference']} • ${st.toUpperCase()}', style: TextStyle(fontSize: 11, color: p.mutedColor)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (st == 'pending' && hasVendorRef)
                          IconButton(
                            tooltip: 'Requery Pending Tx',
                            icon: const Icon(LucideIcons.refreshCw, size: 16, color: Colors.orange),
                            onPressed: () async {
                              final r = await _requeryTransaction(tx['vendor_reference'].toString());
                              if (ctx.mounted && r != null) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(content: Text('Status: ${r['status']} — ${r['remark'] ?? ''}')),
                                );
                              }
                            },
                          ),
                        if (st == 'failed' || st == 'pending')
                          IconButton(
                            tooltip: 'Escalate Refund to Admin',
                            icon: Icon(LucideIcons.flag, size: 16, color: p.redMuted),
                            onPressed: () => _escalateRefundToAdmin(tx),
                          ),
                      ],
                    ),
                  ),
                );
              }),

            if (custFunding.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('RECENT TRANSFER FUNDING ATTEMPTS (${custFunding.length})', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.mutedColor)),
              const SizedBox(height: 8),
              ...custFunding.map((f) {
                final st = (f['status'] ?? 'pending').toString().toLowerCase();
                final col = st == 'success' ? p.emerald : (st == 'failed' ? p.redMuted : (st == 'expired' ? p.amberMuted : p.blueMuted));
                return Card(
                  color: p.inputFill,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(
                      '${CurrencyFormatter.format((f['gross_amount'] as num?)?.toDouble() ?? 0)} → ${f['bank_name'] ?? 'Bank'} ${f['account_number'] ?? ''}',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: p.titleColor),
                    ),
                    subtitle: Text('${f['reference']} • ${st.toUpperCase()}${(f['failure_reason'] ?? '').toString().isNotEmpty ? ' • ${f['failure_reason']}' : ''}',
                        style: TextStyle(fontSize: 10.5, color: p.mutedColor)),
                    trailing: adminExcelPill(st.toUpperCase(), col),
                  ),
                );
              }),
            ],

            if (custBudgets.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('BUDGETS (${custBudgets.length})', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.mutedColor)),
              const SizedBox(height: 8),
              ...custBudgets.map((b) => Card(
                    color: p.inputFill,
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text('${b['title']} (${b['service_type']})', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: p.titleColor)),
                      subtitle: Text('Status: ${b['status']} • ₦${b['amount']} • Auto: ${b['is_automatic']}',
                          style: TextStyle(fontSize: 11, color: p.mutedColor)),
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _promptUnlockPin(BuildContext sheetCtx, Map<String, dynamic> customer) async {
    final reasonCtrl = TextEditingController(text: 'Verified customer identity via chat');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unlock Transaction PIN Lockout'),
        content: TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Verification Reason')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
            child: const Text('Unlock PIN'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true) return;
    try {
      await SupabaseService.client.rpc('support_unlock_pin', params: {
        'p_profile_id': customer['id'].toString(),
        'p_reason': reason,
      });
      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PIN lockout cleared and customer notified!'), backgroundColor: AppColors.successGreen),
        );
        _loadData();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to unlock PIN: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  Future<void> _promptFlagReview(BuildContext sheetCtx, Map<String, dynamic> customer) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Flag Account Under Review'),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Reason for flagging'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
            child: const Text('Flag Account'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (ok != true || reason.isEmpty) return;
    try {
      await SupabaseService.client.rpc('support_flag_account_review', params: {
        'p_profile_id': customer['id'].toString(),
        'p_reason': reason,
      });
      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Account flagged for Admin review.'), backgroundColor: Colors.orange),
        );
        _loadData();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to flag account: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  Future<void> _promptSendUpdate(BuildContext sheetCtx, Map<String, dynamic> customer) async {
    final titleCtrl = TextEditingController(text: 'Update on Your PayLenze Request');
    final bodyCtrl = TextEditingController();
    String actionType = 'support';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Send Customer In-App Update'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 8),
              TextField(controller: bodyCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Message')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: actionType,
                decoration: const InputDecoration(labelText: 'Quick Button Action'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(value: 'support', child: Text('Open Support Chat')),
                  DropdownMenuItem(value: 'history', child: Text('View Transaction History')),
                  DropdownMenuItem(value: 'kyc', child: Text('Open BVN Verification')),
                  DropdownMenuItem(value: 'budget', child: Text('Open Budgeting')),
                ],
                onChanged: (v) => setDlg(() => actionType = v ?? 'support'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryForest, foregroundColor: Colors.white),
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );
    final t = titleCtrl.text.trim();
    final b = bodyCtrl.text.trim();
    titleCtrl.dispose();
    bodyCtrl.dispose();
    if (ok != true || t.isEmpty || b.isEmpty) return;

    try {
      await SupabaseService.client.rpc('support_send_customer_update', params: {
        'p_profile_id': customer['id'].toString(),
        'p_title': t,
        'p_body': b,
        'p_action_type': actionType,
      });
      if (sheetCtx.mounted) Navigator.pop(sheetCtx);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Customer notified!'), backgroundColor: AppColors.successGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send update: $e'), backgroundColor: AppColors.errorRed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AdminTablePalette.of(context);
    final q = _customerSearchCtrl.text.trim().toLowerCase();
    final filteredCustomers = q.isEmpty
        ? _customers
        : _customers.where((c) {
            return (c['full_name'] ?? '').toString().toLowerCase().contains(q) ||
                (c['phone'] ?? '').toString().toLowerCase().contains(q) ||
                (c['email'] ?? '').toString().toLowerCase().contains(q);
          }).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF161920) : AppColors.primaryForest,
        foregroundColor: Colors.white,
        title: Row(
          children: [
            const Icon(LucideIcons.headphones, size: 20),
            const SizedBox(width: 8),
            const Text('Customer Care Desk', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.purple.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(99),
              ),
              child: const Text('SUPPORT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(isDark ? LucideIcons.sun : LucideIcons.moon, size: 19),
            onPressed: () => Provider.of<ThemeProvider>(context, listen: false).toggleTheme(!isDark),
          ),
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            onPressed: _loadData,
          ),
          if (widget.isRootHome) ...[
            IconButton(
              icon: const Icon(LucideIcons.smartphone, size: 19),
              tooltip: 'Switch to User App',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MainNavigationHolder()),
              ),
            ),
            IconButton(
              icon: const Icon(LucideIcons.logOut, size: 18),
              tooltip: 'Log Out',
              onPressed: () => Provider.of<AuthProvider>(context, listen: false).signOut(),
            ),
          ],
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: isDark ? const Color(0xFF3B8C6C) : AppColors.accentLime,
          labelColor: isDark ? Colors.white : AppColors.accentLime,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(
              icon: Badge(
                isLabelVisible: _tickets.any((t) => t['admin_unread'] == true),
                backgroundColor: AppColors.errorRed,
                child: const Icon(LucideIcons.messageSquare, size: 18),
              ),
              text: 'Tickets',
            ),
            const Tab(icon: Icon(LucideIcons.users, size: 18), text: 'Customers'),
            const Tab(icon: Icon(LucideIcons.user, size: 18), text: 'Profile'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          AdminOperationsTab(
            tickets: _tickets,
            systemTransactions: _transactions,
            allBudgets: _budgets,
            isLoadingTickets: _isLoadingTickets,
            isLoadingTransactions: _isLoadingTx,
            onRefresh: _loadData,
            onResolveTicket: _resolveTicket,
            onRequeryTransaction: _requeryTransaction,
            onRefundTransaction: _escalateRefundToAdmin,
            onInspectCustomer: (profileId) {
              for (final c in _customers) {
                if (c['id']?.toString() == profileId) {
                  _openCustomerCareDrawer(c);
                  return;
                }
              }
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Customer profile not loaded yet. Tap Refresh.')),
              );
            },
          ),
          // Customer Lookup Workbench
          Container(
            color: p.bg,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final openCount = _tickets.where((t) => t['status'] != 'resolved' && t['status'] != 'closed').length;
                    final pinLockedCount = _customers.where((c) {
                      final r = c['pin_locked_until']?.toString();
                      return r != null && (DateTime.tryParse(r)?.isAfter(DateTime.now()) ?? false);
                    }).length;
                    return Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 74,
                            child: AdminMetricCard(
                              title: 'OPEN TICKETS',
                              value: '$openCount',
                              icon: LucideIcons.inbox,
                              accentColor: p.amberMuted,
                              isDark: isDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 74,
                            child: AdminMetricCard(
                              title: 'PIN LOCKED USERS',
                              value: '$pinLockedCount',
                              icon: LucideIcons.lock,
                              accentColor: p.redMuted,
                              isDark: isDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 74,
                            child: AdminMetricCard(
                              title: 'CUSTOMERS',
                              value: '${_customers.length}',
                              icon: LucideIcons.users,
                              accentColor: p.emerald,
                              isDark: isDark,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _customerSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 13, color: p.titleColor),
                  decoration: InputDecoration(
                    hintText: 'Search customer by name, phone (Wallet ID), or email...',
                    prefixIcon: Icon(LucideIcons.search, size: 16, color: p.mutedColor),
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.gridColor)),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: AdminExcelTable<Map<String, dynamic>>(
                    isLoading: _isLoadingCustomers,
                    rows: filteredCustomers,
                    footerSummary: '${filteredCustomers.length} customer(s)',
                    footerHint: 'Tap any customer to inspect transactions, unlock PIN, or send updates',
                    onRowTap: _openCustomerCareDrawer,
                    columns: [
                      AdminExcelColumn(
                        key: 'name',
                        label: 'Customer',
                        defaultWidth: 185,
                        cellBuilder: (_, c, _, pal) => adminExcelText((c['full_name'] ?? 'User').toString(), color: pal.titleColor, weight: FontWeight.w600),
                      ),
                      AdminExcelColumn(
                        key: 'phone',
                        label: 'Wallet ID / Phone',
                        defaultWidth: 150,
                        cellBuilder: (_, c, _, pal) => adminExcelText((c['phone'] ?? '').toString(), color: pal.mutedColor, monospace: true),
                      ),
                      AdminExcelColumn(
                        key: 'tier',
                        label: 'Tier',
                        defaultWidth: 80,
                        align: TextAlign.center,
                        cellBuilder: (_, c, _, pal) => adminExcelPill('T${c['kyc_tier'] ?? 1}', c['kyc_verified'] == true ? pal.emerald : pal.amberMuted),
                      ),
                      AdminExcelColumn(
                        key: 'status',
                        label: 'Status',
                        defaultWidth: 120,
                        align: TextAlign.center,
                        cellBuilder: (_, c, _, pal) {
                          final st = (c['account_status'] ?? 'active').toString();
                          return adminExcelPill(
                            st.toUpperCase(),
                            st == 'active' ? pal.emerald : (st == 'frozen' ? pal.redMuted : pal.amberMuted),
                          );
                        },
                      ),
                      AdminExcelColumn(
                        key: 'balance',
                        label: 'Balance',
                        defaultWidth: 130,
                        align: TextAlign.right,
                        cellBuilder: (_, c, _, pal) => adminExcelText(
                          CurrencyFormatter.format((c['wallet_balance'] as num?)?.toDouble() ?? 0),
                          color: pal.titleColor,
                          weight: FontWeight.w700,
                          align: TextAlign.right,
                          tabular: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const ProfileScreen(isEmbeddedInAdmin: true),
        ],
      ),
    );
  }
}
