import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mspay/core/constants/app_colors.dart';
import 'package:mspay/core/services/provider_router_service.dart';
import 'package:mspay/core/utils/currency_formatter.dart';
import 'admin_shared_widgets.dart';

class AdminDashboardTab extends StatelessWidget {
  final List<Map<String, dynamic>> systemTransactions;
  final List<Map<String, dynamic>> allProfiles;
  final List<Map<String, dynamic>> activeBudgets;
  final List<Map<String, dynamic>> tickets;
  final Map<String, Map<String, dynamic>> vendingBalances;
  final Future<void> Function() onRefresh;
  final void Function(int index) onNavigateTab;

  const AdminDashboardTab({
    super.key,
    required this.systemTransactions,
    required this.allProfiles,
    this.activeBudgets = const [],
    required this.tickets,
    this.vendingBalances = const {},
    required this.onRefresh,
    required this.onNavigateTab,
  });

  String _formatDate(dynamic raw) {
    final dt = raw != null ? DateTime.tryParse(raw.toString()) : null;
    if (dt == null) return '';
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F1115) : const Color(0xFFF6F7F9);
    final cardBg = isDark ? const Color(0xFF161920) : Colors.white;
    final borderColor = isDark ? const Color(0xFF262B36) : Colors.grey.shade200;
    final titleColor = isDark ? const Color(0xFFE6EAF0) : AppColors.textDark;
    final mutedColor = isDark ? const Color(0xFF949DAA) : AppColors.textGrey;
    final emerald = isDark ? const Color(0xFF34D399) : AppColors.successGreen;
    final blue = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final amber = isDark ? const Color(0xFFD1A054) : const Color(0xFFB45309);
    final purple = isDark ? const Color(0xFFA78BFA) : const Color(0xFF6D28D9);
    final red = isDark ? const Color(0xFFF87171) : AppColors.errorRed;

    final availableWallets = allProfiles.fold<double>(
      0.0,
      (sum, u) => sum + ((u['wallet_balance'] as num?)?.toDouble() ?? 0.0),
    );
    final lockedEscrow = activeBudgets.fold<double>(
      0.0,
      (sum, b) => sum + ((b['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final totalUserLiability = availableWallets + lockedEscrow;

    final activeUsersCount = allProfiles.length;
    final kycVerifiedCount = allProfiles
        .where((p) => p['kyc_verified'] == true || ((p['tier'] as num?)?.toInt() ?? 1) >= 2)
        .length;

    double completedVolume = 0.0;
    int completedCount = 0;
    double grossDeposits = 0.0;
    int depositCount = 0;
    double netProfit = 0.0;
    int billTotal = 0;
    int billSuccess = 0;
    int pendingCount = 0;
    int failedBills = 0;

    final verticalCounts = <String, int>{
      'Airtime': 0,
      'Data': 0,
      'Electricity': 0,
      'Cable TV': 0,
      'Betting': 0,
      'Exams': 0,
    };
    final verticalVol = <String, double>{
      'Airtime': 0.0,
      'Data': 0.0,
      'Electricity': 0.0,
      'Cable TV': 0.0,
      'Betting': 0.0,
      'Exams': 0.0,
    };

    for (final tx in systemTransactions) {
      final status = (tx['status'] ?? '').toString().toLowerCase();
      final category = (tx['category'] ?? '').toString().toLowerCase();
      final ref = (tx['reference'] ?? '').toString();
      final title = (tx['title'] ?? '').toString().toLowerCase();
      final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;

      final settleList = tx['settlement_ledger'] is List ? tx['settlement_ledger'] as List : const [];
      for (final entry in settleList) {
        if (entry is Map && entry['net_profit'] != null) {
          netProfit += (entry['net_profit'] as num).toDouble();
        }
      }

      if (category == 'budget') continue;

      if (status == 'pending') pendingCount++;

      if (status == 'success' && !ref.endsWith('-IN') && !ref.startsWith('REFUND-')) {
        completedVolume += amt.abs();
        completedCount++;
      }

      if (category == 'wallet' && status == 'success' && amt > 0 && !ref.startsWith('REFUND-') && !ref.startsWith('ADM-ADJ-')) {
        grossDeposits += amt;
        depositCount++;
      }

      if (category == 'bills') {
        billTotal++;
        if (status == 'success') billSuccess++;
        if (status == 'failed') failedBills++;

        String bucket = 'Exams';
        if (title.contains('airtime')) {
          bucket = 'Airtime';
        } else if (title.contains('data')) {
          bucket = 'Data';
        } else if (title.contains('electric') || title.contains('power') || title.contains('meter')) {
          bucket = 'Electricity';
        } else if (title.contains('dstv') || title.contains('gotv') || title.contains('startimes') || title.contains('cable')) {
          bucket = 'Cable TV';
        } else if (title.contains('bet') || title.contains('sporty')) {
          bucket = 'Betting';
        }
        verticalCounts[bucket] = verticalCounts[bucket]! + 1;
        if (status == 'success') {
          verticalVol[bucket] = verticalVol[bucket]! + amt.abs();
        }
      }
    }

    final successRate = billTotal > 0 ? (billSuccess / billTotal) * 100.0 : 0.0;
    final openTickets = tickets.where((t) => t['status'] != 'resolved' && t['status'] != 'closed').length;
    final recentTx = systemTransactions.take(6).toList();

    Widget buildKpiGrid(List<AdminMetricCard> cards, bool narrow) {
      if (narrow) {
        return GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          mainAxisExtent: 86,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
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
    }

    Widget buildGatewayTile({
      required String title,
      required String providerKey,
      required String fallbackName,
      required String fallbackEnv,
      required IconData icon,
      required Color color,
    }) {
      final info = vendingBalances[providerKey];
      final bal = (info?['balance'] as num?)?.toDouble();
      final env = (info?['environment'] ?? fallbackEnv).toString().toUpperCase();
      final isLive = env == 'LIVE';
      final envColor = isLive ? emerald : amber;

      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1C2029) : const Color(0xFFF6F7F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: mutedColor),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: envColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(env, style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: envColor)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fallbackName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: titleColor),
                    ),
                    if (bal != null)
                      Text(
                        'Float: ${CurrencyFormatter.format(bal)}',
                        style: TextStyle(fontSize: 11, color: mutedColor),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      color: bg,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        color: emerald,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Compact Header Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Executive Overview',
                          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: titleColor),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Live treasury, liabilities, vending performance & gateway floats.',
                          style: TextStyle(color: mutedColor, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: onRefresh,
                    icon: const Icon(LucideIcons.refreshCw, size: 14),
                    label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryForest,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Compact KPI Cards (Row 1 + Row 2)
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 760;
                  return Column(
                    children: [
                      buildKpiGrid([
                        AdminMetricCard(
                          title: 'COMPLETED VOLUME',
                          value: CurrencyFormatter.format(completedVolume),
                          subtitle: '$completedCount settled txns',
                          icon: LucideIcons.activity,
                          accentColor: emerald,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'NET PLATFORM PROFIT',
                          value: CurrencyFormatter.format(netProfit),
                          subtitle: 'Realized ledger margin',
                          icon: LucideIcons.trendingUp,
                          accentColor: emerald,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'USER LIABILITY',
                          value: CurrencyFormatter.format(totalUserLiability),
                          subtitle: '${CurrencyFormatter.format(availableWallets)} avail • ${CurrencyFormatter.format(lockedEscrow)} locked',
                          icon: LucideIcons.landmark,
                          accentColor: blue,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'ACTIVE USERS',
                          value: '$activeUsersCount',
                          subtitle: '$kycVerifiedCount KYC verified',
                          icon: LucideIcons.users,
                          accentColor: purple,
                          isDark: isDark,
                        ),
                      ], narrow),
                      const SizedBox(height: 10),
                      buildKpiGrid([
                        AdminMetricCard(
                          title: 'PAYSTACK DEPOSITS',
                          value: CurrencyFormatter.format(grossDeposits),
                          subtitle: '$depositCount verified top-ups',
                          icon: LucideIcons.arrowDownLeft,
                          accentColor: blue,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'BILL SUCCESS RATE',
                          value: billTotal > 0 ? '${successRate.toStringAsFixed(1)}%' : '—',
                          subtitle: '$billSuccess delivered • $failedBills failed',
                          icon: LucideIcons.checkCircle2,
                          accentColor: billSuccess == billTotal && billTotal > 0 ? emerald : amber,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'LOCKED ESCROW',
                          value: CurrencyFormatter.format(lockedEscrow),
                          subtitle: '${activeBudgets.length} active budget(s)',
                          icon: LucideIcons.lock,
                          accentColor: blue,
                          isDark: isDark,
                        ),
                        AdminMetricCard(
                          title: 'OPEN SUPPORT / PENDING',
                          value: '$openTickets tickets',
                          subtitle: '$pendingCount pending bill(s)',
                          icon: LucideIcons.lifeBuoy,
                          accentColor: openTickets > 0 || pendingCount > 0 ? amber : emerald,
                          isDark: isDark,
                        ),
                      ], narrow),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // Active Gateways + Floats
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(LucideIcons.cpu, size: 17, color: mutedColor),
                            const SizedBox(width: 8),
                            Text('Gateways & Live Floats', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: titleColor)),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: () => onNavigateTab(7),
                          icon: Icon(LucideIcons.settings, size: 13, color: emerald),
                          label: Text('Manage', style: TextStyle(fontSize: 12, color: emerald)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, c) {
                        final tiles = [
                          buildGatewayTile(
                            title: 'CLUBKONNECT',
                            providerKey: 'clubkonnect',
                            fallbackName: ProviderRouterService.activeVendingGateway == 'ClubKonnect'
                                ? 'Primary Vending'
                                : 'Standby Vending',
                            fallbackEnv: ProviderRouterService.activeVendingEnvironment,
                            icon: LucideIcons.radio,
                            color: emerald,
                          ),
                          buildGatewayTile(
                            title: 'VTPASS',
                            providerKey: 'vtpass',
                            fallbackName: ProviderRouterService.activeVendingGateway == 'VTPass'
                                ? 'Primary Vending'
                                : 'Backup Vending',
                            fallbackEnv: 'sandbox',
                            icon: LucideIcons.walletCards,
                            color: purple,
                          ),
                          buildGatewayTile(
                            title: 'PAYMENT GATEWAY',
                            providerKey: 'paystack',
                            fallbackName: ProviderRouterService.activePaymentGateway,
                            fallbackEnv: ProviderRouterService.activePaymentEnvironment,
                            icon: LucideIcons.creditCard,
                            color: blue,
                          ),
                        ];
                        if (c.maxWidth < 720) {
                          return Column(
                            children: [
                              for (int i = 0; i < tiles.length; i++) ...[
                                if (i > 0) const SizedBox(height: 8),
                                Row(children: [tiles[i]]),
                              ],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            for (int i = 0; i < tiles.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              tiles[i],
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Two-column bottom: Product Verticals + Recent Activity
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 900;
                  final verticalsCard = Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Product Vertical Performance', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: titleColor)),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _verticalTile('Airtime', verticalCounts['Airtime']!, verticalVol['Airtime']!, LucideIcons.phone, amber, isDark, borderColor, titleColor, mutedColor),
                            _verticalTile('Data', verticalCounts['Data']!, verticalVol['Data']!, LucideIcons.wifi, emerald, isDark, borderColor, titleColor, mutedColor),
                            _verticalTile('Electricity', verticalCounts['Electricity']!, verticalVol['Electricity']!, LucideIcons.zap, blue, isDark, borderColor, titleColor, mutedColor),
                            _verticalTile('Cable TV', verticalCounts['Cable TV']!, verticalVol['Cable TV']!, LucideIcons.tv, purple, isDark, borderColor, titleColor, mutedColor),
                            _verticalTile('Betting', verticalCounts['Betting']!, verticalVol['Betting']!, LucideIcons.gamepad2, red, isDark, borderColor, titleColor, mutedColor),
                            _verticalTile('Exams', verticalCounts['Exams']!, verticalVol['Exams']!, LucideIcons.graduationCap, mutedColor, isDark, borderColor, titleColor, mutedColor),
                          ],
                        ),
                      ],
                    ),
                  );

                  final recentCard = Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Recent Transactions', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: titleColor)),
                            TextButton(
                              onPressed: () => onNavigateTab(2),
                              child: Text('View All', style: TextStyle(fontSize: 12, color: emerald)),
                            ),
                          ],
                        ),
                        if (recentTx.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text('No transactions recorded yet.', style: TextStyle(fontSize: 12.5, color: mutedColor)),
                          )
                        else
                          for (final tx in recentTx) ...[
                            Builder(builder: (_) {
                              final st = (tx['status'] ?? 'pending').toString().toLowerCase();
                              final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                              final isCredit = amt > 0;
                              final stColor = st == 'success'
                                  ? emerald
                                  : (st == 'pending' ? amber : (st == 'locked' ? blue : (st == 'cancelled' ? mutedColor : red)));
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => onNavigateTab(2),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (tx['title'] ?? 'Transaction').toString(),
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: titleColor),
                                            ),
                                            Text(
                                              '${tx['profiles']?['full_name'] ?? 'User'} • ${_formatDate(tx['created_at'])}',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 10.5, color: mutedColor),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: stColor.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(5),
                                        ),
                                        child: Text(st.toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: stColor)),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        '${isCredit ? '+' : '-'}${CurrencyFormatter.format(amt.abs())}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: (st == 'failed' || st == 'cancelled') ? mutedColor : (st == 'locked' ? blue : (isCredit ? emerald : titleColor)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                      ],
                    ),
                  );

                  if (!wide) {
                    return Column(
                      children: [
                        verticalsCard,
                        const SizedBox(height: 14),
                        recentCard,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: verticalsCard),
                      const SizedBox(width: 14),
                      Expanded(flex: 6, child: recentCard),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // Quick Navigation Strip
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onNavigateTab(1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.headphones, color: amber, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('$openTickets Open Support Ticket(s)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: titleColor)),
                            ),
                            Icon(LucideIcons.chevronRight, size: 16, color: mutedColor),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onNavigateTab(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.barChart2, color: emerald, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('Open Accounting & Treasury Ledger', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: titleColor)),
                            ),
                            Icon(LucideIcons.chevronRight, size: 16, color: mutedColor),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _verticalTile(
    String label,
    int count,
    double volume,
    IconData icon,
    Color color,
    bool isDark,
    Color borderColor,
    Color titleColor,
    Color mutedColor,
  ) {
    return Container(
      width: 148,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C2029) : const Color(0xFFF6F7F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: titleColor)),
                Text('$count tx • ${CurrencyFormatter.format(volume)}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: mutedColor)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
